param(
  [switch]$VerifyOnly,
  [switch]$SkipDriverInstall,
  [string]$InstallRoot = 'F:\backup\windowsapps\installed\tv\tizen',
  [string]$RecoveryRoot = 'F:\backup\windowsapps\install\SamsungTvMoonlightRecovery'
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$SunshineSource = Join-Path $ProjectRoot 'deps\Sunshine'
$VddZip = Join-Path $ProjectRoot 'deps\VirtualDisplay\VDD.Control.25.7.23.zip'
$VddDriverZip = Join-Path $ProjectRoot 'deps\VirtualDisplay\VirtualDisplayDriver-x86.Driver.Only.zip'
$RecoverySource = Join-Path $ProjectRoot 'scripts\Recovery'
$TraySource = Join-Path $ProjectRoot 'tray\bin'
$BootstrapSource = Join-Path $ProjectRoot 'bin\MoonlightFreshWindowsBootstrap.exe'
$TrayTarget = Join-Path $InstallRoot 'moonlight-setup-guardian\bin'
$BootstrapTarget = Join-Path $InstallRoot 'fresh-windows-moonlight-bootstrap'
$VddTarget = Join-Path $InstallRoot 'pc-host\virtual-display'
$SunshineTarget = Join-Path $env:ProgramFiles 'Sunshine'
$SunshineConfig = Join-Path $SunshineTarget 'config'

function Assert-File {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) {
    throw "Missing required package file: $Path"
  }
}

function Copy-DirectoryContents {
  param([string]$Source, [string]$Destination)
  New-Item -ItemType Directory -Force -Path $Destination | Out-Null
  Copy-Item -LiteralPath (Join-Path $Source '*') -Destination $Destination -Recurse -Force
}

function Set-ConfigValue {
  param([string]$Path, [string]$Key, [string]$Value)
  $lines = @()
  if (Test-Path -LiteralPath $Path) {
    $lines = @(Get-Content -LiteralPath $Path)
  }
  $pattern = '^\s*' + [regex]::Escape($Key) + '\s*='
  $found = $false
  $lines = @($lines | ForEach-Object {
    if ($_ -match $pattern) {
      $found = $true
      "$Key = $Value"
    } else {
      $_
    }
  })
  if (-not $found) {
    $lines += "$Key = $Value"
  }
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllLines($Path, $lines, $utf8NoBom)
}

function Write-SunshineBaselineConfig {
  New-Item -ItemType Directory -Force -Path $SunshineConfig | Out-Null
  $conf = Join-Path $SunshineConfig 'sunshine.conf'
  $values = [ordered]@{
    sunshine_name = $env:COMPUTERNAME
    capture = 'ddx'
    encoder = 'nvenc'
    hevc_mode = '1'
    av1_mode = '1'
    max_bitrate = '12000'
    nvenc_preset = '1'
    nvenc_twopass = 'disabled'
    nvenc_spatial_aq = 'disabled'
    nvenc_vbv_increase = '0'
    nvenc_realtime_hags = 'disabled'
    nvenc_split_encode = 'disabled'
    fec_percentage = '10'
    ping_timeout = '60000'
    lan_encryption_mode = '0'
    minimum_fps_target = '60'
    min_threads = '4'
    stream_audio = 'enabled'
    dd_configuration_option = 'disabled'
    dd_resolution_option = 'disabled'
    dd_manual_resolution = '1920x1080'
    dd_refresh_rate_option = 'disabled'
    dd_manual_refresh_rate = '60'
  }
  foreach ($key in $values.Keys) {
    Set-ConfigValue -Path $conf -Key $key -Value $values[$key]
  }
}

function Write-SunshineApps {
  $appsPath = Join-Path $SunshineConfig 'apps.json'
  $wandPath = Join-Path $env:LOCALAPPDATA 'Wand\Wand.exe'
  $wandDir = Split-Path -Parent $wandPath
  $stable = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $RecoveryRoot 'Ensure-SunshineTizenStable1080p60.ps1') + '"'
  $protect = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $RecoveryRoot 'Protect-MoonlightStreamRealtime.ps1') + '" -Once'
  $steam = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $RecoveryRoot 'Start-AppOnMoonlightVddOnce.ps1') + '" -AppName "Steam Big Picture" -FilePath "steam://open/bigpicture" -ProcessName steam -TimeoutSeconds 45'
  $wand = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $RecoveryRoot 'Start-AppOnMoonlightVddOnce.ps1') + '" -AppName "WeMod / Wand" -FilePath "' + $wandPath + '" -WorkingDirectory "' + $wandDir + '" -ProcessName Wand,WeMod -TimeoutSeconds 60'
  $prep = @([ordered]@{ do = $stable; undo = '' }, [ordered]@{ do = $protect; undo = '' })
  $apps = @(
    [ordered]@{ name = 'Desktop'; 'image-path' = 'desktop.png'; 'prep-cmd' = $prep },
    [ordered]@{ name = 'Steam Big Picture'; cmd = $steam; 'auto-detach' = $true; 'wait-all' = $false; 'image-path' = 'steam.png'; 'prep-cmd' = $prep }
  )
  if (Test-Path -LiteralPath $wandPath) {
    $apps += [ordered]@{ name = 'WeMod / Wand'; detached = @($wand); 'working-dir' = $wandDir; 'wait-all' = $false; 'image-path' = 'desktop.png'; 'prep-cmd' = $prep }
  }
  $json = [ordered]@{ env = @{}; apps = $apps }
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($appsPath, ($json | ConvertTo-Json -Depth 20), $utf8NoBom)
}

