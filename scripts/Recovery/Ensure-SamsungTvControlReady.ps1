param(
  [string]$TvIp = '192.168.1.173',
  [string]$SdbSerial = '192.168.1.173:26101',
  [ValidateSet('Runtime','Install')]
  [string]$Mode = 'Runtime',
  [int]$PingCount = 4
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$displayScript = Join-Path $root 'Ensure-SunshineTizenStable1080p60.ps1'
$sdb = 'F:\backup\windowsapps\INSTALLED\tv\tizen\tizen-studio\tools\sdb.exe'
$nodeCandidates = @(
  'C:\Program Files\nodejs\node.exe',
  'C:\Users\micha\AppData\Local\OpenAI\CodexPatchedMobileSlash\app\resources\node.exe',
  'F:\study\projects\resumeLinkedinSender\runtime\node\node.exe'
)
$tvControl = 'C:\Users\micha\.codex\tools\tv\samsung-tv-control.js'

if (-not (Test-Path -LiteralPath $sdb)) {
  throw "sdb.exe is missing: $sdb"
}

$node = $nodeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $node) {
  $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
  if ($nodeCommand) { $node = $nodeCommand.Source }
}
if (-not $node) {
  throw 'node.exe was not found in known locations or PATH'
}

if (Test-Path -LiteralPath $displayScript) {
  & $displayScript -VerifyOnly | Out-Null
}

$svc = Get-Service -Name SunshineService -ErrorAction SilentlyContinue
if (-not $svc) {
  throw 'SunshineService is missing'
}
if ($svc.Status -ne 'Running') {
  Start-Service -Name SunshineService
  Start-Sleep -Seconds 4
}

$pings = @(Test-Connection -ComputerName $TvIp -Count $PingCount)
if ($pings.Count -ne $PingCount) {
  throw "Samsung TV ping loss: expected $PingCount replies, got $($pings.Count)"
}

$info = & $node $tvControl info 2>&1
if ($LASTEXITCODE -ne 0) {
  throw "Samsung TV control info failed: $($info -join "`n")"
}
$infoText = $info -join "`n"
if ($infoText -notmatch '"developerMode":\s*"1"') {
  throw "Samsung TV Developer Mode is not reported as enabled: $infoText"
}
if ($Mode -eq 'Runtime') {
  if ($infoText -notmatch '"developerIP":\s*"(127\.0\.0\.1|1\.0\.0\.127)"') {
    throw "Samsung TV Developer Host IP is not the TizenBrew runtime localhost value 127.0.0.1: $infoText"
  }

  Write-Output 'SAMSUNG_TV_RUNTIME_CONTROL_READY'
  Write-Output "TV control IP: $TvIp"
  Write-Output 'Developer Host IP: 127.0.0.1'
  Write-Output 'TizenBrew runtime mode: ready'
  Write-Output 'External SDB install mode: skipped by design'
  return
}

if ($infoText -notmatch '"developerIP":\s*"192\.168\.1\.129"') {
  throw "Samsung TV Developer Host PC IP is not 192.168.1.129 for install mode: $infoText"
}

& $sdb start-server | Out-Null
$devicesBefore = & $sdb devices 2>&1
if (($devicesBefore -join "`n") -notmatch [regex]::Escape($SdbSerial)) {
  & $sdb connect $SdbSerial | Out-Null
}
$devices = & $sdb devices 2>&1
$devicesText = $devices -join "`n"
if ($devicesText -notmatch ([regex]::Escape($SdbSerial) + '\s+device')) {
  throw "Samsung TV SDB is not connected as device: $devicesText"
}

$state = & $sdb -s $SdbSerial get-state 2>&1
if (($state -join "`n").Trim() -ne 'device') {
  throw "Samsung TV SDB state is not device: $($state -join "`n")"
}

Write-Output 'SAMSUNG_TV_CONTROL_READY'
Write-Output "SDB: $SdbSerial device"
Write-Output 'Developer Host PC IP: 192.168.1.129'
Write-Output 'Samsung REST/WebSocket control: ready'
