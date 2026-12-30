# Muse ↔ Termux Bridge

Connect **your own** Muse to **your own** Termux, so your Muse can run commands on your phone.

## Install (one line, in Termux)

```sh
curl -fsSL https://raw.githubusercontent.com/shervinofpersia/muse-termux-bridge/main/install.sh | bash
```

It prints a `URL` and a `TOKEN`. Give both to your Muse and ask it to store the token with a secure link, then test `GET /health` and a `POST /exec` call with the `Authorization: Bearer TOKEN` header.

## Trust and safety, plainly

- The token is generated **locally on your phone** (`~/.muse-bridge/token`, mode 600). This script never sends it anywhere. The only person who ever sees it is you, and whoever you choose to give it to.
- There is no shared server and no shared account. Every phone gets its own token and its own tunnel URL. Nobody else can connect to your phone unless you give them your token.
- Anyone who has your token **can run commands in your Termux**. Treat it like a password. Give it only to your own Muse, through its secure storage link.
- The script is short and open. Read `install.sh` before running it. That is the whole point of it living here.
- Stop everything at any time: `pkill -f muse-bridge`
- Rotate the token: delete `~/.muse-bridge/token` and run the installer again.

## How it works

A small Python server listens on `127.0.0.1:8765` in Termux. A tunnel exposes it over HTTPS, and a watchdog restarts either piece if it dies. Requests without the token are rejected with 401, and every executed command is logged to `~/.muse-bridge/bridge.log`.

The tunnel URL can change if the tunnel restarts. The new one is the last URL in `~/.muse-bridge/tunnel.log`; give it to your Muse to update the connection.

Requirements: Termux with `python3` and `ssh` (`pkg install python openssh`). Wake-lock recommended so Android does not sleep Termux.

## Prompt for your Muse

See [PROMPT.md](PROMPT.md). Paste it to your Muse and it will walk you through the rest.
