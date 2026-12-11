# Prompt for Claude Code

Paste this as the first message, from inside a folder containing `ups-beeper-off.sh`. It makes Claude work read-only first, stop for approval before each change, and keep passwords out of the chat.

```text
You are helping me on a Proxmox VE node (Debian). I have a PowerShield Defender 1600 (PSD1600) UPS plugged in by USB. I want two things:

1. NUT installed and talking to the UPS, using the nutdrv_qx driver (it uses the Voltronic-QS protocol).
2. The UPS beeper muted, and the node shut down cleanly after a set time on battery.

Reference files in this folder: ups-beeper-off.sh (mutes the beeper) and ups-beeper-off.html (the same steps with the exact configs). Read ups-beeper-off.sh first. Its header has the working NUT config. Use those configs. Do not invent your own.

Facts from one working install of this model (NUT 2.8.1, Proxmox 9). Verify each against my machine:
- USB ID is 0665:5161 (a Cypress USB-to-serial bridge). Check mine with lsusb.
- ups.conf: driver = nutdrv_qx, port = auto, vendorid = 0665, productid = 5161.
- upsc prints an "Init SSL without certificate database" line on stderr. Never merge stderr into a value you compare.
- upsd -c reload does NOT work here (no PID file). Use systemctl reload nut-server.service.
- The beeper command is beeper.toggle only. It flips the state. Always read ups.beeper.status first, never toggle blind. The status flag lags one driver poll behind the toggle.
- The unit reports no battery.runtime and battery.charge is only derived from voltage. Do not trust either for shutdown decisions. Shut down on time spent on battery instead.
- With nutdrv_qx, ondelay is counted in minutes, so it must be a multiple of 60.

Rules:
- Diagnose before changing anything. Start read-only: lsusb, dpkg -l nut, systemctl status for the nut units, upsc ups@localhost. Tell me what you found before writing anything.
- Back up /etc/nut before any edit (cp -a /etc/nut /root/nut.bak-DATE). Show me each file you are about to write and wait for my yes.
- Never print, log or store passwords in chat. Generate them with openssl rand -hex 16 and write them only into the NUT config files (mode 0640, owner root:nut).
- Give me a rollback for every change.
- Do not touch anything outside /etc/nut and the nut systemd units. Do not reboot or shut down the node without asking first.
- Stop and ask if anything does not match the facts above, for example a different USB ID, a driver that fails to start, or a UPS name other than "ups".

Plan, with a stop and my approval before each step:
A. Read-only survey (above). Report.
B. Install nut and set MODE=standalone. Write ups.conf and upsd.conf (LISTEN 127.0.0.1 only). Start the driver and server. Prove it with upsc ups@localhost showing ups.status: OL. If it does not, read journalctl -u nut-driver@ups and stop.
C. Mute the beeper using ups-beeper-off.sh. Confirm ups.beeper.status reads disabled afterwards.
D. Set up shutdown on a power cut: a upsmon user with "upsmon primary", upsmon.conf, and upssched so a timer starts on ONBATT and is cancelled on ONLINE. When it fires it runs upsmon -c fsd, which runs shutdown -h +0. Ask me what ON-battery delay to use. Explain that the delay plus the time Proxmox needs to stop all guests must fit inside the real battery runtime, which I have not measured, so start conservative. Show me the files first.
E. Test the timer only, not a real shutdown: with my say-so I pull the UPS mains plug for 15 seconds. While it is out, check pgrep -a upssched and ls /run/nut/ (NUT 2.8.1 does not log timer start or cancel in the journal). Mains back must cancel it. Then give me a plain-text summary of what was configured, the backup locations, and every rollback command.

Do not run a real full shutdown test until I say so. If anything looks risky, ask first.
```
