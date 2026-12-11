# Mute the PowerShield Defender 1600 beeper with NUT

The PowerShield Defender 1600 (PSD1600) beeps constantly during a power cut. With NUT's `nutdrv_qx` driver the only beeper control is `beeper.toggle`, and a fresh NUT install has no user allowed to run it. `ups-beeper-off.sh` adds a temporary NUT user with a random password, toggles the beeper once, then restores `/etc/nut/upsd.users` exactly as it was. No credential is left behind.

## Status: what is and is not tested

Tested once, end to end, on a single PSD1600: NUT 2.8.1 on Proxmox VE 9 (Debian 13), driver `nutdrv_qx` (Voltronic-QS protocol), USB ID `0665:5161`, December 2026.

- Muting works. The beeper stayed silent on a real mains cut.
- Retested after hardening: the status flag changed to `disabled` after 20 s, `upsd.users` was byte-identical afterwards, and NUT clients were unaffected.
- **Not tested:** other UPS models or NUT versions; the repeat-toggle guard when the flag is stale (tested locally with a stub only); whether the setting survives a full UPS power cycle; whether a low-battery alarm still sounds when muted.
- **Not tested:** the shutdown-on-power-cut section of the guide beyond the timer start and cancel. A full shutdown and UPS power-cycle has not been run.

Use at your own risk, and read the script before running it as root.

## What you need

- A node (Proxmox VE, or any systemd Debian) with the UPS on USB and NUT installed. `guide.html` step 0 covers a minimal install if you have none.
- `upscmd -l ups@localhost` lists `beeper.toggle`, and `upsc ups@localhost ups.beeper.status` prints `enabled`.

## Use

```bash
sudo bash ups-beeper-off.sh            # UPS named "ups" in ups.conf
sudo bash ups-beeper-off.sh myupsname  # any other name
```

Expected end of output:

```text
toggle rc=0
beeper status after: disabled (waited 20 s)
upsd.users restored: 0 tmpbeeper entries (expect 0)
```

Then pull the UPS plug for 10 to 15 seconds and listen.

## Gotchas this script is built around

- **It is a toggle, not a setter.** Running it on an already-muted UPS would turn the beeper back on, so it refuses unless the flag reads `enabled`.
- **The status flag lags the toggle** (20 s measured, possibly longer). A stale `enabled` followed by a second toggle undoes the mute. The script waits up to 300 s and refuses a repeat within 15 minutes of the last toggle (`FORCE=1` overrides).
- `upsc` prints `Init SSL without certificate database` on stderr. Do not merge stderr into a value you compare.
- `upsd -c reload` cannot find its PID file on Proxmox. The script uses `systemctl reload nut-server.service`.
- Muting removes the audible warning on a power cut. Make sure something else tells you.

## Files

| File | Purpose |
|---|---|
| `ups-beeper-off.sh` | The script. Its header repeats the instructions. |
| `guide.html` | Step-by-step page with copy buttons: NUT install, the script, and an optional shutdown-on-outage setup. Open it in a browser. |
| `claude-prompt.md` | A prompt for Claude Code that does the same steps read-only first and stops for approval before each change. |

## Licence

MIT, see `LICENSE`. Drafted with Claude Code and tested by hand on real hardware.
