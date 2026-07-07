param(
  [switch]$Once
)

$ErrorActionPreference = 'SilentlyContinue'

$protectedNames = @(
  'sunshine',
  'sunshinesvc'
)

$excludedNames = @(
  'sunshine',
  'sunshinesvc',
  'dwm',
  'explorer',
  'codex',
  'windowsterminal',
  'powershell',
  'pwsh',
  'cmd',
  'nvidia-smi',
  'nvcontainer',
  'nvdisplay.container'
)

function Set-ProcessPrioritySafe {
  param(
    [System.Diagnostics.Process]$Process,
    [string]$Priority
  )
  try {
    if ($Process.PriorityClass.ToString() -ne $Priority) {
      $Process.PriorityClass = $Priority
    }
  } catch {}
}

function Invoke-ProtectionPass {
  foreach ($proc in Get-Process -ErrorAction SilentlyContinue) {
    $name = $proc.ProcessName.ToLowerInvariant()

    if ($protectedNames -contains $name) {
      Set-ProcessPrioritySafe -Process $proc -Priority 'High'
      continue
    }

    if ($excludedNames -contains $name) {
      continue
    }

    $hasGameWindow = $false
    try {
      $hasGameWindow = ($proc.MainWindowTitle -and ($proc.MainWindowTitle -match 'Yakuza|Game|Steam|Unreal|Unity|DirectX|DX11|DX12'))
    } catch {}

    $looksLikeGame = $hasGameWindow -or ($name -match 'game|yakuza|unreal|unity|dx11|dx12')
    if ($looksLikeGame) {
      if ($proc.PriorityClass.ToString() -eq 'BelowNormal' -or $proc.PriorityClass.ToString() -eq 'Idle') {
        Set-ProcessPrioritySafe -Process $proc -Priority 'Normal'
      }
    }
  }
}

do {
  Invoke-ProtectionPass
  if ($Once) { break }
  Start-Sleep -Seconds 5
} while ($true)

Write-Output 'MOONLIGHT_STREAM_REALTIME_PROTECTION_ACTIVE'
