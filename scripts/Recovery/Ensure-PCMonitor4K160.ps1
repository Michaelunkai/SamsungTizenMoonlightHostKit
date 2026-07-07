param(
  [string]$Device = '\\.\DISPLAY1',
  [int]$Width = 3840,
  [int]$Height = 2160,
  [int]$Refresh = 160,
  [switch]$VerifyOnly
)

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Runtime.InteropServices;
public class DisplayModeFix {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
    public short dmSpecVersion;
    public short dmDriverVersion;
    public short dmSize;
    public short dmDriverExtra;
    public int dmFields;
    public int dmPositionX;
    public int dmPositionY;
    public int dmDisplayOrientation;
    public int dmDisplayFixedOutput;
    public short dmColor;
    public short dmDuplex;
    public short dmYResolution;
    public short dmTTOption;
    public short dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
    public short dmLogPixels;
    public int dmBitsPerPel;
    public int dmPelsWidth;
    public int dmPelsHeight;
    public int dmDisplayFlags;
    public int dmDisplayFrequency;
    public int dmICMMethod;
    public int dmICMIntent;
    public int dmMediaType;
    public int dmDitherType;
    public int dmReserved1;
    public int dmReserved2;
    public int dmPanningWidth;
    public int dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet=CharSet.Ansi)]
  public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
  [DllImport("user32.dll", CharSet=CharSet.Ansi)]
  public static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE devMode, IntPtr hwnd, int flags, IntPtr lParam);
}
'@

function New-DevMode {
  $dm = New-Object DisplayModeFix+DEVMODE
  $dm.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($dm)
  return $dm
}

function Get-CurrentMode {
  param([string]$DeviceName)
  $dm = New-DevMode
  if (-not [DisplayModeFix]::EnumDisplaySettings($DeviceName, -1, [ref]$dm)) {
    throw "Unable to read current display mode for $DeviceName"
  }
  return $dm
}

function Test-ModeExists {
  param([string]$DeviceName, [int]$W, [int]$H, [int]$Hz)
  for ($i = 0; $i -lt 1024; $i++) {
    $dm = New-DevMode
    if (-not [DisplayModeFix]::EnumDisplaySettings($DeviceName, $i, [ref]$dm)) { break }
    if ($dm.dmPelsWidth -eq $W -and $dm.dmPelsHeight -eq $H -and $dm.dmDisplayFrequency -eq $Hz) {
      return $true
    }
  }
  return $false
}

function Get-ActiveDisplayNames {
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.Screen]::AllScreens |
    ForEach-Object { $_.DeviceName } |
    Sort-Object -Unique
}

function Resolve-TargetDevice {
  param([int]$W, [int]$H, [int]$Hz)

  $candidates = @(Get-ActiveDisplayNames)
  foreach ($candidate in $candidates) {
    try {
      $mode = Get-CurrentMode -DeviceName $candidate
      if ($mode.dmPelsWidth -eq $W -and $mode.dmPelsHeight -eq $H -and $mode.dmDisplayFrequency -eq $Hz) {
        return $candidate
      }
    } catch {
      Write-Verbose "Skipping unreadable display ${candidate}: $($_.Exception.Message)"
    }
  }

  foreach ($candidate in $candidates) {
    try {
      if (Test-ModeExists -DeviceName $candidate -W $W -H $H -Hz $Hz) {
        return $candidate
      }
    } catch {
      Write-Verbose "Skipping display without mode list ${candidate}: $($_.Exception.Message)"
    }
  }

  throw "PC_MONITOR_4K160_TARGET_NOT_FOUND active=$($candidates -join ',') target=$W`x$H@$Hz"
}

if ($Device -eq '\\.\DISPLAY1') {
  $Device = Resolve-TargetDevice -W $Width -H $Height -Hz $Refresh
} else {
  $null = Get-CurrentMode -DeviceName $Device
}

if (-not $VerifyOnly) {
  $dm = Get-CurrentMode -DeviceName $Device
  if ($dm.dmPelsWidth -ne $Width -or $dm.dmPelsHeight -ne $Height -or $dm.dmDisplayFrequency -ne $Refresh) {
    $dm.dmPelsWidth = $Width
    $dm.dmPelsHeight = $Height
    $dm.dmDisplayFrequency = $Refresh
    $dm.dmBitsPerPel = [Math]::Max($dm.dmBitsPerPel, 32)
    $dm.dmFields = $dm.dmFields -bor 0x00040000 -bor 0x00080000 -bor 0x00100000 -bor 0x00400000
    $result = [DisplayModeFix]::ChangeDisplaySettingsEx($Device, [ref]$dm, [IntPtr]::Zero, 1, [IntPtr]::Zero)
    if ($result -ne 0) {
      $exists = Test-ModeExists -DeviceName $Device -W $Width -H $Height -Hz $Refresh
      throw "PC_MONITOR_4K160_APPLY_FAILED result=$result modeListed=$exists target=$Device $Width`x$Height@$Refresh"
    }
  }
}

$current = Get-CurrentMode -DeviceName $Device
if ($current.dmPelsWidth -ne $Width -or $current.dmPelsHeight -ne $Height -or $current.dmDisplayFrequency -ne $Refresh) {
  throw "PC_MONITOR_4K160_VERIFY_FAILED current=$($current.dmPelsWidth)x$($current.dmPelsHeight)@$($current.dmDisplayFrequency) target=$Device $Width`x$Height@$Refresh"
}

Write-Output "PC_MONITOR_4K160_READY $Device $Width`x$Height@$Refresh"
