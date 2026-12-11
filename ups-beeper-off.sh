#!/bin/bash
# ups-beeper-off.sh: mute the buzzer on a UPS driven by NUT, with no standing credential.
#
# Written for a PowerShield Defender 1600 (PSD1600) on NUT's nutdrv_qx driver
# (Voltronic-QS protocol), where this worked on 11 Dec 2026 (NUT 2.8.1, Proxmox 9 / Debian 13).
# Should work for any UPS where `upscmd -l` lists beeper.toggle. Check that first (step 1).
#
# WHY A SCRIPT: NUT only lets a user with the right permission run an instant command, and a
# fresh install has none. This adds a temporary upsd user (random password, never printed),
# toggles the beeper once, then puts /etc/nut/upsd.users back exactly as it was.
#
# IMPORTANT: beeper.toggle FLIPS the state, it does not set it. The script refuses to run unless
# the beeper currently reads "enabled", so a second run cannot turn it back on. To turn it back
# on, run the toggle by hand once the user exists (see UNDO at the bottom).
#
# WHAT YOU NEED
#   - The machine that runs the NUT server (upsd) and has the UPS on USB. Run as root.
#   - NUT already working: `upsc <upsname>@localhost` prints values. If NUT is not installed
#     yet, do STEP 0 below first.
#   - systemd (the script reloads nut-server.service). Docker, Synology, QNAP and similar need
#     their own reload step; this script will stop rather than guess.
#
# STEP 0: INSTALL AND CONFIGURE NUT (skip if `upsc ups@localhost` already prints values)
#   For Proxmox VE (Debian) with the UPS on USB, on the node the cable is plugged into.
#   Proxmox has no NUT by default. Run as root. This is the minimal standalone setup: it reads
#   the UPS and nothing else. It does NOT shut your node down on a power cut (see the end).
#
#   a) Confirm the USB ID. The PSD1600 on my unit showed up as a Cypress
#      USB-to-serial bridge, 0665:5161:
#        lsusb | grep -i -E '0665|cypress'
#      If yours shows a different ID, use that in vendorid/productid below.
#   b) Install:
#        apt update && apt install -y nut
#   c) Back up, then set standalone mode:
#        cp -a /etc/nut /root/nut.bak-$(date +%Y%m%d)
#        sed -i 's/^MODE=.*/MODE=standalone/' /etc/nut/nut.conf
#   d) Define the UPS. Replace the whole file (my working block, minus the
#      shutdown timings, which you do not need for this):
#        cat > /etc/nut/ups.conf <<'CONF'
#        maxretry = 3
#        [ups]
#          driver = nutdrv_qx
#          port = auto
#          vendorid = 0665
#          productid = 5161
#          desc = "PowerShield Defender 1600VA"
#        CONF
#      Do not set offdelay/ondelay unless you also set up shutdown. With this driver ondelay
#      must be a multiple of 60 (minutes).
#   e) Listen on localhost only, and fix ownership and permissions of the files you edited:
#        echo 'LISTEN 127.0.0.1 3493' > /etc/nut/upsd.conf
#        chown root:nut /etc/nut/ups.conf /etc/nut/upsd.conf
#        chmod 640 /etc/nut/ups.conf /etc/nut/upsd.conf
#   f) Start it:
#        systemctl restart nut-driver-enumerator.service
#        systemctl restart nut-driver.target nut-server.service
#   g) Check. This must print values and "ups.status: OL" (online). Ignore an 'Init SSL' line:
#        upsc ups@localhost 2>/dev/null | grep -E 'ups.status|battery.charge|ups.load|beeper'
#      If it says "Driver not connected" or "Data stale", read `journalctl -u nut-driver@ups -n 30`.
#      Typical causes: wrong vendorid/productid, or the USB cable in a different port. The driver
#      "selected the Voltronic-QS protocol by itself" on my unit; you should see that in
#      the journal. If it picks nothing or errors, stop here: this script cannot help.
#   h) Optional, shut-down-on-outage. Not needed to mute the beeper. It needs upsmon.conf,
#      a monitor user and a decision about timing, so do it separately and test with a short plug-pull.
#
# STEPS
#   1. Check the UPS supports it (read-only; <upsname> is the name in ups.conf, often "ups"):
#        upsc <upsname>@localhost ups.beeper.status 2>/dev/null     # expect: enabled
#        upscmd -l <upsname>@localhost 2>/dev/null | grep -i beep   # expect: beeper.toggle
#      If either is missing, this will not work. Use the front-panel button instead.
#   2. Copy this file to the server and run it:   sudo bash ups-beeper-off.sh [upsname]
#      The UPS name defaults to "ups".
#   3. Expected end of output:
#        toggle rc=0
#        beeper status after: disabled
#        upsd.users restored: 0 tmpbeeper entries (expect 0)
#   4. Test it: pull the UPS plug from the wall for 10 to 15 seconds and listen. Some units
#      still sound a low-battery or fault alarm that this cannot mute, and some reset the
#      buzzer to on after a full shutdown and power-cycle. If it comes back, run this again.
#
# WHAT IT CHANGES: /etc/nut/upsd.users is edited for a few seconds and restored from a backup
# (the backup stays in /root as upsd.users.bak-<date>). nut-server is reloaded twice,
# which does not drop connected clients.
#
# ROLLBACK if the script is killed halfway and "tmpbeeper" is left in the file:
#   cp -a /root/upsd.users.bak-<date> /etc/nut/upsd.users && systemctl reload nut-server.service

