#!/usr/bin/env bash
# Clock guard for the lab hosts (open5gs Ubuntu 22.04, ueransim Ubuntu 24.04). Needs only curl.
#
# Why not htpdate: Ubuntu 22.04 ships htpdate 1.2.6, which has no HTTPS (-c) option (plain HTTP only,
# spoofable). curl with certificate checks works the same on both releases.
#
# What: every 2 minutes, read the Date header from three HTTPS servers with curl (certificates
# checked), take the median, and if the clock is more than 2 s off, step it (date -s) and log to
# the journal (tag clock-guard). Within 2 s it does nothing, so systemd-timesyncd keeps fine control
# whenever NTP gets through. Date headers have 1 s resolution, which the 2 s threshold allows for.
#
#   sudo bash clock-guard-install.sh            install or update (safe to re-run)
#   sudo bash clock-guard-install.sh uninstall  remove the timer, service and script
#   journalctl -t clock-guard                    what it did
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }

if [[ ${1:-} == uninstall ]]; then
    systemctl disable --now clock-guard.timer 2>/dev/null || true
    rm -f /etc/systemd/system/clock-guard.timer /etc/systemd/system/clock-guard.service \
          /usr/local/sbin/clock-guard
    systemctl daemon-reload
    echo "clock guard removed"
    exit 0
fi

command -v curl >/dev/null || { echo "curl missing" >&2; exit 1; }

echo "==> /usr/local/sbin/clock-guard"
cat >/usr/local/sbin/clock-guard <<'EOF'
#!/bin/bash
# Step the clock from HTTPS Date headers when it is more than 2 s off (see clock-guard.timer).
# Sources: servers whose Date header was checked to be live (some sites serve cached dates).
SERVERS="https://www.google.com https://www.apple.com https://www.amazon.com"
offs=()
for s in $SERVERS; do
    d=$(curl -sSI --max-time 10 --proto =https "$s" 2>/dev/null | tr -d '\r' | sed -n 's/^[Dd]ate: //p' | head -1)
    [ -n "$d" ] || continue
    t=$(date -u -d "$d" +%s 2>/dev/null) || continue
    offs+=($(( t - $(date -u +%s) )))
done
if [ ${#offs[@]} -lt 2 ]; then
    logger -t clock-guard "fewer than 2 HTTPS time sources answered (${#offs[@]}): no change"
    exit 0
fi
if [ ${#offs[@]} -eq 2 ]; then                # two sources: they must agree, else one bad source decides
    d=$(( offs[0] - offs[1] )); [ $d -lt 0 ] && d=$(( -d ))
    if [ $d -gt 2 ]; then
        logger -t clock-guard "only 2 HTTPS time sources answered and they disagree (${offs[*]}): no change"
        exit 0
    fi
fi
off=$(printf '%s\n' "${offs[@]}" | sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}')   # median
if [ "$off" -gt 2 ] || [ "$off" -lt -2 ]; then
    if date -u -s "@$(( $(date -u +%s) + off ))" >/dev/null; then
        logger -t clock-guard "clock was ${off} s off (sources: ${offs[*]}): stepped to HTTPS time"
    else
        logger -t clock-guard "clock is ${off} s off, but stepping it failed"
    fi
fi
EOF
chmod 755 /usr/local/sbin/clock-guard

echo "==> clock-guard.service, clock-guard.timer"
cat >/etc/systemd/system/clock-guard.service <<'EOF'
[Unit]
Description=Step the clock from HTTPS time when it is more than 2 s off
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/clock-guard
EOF
cat >/etc/systemd/system/clock-guard.timer <<'EOF'
[Unit]
Description=Check the clock against HTTPS time every 2 minutes

[Timer]
OnBootSec=1min
OnUnitActiveSec=2min
AccuracySec=10s

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now clock-guard.timer
systemctl start clock-guard.service

echo "==> check"
systemctl list-timers clock-guard.timer --no-pager | sed -n 1,2p
journalctl -t clock-guard -n 3 --no-pager -o short-iso 2>/dev/null | tail -3 || true
echo "    done: journalctl -t clock-guard shows each correction (silent when the clock is within 2 s)"
