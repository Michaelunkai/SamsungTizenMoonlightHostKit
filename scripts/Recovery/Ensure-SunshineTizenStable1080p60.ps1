param(
  [switch]$VerifyOnly,
  [switch]$ForceDisplay1080
)

$ErrorActionPreference = 'Stop'

$sunshineConfig = 'C:\Program Files\Sunshine\config\sunshine.conf'
$displayDevice = '\\.\DISPLAY1'
$virtualDisplayInstanceId = 'ROOT\DISPLAY\0000'
$virtualMonitorPattern = 'MTT1337'
$target = @{
  adapter_name = 'NVIDIA GeForce RTX 5080'
  output_name = '{9acddf6d-43cc-576e-9aff-0c5fc80b4cc8}'
  dd_configuration_option = 'disabled'
  dd_resolution_option = 'disabled'
  dd_manual_resolution = '1920x1080'
  dd_refresh_rate_option = 'disabled'
  dd_manual_refresh_rate = '60'
  max_bitrate = '12000'
  encoder = 'nvenc'
  hevc_mode = '1'
  av1_mode = '1'
  capture = 'ddx'
  nvenc_preset = '1'
  nvenc_twopass = 'disabled'
  fec_percentage = '10'
  ping_timeout = '60000'
  lan_encryption_mode = '0'
  minimum_fps_target = '60'
  min_threads = '4'
  stream_audio = 'enabled'
  nvenc_latency_over_power = 'enabled'
  nvenc_opengl_vulkan_on_dxgi = 'enabled'
  nvenc_realtime_hags = 'disabled'
  nvenc_split_encode = 'disabled'
  nvenc_spatial_aq = 'disabled'
  nvenc_vbv_increase = '0'
}

function Test-VirtualDisplayReady {
  $display = & pnputil.exe /enum-devices /instanceid $virtualDisplayInstanceId 2>$null
  if ($LASTEXITCODE -ne 0 -or -not ($display -match 'Status:\s+Started')) {
    return $false
  }
  $monitors = & pnputil.exe /enum-devices /class Monitor 2>$null
  return [bool]($monitors -match $virtualMonitorPattern)
}

function Add-DisplayNativeType {
  if ('DisplayNative' -as [type]) { return }
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public class DisplayNative {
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
}

function Get-DisplayMode {
  param([string]$Device)
  Add-DisplayNativeType
  $dm = New-Object DisplayNative+DEVMODE
  $dm.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($dm)
  if (-not [DisplayNative]::EnumDisplaySettings($Device, -1, [ref]$dm)) {
    throw "Unable to read display mode for $Device"
  }
  return $dm
}

function Set-Display1080p60 {
  param([string]$Device)
  $dm = Get-DisplayMode -Device $Device
  if ($dm.dmPelsWidth -eq 1920 -and $dm.dmPelsHeight -eq 1080 -and $dm.dmDisplayFrequency -eq 60) {
    return
  }

  $dm.dmPelsWidth = 1920
  $dm.dmPelsHeight = 1080
  $dm.dmDisplayFrequency = 60
  $dm.dmFields = $dm.dmFields -bor 0x00080000 -bor 0x00100000 -bor 0x00400000
  $result = [DisplayNative]::ChangeDisplaySettingsEx($Device, [ref]$dm, [IntPtr]::Zero, 0, [IntPtr]::Zero)
  if ($result -ne 0) {
    throw "Failed to set $Device to 1920x1080@60Hz. ChangeDisplaySettingsEx returned $result"
  }
}

function Read-Conf {
  param([string]$Path)
  $map = [ordered]@{}
  if (Test-Path -LiteralPath $Path) {
    foreach ($line in Get-Content -LiteralPath $Path) {
      if ($line -match '^\s*([^#][^=]*?)\s*=\s*(.*?)\s*$') {
        $map[$matches[1].Trim()] = $matches[2].Trim()
      }
    }
  }
  return $map
}

function Write-Conf {
  param([string]$Path, [hashtable]$Values)
  $existing = @()
  if (Test-Path -LiteralPath $Path) {
    $existing = @(Get-Content -LiteralPath $Path)
  }
  $seen = @{}
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in $existing) {
    if ($line -match '^\s*([^#][^=]*?)\s*=') {
      $key = $matches[1].Trim()
      if ($Values.ContainsKey($key)) {
        $out.Add("$key = $($Values[$key])")
        $seen[$key] = $true
        continue
      }
    }
    if ($line.Trim().Length -gt 0) {
      $out.Add($line)
    }
  }
  foreach ($key in $Values.Keys) {
    if (-not $seen.ContainsKey($key)) {
      $out.Add("$key = $($Values[$key])")
    }
  }
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllLines($Path, [string[]]$out, $utf8NoBom)
}

if (-not (Test-Path -LiteralPath $sunshineConfig)) {
  throw "Missing Sunshine config: $sunshineConfig"
}

if ((-not $VerifyOnly) -and $ForceDisplay1080) {
  Set-Display1080p60 -Device $displayDevice
}
if (-not $VerifyOnly) {
  Write-Conf -Path $sunshineConfig -Values $target
}

if (-not (Test-VirtualDisplayReady)) {
  throw "SUNSHINE_TIZEN_STABLE_1080P60_VERIFY_FAILED: Virtual Display Driver is not started or monitor MTT1337 is missing"
}

$current = Read-Conf -Path $sunshineConfig
$missing = @()
foreach ($key in $target.Keys) {
  if (-not $current.Contains($key) -or $current[$key] -ne $target[$key]) {
    $missing += "$key expected '$($target[$key])' got '$($current[$key])'"
  }
}
if ($missing.Count) {
  throw "SUNSHINE_TIZEN_STABLE_1080P60_VERIFY_FAILED: $($missing -join '; ')"
}

Write-Output 'SUNSHINE_TIZEN_STABLE_1080P60_READY'
