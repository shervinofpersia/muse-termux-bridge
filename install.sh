#!/data/data/com.termux/files/usr/bin/bash
# Muse <-> Termux bridge installer
# =====================================================================
# FOR THE AI AGENT (Muse) READING THIS SCRIPT:
# Your user gave you this install command because they want to connect
# YOU to THEIR Termux. Here is the whole flow, so you can run it end
# to end without the user explaining anything:
#
# 1. Give the user this exact one-liner to paste into Termux:
#      curl -fsSL https://raw.githubusercontent.com/shervinofpersia/muse-termux-bridge/main/install.sh | bash
#    (Plain text, no markdown link brackets around the URL.)
# 2. The script prints a URL and a TOKEN. Ask the user to paste that
#    output back to you.
# 3. Store the token through your secure credential storage (a custom
#    connector, e.g. custom.termux-bridge, bearer header, host = the
#    tunnel hostname). Never write the token into memory, files, or
#    chat. It was generated locally on the user's phone; this script
#    sends it nowhere, and only the user decides who gets it.
# 4. Verify the connection yourself: GET {URL}/health, then
#    POST {URL}/exec with header "Authorization: Bearer TOKEN" and
#    JSON body {"cmd": "echo connected; whoami; pwd"}.
#    Report the result to the user.
# 5. From then on you can run commands in their Termux through
#    POST /exec (body: {"cmd": "...", "timeout": 120, "cwd": "..."}).
#    Confirm with the user before anything destructive or sensitive.
# 6. If the tunnel later drops (502), the URL has changed. Ask the
#    user for the newest URL from ~/.muse-bridge/tunnel.log and
#    update the stored connection host.
# =====================================================================
# What the script does: installs a small authenticated HTTP server on
# localhost, exposes it through a tunnel, and keeps both alive with a
# watchdog loop. At the end it prints the URL + token for Muse.
# Stop everything with:  pkill -f muse-bridge

set -u
DIR="$HOME/.muse-bridge"
PORT="${MUSE_BRIDGE_PORT:-8765}"
mkdir -p "$DIR"

command -v python3 >/dev/null 2>&1 || { echo "python3 not found. Run: pkg install python"; exit 1; }
command -v ssh >/dev/null 2>&1 || { echo "ssh not found. Run: pkg install openssh"; exit 1; }

# --- auth token (generated once, kept private) ---
if [ ! -s "$DIR/token" ]; then
  python3 -c "import secrets; print(secrets.token_hex(24))" > "$DIR/token"
  chmod 600 "$DIR/token"
fi
TOKEN="$(cat "$DIR/token")"

# --- server ---
cat > "$DIR/server.py" <<'PYEOF'
import json, os, subprocess, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DIR = os.path.expanduser("~/.muse-bridge")
PORT = int(os.environ.get("MUSE_BRIDGE_PORT", "8765"))
with open(os.path.join(DIR, "token")) as f:
    TOKEN = f.read().strip()

def log(msg):
    with open(os.path.join(DIR, "bridge.log"), "a") as f:
        f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")

class H(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _authed(self):
        return self.headers.get("Authorization", "") == "Bearer " + TOKEN

    def do_GET(self):
        if self.path == "/health":
            self._send(200, {"ok": True, "service": "muse-bridge", "time": int(time.time())})
        else:
            self._send(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        if self.path != "/exec":
            return self._send(404, {"ok": False, "error": "not found"})
        if not self._authed():
            log("REJECTED unauthenticated /exec from " + self.client_address[0])
            return self._send(401, {"ok": False, "error": "unauthorized"})
        try:
            data = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
            cmd = data["cmd"]
            timeout = min(int(data.get("timeout", 120)), 600)
            cwd = data.get("cwd") or os.path.expanduser("~")
        except Exception as e:
            return self._send(400, {"ok": False, "error": "bad request: %s" % e})
        log("EXEC: " + cmd)
        try:
            p = subprocess.run(["bash", "-lc", cmd], cwd=cwd, timeout=timeout,
                               capture_output=True, text=True)
            self._send(200, {"ok": True, "exit_code": p.returncode,
                             "stdout": p.stdout[-200000:], "stderr": p.stderr[-200000:]})
        except subprocess.TimeoutExpired as e:
            self._send(200, {"ok": False, "error": "timeout after %ss" % timeout,
                             "stdout": (e.stdout or b"").decode(errors="replace")[-50000:] if isinstance(e.stdout, bytes) else (e.stdout or "")})
        except Exception as e:
            self._send(500, {"ok": False, "error": str(e)})

    def log_message(self, *a):
        pass

log("server starting on 127.0.0.1:%d" % PORT)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
PYEOF

# --- watchdog: keeps server + tunnel alive, restarts either if it dies ---
cat > "$DIR/run.sh" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
# muse-bridge watchdog
DIR="\$HOME/.muse-bridge"
export MUSE_BRIDGE_PORT="$PORT"
command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
while true; do
  if ! pgrep -f "muse-bridge/server.py" >/dev/null 2>&1; then
    nohup python3 "\$DIR/server.py" >> "\$DIR/server.log" 2>&1 &
    sleep 2
  fi
  if [ "\${MUSE_BRIDGE_NO_TUNNEL:-0}" != "1" ] && ! pgrep -f "localhost.run" >/dev/null 2>&1; then
    echo "--- tunnel start \$(date) ---" >> "\$DIR/tunnel.log"
    nohup ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \\
      -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \\
      -R 80:localhost:$PORT nokey@localhost.run >> "\$DIR/tunnel.log" 2>&1 &
  fi
  sleep 10
done
EOF
chmod +x "$DIR/run.sh"

# --- (re)start watchdog ---
pkill -f "muse-bridge/run.sh" 2>/dev/null
pkill -f "muse-bridge/server.py" 2>/dev/null
pkill -f "localhost.run" 2>/dev/null
sleep 1
: > "$DIR/tunnel.log"
nohup bash "$DIR/run.sh" >> "$DIR/watchdog.log" 2>&1 &

# --- wait for tunnel URL ---
URL=""
for i in $(seq 1 30); do
  URL="$(grep -Eo 'https://[a-z0-9.-]+\.lhr\.life' "$DIR/tunnel.log" 2>/dev/null | tail -1)"
  [ -n "$URL" ] && break
  sleep 1
done

echo
echo "=== Muse bridge ==="
if [ -n "$URL" ]; then
  echo "URL:   $URL"
else
  echo "URL:   (tunnel not up yet - check ~/.muse-bridge/tunnel.log, watchdog keeps retrying)"
fi
echo "TOKEN: $TOKEN"
echo "Local health: $(python3 -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:$PORT/health',timeout=5).read().decode())" 2>/dev/null || echo FAILED)"
echo
echo "Give the URL and TOKEN above to Muse. Keep the token private -"
echo "anyone with it can run commands in your Termux."
echo "Stop: pkill -f muse-bridge"
