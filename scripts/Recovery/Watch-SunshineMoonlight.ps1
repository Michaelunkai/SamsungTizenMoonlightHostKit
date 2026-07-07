$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$displayScript = Join-Path $root 'Ensure-SunshineTizenStable1080p60.ps1'
$service = Get-Service -Name SunshineService -ErrorAction SilentlyContinue
if (-not $service) {
  throw 'SunshineService is missing'
}

$ping = Test-Connection -ComputerName 192.168.1.173 -Count 4 -Quiet
if (-not $ping) {
  throw 'SUNSHINE_SELF_HEAL_FAILED: Samsung TV 192.168.1.173 did not answer LAN ping'
}

if (Test-Path -LiteralPath $displayScript) {
  & $displayScript -VerifyOnly | Out-Null
}

$logPath = 'C:\Program Files\Sunshine\config\sunshine.log'
$needsRestart = $service.Status -ne 'Running'
if (Test-Path -LiteralPath $logPath) {
  $tail = Get-Content -LiteralPath $logPath -Tail 200 -ErrorAction SilentlyContinue
  $recentOutputFailures = @($tail | Where-Object { $_ -match 'Failed to locate an output device|Device ".+" is not available in the system|Initial Ping Timeout' })
  if ($recentOutputFailures.Count -ge 2) {
    $needsRestart = $true
  }
}

if ($needsRestart) {
  Restart-Service -Name SunshineService -Force
  Start-Sleep -Seconds 3
}

$service = Get-Service -Name SunshineService
if ($service.Status -ne 'Running') {
  throw "SUNSHINE_SELF_HEAL_FAILED: service status $($service.Status)"
}

$sunshineProcesses = @(Get-Process -Name sunshine -ErrorAction SilentlyContinue)
foreach ($proc in $sunshineProcesses) {
  try {
    if ($proc.PriorityClass -ne 'High') {
      $proc.PriorityClass = 'High'
    }
  } catch {
    Write-Warning "Could not set Sunshine process priority for PID $($proc.Id): $($_.Exception.Message)"
  }
}

Write-Output 'SUNSHINE_SELF_HEAL_READY'
