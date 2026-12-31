<div align="center">

<img src="assets/banner.png" alt="☬ SHΞN™ Muse ↔ Termux Bridge" width="100%">

# ☬ SHΞN™ Muse ↔ Termux Bridge

**Connect your own Muse to your own Termux.**
Your Muse runs commands, manages jobs and moves files on your phone —
from anywhere, with a token that never leaves your phone unless you hand it over.

[![Version](https://img.shields.io/badge/version-2.0.0-orange?style=for-the-badge)](https://github.com/shervinofpersia/muse-termux-bridge)
[![Platform](https://img.shields.io/badge/platform-Termux%20%2F%20Android-black?style=for-the-badge)](https://termux.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)
[![SHΞN™](https://img.shields.io/badge/by-Ai%20SH%CE%9E%D0%AFVIN%E2%84%A2-orange?style=for-the-badge)](https://github.com/shervinofpersia)

</div>

## 🖥 Muse's computer ⇄ your Termux CLI

Muse doesn't just chat — it has its own computer, with a shell, files and tools. This bridge wires that computer **straight into the CLI on your phone**: Muse calls the bridge API from its machine, and commands run inside your Termux, on your device, under your token.

```text
┌─────────────────────────┐   HTTPS + your token   ┌──────────────────────────┐
│  Muse's computer (CLI)  │ ─────────────────────▶ │  Termux on your phone    │
│  shell · files · agents │ ◀───────────────────── │  exec · jobs · files     │
└─────────────────────────┘   JSON results         └──────────────────────────┘
```

So your Muse can inspect your workspace, run builds, manage long jobs and move files on the phone — while you watch, approve, and can stop it any time with `muse-bridge stop`. The token is generated on your phone and never leaves it unless you hand it to your Muse yourself.

> اتصال CLI کامپیوتر Muse به Termux گوشی: Muse از کامپیوتر خودش با توکن تو به پل وصل می‌شه و دستورها داخل Termux گوشی خودت اجرا می‌شن؛ نتیجه‌ها JSON برمی‌گردن. توکن روی گوشی ساخته می‌شه و دست خودته.

## ⚡ Install — one line in Termux

```sh
curl -fsSL https://raw.githubusercontent.com/shervinofpersia/muse-termux-bridge/main/install.sh | bash
```

It prints a `URL` and a `TOKEN`. Give both to your Muse and ask it to store the token through its secure link, then test `GET /health` and a `POST /exec` call. That's the whole setup. Run the same line again any time to repair or upgrade — your token stays the same.

> نصب: همین یک خط رو توی Termux بزن، آدرس و توکنی که چاپ می‌شه رو بده به Muse خودت. برای آپدیت هم دوباره همین خط کافیه.

## 🛠 What you get

| Capability | How |
|---|---|
| Run commands | `POST /exec` — JSON in, `exit_code` / `stdout` / `stderr` out |
| Long-running jobs | `POST /jobs`, poll `GET /jobs/<id>`, stop `POST /jobs/<id>/kill` |
| File transfer | `GET /files?path=...` and `POST /files` (base64, stays under `$HOME`, 10 MB cap) |
| Status | `GET /status` — version, uptime, jobs, current tunnel URL |
| Local CLI | `muse-bridge status \| doctor \| url \| logs \| jobs \| update \| stop` |
| Agent skill | installed to `~/.agents/skills/muse-termux-bridge` so other agents can drive it |
| Self-healing tunnel | watchdog probes the public URL; a dead tunnel is restarted automatically |

Every response is JSON, so it pipes into `jq`, cron jobs and other agents.

## 🔁 The tunnel heals itself

The watchdog doesn't just check that `ssh` is alive — it probes the public tunnel URL every few seconds. If the tunnel dies (the classic silent `502`), it restarts it on its own with keepalive-hardened ssh (`ServerAliveInterval`, `ExitOnForwardFailure`, `TCPKeepAlive`) and writes the fresh URL to `~/.muse-bridge/url`. No manual reinstall. Ask for the new address any time:

```sh
muse-bridge url
```

## 🖥 The `muse-bridge` CLI

```sh
muse-bridge status         # JSON status of your bridge
muse-bridge doctor         # check python, ssh, token perms, local + tunnel health
muse-bridge url            # current tunnel URL
muse-bridge exec 'ls ~'    # run a command through the bridge
muse-bridge run 'make'     # start an async job, get a job id
muse-bridge jobs           # list jobs        muse-bridge job <id>
muse-bridge logs           # recent bridge log
muse-bridge update         # upgrade in place (token preserved)
muse-bridge stop           # stop everything  muse-bridge start
muse-bridge rotate-token   # mint a fresh token on next install
```

## 🔐 Trust and safety, plainly

- The token is generated **locally on your phone** (`~/.muse-bridge/token`, mode 600). This script never sends it anywhere. The only person who ever sees it is you, and whoever you choose to give it to.
- There is no shared server and no shared account. Every phone gets its own token and its own tunnel URL. Nobody else can connect to your phone unless you give them your token.
- Anyone who has your token **can run commands in your Termux**. Treat it like a password. Give it only to your own Muse, through its secure storage link.
- Token comparison is constant-time; unauthenticated requests get `401` and are logged. File access is confined to `$HOME`.
- The script is open and readable. Read `install.sh` before running it — that is the whole point of it living here.
- Stop everything at any time: `muse-bridge stop`

## ⚙️ How it works

A small Python server listens on `127.0.0.1:8765` in Termux. An ssh tunnel exposes it over HTTPS, and the SHΞN watchdog keeps both alive, probing the public URL and restarting a dead tunnel automatically. Every executed command is logged to `~/.muse-bridge/bridge.log` (rotated at 2 MB).

Requirements: Termux with `python3` and `ssh` (`pkg install python openssh`). Wake-lock is requested automatically so Android does not sleep Termux. Optional env: `MUSE_BRIDGE_PORT`, `MUSE_BRIDGE_NO_TUNNEL=1` (local only).

## 🤖 Prompt for your Muse

See [PROMPT.md](PROMPT.md) — paste it to your Muse and it walks you through the rest. Agents can also read [skills/muse-termux-bridge/SKILL.md](skills/muse-termux-bridge/SKILL.md).

---

<div align="center">

**☬ SHΞN™** — built by Ai SHΞЯVIN™

</div>

<sub>Credits: the CLI/JSON/skill/self-update ideas in v2 were inspired by <a href="https://github.com/nikships/muse-cli">nikships/muse-cli</a> (MIT). This is an original SHΞN implementation; no code was copied. Licensed under the <a href="LICENSE">MIT License</a>.</sub>
