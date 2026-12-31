---
name: muse-termux-bridge
description: SHΞN™ Muse-Termux Bridge — run commands in the user's own Termux through their authenticated bridge, check status, manage async jobs and files.
---

# ☬ SHΞN™ Muse ↔ Termux Bridge

The bridge exposes the user's own Termux over an HTTPS tunnel. The token is
generated on the user's phone; store it only in secure credential storage,
never in memory, files, or chat.

- Install/upgrade (one line in Termux):
  `curl -fsSL https://raw.githubusercontent.com/shervinofpersia/muse-termux-bridge/main/install.sh | bash`
- Health: `GET {URL}/health` (no auth)
- Status: `GET {URL}/status` (bearer token)
- Run: `POST {URL}/exec` `{"cmd": "...", "timeout": 120, "cwd": "..."}`
- Long work: `POST {URL}/jobs`, then poll `GET {URL}/jobs/<id>`,
  stop with `POST {URL}/jobs/<id>/kill`
- Files: `GET {URL}/files?path=rel/path`, `POST {URL}/files`
  `{"path": "rel/path", "content_base64": "..."}` (paths stay under $HOME)
- If the tunnel URL stops answering, the watchdog restarts it by itself;
  ask the user for the new one: `muse-bridge url`
- Confirm with the user before destructive or sensitive commands.
