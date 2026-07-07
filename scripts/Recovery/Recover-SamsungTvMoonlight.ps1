param(
  [switch]$VerifyOnly,
  [switch]$CaptureCurrentBackup,
  [switch]$NoElevate
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$configDir = 'C:\Program Files\Sunshine\config'
$confPath = Join-Path $configDir 'sunshine.conf'
$appsPath = Join-Path $configDir 'apps.json'
$statePath = Join-Path $configDir 'sunshine_state.json'
$displayScript = Join-Path $root 'Ensure-SunshineTizenStable1080p60.ps1'
$watchScript = Join-Path $root 'Watch-SunshineMoonlight.ps1'
$prep = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\Ensure-SunshineTizenStable1080p60.ps1"'
$protectPrep = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\Protect-MoonlightStreamRealtime.ps1" -Once'
$steamTvCmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\Start-AppOnMoonlightVddOnce.ps1" -AppName "Steam Big Picture" -FilePath "steam://open/bigpicture" -ProcessName steam -TimeoutSeconds 45'
$wandPath = Join-Path $env:LOCALAPPDATA 'Wand\Wand.exe'
$wandDir = Split-Path -Parent $wandPath
$wandTvCmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "F:\backup\windowsapps\install\SamsungTvMoonlightRecovery\Start-AppOnMoonlightVddOnce.ps1" -AppName "WeMod / Wand" -FilePath "' + $wandPath + '" -WorkingDirectory "' + $wandDir + '" -ProcessName Wand,WeMod -TimeoutSeconds 60'
$sunshineUser = 'sunshine'
$sunshinePass = if ($env:SUNSHINE_PASSWORD) { $env:SUNSHINE_PASSWORD } else { '' }
$expectedClientName = if ($env:MOONLIGHT_CLIENT_NAME) { $env:MOONLIGHT_CLIENT_NAME } else { 'Samsung TV Moonlight' }
$expectedClientUuid = if ($env:MOONLIGHT_CLIENT_UUID) { $env:MOONLIGHT_CLIENT_UUID } else { '' }
$expectedClientCert = if ($env:MOONLIGHT_CLIENT_CERT) { $env:MOONLIGHT_CLIENT_CERT } else { '' }

function Save-Backup {
  $backupDir = Join-Path $root 'backup'
  New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  foreach ($path in @($confPath, $appsPath, $statePath)) {
    if (Test-Path -LiteralPath $path) {
      Copy-Item -LiteralPath $path -Destination (Join-Path $backupDir "$([IO.Path]::GetFileName($path)).$stamp.bak") -Force
    }
  }
}

function Set-AppPrep {
  param([object]$App)

  $prepCmds = @($App.'prep-cmd')
  $existingDo = @($prepCmds | ForEach-Object { $_.do })
  if ($existingDo -notcontains $prep) {
    $prepCmds += [pscustomobject]@{ do = $prep; undo = '' }
  }
  if ($existingDo -notcontains $protectPrep) {
    $prepCmds += [pscustomobject]@{ do = $protectPrep; undo = '' }
  }
  $App | Add-Member -NotePropertyName 'prep-cmd' -NotePropertyValue $prepCmds -Force
}

function Ensure-Apps {
  New-Item -ItemType Directory -Force -Path $configDir | Out-Null
  if (-not (Test-Path -LiteralPath $appsPath)) {
    $base = [ordered]@{ env = @{}; apps = @(@{ name = 'Desktop'; 'image-path' = 'desktop.png' }) }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($appsPath, ($base | ConvertTo-Json -Depth 10), $utf8NoBom)
  }

  $json = Get-Content -LiteralPath $appsPath -Raw | ConvertFrom-Json
  if (-not $json.apps) {
    $json | Add-Member -NotePropertyName apps -NotePropertyValue @() -Force
  }

  $names = @($json.apps | ForEach-Object { $_.name })
  if ($names -notcontains 'Desktop') {
    $json.apps += [pscustomobject]@{ name = 'Desktop'; 'image-path' = 'desktop.png' }
  }
  if ($names -notcontains 'Steam Big Picture') {
    $json.apps += [pscustomobject]@{ name = 'Steam Big Picture'; cmd = $steamTvCmd; 'auto-detach' = $true; 'wait-all' = $false; 'image-path' = 'steam.png' }
  }
  if (($names -notcontains 'WeMod / Wand') -and (Test-Path -LiteralPath $wandPath)) {
    $json.apps += [pscustomobject]@{
      name = 'WeMod / Wand'
      detached = @($wandTvCmd)
      'working-dir' = $wandDir
      'wait-all' = $false
      'image-path' = 'desktop.png'
    }
  }

  foreach ($app in $json.apps) {
    if ($app.name -eq 'Steam Big Picture') {
      $app | Add-Member -NotePropertyName cmd -NotePropertyValue $steamTvCmd -Force
      $app | Add-Member -NotePropertyName 'auto-detach' -NotePropertyValue $true -Force
      $app | Add-Member -NotePropertyName 'wait-all' -NotePropertyValue $false -Force
    }
    if ($app.name -eq 'WeMod / Wand') {
      $app.PSObject.Properties.Remove('cmd')
      $app.PSObject.Properties.Remove('auto-detach')
      $app | Add-Member -NotePropertyName detached -NotePropertyValue @($wandTvCmd) -Force
      $app | Add-Member -NotePropertyName 'working-dir' -NotePropertyValue $wandDir -Force
      $app | Add-Member -NotePropertyName 'wait-all' -NotePropertyValue $false -Force
    }
    Set-AppPrep -App $app
  }

  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($appsPath, ($json | ConvertTo-Json -Depth 20), $utf8NoBom)
}

function Invoke-SunshineJson {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not $sunshinePass) {
    throw 'Set SUNSHINE_PASSWORD before using Sunshine API verification from this public package copy.'
  }
  $curl = (Get-Command curl.exe -ErrorAction Stop).Source
  $raw = & $curl -k --max-time 10 -sS -u "${sunshineUser}:${sunshinePass}" "https://127.0.0.1:47990$Path"
  if ($LASTEXITCODE -ne 0) {
    throw "curl.exe failed for Sunshine API $Path with exit code $LASTEXITCODE"
  }
  return ($raw | ConvertFrom-Json)
}

