param(
  [string]$TvIp = '192.168.1.173',
  [string]$AppId = 'xvvl3S1bvH.TizenBrewStandalone',
  [string]$SdbSerial = '192.168.1.173:26101'
)

$ErrorActionPreference = 'Stop'

$nodeCandidates = @(
  'C:\Program Files\nodejs\node.exe',
  'C:\Users\micha\AppData\Local\OpenAI\CodexPatchedMobileSlash\app\resources\node.exe',
  'F:\study\projects\resumeLinkedinSender\runtime\node\node.exe'
)
$node = $nodeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $node) {
  $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
  if ($nodeCommand) { $node = $nodeCommand.Source }
}
if (-not $node) { throw 'node.exe was not found in known locations or PATH' }

$tvControl = 'C:\Users\micha\.codex\tools\tv\samsung-tv-control.js'
$sdb = 'F:\backup\windowsapps\installed\tv\tizen\tizen-studio\tools\sdb.exe'
$statusUri = "http://$TvIp`:8001/api/v2/applications/$AppId"

function Get-AppStatus {
  Invoke-RestMethod -Uri $statusUri -TimeoutSec 8
}

function Test-Visible {
  try {
    $status = Get-AppStatus
    return ($status.running -and $status.visible)
  } catch {
    return $false
  }
}

function Invoke-NormalLaunch {
  try { Invoke-RestMethod -Method PUT -Uri $statusUri -TimeoutSec 8 | Out-Null } catch {}
  & $node $tvControl app $AppId | Out-Host
}

Invoke-NormalLaunch
Start-Sleep -Seconds 8
if (Test-Visible) {
  Write-Output 'TIZENBREW_LOADED'
  return
}

if (-not (Test-Path -LiteralPath $sdb)) {
  throw "TizenBrew did not become visible and sdb.exe is missing: $sdb"
}

$devices = & $sdb devices 2>&1
if (($devices -join "`n") -notmatch ([regex]::Escape($SdbSerial) + '\s+device')) {
  & $sdb connect $SdbSerial | Out-Host
}

$devices = & $sdb devices 2>&1
if (($devices -join "`n") -match ([regex]::Escape($SdbSerial) + '\s+device')) {
  & $sdb -s $SdbSerial shell 0 debug $AppId | Out-Host
  Start-Sleep -Seconds 6
  if (Test-Visible) {
    Write-Output 'TIZENBREW_LOADED'
    return
  }
}

$finalStatus = $null
try { $finalStatus = Get-AppStatus | ConvertTo-Json -Compress } catch { $finalStatus = $_.Exception.Message }
throw "TizenBrew did not report running and visible after normal/SDB launch attempts: $finalStatus"
