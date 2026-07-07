# Session Learnings

- Samsung Tizen developer mode can show IP octets right-to-left on Hebrew UI screens.
- TizenBrew runtime SDB daemon expects `127.0.0.1` on the TV-side developer host setting.
- Moonlight should connect to the PC LAN IP, not the TizenBrew loopback IP.
- The stable Samsung TV stream target for this setup is a dedicated virtual display at 1920x1080 60 Hz.
- Sunshine should capture the virtual display instead of mirroring the cabled primary monitor.
- WeMod/Wand must be configured as a detached Sunshine app, not a `cmd` app, because the launcher can exit before the real app window is ready.
- Window placement should be one-shot at launch time. A permanent global window guard makes manually moved windows jump back to the TV display.
- The tray guardian is the durable runtime surface. Closing the tray icon should stop the guardian process, while Windows startup should relaunch it silently.
- Private pairing credentials belong only in the private repo variant.
