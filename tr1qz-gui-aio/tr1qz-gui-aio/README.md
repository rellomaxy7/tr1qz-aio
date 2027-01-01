# TR1QZ GUI - AIO

All-in-one VPS control center with a dark red terminal UI.

## Quick start

```bash
git clone https://github.com/YOUR_USERNAME/tr1qz-gui-aio.git
cd tr1qz-gui-aio
sudo bash tr1qz.sh --install
sudo tr1qz
```

`bash tr1qz.sh --dry-run` shows what would happen without changing anything.

## Features

- Opening animation and dark red theme
- 44 hosting panels and apps, each with a toolkit: install, status, logs, restart,
  health, backup, restore, update, SSL, firewall, uninstall
- Server toolbox: Docker, services, swap, BBR, SSL, Tailscale, Cloudflare Tunnel, SSHX
- Security center: audit score, firewall, Fail2ban, SSH hardening, auto updates
- Encrypted backups with daily schedule, rclone upload and Discord notification
- Discord bot with a fixed command set and an admin allowlist (`sudo tr1qz bot`)

## Commands

| Command | Action |
|---|---|
| `tr1qz` | open the menu |
| `tr1qz info` / `audit` / `list` | status, security audit, panel ids |
| `tr1qz install <id>` | install a panel |
| `tr1qz health <id>` / `update <id>` / `uninstall <id>` | manage a panel |
| `tr1qz backup` | encrypted backup |
| `tr1qz bot` | set up the Discord bot |

Flags: `--dry-run`, `--no-anim`.

## Tested status

- Paymenter: installed on Ubuntu 24.04 without systemd (HTTP 200); backup, update and uninstall ran.
  The queue worker was not tested.
- Discord bot: commands load and permission checks pass; not yet run against real Discord.
- Tools run for real in the test box: cloudflared install, swap, BBR, auto updates, cleanup, monitor.
- Cloudflare Tunnel service: checked with a stand-in systemctl and a fake token; not yet connected to a real tunnel.
- Not verified on a real server: UFW, SSH hardening, Certbot certificates, speedtest, Tailscale, SSHX, daily backup timer.
- Every other panel: dry-run only. Try it on a test VPS first.

## Notes

- Most panels expect a fresh Ubuntu or Debian server. Run one panel per server.
- cPanel, Plesk, DirectAdmin, AMP, Multicraft and WHMCS need paid licenses.
- WHMCS also needs your own zip file and a manual ionCube Loader install.
- Restore unpacks into `/root/tr1qz-restore/`; moving files and databases back is manual.
- The Discord bot can restart services and reboot servers. Keep its token private.
