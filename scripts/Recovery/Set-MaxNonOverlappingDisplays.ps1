param(
  [switch]$ListOnly
)

$ErrorActionPreference = 'Stop'

$source = @"
using System;
using System.Runtime.InteropServices;

public class DisplayTools {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
  public struct DEVMODE {
    private const int CCHDEVICENAME = 32;
    private const int CCHFORMNAME = 32;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHDEVICENAME)]
    public string dmDeviceName;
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
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHFORMNAME)]
    public string dmFormName;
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

  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
  public struct DISPLAY_DEVICE {
    public int cb;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
    public string DeviceName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
    public string DeviceString;
    public int StateFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
    public string DeviceID;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
    public string DeviceKey;
  }

  [DllImport("user32.dll", CharSet = CharSet.Ansi)]
  public static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);

  [DllImport("user32.dll", CharSet = CharSet.Ansi)]
  public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

  [DllImport("user32.dll", CharSet = CharSet.Ansi)]
  public static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, int dwflags, IntPtr lParam);
}
"@

Add-Type -TypeDefinition $source
Add-Type -AssemblyName System.Windows.Forms

$ENUM_CURRENT_SETTINGS = -1
$CDS_UPDATEREGISTRY = 0x00000001
$CDS_NORESET = 0x10000000
$DISP_CHANGE_SUCCESSFUL = 0
$DM_POSITION = 0x20
$DM_BITSPERPEL = 0x40000
$DM_PELSWIDTH = 0x80000
$DM_PELSHEIGHT = 0x100000
$DM_DISPLAYFREQUENCY = 0x400000

function New-DevMode {
  $dm = New-Object DisplayTools+DEVMODE
  $dm.dmSize = [Runtime.InteropServices.Marshal]::SizeOf([type][DisplayTools+DEVMODE])
  return $dm
}

function Get-DisplayDevices {
  $devices = @()
  for ($i = 0; $i -lt 16; $i++) {
    $dd = New-Object DisplayTools+DISPLAY_DEVICE
    $dd.cb = [Runtime.InteropServices.Marshal]::SizeOf([type][DisplayTools+DISPLAY_DEVICE])
    if (-not [DisplayTools]::EnumDisplayDevices($null, [uint32]$i, [ref]$dd, 0)) { continue }
    if (($dd.StateFlags -band 0x1) -eq 0) { continue }
    $devices += $dd
  }
  return $devices
}

function Get-BestMode {
  param([string]$DeviceName)
  $modes = @()
  for ($i = 0; $i -lt 512; $i++) {
    $dm = New-DevMode
    if (-not [DisplayTools]::EnumDisplaySettings($DeviceName, $i, [ref]$dm)) { break }
    if ($dm.dmPelsWidth -lt 1024 -or $dm.dmPelsHeight -lt 768) { continue }
    if ($dm.dmDisplayFrequency -lt 50) { continue }
    $modes += [pscustomobject]@{
      Width = $dm.dmPelsWidth
      Height = $dm.dmPelsHeight
      Frequency = $dm.dmDisplayFrequency
      Bits = $dm.dmBitsPerPel
    }
  }
  $modes |
    Sort-Object @{ Expression = { $_.Width * $_.Height }; Descending = $true },
                @{ Expression = { $_.Frequency }; Descending = $true },
                @{ Expression = { $_.Bits }; Descending = $true } |
    Select-Object -First 1
}

function Get-DisplayModes {
  param([string]$DeviceName)
  $modes = @()
  for ($i = 0; $i -lt 512; $i++) {
    $dm = New-DevMode
    if (-not [DisplayTools]::EnumDisplaySettings($DeviceName, $i, [ref]$dm)) { break }
    if ($dm.dmPelsWidth -lt 1024 -or $dm.dmPelsHeight -lt 768) { continue }
    if ($dm.dmDisplayFrequency -lt 50) { continue }
    $modes += [pscustomobject]@{
      Device = $DeviceName
      Width = $dm.dmPelsWidth
      Height = $dm.dmPelsHeight
      Frequency = $dm.dmDisplayFrequency
      Bits = $dm.dmBitsPerPel
    }
  }
  $modes |
    Sort-Object @{ Expression = { $_.Width * $_.Height }; Descending = $true },
                @{ Expression = { $_.Frequency }; Descending = $true },
                @{ Expression = { $_.Bits }; Descending = $true },
                Width, Height -Unique
}

$devices = @([System.Windows.Forms.Screen]::AllScreens | Sort-Object Primary -Descending | ForEach-Object {
  [pscustomobject]@{
    DeviceName = $_.DeviceName
    DeviceString = $_.DeviceName
  }
})
if ($devices.Count -lt 1) { throw 'No active displays found' }

if ($ListOnly) {
  foreach ($device in $devices) {
    Get-DisplayModes -DeviceName $device.DeviceName | Select-Object -First 20
  }
  Write-Output 'MAX_NON_OVERLAPPING_DISPLAY_MODES_LISTED'
  return
}

$x = 0
$applied = @()
foreach ($device in $devices) {
  $best = Get-BestMode -DeviceName $device.DeviceName
  if (-not $best) { continue }

  $dm = New-DevMode
  if (-not [DisplayTools]::EnumDisplaySettings($device.DeviceName, $ENUM_CURRENT_SETTINGS, [ref]$dm)) {
    throw "Failed to read current settings for $($device.DeviceName)"
  }

  $dm.dmFields = $DM_POSITION -bor $DM_BITSPERPEL -bor $DM_PELSWIDTH -bor $DM_PELSHEIGHT -bor $DM_DISPLAYFREQUENCY
  $dm.dmPositionX = $x
  $dm.dmPositionY = 0
  $dm.dmPelsWidth = $best.Width
  $dm.dmPelsHeight = $best.Height
  $dm.dmDisplayFrequency = $best.Frequency
  $dm.dmBitsPerPel = [Math]::Max($best.Bits, 32)

  $result = [DisplayTools]::ChangeDisplaySettingsEx($device.DeviceName, [ref]$dm, [IntPtr]::Zero, $CDS_UPDATEREGISTRY -bor $CDS_NORESET, [IntPtr]::Zero)
  if ($result -ne $DISP_CHANGE_SUCCESSFUL) {
    throw "Display change failed for $($device.DeviceName) result=$result"
  }

  $applied += [pscustomobject]@{
    Device = $device.DeviceName
    Name = $device.DeviceString
    X = $x
    Y = 0
    Width = $best.Width
    Height = $best.Height
    Refresh = $best.Frequency
  }
  $x += $best.Width
}

$nullDev = New-DevMode
$commit = [DisplayTools]::ChangeDisplaySettingsEx($null, [ref]$nullDev, [IntPtr]::Zero, 0, [IntPtr]::Zero)
if ($commit -ne $DISP_CHANGE_SUCCESSFUL) {
  throw "Display commit failed result=$commit"
}

$applied | Format-Table -AutoSize
Write-Output 'MAX_NON_OVERLAPPING_DISPLAYS_APPLIED'
