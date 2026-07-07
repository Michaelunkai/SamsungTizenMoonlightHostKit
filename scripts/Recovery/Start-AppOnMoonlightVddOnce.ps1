param(
  [Parameter(Mandatory = $true)][string]$AppName,
  [Parameter(Mandatory = $true)][string]$FilePath,
  [string]$ArgumentList = '',
  [string]$WorkingDirectory = '',
  [Parameter(Mandatory = $true)][string[]]$ProcessName,
  [string]$TargetDisplay = '\\.\DISPLAY10',
  [int]$TimeoutSeconds = 45,
  [int]$FollowSeconds = 25,
  [int]$StableSeconds = 4,
  [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms

if (-not ('MoonlightLaunchPlacementWin32' -as [type])) {
  Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public class MoonlightLaunchPlacementWin32 {
  public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int count);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder text, int count);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
}
'@
}

function Get-TextValue {
  param([IntPtr]$Handle, [switch]$ClassName)
  $buffer = New-Object System.Text.StringBuilder 512
  if ($ClassName) {
    [void][MoonlightLaunchPlacementWin32]::GetClassName($Handle, $buffer, $buffer.Capacity)
  } else {
    [void][MoonlightLaunchPlacementWin32]::GetWindowText($Handle, $buffer, $buffer.Capacity)
  }
  return $buffer.ToString()
}

function Test-RectIntersects {
  param(
    [MoonlightLaunchPlacementWin32+RECT]$Rect,
    [System.Drawing.Rectangle]$Bounds
  )
  return ($Rect.Left -lt $Bounds.Right -and $Rect.Right -gt $Bounds.Left -and $Rect.Top -lt $Bounds.Bottom -and $Rect.Bottom -gt $Bounds.Top)
}

function Get-AppWindows {
  param([string[]]$Names)

  $matches = New-Object System.Collections.Generic.List[object]
  $wanted = @($Names | ForEach-Object {
    $_.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
  } | ForEach-Object { $_.ToLowerInvariant() })
  $skipClasses = @('Shell_TrayWnd', 'Shell_SecondaryTrayWnd', 'Progman', 'WorkerW', 'PseudoConsoleWindow')

  [MoonlightLaunchPlacementWin32]::EnumWindows({
    param([IntPtr]$handle, [IntPtr]$lParam)

    if (-not [MoonlightLaunchPlacementWin32]::IsWindowVisible($handle)) { return $true }

    $className = Get-TextValue -Handle $handle -ClassName
    if ($skipClasses -contains $className) { return $true }

    [uint32]$windowProcessId = 0
    [void][MoonlightLaunchPlacementWin32]::GetWindowThreadProcessId($handle, [ref]$windowProcessId)
    if ($windowProcessId -eq 0) { return $true }

    try {
      $proc = Get-Process -Id ([int]$windowProcessId) -ErrorAction Stop
    } catch {
      return $true
    }

    if ($wanted -notcontains $proc.ProcessName.ToLowerInvariant()) { return $true }

    $rect = New-Object MoonlightLaunchPlacementWin32+RECT
    if (-not [MoonlightLaunchPlacementWin32]::GetWindowRect($handle, [ref]$rect)) { return $true }
    $width = $rect.Right - $rect.Left
    $height = $rect.Bottom - $rect.Top
    if ($width -lt 300 -or $height -lt 220) { return $true }

    $title = Get-TextValue -Handle $handle
    $area = $width * $height
    $matches.Add([pscustomobject]@{
      Handle = $handle
      ProcessId = $proc.Id
      ProcessName = $proc.ProcessName
      Title = $title
      ClassName = $className
      Rect = $rect
      Width = $width
      Height = $height
      Area = $area
    }) | Out-Null
    return $true
  }, [IntPtr]::Zero) | Out-Null

  return @($matches | Sort-Object Area -Descending)
}

