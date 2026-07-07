param(
  [switch]$VerifyOnly
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms

$display1 = [System.Windows.Forms.Screen]::AllScreens |
  Where-Object { $_.DeviceName -eq '\\.\DISPLAY1' } |
  Select-Object -First 1

if (-not $display1) {
  throw 'PHYSICAL_DISPLAY_PRIMARY_VERIFY_FAILED: \\.\DISPLAY1 missing'
}

if (-not $display1.Primary) {
  throw 'PHYSICAL_DISPLAY_PRIMARY_VERIFY_FAILED: \\.\DISPLAY1 is not primary; no automatic primary change applied because window placement is user-controlled'
}

Write-Output 'PHYSICAL_DISPLAY_PRIMARY_VERIFIED_NO_CHANGE \\.\DISPLAY1 primary; window placement remains user-controlled'
