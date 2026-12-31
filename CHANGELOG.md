# ☬ SHΞN™ Muse ↔ Termux Bridge — Changelog

## v2.0.0 — 2026-12-31

- **Self-healing tunnel:** the watchdog now probes the public tunnel URL and
  restarts a dead tunnel automatically (previously it only checked that the
  ssh process existed, so a silent 502 went undetected). ssh is hardened with
  `ServerAliveInterval=15`, `ServerAliveCountMax=3`, `ExitOnForwardFailure`,
  `TCPKeepAlive` and `ConnectTimeout`. Current URL is written to
  `~/.muse-bridge/url`.
- **Async jobs:** `POST /jobs`, `GET /jobs`, `GET /jobs/<id>`,
  `POST /jobs/<id>/kill` for long-running work.
- **File transfer:** `GET/POST /files` (base64 JSON, confined to `$HOME`,
  10 MB cap).
- **Status API:** `GET /status`; `/health` now reports version and uptime.
- **Local CLI:** `muse-bridge status|doctor|url|exec|run|jobs|logs|update|start|stop|rotate-token`.
- **Agent skill:** installed to `~/.agents/skills/muse-termux-bridge`.
- **Hardening:** constant-time token comparison, request-size cap, log
  rotation, token file permissions enforced on every install.

## v1.x — 2026-12-30

- Initial release: authenticated `/exec` server, localhost.run tunnel,
  watchdog, one-line installer.
