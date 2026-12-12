"""Starts a tray icon to control streaming this PC's sound to OwnTone (in WSL).

Who runs it: you, the usual way to use this setup. It can also start
itself with Windows (menu: Start with Windows). See
docs/advanced/windows-pc-audio.md.

Tray menu:
  - Start / Stop streaming (runs stream_pc_audio.py in the background)
  - Speaker: pick the AirPlay speaker, and take it back after a phone took over
  - Open OwnTone (web interface)
  - Apply settings: after you edit owntone-windows.yaml, sends the changes
    to OwnTone and restarts streaming
  - Start with Windows
  - Quit

Icon colours: green = playing, amber = streaming but OwnTone is not playing
(e.g. a phone took over the speaker), grey = stopped.

Requirements:  pip install pystray pillow  (plus those of stream_pc_audio.py)
Run without a console window:  pythonw start_tray_icon.py
Settings: owntone-windows.yaml (see load_settings.py). The tray app reads
owntone, wsl, speaker and tray; the capture script it starts reads the rest.
"""
import json
import os
import subprocess
import sys
import threading
import time
import urllib.request
import webbrowser
from pathlib import Path

import pystray
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent / "helpers"))

HERE = Path(__file__).resolve().parent
SENDER = HERE / "stream_pc_audio.py"
import load_settings  # noqa: E402

APPDIR = load_settings.APPDIR
LOG = APPDIR / "stream.log"
STARTUP_LNK = (Path(os.environ.get("APPDATA", "")) / "Microsoft/Windows/Start Menu/Programs/Startup"
               / "OwnTone PC Audio.lnk")
NO_WINDOW = 0x08000000  # CREATE_NO_WINDOW

class OwnTone:
    def __init__(self, base):
        self.base = base.rstrip("/")

    def _req(self, method, path, body=None, timeout=3):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(self.base + path, data=data, method=method,
                                     headers={"Content-Type": "application/json"} if data else {})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read()
        return json.loads(raw) if raw else None

    def player(self):
        return self._req("GET", "/api/player")

    def outputs(self):
        return self._req("GET", "/api/outputs")["outputs"]

    def select(self, output_id):
        self._req("PUT", "/api/outputs/set", {"outputs": [str(output_id)]})

    def play_pipe(self):
        """Start playback of the first pipe in the library (the PC audio pipe)."""
        items = self._req("GET", "/api/search?type=tracks&expression=data_kind%20is%20pipe")["tracks"]["items"]
        if items:
            self._req("POST", f"/api/queue/items/add?uris={items[0]['uri']}&clear=true&playback=start")


