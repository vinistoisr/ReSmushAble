#!/bin/sh
# Build the ARM binaries and deploy ReSmushAble to a reMarkable 2 over USB/SSH,
# then (re)start the background document launcher.
# Usage: ./deploy.sh [ssh-host]     (default: remarkable; e.g. root@10.11.99.1)
set -e
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"

HOST="${1:-remarkable}"
ZIG="uv run --with ziglang python -m ziglang cc -target arm-linux-gnueabihf.2.31 -mcpu=cortex_a7 -O2 -s"
for b in launcher tap watcher; do $ZIG -o "launcher/$b" "launcher/$b.c"; done

node test/logic.test.js

# Detect local POSIX TZ offset (e.g. UTC+7 for UTC-7) so daily puzzles roll over
# at midnight in your local timezone even though the reMarkable OS clock is UTC.
LOCAL_TZ="${RESMUSHABLE_TZ:-$(python3 -c 'import time; off=time.timezone if not (time.daylight and time.localtime().tm_isdst) else time.altzone; h,m=divmod(abs(off)//60,60); s="+" if off>=0 else "-"; print(f"UTC{s}{h}:{m:02d}" if m else f"UTC{s}{h}")' 2>/dev/null || python -c 'import time; off=time.timezone if not (time.daylight and time.localtime().tm_isdst) else time.altzone; h,m=divmod(abs(off)//60,60); s="+" if off>=0 else "-"; print(f"UTC{s}{h}:{m:02d}" if m else f"UTC{s}{h}")' 2>/dev/null || echo UTC)}"

ssh "$HOST" 'mkdir -p /home/root/wordpile/app && (systemctl stop wordpile-watcher 2>/dev/null; killall watcher 2>/dev/null; true)'
scp -q launcher/launcher launcher/tap launcher/watcher run.sh autotest.sh wordpile-watcher.service "$HOST:/home/root/wordpile/"
# Copy app files and puzzles while preserving any existing save.ini on the tablet
scp -q app/main.qml app/Btn.qml app/Tile.qml app/game.js "$HOST:/home/root/wordpile/app/"
tar -C app -cf - days | ssh "$HOST" "tar -C /home/root/wordpile/app -xf -"

# Store timezone if not already configured (or if RESMUSHABLE_TZ was passed explicitly)
if [ -n "${RESMUSHABLE_TZ:-}" ]; then
  ssh "$HOST" "printf '%s\n' '$LOCAL_TZ' > /home/root/wordpile/tz"
else
  ssh "$HOST" "[ -s /home/root/wordpile/tz ] || printf '%s\n' '$LOCAL_TZ' > /home/root/wordpile/tz"
fi

# Install the launcher as a boot service (the only file outside /home/root/wordpile).
# A reMarkable software update removes it; run this script again afterwards.
ssh "$HOST" 'cd /home/root/wordpile && chmod +x launcher tap watcher run.sh autotest.sh \
  && cp wordpile-watcher.service /etc/systemd/system/ && systemctl daemon-reload \
  && systemctl enable wordpile-watcher && systemctl restart wordpile-watcher \
  && sleep 1 && systemctl is-active wordpile-watcher && echo "watcher pid: $(pidof watcher)"'
