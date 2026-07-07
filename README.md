# Samsung Tizen Moonlight Host Kit

This package recreates the Windows 11 host-side setup used for a Samsung Tizen TV running Moonlight/Moonlighter against Sunshine.

It includes:

- `MoonlightFreshWindowsBootstrap.exe`
- `MoonlightSetupGuardian.exe` system tray guardian
- bundled Sunshine runtime
- bundled Virtual Display Driver packages
- recovery and self-heal PowerShell scripts
- a one-command setup batch file

## Quick Start

Run this from an elevated Command Prompt or double-click it and accept the Windows elevation prompt:

```cmd
setup-moonlight-tv-host.cmd
```

Verify the package without installing:

```cmd
setup-moonlight-tv-host.cmd --verify-only
```

The installer copies the runtime to:

- Sunshine: `C:\Program Files\Sunshine`
- TV/Tizen tools: `F:\backup\windowsapps\installed\tv\tizen`
- Recovery scripts: `F:\backup\windowsapps\install\SamsungTvMoonlightRecovery`

It also sets:

- Sunshine service startup
- `MoonlightSetupGuardian.exe` in the current user startup registry key
- scheduled self-heal tasks for Sunshine/Moonlight display stability
- Sunshine apps for Desktop, Steam Big Picture, and WeMod/Wand when installed

## Fresh Windows 11 Notes

This repository does not include private pairing state in the public version. On a new Windows install, run the setup, open Moonlight on the Samsung TV, add the PC using the PC LAN IP, then pair once with the PIN shown by Moonlight.

For a Samsung Hebrew/RTL developer-mode screen:

- TizenBrew runtime host IP `127.0.0.1` may appear as `1.0.0.127`
- Tizen install/developer host IP is the Windows PC LAN IP

## Why WeMod/Wand Uses Detached Mode

Sunshine can close a stream when an app entry uses `cmd` and the launcher process exits. The kit writes WeMod/Wand as a `detached` app and uses `Start-AppOnMoonlightVddOnce.ps1` to move its first real window to the Moonlight virtual display without forcing other apps back to that display.

## Public vs Private Repositories

The public repository intentionally excludes:

- Sunshine password
- Moonlight pairing UUID/certificate
- `sunshine_state.json`
- local Sunshine logs and backup snapshots

The private repository variant includes those machine-specific credentials and pairing artifacts by request. Treat that repository as sensitive.

## Important Limits

This setup can enforce the host-side configuration and startup behavior, but it cannot guarantee zero frame drops on every network or TV firmware state. Use wired Ethernet where possible and keep the TV and PC on the same LAN for the most stable result.
