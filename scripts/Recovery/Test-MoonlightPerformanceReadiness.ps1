param(
  [int]$PingCount = 40
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$displayScript = Join-Path $root 'Ensure-SunshineTizenStable1080p60.ps1'
$sunshineUrl = 'https://127.0.0.1:47990'
$sunshineUser = 'sunshine'
$sunshinePass = if ($env:SUNSHINE_PASSWORD) { $env:SUNSHINE_PASSWORD } else { '' }
$tvIp = if ($env:SAMSUNG_TV_IP) { $env:SAMSUNG_TV_IP } else { '' }
$expectedClientUuid = if ($env:MOONLIGHT_CLIENT_UUID) { $env:MOONLIGHT_CLIENT_UUID } else { '' }
$expectedVddOutput = if ($env:MOONLIGHT_VDD_OUTPUT_NAME) { $env:MOONLIGHT_VDD_OUTPUT_NAME } else { '' }

function Invoke-SunshineJson {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not $sunshinePass) {
    throw 'Set SUNSHINE_PASSWORD before using Sunshine API checks from the public package.'
  }
  $raw = & curl.exe -k --max-time 10 -sS -u "${sunshineUser}:${sunshinePass}" "$sunshineUrl$Path"
  if ($LASTEXITCODE -ne 0) {
    throw "curl.exe failed for Sunshine API $Path with exit code $LASTEXITCODE"
  }
  return ($raw | ConvertFrom-Json)
}

& $displayScript -VerifyOnly | Out-Host

$vdd = & pnputil.exe /enum-devices /instanceid 'ROOT\DISPLAY\0000' 2>$null
if ($LASTEXITCODE -ne 0 -or -not ($vdd -match 'Status:\s+Started')) {
  throw 'Virtual Display Driver ROOT\DISPLAY\0000 is not started'
}

$svc = Get-Service -Name SunshineService -ErrorAction Stop
if ($svc.Status -ne 'Running') {
  throw "SunshineService is $($svc.Status)"
}

$config = Invoke-SunshineJson -Path '/api/config'
$requiredConfig = @{
  encoder = 'nvenc'
  hevc_mode = '1'
  av1_mode = '1'
  max_bitrate = '12000'
  nvenc_preset = '1'
  nvenc_twopass = 'disabled'
  fec_percentage = '10'
  ping_timeout = '60000'
  lan_encryption_mode = '0'
  minimum_fps_target = '60'
  min_threads = '4'
  stream_audio = 'enabled'
  nvenc_spatial_aq = 'disabled'
  nvenc_vbv_increase = '0'
  nvenc_realtime_hags = 'disabled'
  nvenc_split_encode = 'disabled'
  dd_configuration_option = 'disabled'
  dd_resolution_option = 'disabled'
  dd_manual_resolution = '1920x1080'
  dd_refresh_rate_option = 'disabled'
  dd_manual_refresh_rate = '60'
  capture = 'ddx'
}
if ($expectedVddOutput) {
  $requiredConfig.output_name = $expectedVddOutput
}
foreach ($key in $requiredConfig.Keys) {
  if ($config.$key -ne $requiredConfig[$key]) {
    throw "Sunshine config $key expected '$($requiredConfig[$key])' got '$($config.$key)'"
  }
}

if ($expectedClientUuid) {
  $clients = Invoke-SunshineJson -Path '/api/clients/list'
  $client = $clients.named_certs | Where-Object { $_.uuid -eq $expectedClientUuid -and $_.enabled -eq $true } | Select-Object -First 1
  if (-not $client) {
    throw "Samsung TV Moonlight client $expectedClientUuid is not paired and enabled"
  }
}

if ($tvIp) {
  $pings = @(Test-Connection -ComputerName $tvIp -Count $PingCount)
  if ($pings.Count -ne $PingCount) {
    throw "LAN ping loss detected: expected $PingCount replies, got $($pings.Count)"
  }
  $maxLatency = ($pings | Measure-Object -Property ResponseTime -Maximum).Maximum
  $avgLatency = [math]::Round((($pings | Measure-Object -Property ResponseTime -Average).Average), 2)
  $spikes = @($pings | Where-Object { $_.ResponseTime -gt 5 })
  if ($spikes.Count) {
    throw "LAN ping latency too high for local stream path: $($spikes.Count) replies above 5ms, max ${maxLatency}ms"
  }
}

$log = @(Get-Content -LiteralPath 'C:\Program Files\Sunshine\config\sunshine.log' -Tail 260 -ErrorAction SilentlyContinue)
if (-not ($log -match 'Display refresh rate \[60Hz\]')) {
  throw 'Sunshine log does not show the expected 60Hz virtual-display refresh in the recent tail'
}
if (-not ($log -match 'Capture size\s+:\s+1920x1080')) {
  throw 'Sunshine log does not show 1920x1080 virtual-display capture in the recent tail'
}
if (-not ($log -match 'Requested frame rate \[60/1 exactly 60 fps\]')) {
  throw 'Sunshine log does not show the requested 60 fps stream timing in the recent tail'
}
if ($log -match 'Failed to locate an output device|Initial Ping Timeout|Device ".+" is not available in the system') {
  throw 'Recent Sunshine log still contains output-device or ping-timeout stream failure text'
}

$apps = Invoke-SunshineJson -Path '/api/apps'
$prep = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\Ensure-SunshineTizenStable1080p60.ps1"'
$badApps = @($apps.apps | Where-Object {
  @($_.'prep-cmd' | ForEach-Object { $_.do }) -notcontains $prep
} | ForEach-Object { $_.name })
if ($badApps.Count) {
    throw "Sunshine apps missing stable Tizen prep command: $($badApps -join ', ')"
}

$sunshineProcesses = @(Get-Process -Name sunshine -ErrorAction SilentlyContinue)
if (-not $sunshineProcesses) {
  throw 'No sunshine.exe process is running'
}
foreach ($proc in $sunshineProcesses) {
  if ($proc.PriorityClass -ne 'High') {
    $proc.PriorityClass = 'High'
    Start-Sleep -Milliseconds 150
    $proc.Refresh()
  }
  if ($proc.PriorityClass -ne 'High') {
    throw "sunshine.exe PID $($proc.Id) priority is $($proc.PriorityClass), expected High"
  }
}

Write-Output 'MOONLIGHT_PERFORMANCE_READY'
Write-Output "Pairing: $($client.name) $($client.uuid)"
Write-Output "LAN ping: $PingCount/$PingCount replies, avg ${avgLatency}ms, max ${maxLatency}ms"
Write-Output "Sunshine config: VDD 1920x1080@60 stream, NVENC H.264, 12Mbps, FEC 10"
