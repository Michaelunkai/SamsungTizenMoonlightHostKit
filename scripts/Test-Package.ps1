param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$required = @(
  'setup-moonlight-tv-host.cmd',
  'scripts\Install-SamsungTizenMoonlightHost.ps1',
  'bin\MoonlightFreshWindowsBootstrap.exe',
  'tray\bin\MoonlightSetupGuardian.exe',
  'deps\VirtualDisplay\VDD.Control.25.7.23.zip',
  'deps\VirtualDisplay\VirtualDisplayDriver-x86.Driver.Only.zip',
  'deps\Sunshine\sunshine.exe',
  'scripts\Recovery\Recover-SamsungTvMoonlight.ps1'
)
foreach ($rel in $required) {
  $path = Join-Path $root $rel
  if (-not (Test-Path -LiteralPath $path)) {
    throw "Missing required file: $rel"
  }
}

$tooLarge = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.Length -gt 100MB })
if ($tooLarge.Count) {
  throw "Files exceed GitHub 100MB limit: $($tooLarge.FullName -join ', ')"
}

$forbidden = @(
  ('Aa' + '1111111'),
  ('BEGIN ' + 'CERTIFICATE'),
  ('expectedClient' + 'Cert\s*=\s*@'''),
  ('EAD6F386' + '-A710-BE2A-2D97-80F78CC1F968'),
  ('sunshine_state' + '\.json\.\d+\.bak')
) -join '|'
$secretHits = @(rg -n --hidden --glob '!deps/Sunshine/assets/web/**' $forbidden $root)
if ($LASTEXITCODE -eq 0 -and $secretHits.Count) {
  throw "Public package secret scan failed:`n$($secretHits -join [Environment]::NewLine)"
}
if ($LASTEXITCODE -gt 1) {
  throw 'rg secret scan failed'
}

$parseErrors = @()
Get-ChildItem -LiteralPath $root -Recurse -Filter *.ps1 | ForEach-Object {
  $errors = $null
  [void][System.Management.Automation.PSParser]::Tokenize((Get-Content -LiteralPath $_.FullName -Raw), [ref]$errors)
  if ($errors) {
    $parseErrors += "$($_.FullName): $($errors[0].Message)"
  }
}
if ($parseErrors.Count) {
  throw "PowerShell parse errors:`n$($parseErrors -join [Environment]::NewLine)"
}

& (Join-Path $root 'setup-moonlight-tv-host.cmd') --verify-only
if ($LASTEXITCODE -ne 0) {
  throw "setup-moonlight-tv-host.cmd --verify-only failed with exit code $LASTEXITCODE"
}

Write-Host 'PACKAGE_TESTS_PASSED'
