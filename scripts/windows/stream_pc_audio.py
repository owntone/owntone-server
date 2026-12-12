"""Stream this PC's own sound to your local OwnTone, so it plays on your AirPlay speaker.

What it does, and what it doesn't: it takes the audio that Windows is
playing (the same sound you would hear from your speakers) and passes it,
live, to the OwnTone server on this same PC (in WSL, over 127.0.0.1). Nothing
is recorded or saved to disk, nothing is sent anywhere else, and it stops
as soon as you quit it. It doesn't use the microphone.

Who runs it: normally the tray icon (start_tray_icon.py) or the optimizer;
you can also run it directly in a console. See
docs/advanced/windows-pc-audio.md.

How: it takes what Windows
plays with WASAPI loopback at the device's own sample rate, resamples with
soxr only if the rate differs, adds headroom and dither, and sends raw PCM
(16 or 32 bit) to a TCP listener in WSL that writes it into an OwnTone pipe.

Settings come from %APPDATA%\\owntone-windows\\owntone-windows.yaml (see
owntone-windows.example.yaml); command line flags override them.

Requirements:  pip install soundcard numpy soxr pycaw pyyaml

Examples:
  python stream_pc_audio.py                      # defaults: loopback of default output, soxr VHQ
  python stream_pc_audio.py --quality HQ         # lighter resampler
  python stream_pc_audio.py --headroom-db 0 --no-dither
  python stream_pc_audio.py --device "CABLE Input"   # loopback of a specific output
  python stream_pc_audio.py --no-volume-sync     # don't let Windows volume control OwnTone
"""
import argparse
import socket
import sys
import time

import numpy as np
import soundcard as sc
import soxr

OUT_RATE = 44100  # OwnTone pipe default (pipe_sample_rate)


class Converter:
    """float32 at device rate -> PCM16 at 44.1 kHz.

    - Resampling with soxr instead of Windows' built-in conversion.
    - Headroom so resampler overshoot / inter-sample peaks cannot hard-clip.
      The speaker volume makes up for the small level drop.
    - TPDF dither when reducing to 16-bit, instead of truncation distortion.
    """

    def __init__(self, in_rate, quality, headroom_db, dither, out_rate=OUT_RATE, bits=16):
        self.bits = bits
        self.rs = (soxr.ResampleStream(in_rate, out_rate, 2, dtype="float32", quality=quality)
                   if in_rate != out_rate else None)
        self.gain = 10 ** (-headroom_db / 20)
        self.dither = dither
        self.rng = np.random.default_rng()
        self.clipped = 0

    def __call__(self, block):
        x = block.astype(np.float32, copy=False) * self.gain
        if self.rs is not None:
            x = self.rs.resample_chunk(x)
        if not len(x):
            return b""
        if self.bits == 32:
            # 24 bit audio in 32 bit samples (what OwnTone uses for 24 bit ALAC):
            # full-scale int32, TPDF dither at the 24 bit LSB (256 in int32 units)
            y = x.astype(np.float64) * 2147483647.0
            if self.dither:
                y += (self.rng.random(y.shape) - self.rng.random(y.shape)) * 256.0
            self.clipped += int((np.abs(y) > 2147483647.0).sum())
            return np.clip(np.rint(y), -2147483648, 2147483647).astype("<i4").tobytes()
        x = x * 32767.0
        if self.dither:
            x += self.rng.random(x.shape, dtype=np.float32) - self.rng.random(x.shape, dtype=np.float32)
        self.clipped += int((np.abs(x) > 32767.0).sum())
        return np.clip(np.rint(x), -32768, 32767).astype("<i2").tobytes()


def device_rate(mic):
    """The endpoint's Windows mix rate, so capture needs no conversion by Windows."""
    try:
        import winreg
        guid = mic.id.split("}.")[-1]  # soundcard id: {0.0.0.00000000}.{guid}
        flow = "Render" if mic.isloopback else "Capture"
        key = winreg.OpenKey(
            winreg.HKEY_LOCAL_MACHINE,
            rf"SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\{flow}\{guid}\Properties")
        fmt, _ = winreg.QueryValueEx(key, "{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0")
        return int.from_bytes(bytes(fmt)[12:16], "little")
    except Exception:
        return 48000


def pick_source(device):
    """Loopback of the default output, or of the output whose name contains `device`."""
    if device:
        for spk in sc.all_speakers():
            if device.lower() in spk.name.lower():
                return sc.get_microphone(spk.id, include_loopback=True), spk.name
        sys.exit(f"No output device matching '{device}'")
    spk = sc.default_speaker()
    return sc.get_microphone(spk.id, include_loopback=True), spk.name


