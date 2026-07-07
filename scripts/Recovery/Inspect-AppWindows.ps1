param(
  [string[]]$ProcessName = @('Wand', 'WeMod')
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms

if (-not ('MoonlightInspectWindowsWin32' -as [type])) {
  Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public class MoonlightInspectWindowsWin32 {
  public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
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
    [void][MoonlightInspectWindowsWin32]::GetClassName($Handle, $buffer, $buffer.Capacity)
  } else {
    [void][MoonlightInspectWindowsWin32]::GetWindowText($Handle, $buffer, $buffer.Capacity)
  }
  return $buffer.ToString()
}

$wanted = @($ProcessName | ForEach-Object {
  $_.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
} | ForEach-Object { $_.ToLowerInvariant() })
$screens = @([System.Windows.Forms.Screen]::AllScreens | ForEach-Object {
  [pscustomobject]@{
    DeviceName = $_.DeviceName
    Primary = $_.Primary
    Bounds = $_.Bounds
    WorkingArea = $_.WorkingArea
  }
})

$rows = New-Object System.Collections.Generic.List[object]
[MoonlightInspectWindowsWin32]::EnumWindows({
  param([IntPtr]$handle, [IntPtr]$lParam)
  [uint32]$windowProcessId = 0
  [void][MoonlightInspectWindowsWin32]::GetWindowThreadProcessId($handle, [ref]$windowProcessId)
  if ($windowProcessId -eq 0) { return $true }
  try { $proc = Get-Process -Id ([int]$windowProcessId) -ErrorAction Stop } catch { return $true }
  if ($wanted -notcontains $proc.ProcessName.ToLowerInvariant()) { return $true }

  $rect = New-Object MoonlightInspectWindowsWin32+RECT
  if (-not [MoonlightInspectWindowsWin32]::GetWindowRect($handle, [ref]$rect)) { return $true }
  $width = $rect.Right - $rect.Left
  $height = $rect.Bottom - $rect.Top
  $centerX = $rect.Left + [int]($width / 2)
  $centerY = $rect.Top + [int]($height / 2)
  $screenName = ''
  foreach ($screen in $screens) {
    if ($centerX -ge $screen.Bounds.Left -and $centerX -lt $screen.Bounds.Right -and $centerY -ge $screen.Bounds.Top -and $centerY -lt $screen.Bounds.Bottom) {
      $screenName = $screen.DeviceName
      break
    }
  }
  $rows.Add([pscustomobject]@{
    Handle = ('0x{0:X}' -f $handle.ToInt64())
    ProcessId = $proc.Id
    ProcessName = $proc.ProcessName
    Visible = [MoonlightInspectWindowsWin32]::IsWindowVisible($handle)
    Minimized = [MoonlightInspectWindowsWin32]::IsIconic($handle)
    ClassName = Get-TextValue -Handle $handle -ClassName
    Title = Get-TextValue -Handle $handle
    X = $rect.Left
    Y = $rect.Top
    Width = $width
    Height = $height
    CenterDisplay = $screenName
  }) | Out-Null
  return $true
}, [IntPtr]::Zero) | Out-Null

$rows | Sort-Object ProcessName,ProcessId,Visible,Width -Descending