class Tray:
    def __init__(self):
        self.cfg = load_settings.load()
        self.ot = OwnTone(self.cfg["owntone"]["url"])
        self.proc = None
        self.status = "stopped"
        self.speakers = []
        self.lock = threading.Lock()
        self.icon = pystray.Icon("owntone-pc-audio", self._image("grey"), "OwnTone PC Audio",
                                 menu=pystray.Menu(self._menu_items))

    # ---------- icon ----------
    @staticmethod
    def _image(colour):
        fill = {"green": (46, 160, 67), "amber": (230, 160, 20), "grey": (128, 128, 128)}[colour]
        img = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        d.ellipse((4, 4, 60, 60), fill=fill)
        # simple speaker glyph
        d.polygon([(18, 26), (26, 26), (36, 16), (36, 48), (26, 38), (18, 38)], fill="white")
        d.arc((34, 20, 50, 44), -60, 60, fill="white", width=4)
        return img

    # ---------- actions ----------
    def _wsl(self, *args):
        distro = self.cfg["wsl"]["distro"]
        cmd = ["wsl.exe"] + (["-d", distro] if distro else []) + list(args)
        return subprocess.run(cmd, creationflags=NO_WINDOW, capture_output=True, timeout=60)

    def start_services(self):
        # Start each service on its own, so a missing optional one doesn't stop the others
        script = "; ".join(f"systemctl start {s} 2>/dev/null" for s in self.cfg["wsl"]["services"])
        try:
            self._wsl("-u", "root", "--", "sh", "-c", script + "; true")
        except Exception:
            pass

    def start_stream(self, *_):
        with self.lock:
            if self.proc and self.proc.poll() is None:
                return
            self.cfg = load_settings.load()  # pick up edits to the settings file
            self.start_services()
            APPDIR.mkdir(parents=True, exist_ok=True)
            log = open(LOG, "a", buffering=1)
            log.write(f"\n--- start {time.ctime()} ---\n")
            py = Path(sys.executable)
            if py.name.lower() == "pythonw.exe":  # child needs no console either way
                py = py.with_name("python.exe")
            self.proc = subprocess.Popen(
                [str(py), "-u", str(SENDER), "--config", str(load_settings.PATH)],
                stdout=log, stderr=subprocess.STDOUT, creationflags=NO_WINDOW)
        threading.Thread(target=self._after_start, daemon=True).start()

    def _after_start(self):
        time.sleep(3)
        self.take_back()

    def stop_stream(self, *_):
        with self.lock:
            if self.proc and self.proc.poll() is None:
                self.proc.terminate()
                try:
                    self.proc.wait(5)
                except subprocess.TimeoutExpired:
                    self.proc.kill()
            self.proc = None
        try:
            self.ot._req("PUT", "/api/player/stop")
        except Exception:
            pass

    def take_back(self, *_):
        """Select the chosen speaker and make sure the pipe is playing."""
        try:
            spk = self.cfg["speaker"]
            airplay = [o for o in self.ot.outputs() if o.get("type", "").startswith("AirPlay")]
            match = [o for o in airplay if spk["name"] and o["name"] == spk["name"]] or \
                    [o for o in airplay if spk["id"] and str(o["id"]) == str(spk["id"])] or \
                    (airplay if len(airplay) == 1 else [])
            sid = None
            if match:
                sid = match[0]["id"]
                if str(sid) != str(spk["id"]) or match[0]["name"] != spk["name"]:
                    self._remember_speaker(match[0])
            if sid:
                self.ot.select(sid)
            time.sleep(1)
            if self.ot.player()["state"] != "play":
                self.ot.play_pipe()
        except Exception:
            pass

    def _remember_speaker(self, output):
        self.cfg["speaker"]["name"], self.cfg["speaker"]["id"] = output["name"], str(output["id"])
        load_settings.set_value("speaker.name", output["name"])
        load_settings.set_value("speaker.id", str(output["id"]))

    def choose_speaker(self, output):
        def action(*_):
            self._remember_speaker(output)
            threading.Thread(target=self.take_back, daemon=True).start()
        return action

    def apply_settings(self, *_):
        """Send edits of owntone-windows.yaml to OwnTone (helpers/apply_settings.ps1), then restart streaming."""
        def run():
            was_streaming = self._streaming()
            self.stop_stream()
            with open(LOG, "a", buffering=1) as log:
                log.write(f"\n--- apply settings {time.ctime()} ---\n")
                subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                str(HERE / "helpers" / "apply_settings.ps1")],
                               stdout=log, stderr=subprocess.STDOUT, creationflags=NO_WINDOW)
            self.cfg = load_settings.load()
            self.ot = OwnTone(self.cfg["owntone"]["url"])
            if was_streaming:
                self.start_stream()
        threading.Thread(target=run, daemon=True).start()

    def open_web(self, *_):
        webbrowser.open(self.cfg["owntone"]["url"])

    def open_log(self, *_):
        if LOG.exists():
            os.startfile(LOG)

    def autostart_enabled(self, *_):
        return STARTUP_LNK.exists()

    def toggle_autostart(self, *_):
        if STARTUP_LNK.exists():
            STARTUP_LNK.unlink()
            return
        pyw = Path(sys.executable).with_name("pythonw.exe")
        target = pyw if pyw.exists() else Path(sys.executable)
        ps = ("$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:LNK);"
              "$s.TargetPath=$env:TGT;$s.Arguments='\"'+$env:ARG+'\"';"
              "$s.WorkingDirectory=$env:WD;$s.Save()")
        env = dict(os.environ, LNK=str(STARTUP_LNK), TGT=str(target), ARG=str(Path(__file__).resolve()), WD=str(HERE))
        subprocess.run(["powershell", "-NoProfile", "-Command", ps], env=env, creationflags=NO_WINDOW)

    def quit(self, *_):
        self.stop_stream()
        self.icon.stop()

    # ---------- menu ----------
    def _status_text(self):
        return {"playing": "Playing on speaker", "waiting": "Streaming, speaker not playing",
                "stopped": "Stopped"}[self.status]

    def _streaming(self):
        return bool(self.proc and self.proc.poll() is None)

    def _menu_items(self):
        speakers = [pystray.MenuItem(o["name"], self.choose_speaker(o),
                                     checked=lambda _, o=o: o["name"] == self.cfg["speaker"]["name"],
                                     radio=True)
                    for o in self.speakers if o.get("type", "").startswith("AirPlay")] \
            or [pystray.MenuItem("(no AirPlay speakers found)", None, enabled=False)]
        return (
            pystray.MenuItem(lambda _: self._status_text(), None, enabled=False),
            pystray.Menu.SEPARATOR,
            pystray.MenuItem("Stop streaming" if self._streaming() else "Start streaming",
                             self.stop_stream if self._streaming() else self.start_stream, default=True),
            pystray.MenuItem("Take back speaker", self.take_back, enabled=lambda _: self._streaming()),
            pystray.MenuItem("Speaker", pystray.Menu(*speakers)),
            pystray.Menu.SEPARATOR,
            pystray.MenuItem("Open OwnTone", self.open_web),
            pystray.MenuItem("Apply settings", self.apply_settings),
            pystray.MenuItem("Show log", self.open_log),
            pystray.MenuItem("Start with Windows", self.toggle_autostart, checked=self.autostart_enabled),
            pystray.Menu.SEPARATOR,
            pystray.MenuItem("Quit", self.quit),
        )

    # ---------- status loop ----------
    def _poll(self):
        while True:
            try:
                self.speakers = self.ot.outputs()
                playing = self.ot.player()["state"] == "play" and any(
                    o.get("selected") for o in self.speakers)
            except Exception:
                playing = False
            status = "stopped" if not self._streaming() else ("playing" if playing else "waiting")
            if status != self.status:
                self.status = status
                self.icon.icon = self._image({"playing": "green", "waiting": "amber", "stopped": "grey"}[status])
                self.icon.title = f"OwnTone PC Audio: {self._status_text()}"
            self.icon.update_menu()
            time.sleep(2)

    def run(self):
        def setup(icon):
            icon.visible = True
            threading.Thread(target=self._poll, daemon=True).start()
            if self.cfg["tray"]["autostart_stream"]:
                threading.Thread(target=self.start_stream, daemon=True).start()
        self.icon.run(setup)


if __name__ == "__main__":
    Tray().run()
