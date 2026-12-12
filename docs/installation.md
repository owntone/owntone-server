# How to get and install OwnTone

You can compile and run OwnTone on pretty much any Linux- or BSD-platform. The
instructions are [here](building.md).

Apt repositories, images and precompiled binaries are available for some
platforms. These can save you some work and make it easier to stay up to date:

|Platform              | How to get
|----------------------|---------------------------------------------------------
|RPi w/Raspberry Pi OS | Add OwnTone repository to apt sources<br>(See: [Raspberry Pi Forums](http://www.raspberrypi.org/phpBB3/viewtopic.php?t=49928))
|Debian/Ubuntu amd64   | Packages available [here](https://github.com/owntone/owntone-debian/releases)
|OpenWrt               | Run `opkg install libwebsockets-full owntone`
|Docker / Podman       | See [official image](https://github.com/owntone/owntone-container)
|FreeBSD               | Run `pkg install owntone` (See: [FreeBSD ports](https://cgit.freebsd.org/ports/tree/audio/owntone))
|Windows 10/11 (WSL2)  | From a clone of this repository, in `scripts\windows`: 1. `setup_windows.ps1`, 2. `optimize_settings.ps1` (optional), 3. `start_tray_icon.py`<br>(See: [Windows PC Audio via WSL](advanced/windows-pc-audio.md))

OwnTone is not in the official Debian repositories due to lack of Debian
maintainer and Debian policy difficulties concerning the web UI, see
[this issue](https://github.com/owntone/owntone-server/issues/552).
