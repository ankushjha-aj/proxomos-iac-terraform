# Proxomos-IAC local dashboard backend (Windows PowerShell 5.1, no extra installs).
# Serves http://localhost:<Port> only. Edits <ProjectDir>/config.yml and the vm_passwords
# block of <ProjectDir>/terraform/terraform.tfvars, and runs terraform in <ProjectDir>/terraform.
#   -ProjectDir  path to the Terraform project (the folder holding config.yml).
#                Default: the parent folder of this dashboard, or $env:PROXOMOS_IAC_DIR.
param([int]$Port = 8790, [switch]$NoBrowser, [string]$ProjectDir = $env:PROXOMOS_IAC_DIR)
$ErrorActionPreference = 'Stop'

$Here = $PSScriptRoot
if (-not $ProjectDir) { $ProjectDir = Split-Path -Parent $Here }
$Root = (Resolve-Path $ProjectDir).Path
if (-not (Test-Path (Join-Path $Root 'config.yml')) -or -not (Test-Path (Join-Path $Root 'terraform'))) {
  Write-Host "  Terraform project not found at '$Root' (needs config.yml and terraform\)." -ForegroundColor Red
  Write-Host '  Run with: start-dashboard.bat -ProjectDir C:\path\to\proxomos-iac-terraform   (Mac: ./start-dashboard.command -ProjectDir ~/path/to/project)'
  exit 1
}
$TfDir    = Join-Path $Root 'terraform'
$CfgPath  = Join-Path $Root 'config.yml'
$VarsPath = Join-Path $TfDir 'terraform.tfvars'
$UiPath   = Join-Path $Here 'index.html'
$RunDir   = Join-Path $Here '.run'
$LogPath  = Join-Path $RunDir 'job.log'
$PlanFile = Join-Path $TfDir 'tfplan'
New-Item -ItemType Directory -Force $RunDir | Out-Null

# Windows PowerShell 5.1 or PowerShell 7 on Windows / macOS / Linux.
$OnWindows = ($PSVersionTable.PSVersion.Major -lt 6) -or $IsWindows
$Curl = if ($OnWindows) { 'curl.exe' } else { 'curl' }

$Utf8  = New-Object Text.UTF8Encoding $false
$Token = [guid]::NewGuid().ToString('N')   # required on every POST (blocks other websites)
$env:TF_IN_AUTOMATION = '1'

$script:Job    = $null
$script:JobSeq = 0
$script:Plan   = $null
$StdKeys = @('name','vm_id','ip','username','cpu','memory_mb','disk_gb')

# ---------------------------------------------------------------- config.yml
function ConvertFrom-YamlScalar([string]$v) {
  $v = $v.Trim()
  if ($v -match '^\[(.*)\]$') {
    return ,@($Matches[1].Split(',') | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ -ne '' })
  }
  $v = $v.Trim('"', "'")
  if ($v -match '^-?\d+$') { return [int64]$v }
  return $v
}

function Read-Config {
  $defaults = [ordered]@{}
  $servers  = New-Object Collections.ArrayList
  $section = $null; $cur = $null
  foreach ($raw in [IO.File]::ReadAllLines($CfgPath)) {
    if ($raw -match '^\s*#' -or $raw.Trim() -eq '') { continue }
    $line = $raw -replace '\s+#.*$', ''
    if ($line -match '^(defaults|servers):') { $section = $Matches[1]; $cur = $null; continue }
    if ($section -eq 'defaults' -and $line -match '^\s+([a-z_]+):\s*(.*)$') {
      $defaults[$Matches[1]] = ConvertFrom-YamlScalar $Matches[2]; continue
    }
    if ($section -eq 'servers') {
      if ($line -match '^\s*-\s+([a-z_]+):\s*(.*)$') {
        $cur = [ordered]@{}; [void]$servers.Add($cur)
        $cur[$Matches[1]] = ConvertFrom-YamlScalar $Matches[2]; continue
      }
      if ($cur -and $line -match '^\s+([a-z_]+):\s*(.*)$') { $cur[$Matches[1]] = ConvertFrom-YamlScalar $Matches[2] }
    }
  }
  @{ defaults = $defaults; servers = $servers }
}

