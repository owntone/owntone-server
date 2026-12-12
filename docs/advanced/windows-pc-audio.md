# Windows PC Audio via WSL

You can use OwnTone, running in WSL2 on a Windows PC, to stream your PC's
sound live to AirPlay 2 speakers such as a HomePod. This page covers the
parts that are specific to that setup. Building OwnTone in WSL is the same
as on any other Linux (see [Building](../building.md)). See
[Setup step by step](#setup-step-by-step) for what to install and run.

## How it works

```
Windows audio -> capture (WASAPI loopback) -> TCP -> WSL -> named pipe -> OwnTone -> AirPlay 2
```

1. Windows plays its sound to a virtual output device such as
   [VB-CABLE](https://vb-audio.com/Cable/). The PC itself stays silent.
2. A small capture program on Windows records that output with WASAPI
   loopback and sends raw PCM16 (44.1 kHz stereo) over TCP to
   `127.0.0.1`.
3. In WSL, `socat` writes the TCP stream into a named pipe in the
   library, which OwnTone autostarts (see [Pipes](../library.md#pipes-for-eg-multiroom-with-shairport-sync)).

## Setup step by step

These steps were tested on Windows 11 with WSL2 and Ubuntu 24.04. The
sections further down explain each step in more detail.

**Quick way, in this order.** You need [Git](https://git-scm.com/download/win)
and [Python 3](https://www.python.org/) (tick "Add to PATH"). Run these in
PowerShell:

**0. Get the scripts** (setup builds OwnTone from this clone, so use `git clone`,
not a ZIP download):

```powershell
git clone https://github.com/owntone/owntone-server.git
cd owntone-server\scripts\windows
```

**1. Set everything up.** Run it once. At the end it offers to run step 2.

```powershell
powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1
```

**2. Optional: find the best quality and lowest delay.** Run it again after
changing your network or speaker.

```powershell
powershell -ExecutionPolicy Bypass -File .\optimize_settings.ps1
```

**3. Start streaming.** In the tray icon's menu, pick your speaker and tick
**Start with Windows**, so you don't need this command again.

```powershell
pythonw .\start_tray_icon.py
```

The tray icon runs `stream_pc_audio.py` for you. Run that one directly only
for manual or advanced use.

`setup_windows.ps1` does manual steps 1 to 6 below for you, except
installing VB-CABLE, which it only checks for. It also creates the
[settings file](#settings-file). You can run it again safely, because it
skips what's already done, and `-DryRun` shows what it would do.

**Manual setup**, if you'd rather do it by hand. After step 6, continue with
step 7.

**1. Install WSL2 with Ubuntu** (PowerShell as administrator), then restart:

```powershell
wsl --install -d Ubuntu
```

**2. Turn on mirrored networking.** Create `%UserProfile%\.wslconfig`
containing the following, then run `wsl --shutdown` in PowerShell:

```conf
[wsl2]
networkingMode=mirrored
```

**3. Build and install OwnTone in WSL.** Install the build dependencies
listed in [Building](../building.md), plus `avahi-daemon` and `socat`.
Then build:

```shell
sudo apt install avahi-daemon socat
autoreconf -fi
./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --enable-install-user
make && sudo make install
```

**4. Configure OwnTone.** In `/etc/owntone.conf`, set the following and
keep the library directory as `/srv/music`:

```conf
general {
	ipv6 = no
	start_buffer_ms = 500
}
library {
	directories = { "/srv/music" }
	pipe_autostart = true
	pipe_live_max_ms = 150
}
```

**5. Create the pipe and the bridge service, then start everything:**

```shell
sudo mkdir -p /srv/music
sudo mkfifo "/srv/music/PC Audio"
sudo chown -R owntone /srv/music
sudo cp scripts/windows/helpers/forward_pc_audio.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now avahi-daemon owntone forward_pc_audio
```

**6. Set up Windows.** (`setup_windows.ps1` also writes the step 4 values and the
bridge's port and pipe for you, from the [settings file](#settings-file).)

- Install [VB-CABLE](https://vb-audio.com/Cable/) and set "CABLE Input"
  as the default output in Windows sound settings. This step is optional:
  without it, the PC's own speakers keep playing as well.
- Install [Python](https://www.python.org/) and the script's packages:

```powershell
pip install soundcard numpy soxr pycaw pystray pillow pyyaml
```

**7. Pick the speaker.** Open http://localhost:3689 in a browser and
select your AirPlay speaker.

**8. Start streaming** from a PowerShell window in the folder that holds
the script:

```powershell
python stream_pc_audio.py
```

Or use the tray app instead, which runs the capture script for you:

```powershell
pythonw start_tray_icon.py
```

Its icon is green while playing, amber when streaming but the speaker is
not playing (e.g. a phone took it over), and grey when stopped. The menu
has Start/Stop streaming, Take back speaker, a speaker picker, Open
OwnTone, Apply settings, Show log and Start with Windows. It uses the
[settings file](#settings-file), and the speaker you pick in its menu is
saved there.

Play something on the PC and it comes out of the speaker. Press Ctrl+C
to stop. To get sound back on the PC, switch the Windows output back to
your normal speakers. OwnTone keeps running in WSL and starts on its own.

## Files

Everything for Windows is in `scripts/windows/`. You only run the files at
the top level. The ones in `helpers/` are used by those, so you don't run
them yourself.

| File | What it does |
|------|--------------|
| `setup_windows.ps1` | Sets everything up, once |
| `start_tray_icon.py` | Tray icon to start and stop streaming, pick the speaker and apply settings |
| `optimize_settings.ps1` | Finds the best quality and lowest safe delay, and saves them |
| `stream_pc_audio.py` | Streams this PC's sound to OwnTone (the tray icon runs it for you) |
| `owntone-windows.example.yaml` | Template for your settings file |
| `helpers/build_owntone_in_wsl.sh` | Builds OwnTone inside WSL (run by the setup) |
| `helpers/apply_settings.ps1` | Copies your settings into OwnTone's `owntone.conf` |
| `helpers/load_settings.py` | Reads and writes the settings file |
| `helpers/update_owntone_conf.py` | Changes single values in `owntone.conf` |
| `helpers/forward_pc_audio.service` | WSL service that feeds the incoming audio into OwnTone's pipe |

## Settings file

All the Windows-side settings live in one file,
`%APPDATA%\owntone-windows\owntone-windows.yaml`. `setup_windows.ps1` creates it
from
[`scripts/windows/owntone-windows.example.yaml`](https://github.com/owntone/owntone-server/blob/master/scripts/windows/owntone-windows.example.yaml),
which documents every setting:

- **owntone:** where to reach OwnTone (host, web port), `start_buffer_ms`
  and `pipe_live_max_ms`
- **wsl:** the distro and the services to start
- **bridge:** the TCP port and the pipe path
- **speaker:** the speaker's name, and whether it reconnects when a phone
  takes it over
- **capture:** the output device, sample rate, bits, resampler quality,
  headroom, dither, block size and volume sync
- **tray** and **optimizer** options

There are two files, and you only edit one of them:

- **`owntone-windows.yaml`** is the one you edit. The capture script, tray
  app, setup script and optimizer all read it. Command line flags override it
  for a single run, and the optimizer writes its results back to it.
- **`owntone.conf`** is OwnTone's own file, and OwnTone keeps its native
  format. `apply_settings.ps1` copies the matching values into it:
  `start_buffer_ms`, `port`, `pipe_live_max_ms`, `pipe_sample_rate` and
  `pipe_bits_per_sample`, plus the speaker's `sample_rate`,
  `bits_per_sample` and `reconnect`. It also writes the bridge's port and
  pipe to `/etc/default/forward_pc_audio`.

After editing the settings file, click **Apply settings** in the tray icon's
menu, or run:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\helpers\apply_settings.ps1
```

## WSL networking

Use mirrored networking, so that WSL shares the PC's LAN address and
localhost. Then mDNS discovery of speakers and the AirPlay connections
work without any port forwarding. In `%UserProfile%\.wslconfig`:

```conf
[wsl2]
networkingMode=mirrored
```

Install and enable `avahi-daemon` in WSL. If you see "Network is
unreachable" when OwnTone sends to a speaker, set `ipv6 = no` in the
general section of `owntone.conf`.

## Bridge from Windows into the pipe

Create the pipe and a service that writes incoming audio into it:

```shell
mkfifo "/srv/music/PC Audio"
socat -u TCP-LISTEN:5555,bind=127.0.0.1,reuseaddr,fork,nodelay \
  "OPEN:/srv/music/PC Audio,wronly"
```

Run `socat` as a systemd service so that it is always ready. The unit
reads its port and pipe from `/etc/default/forward_pc_audio`
(`BRIDGE_PORT`, `BRIDGE_PIPE`), which `apply_settings.ps1` writes from the
settings file. The unit is in
[`scripts/windows/helpers/forward_pc_audio.service`](https://github.com/owntone/owntone-server/blob/master/scripts/windows/helpers/forward_pc_audio.service).

## Capturing on Windows

**What this does, and what it doesn't:** the script streams the sound your
PC is already playing, the same audio you would hear from its speakers, to
the OwnTone server on the same PC, so that it plays on your AirPlay speaker.
It doesn't record or save anything, doesn't use the microphone, and sends
nothing anywhere other than your local OwnTone. It stops when you quit it.

An optional capture script is in
[`scripts/windows/stream_pc_audio.py`](https://github.com/owntone/owntone-server/blob/master/scripts/windows/stream_pc_audio.py).
It needs Python with `pip install soundcard numpy soxr pycaw pyyaml`. Run it
with `python stream_pc_audio.py`, and stop it with Ctrl+C. It takes its
settings from the `capture` section of the [settings file](#settings-file).
`--help` lists the flags, which override the file for one run.

If you write your own capture program, these are the points to get right:

- **Use loopback capture** of the output device. Recording the virtual
  cable's "CABLE Output" as a microphone can fail with
  `E_ACCESSDENIED` if Windows microphone privacy blocks desktop apps.
  DirectShow capture also adds about 500 ms of buffering.
- **Send small blocks** (10 ms) with `TCP_NODELAY`.
- **Volume:** loopback audio is captured before the Windows volume is
  applied. To make the Windows volume keys work, read the endpoint's
  master volume and mute, and set OwnTone's volume through the
  [JSON API](../json-api.md) (`PUT /api/player/volume`). This changes the
  speaker's own volume and doesn't lower the quality of the samples. In
  the script, `--no-volume-sync` turns this off.

## Sound quality

The audio is converted only once on its way to the speaker, from the
Windows mix format to PCM16 44.1 kHz. AirPlay then carries it losslessly
as ALAC. Getting that one conversion right is what matters:

| What | Why | In the script |
|------|-----|---------------|
| Turn off Windows enhancements | Spatial sound, loudness equalization and other effects on the output device change the sound. Turn them off in Sound settings > device properties. | - |
| Match or convert the sample rate well | Windows usually mixes at 48 kHz. Capture at the device's own rate and resample with a high-quality resampler ([soxr](https://sourceforge.net/projects/soxr/)) instead of Windows' built-in converter. Or set the output device to 44.1 kHz in its Advanced properties, and then no resampling happens at all. | `capture.quality: VHQ` (default). `HQ` uses less CPU. |
| Headroom | Resampling can make peaks slightly louder than the input. Without headroom, loud music would clip. The speaker volume makes up for the small level drop. | `capture.headroom_db: 1` (default). Use `0` when no resampling happens. |
| Dither | Reducing to 16-bit without dither adds a little distortion to quiet passages. TPDF dither replaces it with very low-level noise. | `capture.dither: true` (default). |
| Volume on the speaker, not the samples | Turning the samples down loses resolution. Changing the speaker's volume through OwnTone doesn't. | `capture.volume_sync: true` (default) |

If you set the output device to 44.1 kHz, the script detects that and
skips resampling.

**Highest quality: 24-bit at 48 kHz, no conversion at all.** AirPlay 2
speakers also accept 48 kHz and 24-bit ALAC. To keep Windows' own format
all the way to the speaker, set this in the [settings file](#settings-file)
and run `apply_settings.ps1`, or let the [optimizer](#auto-optimize) pick it:

```yaml
speaker:
  name: <your speaker>
capture:
  rate: 48000       # -> pipe_sample_rate and the speaker's sample_rate
  bits: 32          # -> pipe_bits_per_sample = 32, speaker bits_per_sample = 24
  headroom_db: 0    # no resampling, so no overshoot to leave room for
```

This uses the AirPlay device options described in
[sample rate and bit depth](../audio-outputs/airplay.md#sample-rate-and-bit-depth).
Tested with a HomePod mini.

## Auto-optimize

`optimize_settings.ps1` finds the best settings for your speaker and network
and applies them:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\optimize_settings.ps1
```

- **Windows device:** it reads the output device's mix rate and reports
  whether sound enhancements are on.
- **Format:** it tries 24-bit, then 16-bit, at the Windows mix rate, and
  keeps the best format the speaker accepts.
- **Delay:** it plays the live stream at increasing `start_buffer_ms`
  values and keeps the lowest one with no dropouts. On Wi-Fi it adds one
  step of margin.
- **Saving:** it saves the results to the settings file, then runs
  `apply_settings.ps1`, which writes them into `owntone.conf` and restarts
  OwnTone.

During the test the speaker plays silence from the PC for a few minutes.
`-DryRun` shows what it would do, `-Speaker "<name>"` picks the speaker,
and the old config is kept as `/etc/owntone.conf.before-optimize`. Run it
again after changing your network, for example after moving from Wi-Fi to
Ethernet. `setup_windows.ps1` offers to run it at the end.

## Low delay settings

AirPlay normally has about 2 seconds of delay, which is too much for
video. Two OwnTone settings bring it down to about half a second. They
are described for all platforms under
[pipes](../library.md#pipes-for-eg-multiroom-with-shairport-sync):

- `pipe_live_max_ms` (150) stops audio from building up in the queue.
- `start_buffer_ms` (500, or lower on a wired network) sets the buffer.

On Windows, set them as `owntone.pipe_live_max_ms` and
`owntone.start_buffer_ms` in the [settings file](#settings-file), or let the
[optimizer](#auto-optimize) find the lowest safe buffer. Raise
`start_buffer_ms` if you hear crackles.

## Tips

- **Wi-Fi:** with mirrored networking on Wi-Fi, WSL briefly removes and
  re-adds its routes every few seconds to minutes. OwnTone treats the
  resulting send errors as lost packets, so playback continues. A wired
  connection avoids these resets.
- **Taking over from a phone:** if you play to the speaker from an
  iPhone, the speaker drops the OwnTone session. To let the phone keep
  the speaker, set `reconnect = false` for that speaker in an
  `airplay "<name>"` section. Select the speaker again in OwnTone when you
  want the PC back.
- **Comparing with an iPhone:** iPhone apps usually send compressed
  (AAC) buffered streams. Streaming sites may also give the phone a
  different codec than the PC's browser gets, so the two may sound a
  little different.