function Install-VirtualDisplayDriver {
  if ($SkipDriverInstall) {
    return
  }
  New-Item -ItemType Directory -Force -Path $VddTarget | Out-Null
  Expand-Archive -LiteralPath $VddZip -DestinationPath (Join-Path $VddTarget 'VDD.Control.25.7.23') -Force
  Expand-Archive -LiteralPath $VddDriverZip -DestinationPath (Join-Path $VddTarget 'VirtualDisplayDriver-x86.Driver.Only') -Force
  $inf = Get-ChildItem -LiteralPath $VddTarget -Recurse -Filter 'MttVDD.inf' | Select-Object -First 1
  if ($inf) {
    pnputil.exe /add-driver $inf.FullName /install | Out-Host
  } else {
    Write-Warning 'Virtual display INF was not found after extraction.'
  }
}

function Install-SunshineService {
  Copy-DirectoryContents -Source $SunshineSource -Destination $SunshineTarget
  New-Item -ItemType Directory -Force -Path $SunshineConfig | Out-Null
  $svcExe = Join-Path $SunshineTarget 'tools\sunshinesvc.exe'
  if (Test-Path -LiteralPath $svcExe) {
    & $svcExe uninstall 2>$null | Out-Null
    & $svcExe install | Out-Host
    sc.exe config SunshineService start= auto | Out-Null
    Start-Service -Name SunshineService -ErrorAction SilentlyContinue
  }
}

function Install-Startup {
  New-Item -ItemType Directory -Force -Path $TrayTarget | Out-Null
  Copy-Item -LiteralPath (Join-Path $TraySource '*') -Destination $TrayTarget -Recurse -Force
  New-Item -ItemType Directory -Force -Path $BootstrapTarget | Out-Null
  Copy-Item -LiteralPath $BootstrapSource -Destination $BootstrapTarget -Force
  $trayExe = Join-Path $TrayTarget 'MoonlightSetupGuardian.exe'
  Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'MoonlightSetupGuardian' -Value ('"' + $trayExe + '"')
  Start-Process -FilePath $trayExe -WindowStyle Hidden -ErrorAction SilentlyContinue

  $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $displayScript = Join-Path $RecoveryRoot 'Ensure-SunshineTizenStable1080p60.ps1'
  $watchScript = Join-Path $RecoveryRoot 'Watch-SunshineMoonlight.ps1'
  $pcMonitorScript = Join-Path $RecoveryRoot 'Ensure-PCMonitor4K160.ps1'
  schtasks.exe /Create /TN 'Sunshine Tizen Stable 1080p60 Self Heal' /SC MINUTE /MO 1 /RU SYSTEM /RL HIGHEST /TR "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$displayScript`" -VerifyOnly" /F | Out-Null
  schtasks.exe /Create /TN 'Sunshine Moonlight Self Heal' /SC MINUTE /MO 1 /RU SYSTEM /RL HIGHEST /TR "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$watchScript`"" /F | Out-Null
  if (Test-Path -LiteralPath $pcMonitorScript) {
    schtasks.exe /Create /TN 'PC Monitor 4K160 At Logon' /SC ONLOGON /RL HIGHEST /TR "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$pcMonitorScript`"" /F | Out-Null
  }
}

function Test-Package {
  foreach ($path in @($SunshineSource, $VddZip, $VddDriverZip, $RecoverySource, $TraySource, $BootstrapSource)) {
    Assert-File -Path $path
  }
  Write-Host 'PACKAGE_FILES_READY'
}

Test-Package
if ($VerifyOnly) {
  exit 0
}

New-Item -ItemType Directory -Force -Path $InstallRoot, $RecoveryRoot | Out-Null
Copy-DirectoryContents -Source $RecoverySource -Destination $RecoveryRoot
Install-VirtualDisplayDriver
Install-SunshineService
Write-SunshineBaselineConfig
Write-SunshineApps
Install-Startup

Write-Host 'SAMSUNG_TIZEN_MOONLIGHT_HOST_SETUP_COMPLETE'
