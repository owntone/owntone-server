"""Helper: loads and saves the settings file owntone-windows.yaml for the other scripts.

Who uses it: every script in scripts/windows (imported, or called from
PowerShell). You don't need to run it; edit the settings file instead.
See ../owntone-windows.example.yaml for every setting.

Precedence: built-in defaults < config file < command line flags.

As a module:   from load_settings import load; cfg = load()   ->  cfg["capture"]["rate"]
As a command (used by the PowerShell scripts):
  python load_settings.py path                  # print the config file path
  python load_settings.py json                  # print the merged settings as JSON
  python load_settings.py init                  # create the config file from the example if missing
  python load_settings.py set capture.rate 48000   # change one value, keeping comments

The file is %APPDATA%\\owntone-windows\\owntone-windows.yaml unless OWNTONE_WINDOWS_SETTINGS
points elsewhere. Requires PyYAML (pip install pyyaml).
"""
import copy
import json
import os
import re
import shutil
import sys
from pathlib import Path

import yaml

HERE = Path(__file__).resolve().parent
EXAMPLE = HERE.parent / "owntone-windows.example.yaml"
APPDIR = Path(os.environ.get("APPDATA", Path.home())) / "owntone-windows"
PATH = Path(os.environ.get("OWNTONE_WINDOWS_SETTINGS", APPDIR / "owntone-windows.yaml"))

DEFAULTS = {
    "owntone": {"host": "127.0.0.1", "web_port": 3689, "start_buffer_ms": 500, "pipe_live_max_ms": 150},
    "wsl": {"distro": "", "services": ["avahi-daemon", "owntone", "forward_pc_audio"]},
    "bridge": {"port": 5555, "pipe": "/srv/music/PC Audio"},
    "speaker": {"name": "", "id": "", "reconnect": False},
    "capture": {"device": "", "rate": 44100, "bits": 16, "quality": "VHQ", "headroom_db": 1.0,
                "dither": True, "block_ms": 10, "volume_sync": True},
    "tray": {"autostart_stream": True},
    "optimizer": {"buffers": [300, 400, 500, 750, 1000], "test_seconds": 30, "wifi_margin": True},
}


def _merge(base, over):
    for k, v in (over or {}).items():
        if isinstance(v, dict) and isinstance(base.get(k), dict):
            _merge(base[k], v)
        elif v is not None:
            base[k] = v
    return base


def load(path=PATH):
    cfg = copy.deepcopy(DEFAULTS)
    if Path(path).exists():
        _merge(cfg, yaml.safe_load(Path(path).read_text(encoding="utf-8-sig")) or {})
    cfg["owntone"]["url"] = f"http://{cfg['owntone']['host']}:{cfg['owntone']['web_port']}"
    return cfg


def init(path=PATH):
    path = Path(path)
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(EXAMPLE, path)
    return path


def _yaml_scalar(value):
    return yaml.safe_dump(value, default_flow_style=True).strip().removesuffix("...").strip()


def set_value(key, value, path=PATH):
    """Set section.key in the file, keeping comments and layout."""
    path = init(path)
    section, name = key.split(".", 1)
    lines = path.read_text(encoding="utf-8-sig").split("\n")
    text = _yaml_scalar(value)
    sec = next((i for i, l in enumerate(lines) if re.match(rf"^{re.escape(section)}:\s*(#.*)?$", l)), None)
    if sec is None:
        while lines and not lines[-1].strip():
            lines.pop()
        lines += ["", f"{section}:", f"  {name}: {text}", ""]
    else:
        end = next((i for i in range(sec + 1, len(lines)) if re.match(r"^\S", lines[i])), len(lines))
        for i in range(sec + 1, end):
            m = re.match(rf"^(\s+){re.escape(name)}:\s*(.*?)(\s+#.*)?$", lines[i])
            if m:
                lines[i] = f"{m.group(1)}{name}: {text}{m.group(3) or ''}"
                break
        else:
            while end > sec + 1 and not lines[end - 1].strip():
                end -= 1
            lines.insert(end, f"  {name}: {text}")
    path.write_text("\n".join(lines), encoding="utf-8")


def _parse_cli_value(s):
    try:
        return yaml.safe_load(s)
    except yaml.YAMLError:
        return s


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "json"
    if cmd == "path":
        print(PATH)
    elif cmd == "init":
        print(init())
    elif cmd == "json":
        print(json.dumps(load()))
    elif cmd == "set" and len(sys.argv) == 4:
        set_value(sys.argv[2], _parse_cli_value(sys.argv[3]))
    else:
        sys.exit(__doc__)