set -u
UPS="${1:-ups}"
TARGET="$UPS@localhost"

[ "$(id -u)" -eq 0 ] || { echo "STOP: run as root (sudo bash $0)" >&2; exit 1; }

F=""
for c in /etc/nut/upsd.users /etc/ups/upsd.users; do [ -f "$c" ] && F="$c" && break; done
[ -n "$F" ] || { echo "STOP: cannot find upsd.users in /etc/nut or /etc/ups" >&2; exit 1; }

systemctl cat nut-server.service >/dev/null 2>&1 \
  || { echo "STOP: no nut-server.service. Reload upsd by hand for your setup." >&2; exit 1; }

# upsc prints an 'Init SSL' banner on stderr; keep stderr out of the value.
before=$(upsc "$TARGET" ups.beeper.status 2>/dev/null)
echo "beeper status before: ${before:-<none>}"
case "$before" in
  enabled) ;;
  disabled) echo "Already disabled. Nothing to do."; exit 0 ;;
  *) echo "STOP: UPS '$UPS' does not report ups.beeper.status. Check the name and driver." >&2; exit 1 ;;
esac

# The status flag lags the toggle by tens of seconds or more (measured on a PSD1600), so a stale
# "enabled" right after a toggle looks identical to "toggle failed". Without this check a second
# run flips the beeper straight back on. Record each toggle and refuse a repeat for 15 minutes.
STATE=/root/.ups-beeper-toggled
if [ -f "$STATE" ] && [ "${FORCE:-}" != "1" ]; then
  last=$(cat "$STATE" 2>/dev/null); now=$(date +%s)
  if [ -n "$last" ] && [ $((now - last)) -lt 900 ]; then
    echo "STOP: toggled $((now - last)) s ago and the status flag may not have caught up." >&2
    echo "      Wait 15 minutes and read ups.beeper.status again. FORCE=1 overrides this." >&2
    exit 1
  fi
fi

upscmd -l "$TARGET" 2>/dev/null | grep -q '^beeper.toggle' \
  || { echo "STOP: beeper.toggle is not offered by this UPS." >&2; exit 1; }

B="/root/upsd.users.bak-$(date +%Y%m%d-%H%M%S)"
cp -a "$F" "$B" || { echo "STOP: backup failed" >&2; exit 1; }
echo "backup: $B"

restore() {
  cp -a "$B" "$F" && systemctl reload nut-server.service
}
trap 'restore' EXIT   # restores on any exit path, including Ctrl-C and errors below

PW=$(head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)
[ "${#PW}" -ge 16 ] || { echo "STOP: could not generate a password" >&2; exit 1; }

printf '\n[tmpbeeper]\n\tpassword = %s\n\tinstcmds = beeper.toggle\n' "$PW" >> "$F"
systemctl reload nut-server.service || { echo "STOP: reload failed" >&2; exit 1; }
sleep 2

upscmd -u tmpbeeper -p "$PW" "$TARGET" beeper.toggle
rc=$?
unset PW
[ "$rc" -eq 0 ] && date +%s > "$STATE"

# The flag can take minutes to follow the toggle. Wait up to 5 minutes and report how long it took.
echo "toggle sent; waiting for ups.beeper.status to change (up to 300 s)..."
after=""
waited=0
while [ "$waited" -lt 300 ]; do
  sleep 5
  waited=$((waited + 5))
  after=$(upsc "$TARGET" ups.beeper.status 2>/dev/null)
  [ "$after" = "disabled" ] && break
done

# Restore now (the trap runs it again harmlessly) so the check below reflects the final file.
restore
trap - EXIT

echo "toggle rc=$rc"
echo "beeper status after: ${after:-<none>} (waited ${waited} s)"
if [ "$after" != "disabled" ]; then
  echo "WARNING: the flag still reads '${after:-<none>}' after ${waited} s. The real state is unknown." >&2
  echo "         Do NOT run this again for 15 minutes. Read ups.beeper.status later; if it is" >&2
  echo "         still enabled after that, the toggle did not take." >&2
fi
echo "upsd.users restored: $(grep -c tmpbeeper "$F") tmpbeeper entries (expect 0)"

# UNDO (turn the beeper back on): add the same [tmpbeeper] block by hand, reload, then
#   upscmd -u tmpbeeper -p '<pw>' <upsname>@localhost beeper.toggle
# and restore upsd.users from the backup again.