function Test-WindowOnTarget {
  param(
    [MoonlightLaunchPlacementWin32+RECT]$Rect,
    [System.Drawing.Rectangle]$Bounds
  )
  $width = $Rect.Right - $Rect.Left
  $height = $Rect.Bottom - $Rect.Top
  $centerX = $Rect.Left + [int]($width / 2)
  $centerY = $Rect.Top + [int]($height / 2)
  return ($centerX -ge $Bounds.Left -and $centerX -lt $Bounds.Right -and $centerY -ge $Bounds.Top -and $centerY -lt $Bounds.Bottom)
}

function Test-IsWandLaunch {
  $haystack = @($AppName, $FilePath) + @($ProcessName)
  return [bool](@($haystack | Where-Object { $_ -match '(?i)\b(wand|wemod)\b' }).Count)
}

function Set-WandInitialBounds {
  param([System.Drawing.Rectangle]$Bounds)

  if (-not (Test-IsWandLaunch)) { return }

  $initPath = Join-Path $env:APPDATA 'wemod\App\init.json'
  if (-not (Test-Path -LiteralPath $initPath)) { return }

  $targetWidth = [Math]::Min(1440, [Math]::Max(1200, $Bounds.Width - 160))
  $targetHeight = [Math]::Min(900, [Math]::Max(760, $Bounds.Height - 120))
  $targetX = $Bounds.Left + [int](($Bounds.Width - $targetWidth) / 2)
  $targetY = $Bounds.Top + [int](($Bounds.Height - $targetHeight) / 2)

  $json = (Get-Content -LiteralPath $initPath -Raw) | ConvertFrom-Json
  if (-not $json.windows) {
    $json | Add-Member -NotePropertyName windows -NotePropertyValue ([pscustomobject]@{}) -Force
  }
  if (-not $json.windows.app) {
    $json.windows | Add-Member -NotePropertyName app -NotePropertyValue ([pscustomobject]@{}) -Force
  }
  if (-not $json.windows.app.bounds) {
    $json.windows.app | Add-Member -NotePropertyName bounds -NotePropertyValue ([pscustomobject]@{}) -Force
  }

  $json.windows.app.bounds | Add-Member -NotePropertyName x -NotePropertyValue $targetX -Force
  $json.windows.app.bounds | Add-Member -NotePropertyName y -NotePropertyValue $targetY -Force
  $json.windows.app.bounds | Add-Member -NotePropertyName width -NotePropertyValue $targetWidth -Force
  $json.windows.app.bounds | Add-Member -NotePropertyName height -NotePropertyValue $targetHeight -Force
  $json.windows.app | Add-Member -NotePropertyName maximized -NotePropertyValue $false -Force

  $tmp = "$initPath.tmp"
  $json | ConvertTo-Json -Depth 20 -Compress | Set-Content -LiteralPath $tmp -Encoding UTF8
  Move-Item -LiteralPath $tmp -Destination $initPath -Force
}

function Stop-WandForFreshTvLaunch {
  if (-not (Test-IsWandLaunch)) { return }

  $existing = @(Get-Process -Name Wand,WeMod -ErrorAction SilentlyContinue)
  if ($existing.Count -eq 0) { return }

  $existing | Stop-Process -Force -ErrorAction SilentlyContinue
  $deadline = (Get-Date).AddSeconds(8)
  do {
    Start-Sleep -Milliseconds 250
    $remaining = @(Get-Process -Name Wand,WeMod -ErrorAction SilentlyContinue)
  } while ($remaining.Count -gt 0 -and (Get-Date) -lt $deadline)
}

$screen = [System.Windows.Forms.Screen]::AllScreens |
  Where-Object { $_.DeviceName -eq $TargetDisplay } |
  Select-Object -First 1
if (-not $screen) {
  throw "TV launch placement failed: target display $TargetDisplay was not found"
}

$bounds = $screen.WorkingArea
Stop-WandForFreshTvLaunch
Set-WandInitialBounds -Bounds $bounds

