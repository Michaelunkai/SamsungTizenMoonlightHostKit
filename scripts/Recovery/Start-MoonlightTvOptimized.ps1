$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$recoverScript = Join-Path $root 'Recover-SamsungTvMoonlight.ps1'
$readinessScript = Join-Path $root 'Test-MoonlightPerformanceReadiness.ps1'
$displayScript = Join-Path $root 'Ensure-SunshineTizenStable1080p60.ps1'
$tvControl = 'C:\Users\micha\.codex\tools\tv\samsung-tv-control.js'
$moonlightAppId = 'MoonLightS.MoonlightWasm'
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
if (-not $node) {
  throw 'node.exe was not found in known locations or PATH'
}

& $displayScript | Out-Host
& $recoverScript -VerifyOnly | Out-Host
& $readinessScript -PingCount 60 | Out-Host

function Get-MoonlightStatus {
  Invoke-RestMethod -Uri $appStatusUri -TimeoutSec 8
}

$appStatusUri = "http://192.168.1.173:8001/api/v2/applications/$moonlightAppId"
foreach ($method in @('DELETE', 'POST')) {
  try {
    Invoke-RestMethod -Method $method -Uri $appStatusUri -TimeoutSec 5 | Out-Null
  } catch {
    Write-Verbose "Samsung app $method prelaunch request failed: $($_.Exception.Message)"
  }
}
Start-Sleep -Seconds 2

$status = $null
for ($attempt = 1; $attempt -le 3; $attempt++) {
  try {
    Invoke-RestMethod -Method PUT -Uri $appStatusUri -TimeoutSec 5 | Out-Null
  } catch {
    Write-Verbose "Samsung app PUT launch request failed: $($_.Exception.Message)"
  }

  $launch = & $node $tvControl app $moonlightAppId
  if ($LASTEXITCODE -ne 0) {
    throw "Samsung TV Moonlight launch failed with exit code $LASTEXITCODE"
  }
  $launch | Out-Host
  Start-Sleep -Seconds (4 + $attempt)

  $status = Get-MoonlightStatus
  if ($status.running -and $status.visible) {
    Write-Output 'MOONLIGHT_TV_OPTIMIZED_LAUNCHED'
    return
  }
}

throw "Moonlight TV app did not report running and visible after launch: $($status | ConvertTo-Json -Compress)"
