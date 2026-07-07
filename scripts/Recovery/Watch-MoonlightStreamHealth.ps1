param(
  [int]$MaxLatencyMs = 120,
  [int]$MinFps = 45
)

$ErrorActionPreference = 'SilentlyContinue'
$logDir = 'F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'moonlight-stream-watchdog.log'

function Write-WatchLog {
  param([string]$Message)
  $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  Add-Content -LiteralPath $log -Value "$stamp $Message"
}

function Restart-SunshineStreaming {
  param([string]$Reason)
  Write-WatchLog "RESTART reason=$Reason"
  try { Stop-Process -Name capture -Force -ErrorAction SilentlyContinue } catch {}
  try { Restart-Service -Name SunshineService -Force -ErrorAction Stop } catch {
    Write-WatchLog "RESTART_FAILED $($_.Exception.Message)"
    return
  }
  Start-Sleep -Seconds 4
  try {
    & 'F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\Protect-MoonlightStreamRealtime.ps1' -Once | Out-Null
  } catch {}
  Write-WatchLog 'RESTART_DONE'
}

$svc = Get-Service -Name SunshineService -ErrorAction SilentlyContinue
if (-not $svc -or $svc.Status -ne 'Running') {
  Restart-SunshineStreaming -Reason 'sunshine_service_not_running'
  Write-Output 'MOONLIGHT_WATCHDOG_RESTARTED_SERVICE'
  return
}

$tmp = Join-Path $env:TEMP ("moonlight-nvidia-{0}.txt" -f ([guid]::NewGuid().ToString('N')))
$args = '--query-gpu=encoder.stats.sessionCount,encoder.stats.averageFps,encoder.stats.averageLatency --format=csv,noheader,nounits'
$proc = Start-Process -FilePath 'nvidia-smi.exe' -ArgumentList $args -NoNewWindow -PassThru -RedirectStandardOutput $tmp -RedirectStandardError "$tmp.err"
if (-not $proc.WaitForExit(6000)) {
  try { $proc.Kill() } catch {}
  Restart-SunshineStreaming -Reason 'nvidia_smi_timeout_encoder_stall'
  Write-Output 'MOONLIGHT_WATCHDOG_RESTARTED_ENCODER_TIMEOUT'
  return
}

$line = (Get-Content -LiteralPath $tmp -ErrorAction SilentlyContinue | Select-Object -First 1)
Remove-Item -LiteralPath $tmp, "$tmp.err" -Force -ErrorAction SilentlyContinue
if (-not $line) {
  Write-WatchLog 'NO_ENCODER_STATS'
  Write-Output 'MOONLIGHT_WATCHDOG_NO_STATS'
  return
}

$parts = @($line -split ',' | ForEach-Object { $_.Trim() })
if ($parts.Count -lt 3) {
  Write-WatchLog "BAD_ENCODER_STATS line=$line"
  Write-Output 'MOONLIGHT_WATCHDOG_BAD_STATS'
  return
}

$sessionCount = [int]$parts[0]
$fps = [int]$parts[1]
$latency = [int]$parts[2]
if ($sessionCount -gt 0 -and ($fps -lt $MinFps -or $latency -gt $MaxLatencyMs)) {
  Restart-SunshineStreaming -Reason "bad_encoder_stats sessions=$sessionCount fps=$fps latency=$latency"
  Write-Output 'MOONLIGHT_WATCHDOG_RESTARTED_BAD_ENCODER_STATS'
  return
}

Write-WatchLog "OK sessions=$sessionCount fps=$fps latency=$latency"
Write-Output 'MOONLIGHT_WATCHDOG_OK'