if (-not $NoLaunch) {
  $start = @{
    FilePath = $FilePath
  }
  if ($ArgumentList) { $start.ArgumentList = $ArgumentList }
  if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
  Start-Process @start
}

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
$windows = @()
do {
  Start-Sleep -Milliseconds 500
  $windows = @(Get-AppWindows -Names $ProcessName)
} while ($windows.Count -eq 0 -and (Get-Date) -lt $deadline)

if ($windows.Count -eq 0) {
  throw "TV launch placement failed: no window found for $AppName process names [$($ProcessName -join ', ')]"
}

$followDeadline = (Get-Date).AddSeconds($FollowSeconds)
$stableSince = $null
$moveCount = 0
$lastSummary = ''

do {
  $windows = @(Get-AppWindows -Names $ProcessName)
  $offTarget = @()

  foreach ($window in $windows) {
    if (-not (Test-WindowOnTarget -Rect $window.Rect -Bounds $bounds)) {
      $offTarget += $window
    }
  }

  if ($offTarget.Count -eq 0 -and $windows.Count -gt 0) {
    if (-not $stableSince) { $stableSince = Get-Date }
    if (((Get-Date) - $stableSince).TotalSeconds -ge $StableSeconds) {
      break
    }
    Start-Sleep -Milliseconds 500
    continue
  }

  $stableSince = $null
  foreach ($window in $offTarget) {
    if ([MoonlightLaunchPlacementWin32]::IsIconic($window.Handle)) {
      [void][MoonlightLaunchPlacementWin32]::ShowWindow($window.Handle, 9)
      Start-Sleep -Milliseconds 150
    }

    $targetWidth = [Math]::Max(900, [Math]::Min($bounds.Width, $window.Width))
    $targetHeight = [Math]::Max(650, [Math]::Min($bounds.Height, $window.Height))
    $x = $bounds.Left + [Math]::Max(0, [int](($bounds.Width - $targetWidth) / 2))
    $y = $bounds.Top + [Math]::Max(0, [int](($bounds.Height - $targetHeight) / 2))
    [void][MoonlightLaunchPlacementWin32]::ShowWindow($window.Handle, 9)
    $moved = [MoonlightLaunchPlacementWin32]::MoveWindow($window.Handle, $x, $y, $targetWidth, $targetHeight, $true)
    Start-Sleep -Milliseconds 100
    $ok = [MoonlightLaunchPlacementWin32]::SetWindowPos($window.Handle, [IntPtr]::Zero, $x, $y, $targetWidth, $targetHeight, 0x0044)
    if ($moved -or $ok) { $moveCount++ }
    $lastSummary = "pid=$($window.ProcessId) process=$($window.ProcessName) title='$($window.Title)' from=$($window.Rect.Left),$($window.Rect.Top),$($window.Width)x$($window.Height) to=$x,$y,$targetWidth`x$targetHeight"
  }

  Start-Sleep -Milliseconds 500
} while ((Get-Date) -lt $followDeadline)

$finalWindows = @(Get-AppWindows -Names $ProcessName)
$badFinal = @($finalWindows | Where-Object { -not (Test-WindowOnTarget -Rect $_.Rect -Bounds $bounds) })
if ($finalWindows.Count -eq 0) {
  throw "TV launch placement failed: $AppName window disappeared before final verification"
}
if ($badFinal.Count -gt 0) {
  $details = @($badFinal | ForEach-Object { "pid=$($_.ProcessId) process=$($_.ProcessName) title='$($_.Title)' rect=$($_.Rect.Left),$($_.Rect.Top),$($_.Width)x$($_.Height)" })
  throw "TV launch placement failed: $AppName still has window(s) outside $TargetDisplay after $FollowSeconds seconds: $($details -join '; ')"
}

Write-Output "TV_APP_LAUNCHED_ON_MOONLIGHT_VDD $AppName display=$TargetDisplay windows=$($finalWindows.Count) moves=$moveCount stableSeconds=$StableSeconds last=$lastSummary"
