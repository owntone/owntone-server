# OwnTone on Windows: play this PC's sound on AirPlay speakers

These optional scripts stream the sound your Windows PC is playing to OwnTone
running in WSL, so it plays on your AirPlay speakers (e.g. a HomePod). They
don't record anything or use the microphone, and they send the audio only to
your local OwnTone.

Full guide: [docs/advanced/windows-pc-audio.md](../../docs/advanced/windows-pc-audio.md)

## In this order

You need Git and Python 3. In PowerShell:

```powershell
git clone https://github.com/owntone/owntone-server.git
cd owntone-server\scripts\windows
powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1      # 1. once
powershell -ExecutionPolicy Bypass -File .\optimize_settings.ps1  # 2. optional
pythonw .\start_tray_icon.py                                      # 3. start streaming
```

Step 1 offers to run step 2 at the end. In the tray menu, tick **Start with
Windows**.

`stream_pc_audio.py` is started by the tray icon, so run it yourself only for
manual or advanced use.

## Files you run

| File | What it does |
|------|--------------|
| `setup_windows.ps1` | Sets everything up. Run it once, from PowerShell |
| `start_tray_icon.py` | Tray icon to start and stop streaming, pick the speaker and apply settings |
| `optimize_settings.ps1` | Finds the best quality and lowest safe delay for your speaker and network |
| `stream_pc_audio.py` | Streams the PC's sound. The tray icon runs it for you |

## Settings

There's one settings file, `%APPDATA%\owntone-windows\owntone-windows.yaml`,
which setup creates from `owntone-windows.example.yaml`. After editing it,
click **Apply settings** in the tray menu.

## helpers/

These are used by the scripts above, so you don't run them yourself:
`build_owntone_in_wsl.sh`, `apply_settings.ps1`, `load_settings.py`,
`update_owntone_conf.py` and `forward_pc_audio.service`.