function Ensure-PairedClientState {
  if (-not $expectedClientUuid -or -not $expectedClientCert) {
    Write-Host 'Skipping Moonlight client state injection because MOONLIGHT_CLIENT_UUID and MOONLIGHT_CLIENT_CERT are not set. Pair this client normally in Moonlight.'
    return
  }

  if (-not (Test-Path -LiteralPath $statePath)) {
    throw "Missing Sunshine state file: $statePath"
  }
  $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
  if (-not $state.root) {
    $state | Add-Member -NotePropertyName root -NotePropertyValue ([pscustomobject]@{ uniqueid = [guid]::NewGuid().ToString().ToUpperInvariant(); named_devices = @() }) -Force
  }
  if (-not $state.root.named_devices) {
    $state.root | Add-Member -NotePropertyName named_devices -NotePropertyValue @() -Force
  }
  $existing = $state.root.named_devices | Where-Object {
    $_.uuid -eq $expectedClientUuid -or $_.name -eq $expectedClientName
  } | Select-Object -First 1
  if ($existing) {
    $existing.name = $expectedClientName
    $existing.uuid = $expectedClientUuid
    $existing.cert = $expectedClientCert
    $existing.enabled = $true
  } else {
    $state.root.named_devices += [pscustomobject]@{ name = $expectedClientName; cert = $expectedClientCert; uuid = $expectedClientUuid; enabled = $true }
  }
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 20), $utf8NoBom)
}

function Ensure-Tasks {
  $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  schtasks.exe /Create /TN 'Sunshine Tizen Stable 1080p60 Self Heal' /SC MINUTE /MO 1 /RU SYSTEM /RL HIGHEST /TR "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$displayScript`" -VerifyOnly" /F | Out-Null
  schtasks.exe /Create /TN 'Sunshine Moonlight Self Heal' /SC MINUTE /MO 1 /RU SYSTEM /RL HIGHEST /TR "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$watchScript`"" /F | Out-Null
}

function Assert-Ready {
  & $displayScript -VerifyOnly | Out-Host
  $apps = Get-Content -LiteralPath $appsPath -Raw | ConvertFrom-Json
  $badApps = @($apps.apps | Where-Object {
    $cmds = @($_.'prep-cmd' | ForEach-Object { $_.do })
    $cmds -notcontains $prep
  } | ForEach-Object { $_.name })
  if ($badApps.Count) {
    throw "Missing Tizen stable 1080p60 prep command on apps: $($badApps -join ', ')"
  }
  $wand = $apps.apps | Where-Object { $_.name -eq 'WeMod / Wand' } | Select-Object -First 1
  if ($wand -and $wand.cmd) {
    throw 'WeMod / Wand must use detached, not cmd, or Sunshine can tear down the stream when the launcher exits.'
  }
  if ($sunshinePass) {
    $clients = Invoke-SunshineJson -Path '/api/clients/list'
    $client = @($clients.named_certs | Where-Object {
      ($expectedClientUuid -and $_.uuid -eq $expectedClientUuid) -or $_.name -eq $expectedClientName
    } | Select-Object -First 1)
    if (-not $client) {
      Write-Host 'Moonlight client is not paired yet. Pair from the TV once; host-side setup is ready.'
    }
  }
  foreach ($task in @('Sunshine Tizen Stable 1080p60 Self Heal', 'Sunshine Moonlight Self Heal')) {
    $result = schtasks.exe /Query /TN $task 2>$null
    if ($LASTEXITCODE -ne 0) {
      throw "Missing scheduled task: $task"
    }
  }
  Write-Host 'SAMSUNG_TV_MOONLIGHT_RECOVERY_READY'
}

if ($CaptureCurrentBackup) {
  Save-Backup
}
if (-not $VerifyOnly) {
  Save-Backup
  Ensure-Apps
  Ensure-PairedClientState
  Ensure-Tasks
}
Assert-Ready
