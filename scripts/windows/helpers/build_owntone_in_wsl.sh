#!/bin/bash
# Helper: builds and installs OwnTone inside WSL (Linux) and installs the
# bridge service. It is a separate bash script because these steps run
# inside Linux, not in Windows PowerShell.
# Who runs it: setup_windows.ps1, for you. You don't need to run it. Normally started by setup_windows.ps1,
# which then runs apply_settings.ps1 to write owntone-windows.yaml's values
# (port, pipe, buffer, format, speaker) into owntone.conf and
# /etc/default/forward_pc_audio. Run as root from the owntone-server
# checkout:  sudo bash scripts/windows/build_owntone_in_wsl.sh
# Safe to run again: each step checks what is already done.
#
# Environment: DRY_RUN=1 only shows what would be done.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
CONF=/etc/owntone.conf
UNIT=/etc/systemd/system/forward_pc_audio.service

run() { if [ -n "${DRY_RUN:-}" ]; then echo "[dry-run] $*"; else "$@"; fi; }
step() { echo; echo "==> $*"; }

[ "$(id -u)" -eq 0 ] || [ -n "${DRY_RUN:-}" ] || { echo "Run as root (sudo)."; exit 1; }

step "Installing build dependencies, avahi and socat"
export DEBIAN_FRONTEND=noninteractive
run apt-get update -qq
run apt-get install -y -qq build-essential git autotools-dev autoconf automake libtool \
  gettext gawk gperf bison flex libconfuse-dev libunistring-dev libsqlite3-dev \
  libavcodec-dev libavformat-dev libavfilter-dev libswscale-dev libavutil-dev \
  libasound2-dev libxml2-dev libgcrypt20-dev libavahi-client-dev zlib1g-dev \
  libevent-dev libplist-dev libsodium-dev libjson-c-dev libwebsockets-dev \
  libcurl4-openssl-dev libprotobuf-c-dev libgnutls28-dev avahi-daemon socat

step "Building OwnTone from $SRC_DIR"
BUILD=/tmp/owntone-build
if [ -z "${DRY_RUN:-}" ]; then
  # Build on the Linux filesystem: much faster than /mnt/c and avoids CRLF trouble
  rm -rf "$BUILD" && mkdir -p "$BUILD"
  # The checkout on /mnt/c is owned by the Windows user, so let git read it
  # as root. Export with LF line endings, then add any uncommitted changes.
  git -c safe.directory='*' -c core.autocrlf=false -C "$SRC_DIR" archive --format=tar HEAD | tar -x -C "$BUILD"
  git -c safe.directory='*' -c core.autocrlf=true -C "$SRC_DIR" diff --binary | (cd "$BUILD" && git apply --allow-empty)
  cd "$BUILD"
  autoreconf -fi >/tmp/owntone-autoreconf.log 2>&1
  ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --enable-install-user \
    >/tmp/owntone-configure.log 2>&1
  make -j"$(nproc)" >/tmp/owntone-make.log 2>&1 || { echo "Build failed, see /tmp/owntone-make.log"; exit 1; }
  make install >/tmp/owntone-install.log 2>&1
  cd - >/dev/null
else
  echo "[dry-run] clone, configure, make, make install in $BUILD"
fi

step "Configuring $CONF (live audio settings are written by apply_settings.ps1)"
[ -f "$CONF.before-pc-audio" ] || run cp "$CONF" "$CONF.before-pc-audio"
# Mirrored networking can make IPv6 sends fail with "Network is unreachable"
run python3 "$(dirname "$0")/update_owntone_conf.py" set general ipv6 no

step "Installing the bridge service (port and pipe come from /etc/default/forward_pc_audio)"
run install -m 644 "$(dirname "$0")/forward_pc_audio.service" "$UNIT"

step "Enabling services"
run systemctl daemon-reload
run systemctl enable avahi-daemon owntone forward_pc_audio

echo
echo "Done. Next, apply_settings.ps1 writes the settings and starts the services."