function Format-YamlValue($v) {
  if ($v -is [Collections.IList]) { return '[' + (($v | ForEach-Object { Format-YamlValue $_ }) -join ', ') + ']' }
  $s = [string]$v
  if ($s -match '^[A-Za-z0-9._/:-]+$') { return $s }
  return '"' + $s.Replace('\', '\\').Replace('"', '\"') + '"'
}

# Keeps everything above "servers:" (header + defaults) verbatim; rewrites the server list.
function Write-Config($servers) {
  $out = New-Object Collections.Generic.List[string]
  foreach ($l in [IO.File]::ReadAllLines($CfgPath)) { if ($l -match '^servers:') { break }; $out.Add($l) }
  if ($servers.Count -eq 0) { $out.Add('servers: []') } else {
    $out.Add('servers:')
    foreach ($s in $servers) {
      $first = $true
      foreach ($k in $s.Keys) {
        $prefix = '    '; if ($first) { $prefix = '  - ' }
        $out.Add($prefix + $k + ': ' + (Format-YamlValue $s[$k])); $first = $false
      }
      $out.Add('')
    }
  }
  foreach ($l in @(
      '  # Example: copy-paste the block above and edit it, like this',
      '  # (or use the dashboard: dashboard\start-dashboard.bat):',
      '  # - name: ankush-web-01', '  #   vm_id: 102', '  #   ip: 192.168.64.22/24', '  #   username: ankush',
      '  #   cpu: 2', '  #   memory_mb: 2048', '  #   disk_gb: 20')) { $out.Add($l) }
  [IO.File]::WriteAllText($CfgPath, (($out -join "`n").TrimEnd() + "`n"), $Utf8)
}

# ---------------------------------------------------------------- terraform.tfvars
function ConvertTo-HclString([string]$s) { $s.Replace('\', '\\').Replace('"', '\"').Replace('${', '$${').Replace('%{', '%%{') }
function ConvertFrom-HclString([string]$s) { ([regex]::Replace($s, '\\(.)', '$1')).Replace('$${', '${').Replace('%%{', '%{') }
function Read-Tfvars { [IO.File]::ReadAllText($VarsPath) }
function Get-TfvarString([string]$text, [string]$key) {
  $m = [regex]::Match($text, '(?m)^\s*' + $key + '\s*=\s*"((?:[^"\\]|\\.)*)"')
  if ($m.Success) { ConvertFrom-HclString $m.Groups[1].Value }
}
$PwBlock = '(?ms)^[ \t]*vm_passwords\s*=\s*\{(.*?)^[ \t]*\}[ \t]*\r?\n?'
function Read-Passwords {
  $h = [ordered]@{}
  $m = [regex]::Match((Read-Tfvars), $PwBlock)
  if ($m.Success) {
    foreach ($e in [regex]::Matches($m.Groups[1].Value, '"([^"]+)"\s*=\s*"((?:[^"\\]|\\.)*)"')) {
      $h[$e.Groups[1].Value] = ConvertFrom-HclString $e.Groups[2].Value
    }
  }
  $h
}
function Write-Passwords($h) {
  $t = [regex]::Replace((Read-Tfvars), $PwBlock, '')
  $t = [regex]::Replace($t, '(?m)^# Console password per server.*\r?\n', '')
  $t = $t.TrimEnd() + "`n`n# Console password per server (managed by the dashboard)`nvm_passwords = {`n"
  foreach ($k in $h.Keys) { $t += '  "' + $k + '" = "' + (ConvertTo-HclString $h[$k]) + "`"`n" }
  $t += "}`n"
  [IO.File]::WriteAllText($VarsPath, $t, $Utf8)
}

function Get-ConfigHash {
  $bytes = [byte[]]([IO.File]::ReadAllBytes($CfgPath) + [IO.File]::ReadAllBytes($VarsPath))
  [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes))
}

# ---------------------------------------------------------------- validation
function ConvertTo-Int($v, [string]$label, [ref]$errs) {
  $n = 0L
  if ($null -eq $v -or -not [int64]::TryParse(([string]$v).Trim(), [ref]$n)) { $errs.Value += "$label must be a whole number."; return $null }
  return $n
}

function Test-Server($s, $orig, $servers, $defaults) {
  $e = @()
  if ($s.name -notmatch '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$') { $e += 'Name: lowercase letters, digits and "-" only (no spaces, max 63, cannot start/end with "-"). It becomes the hostname.' }
  if ($s.username -notmatch '^[a-z_][a-z0-9_-]{0,31}$' -or $s.username -eq 'root') { $e += 'Username: lowercase Linux user name, not "root".' }
  if ($null -ne $s.vm_id -and ($s.vm_id -lt 100 -or $s.vm_id -gt 999999)) { $e += 'VM ID must be between 100 and 999999.' }
  if ($s.vm_id -eq 9000) { $e += 'VM ID 9000 is the Ubuntu template.' }
  if ($null -ne $s.cpu -and ($s.cpu -lt 1 -or $s.cpu -gt 2)) { $e += 'CPU: 1 or 2 cores (the Proxmox host has 2).' }
  if ($null -ne $s.memory_mb -and ($s.memory_mb -lt 512 -or $s.memory_mb -gt 5120)) { $e += 'RAM: 512 to 5120 MB (the Proxmox host has about 5.8 GB).' }
  if ($null -ne $s.disk_gb -and ($s.disk_gb -lt 8 -or $s.disk_gb -gt 100)) { $e += 'Disk: 8 to 100 GB (the template disk is 8 GB).' }
  $ipOk = $false
  if ($s.ip -match '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})/(\d{1,2})$') {
    $oct = 1..4 | ForEach-Object { [int]$Matches[$_] }
    $ipOk = (@($oct | Where-Object { $_ -gt 255 }).Count -eq 0) -and [int]$Matches[5] -ge 8 -and [int]$Matches[5] -le 30
  }
  if (-not $ipOk) { $e += 'IP must look like 192.168.64.21/24 (address/prefix).' }
  else {
    # Reserved: network and broadcast addresses, the gateway, and the Proxmox host itself.
    $addr = ($s.ip -split '/')[0]; $last = [int](($addr -split '\.')[3])
    $gw = [string]$defaults.gateway
    $pveHost = ''; $ep = Get-TfvarString (Read-Tfvars) 'pve_endpoint'
    if ($ep -match '^https?://([0-9.]+)[:/]') { $pveHost = $Matches[1] }
    if ($last -eq 0 -or $last -eq 255) { $e += "IP $addr is a network or broadcast address." }
    elseif ($gw -and $addr -eq $gw) { $e += "IP $addr is the gateway." }
    elseif ($pveHost -and $addr -eq $pveHost) { $e += "IP $addr is the Proxmox host." }
    elseif ($gw -and ((($addr -split '\.')[0..2]) -join '.') -ne ((($gw -split '\.')[0..2]) -join '.')) { $e += "IP must be in the gateway's network ($((($gw -split '\.')[0..2]) -join '.').x)." }
  }
  foreach ($o in $servers) {
    if ($orig -and $o.name -eq $orig) { continue }
    if ($o.name -eq $s.name) { $e += "Name '$($s.name)' is already used." }
    if ([string]$o.vm_id -eq [string]$s.vm_id) { $e += "VM ID $($s.vm_id) is already used by $($o.name)." }
    if (($o.ip -split '/')[0] -eq ($s.ip -split '/')[0]) { $e += "IP $($s.ip) is already used by $($o.name)." }
  }
  if ($orig) {
    $old = $servers | Where-Object { $_.name -eq $orig } | Select-Object -First 1
    if ($old -and $old.disk_gb -and $s.disk_gb -lt [int64]$old.disk_gb) { $e += "Disk cannot shrink (currently $($old.disk_gb) GB)." }
  }
  if ($null -ne $s.password -and $s.password -match '[\x00-\x1f\x7f]') { $e += 'Password cannot contain control characters or line breaks.' }
  ,$e
}

# ---------------------------------------------------------------- terraform jobs
$Actions = @{
  init     = 'init -input=false -no-color'
  validate = 'validate -no-color'
  plan     = 'plan -input=false -no-color -detailed-exitcode -out=tfplan'
  apply    = 'apply -input=false -no-color tfplan'
  output   = 'output -no-color'
}

function Test-JobRunning { $null -ne $script:Job -and $null -eq $script:Job.exit }

function Update-Job {
  $j = $script:Job
  if ($j -and $null -eq $j.exit -and $j.proc.HasExited) {
    $j.exit = $j.proc.ExitCode
    $j.ended = (Get-Date).ToString('HH:mm:ss')
    $text = (Read-Log 0).text
    if ($j.action -eq 'plan') {
      $script:Plan = @{ hash = $j.hash; exit = $j.exit; summary = ([regex]::Match($text, '(?m)^(Plan: .*|No changes\..*)$')).Value.Trim() }
    } elseif ($j.action -eq 'apply') {
      $script:Plan = $null
      Remove-Item $PlanFile -ErrorAction SilentlyContinue
    }
  }
}

function Start-TfJob([string]$action) {
  $tfArgs = $Actions[$action]
  $script:JobSeq++
  [IO.File]::WriteAllText($LogPath, "> terraform $tfArgs`r`n`r`n", $Utf8)
  if ($OnWindows) {
    $psi = New-Object Diagnostics.ProcessStartInfo 'cmd.exe', ('/c terraform ' + $tfArgs + ' >> "' + $LogPath + '" 2>&1')
  } else {
    $psi = New-Object Diagnostics.ProcessStartInfo '/bin/sh'
    $psi.ArgumentList.Add('-c')
    $psi.ArgumentList.Add('terraform ' + $tfArgs + " >> '" + $LogPath.Replace("'", "'\''") + "' 2>&1")
  }
  $psi.WorkingDirectory = $TfDir
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $p = [Diagnostics.Process]::Start($psi)
  $script:Job = @{ id = $script:JobSeq; action = $action; proc = $p; exit = $null; hash = (Get-ConfigHash); started = (Get-Date).ToString('HH:mm:ss'); ended = $null }
}

function Read-Log([long]$offset) {
  if (-not (Test-Path $LogPath)) { return @{ text = ''; offset = 0 } }
  $fs = [IO.File]::Open($LogPath, 'Open', 'Read', 'ReadWrite')
  try {
    if ($offset -gt $fs.Length) { $offset = 0 }
    [void]$fs.Seek($offset, 'Begin')
    $n = [int][Math]::Min($fs.Length - $offset, 4MB)
    $buf = New-Object byte[] $n
    $r = $fs.Read($buf, 0, $n)
    @{ text = $Utf8.GetString($buf, 0, $r); offset = $offset + $r }
  } finally { $fs.Close() }
}

function Get-PlanState {
  if (-not $script:Plan) { return 'none' }
  if ($script:Plan.exit -eq 1) { return 'error' }
  if ($script:Plan.hash -ne (Get-ConfigHash)) { return 'stale' }
  if ($script:Plan.exit -eq 0) { return 'nochanges' }
  if (-not (Test-Path $PlanFile)) { return 'none' }
  return 'ready'
}

# ---------------------------------------------------------------- Proxmox live status
function Get-PveStatus {
  try {
    $t = Read-Tfvars
    $tok = Get-TfvarString $t 'pve_api_token'
    $ep = Get-TfvarString $t 'pve_endpoint'; if (-not $ep) { $ep = 'https://localhost:8006/' }; $ep = $ep.TrimEnd('/')
    $node = Get-TfvarString $t 'pve_node'; if (-not $node) { $node = 'pve' }
    $h = "Authorization: PVEAPIToken=$tok"
    $vms = (& $Curl -sk -m 5 -H $h "$ep/api2/json/nodes/$node/qemu" | ConvertFrom-Json).data
    $st  = (& $Curl -sk -m 5 -H $h "$ep/api2/json/nodes/$node/status" | ConvertFrom-Json).data
    $ds  = (& $Curl -sk -m 5 -H $h "$ep/api2/json/nodes/$node/storage/local-lvm/status" | ConvertFrom-Json).data
    @{
      online   = $true
      node     = $node
      mem_used = $st.memory.used; mem_total = $st.memory.total; cpus = $st.cpuinfo.cpus
      disk_avail = $ds.avail; disk_total = $ds.total
      vms = @($vms | ForEach-Object { @{ vmid = $_.vmid; name = $_.name; status = $_.status; template = [int]$_.template; maxmem = $_.maxmem; cpus = $_.cpus
                                         mem = $_.mem; cpu = $_.cpu; uptime = $_.uptime; maxdisk = $_.maxdisk; netin = $_.netin; netout = $_.netout; tags = $_.tags } })
    }
  } catch { @{ online = $false; error = $_.Exception.Message } }
}

# ---------------------------------------------------------------- HTTP
function Send-Text($ctx, [string]$body, [string]$type, [int]$code = 200) {
  $b = $Utf8.GetBytes($body)
  $ctx.Response.StatusCode = $code
  $ctx.Response.ContentType = "$type; charset=utf-8"
  $ctx.Response.Headers['Cache-Control'] = 'no-store'
  $ctx.Response.Headers['X-Frame-Options'] = 'DENY'
  $ctx.Response.OutputStream.Write($b, 0, $b.Length)
  $ctx.Response.Close()
}
function Send-Json($ctx, $obj, [int]$code = 200) { Send-Text $ctx (ConvertTo-Json -InputObject $obj -Depth 8 -Compress) 'application/json' $code }
function Read-Body($req) {
  $sr = New-Object IO.StreamReader($req.InputStream, $Utf8)
  $t = $sr.ReadToEnd(); $sr.Close()
  if ($t) { $t | ConvertFrom-Json } else { $null }
}

function Get-State {
  $cfg = Read-Config; $pw = Read-Passwords
  $list = @(foreach ($s in $cfg.servers) {
    $o = [ordered]@{}
    foreach ($k in $cfg.defaults.Keys) { $o[$k] = $cfg.defaults[$k] }
    foreach ($k in $s.Keys) { $o[$k] = $s[$k] }
    $o['password_set'] = $pw.Contains([string]$s.name)
    $o
  })
  $j = $null
  if ($script:Job) { $j = @{ id = $script:Job.id; action = $script:Job.action; running = (Test-JobRunning); exit = $script:Job.exit; started = $script:Job.started; ended = $script:Job.ended } }
  $summary = ''; if ($script:Plan) { $summary = $script:Plan.summary }
  @{
    servers = $list
    defaults = $cfg.defaults
    job = $j
    plan = @{ state = (Get-PlanState); summary = $summary }
    initialized = (Test-Path (Join-Path $TfDir '.terraform'))
    ssh_jump = $(if ($null -ne ($j2 = Get-TfvarString (Read-Tfvars) 'ssh_jump')) { $j2 } else { 'root@127.0.0.1:2222' })
    project = $Root
  }
}

function Save-Server($b) {
  if (Test-JobRunning) { throw 'Terraform is running; wait for it to finish.' }
  $cfg = Read-Config
  $orig = [string]$b.original_name
  $errs = @()
  $in = $b.server
  $s = [ordered]@{
    name      = ([string]$in.name).Trim()
    vm_id     = ConvertTo-Int $in.vm_id 'VM ID' ([ref]$errs)
    ip        = ([string]$in.ip).Trim()
    username  = ([string]$in.username).Trim()
    cpu       = ConvertTo-Int $in.cpu 'CPU' ([ref]$errs)
    memory_mb = ConvertTo-Int $in.memory_mb 'RAM' ([ref]$errs)
    disk_gb   = ConvertTo-Int $in.disk_gb 'Disk' ([ref]$errs)
  }
  if ($s.ip -and $s.ip -notmatch '/') { $s.ip = $s.ip + '/24' }
  $check = [pscustomobject]@{} ; foreach ($k in $s.Keys) { $check | Add-Member $k $s[$k] }
  $check | Add-Member password ([string]$b.password)
  $errs += Test-Server $check $orig $cfg.servers $cfg.defaults
  if ($errs.Count) { return @{ ok = $false; errors = $errs } }

  $servers = New-Object Collections.ArrayList
  $replaced = $false
  foreach ($o in $cfg.servers) {
    if ($orig -and $o.name -eq $orig) {
      foreach ($k in $o.Keys) { if ($StdKeys -notcontains $k) { $s[$k] = $o[$k] } }   # keep extra fields (tags, gateway...)
      [void]$servers.Add($s); $replaced = $true
    } else { [void]$servers.Add($o) }
  }
  if (-not $replaced) { [void]$servers.Add($s) }
  Write-Config $servers

  $pw = Read-Passwords
  if ($orig -and $orig -ne $s.name -and $pw.Contains($orig)) { $pw[$s.name] = $pw[$orig]; $pw.Remove($orig) }
  if ([string]$b.password -ne '') { $pw[$s.name] = [string]$b.password }
  if ($b.clear_password -and $pw.Contains($s.name)) { $pw.Remove($s.name) }
  Write-Passwords $pw
  @{ ok = $true; recreate = [bool]($orig -and ($orig -ne $s.name)) }
}

function Remove-Server($b) {
  if (Test-JobRunning) { throw 'Terraform is running; wait for it to finish.' }
  $cfg = Read-Config
  $servers = New-Object Collections.ArrayList
  foreach ($o in $cfg.servers) { if ($o.name -ne [string]$b.name) { [void]$servers.Add($o) } }
  Write-Config $servers
  $pw = Read-Passwords
  if ($pw.Contains([string]$b.name)) { $pw.Remove([string]$b.name); Write-Passwords $pw }
  @{ ok = $true }
}

# Console password of one server: the one set in terraform.tfvars, otherwise the random one
# Terraform generated (kept in the local state file). Only ever returned for an explicit POST.
function Get-ServerPassword($b) {
  $name = [string]$b.name
  if (-not ((Read-Config).servers | Where-Object { $_.name -eq $name })) { return @{ error = "No server named '$name' in config.yml." } }
  $pw = Read-Passwords
  if ($pw.Contains($name)) { return @{ ok = $true; password = $pw[$name]; source = 'tfvars' } }
  $statePath = Join-Path (Join-Path $TfDir 'state') 'terraform.tfstate'
  if (Test-Path $statePath) {
    $st = [IO.File]::ReadAllText($statePath, $Utf8) | ConvertFrom-Json
    foreach ($r in $st.resources) {
      if ($r.type -eq 'random_password' -and $r.name -eq 'vm') {
        foreach ($i in $r.instances) { if ($i.index_key -eq $name) { return @{ ok = $true; password = $i.attributes.result; source = 'random' } } }
      }
    }
  }
  @{ error = 'No password yet: Terraform creates the random password on the first Apply.' }
}

function Invoke-Route($ctx) {
  $req = $ctx.Request
  $route = $req.HttpMethod + ' ' + $req.Url.AbsolutePath
  if ($req.Headers['Host'] -ne "localhost:$Port") { Send-Text $ctx 'Forbidden' 'text/plain' 403; return }
  if ($req.HttpMethod -eq 'POST' -and $req.Headers['X-Dash-Token'] -ne $Token) { Send-Json $ctx @{ error = 'Session expired: reload the page.' } 403; return }
  Update-Job

  if ($route -eq 'GET /') {
    Send-Text $ctx (([IO.File]::ReadAllText($UiPath, $Utf8)).Replace('__DASH_TOKEN__', $Token)) 'text/html'
  } elseif ($route -eq 'GET /api/state') {
    Send-Json $ctx (Get-State)
  } elseif ($route -eq 'GET /api/proxmox') {
    Send-Json $ctx (Get-PveStatus)
  } elseif ($route -eq 'GET /api/log') {
    $off = 0L; [void][int64]::TryParse($req.QueryString['offset'], [ref]$off)
    Send-Json $ctx (Read-Log $off)
  } elseif ($route -eq 'POST /api/server') {
    $r = Save-Server (Read-Body $req)
    if ($r.ok) { Send-Json $ctx $r } else { Send-Json $ctx $r 400 }
  } elseif ($route -eq 'POST /api/server/password') {
    $r = Get-ServerPassword (Read-Body $req)
    if ($r.ok) { Send-Json $ctx $r } else { Send-Json $ctx $r 404 }
  } elseif ($route -eq 'POST /api/server/delete') {
    Send-Json $ctx (Remove-Server (Read-Body $req))
  } elseif ($route -eq 'POST /api/run') {
    $a = [string](Read-Body $req).action
    if (-not $Actions.ContainsKey($a)) { Send-Json $ctx @{ error = "Unknown action '$a'." } 400; return }
    if (Test-JobRunning) { Send-Json $ctx @{ error = 'Terraform is already running.' } 409; return }
    if ($a -eq 'apply' -and (Get-PlanState) -ne 'ready') { Send-Json $ctx @{ error = 'Run Plan first. Apply only runs a fresh plan with changes.' } 409; return }
    if ($a -eq 'plan') { $script:Plan = $null }
    Start-TfJob $a
    Send-Json $ctx @{ ok = $true; id = $script:JobSeq }
  } else {
    Send-Json $ctx @{ error = 'Not found' } 404
  }
}

$listener = New-Object Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host ''
Write-Host "  Proxomos-IAC dashboard running at  http://localhost:$Port" -ForegroundColor Green
Write-Host '  Keep this window open. Press Ctrl+C (or close it) to stop.'
Write-Host ''
if (-not $NoBrowser) {
  if ($IsMacOS) { & open "http://localhost:$Port/" }
  elseif ($IsLinux) { & xdg-open "http://localhost:$Port/" 2>$null }
  else { Start-Process "http://localhost:$Port/" }
}
try {
  while ($listener.IsListening) {
    $task = $listener.GetContextAsync()
    while (-not $task.AsyncWaitHandle.WaitOne(300)) { }
    $ctx = $task.GetAwaiter().GetResult()
    try { Invoke-Route $ctx }
    catch {
      Write-Host ("  error: " + $_.Exception.Message) -ForegroundColor Yellow
      try { Send-Json $ctx @{ error = $_.Exception.Message } 500 } catch { }
    }
  }
} finally { $listener.Stop() }
