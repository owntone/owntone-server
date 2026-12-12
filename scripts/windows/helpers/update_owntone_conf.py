#!/usr/bin/env python3
"""Helper: changes single settings in OwnTone's owntone.conf (runs inside WSL).

Who uses it: apply_settings.ps1, optimize_settings.ps1 and
build_owntone_in_wsl.sh. You don't need to run it.

  update_owntone_conf.py set  <section> <option> <value>   # section: general, library, 'airplay "Name"', ...
  update_owntone_conf.py get  <section> <option>
  update_owntone_conf.py del  <section> <option>
  update_owntone_conf.py --b64 set <base64 section> <option> <value>

Sets/uncomments the option inside the section, creating an airplay "Name"
section at the end of the file if needed. Values are written as given, so
quote strings yourself. File: $OWNTONE_CONF or /etc/owntone.conf.
"""
import os
import re
import sys

CONF = os.environ.get("OWNTONE_CONF", "/etc/owntone.conf")


def find_section(lines, section):
    head = re.compile(r"^" + re.escape(section) + r"\s*\{")
    for i, l in enumerate(lines):
        if head.match(l):
            for j in range(i + 1, len(lines)):
                if lines[j].startswith("}"):
                    return i, j
    return None


def main():
    args = sys.argv[1:]
    if args and args[0] == "--b64":  # section name base64-encoded (avoids shell quoting from Windows)
        import base64
        args = args[1:]
        args[1] = base64.b64decode(args[1]).decode()
    sys.argv[1:] = args
    cmd, section, opt = sys.argv[1:4]
    lines = open(CONF).read().split("\n")
    sec = find_section(lines, section)
    pat = re.compile(r"^\s*(#\s*)?" + re.escape(opt) + r"\s*=\s*(.*)$")
    if cmd == "get":
        if sec:
            for l in lines[sec[0] + 1:sec[1]]:
                m = pat.match(l)
                if m and not m.group(1):
                    print(m.group(2).strip())
                    return
        sys.exit(1)
    if sec is None:
        if cmd == "del":
            return
        while lines and not lines[-1].strip():
            lines.pop()
        lines += ["", section + " {", "}", ""]
        sec = (len(lines) - 3, len(lines) - 2)
    start, end = sec
    matches = [(i, bool(pat.match(lines[i]).group(1))) for i in range(start + 1, end) if pat.match(lines[i])]
    active = [i for i, commented in matches if not commented]
    if cmd == "del":
        for i in reversed(active):
            del lines[i]
    elif active:
        lines[active[0]] = f"\t{opt} = {sys.argv[4]}"
    elif matches:  # uncomment the documented line
        lines[matches[0][0]] = f"\t{opt} = {sys.argv[4]}"
    else:
        lines.insert(end, f"\t{opt} = {sys.argv[4]}")
    open(CONF, "w").write("\n".join(lines))


if __name__ == "__main__":
    main()