def volume_sync(owntone_url, interval=0.15):
    """Mirror the Windows master volume/mute onto OwnTone's volume.

    Loopback audio is captured before the Windows volume is applied, so the
    volume keys would otherwise do nothing. Setting OwnTone's (and so the
    speaker's) volume keeps full sample resolution.
    """
    import urllib.request

    import comtypes
    from pycaw.pycaw import AudioUtilities

    comtypes.CoInitialize()
    last = vol = None
    while True:
        try:
            if vol is None:
                vol = AudioUtilities.GetSpeakers().EndpointVolume
            level = 0 if vol.GetMute() else round(vol.GetMasterVolumeLevelScalar() * 100)
            if level != last:
                req = urllib.request.Request(f"{owntone_url}/api/player/volume?volume={level}", method="PUT")
                urllib.request.urlopen(req, timeout=2).read()
                last = level
                print(f"Volume -> {level}")
        except Exception:  # default device changed, OwnTone restarting, ...
            vol = last = None
            time.sleep(1)
        time.sleep(interval)


def main():
    # Defaults come from the config file (load_settings.py); flags override it
    pre = argparse.ArgumentParser(add_help=False)
    pre.add_argument("--config")
    known, _ = pre.parse_known_args()
    sys.path.insert(0, str(__import__('pathlib').Path(__file__).resolve().parent / "helpers"))
    import load_settings
    cfg = load_settings.load(known.config) if known.config else load_settings.load()
    c = cfg["capture"]

    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--config", help=f"settings file (default {load_settings.PATH})")
    ap.add_argument("--host", default="127.0.0.1", help="TCP listener (the bridge in WSL)")
    ap.add_argument("--port", type=int, default=cfg["bridge"]["port"], help="bridge TCP port (bridge.port)")
    ap.add_argument("--owntone", default=cfg["owntone"]["url"], help="OwnTone web/API address (owntone.host/web_port)")
    ap.add_argument("--device", default=c["device"] or None,
                    help="capture this output instead of the default, part of its name (capture.device)")
    ap.add_argument("--rate", type=int, default=c["rate"], choices=[44100, 48000],
                    help="sample rate sent to OwnTone; must match pipe_sample_rate (capture.rate)")
    ap.add_argument("--bits", type=int, default=c["bits"], choices=[16, 32],
                    help="sample size sent to OwnTone; must match pipe_bits_per_sample, 32 for 24 bit ALAC (capture.bits)")
    ap.add_argument("--quality", default=c["quality"], choices=["QQ", "LQ", "MQ", "HQ", "VHQ"],
                    help="soxr resampler quality (capture.quality)")
    ap.add_argument("--headroom-db", type=float, default=c["headroom_db"],
                    help="level reduction before resampling (capture.headroom_db)")
    ap.add_argument("--no-dither", action="store_true", default=not c["dither"],
                    help="truncate instead of TPDF dither (capture.dither: false)")
    ap.add_argument("--block-ms", type=int, default=c["block_ms"], help="capture/send block size (capture.block_ms)")
    ap.add_argument("--no-volume-sync", action="store_true", default=not c["volume_sync"],
                    help="don't mirror Windows volume onto OwnTone (capture.volume_sync: false)")
    args = ap.parse_args()

    if not args.no_volume_sync:
        import threading
        threading.Thread(target=volume_sync, args=(args.owntone,), daemon=True).start()

    mic, name = pick_source(args.device)
    in_rate = device_rate(mic)
    block = in_rate * args.block_ms // 1000
    print(f"Capturing '{name}' at {in_rate} Hz -> {args.rate} Hz PCM{args.bits} "
          f"(soxr {args.quality}, headroom {args.headroom_db} dB, dither {'off' if args.no_dither else 'on'}) "
          f"-> {args.host}:{args.port}")
    while True:
        try:
            with socket.create_connection((args.host, args.port), timeout=5) as s:
                s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                s.settimeout(None)
                print("Streaming to OwnTone... (Ctrl+C to stop)")
                conv = Converter(in_rate, args.quality, args.headroom_db, not args.no_dither, args.rate, args.bits)
                with mic.recorder(samplerate=in_rate, channels=2, blocksize=block) as rec:
                    while True:
                        out = conv(rec.record(numframes=block))
                        if out:
                            s.sendall(out)
        except KeyboardInterrupt:
            return
        except OSError as e:
            print(f"Connection problem ({e}), retrying in 2 s")
            time.sleep(2)


if __name__ == "__main__":
    main()
