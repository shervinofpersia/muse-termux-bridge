#!/data/data/com.termux/files/usr/bin/bash
# ☬ SHΞN™ Muse ↔ Termux Bridge — installer v2.0.0
# =====================================================================
# SETUP GUIDE — for the user and their Muse:
# This connects the user's own Muse to the user's own Termux.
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
# 4. Verify: GET {URL}/health, then POST {URL}/exec with header
#    "Authorization: Bearer TOKEN", body {"cmd":"echo connected; whoami"}.
# 5. API (all JSON, all need the bearer token except /health):
#      GET  /health            liveness + version
#      GET  /status            version, uptime, jobs, tunnel URL
#      POST /exec              {cmd, timeout, cwd} -> exit_code/stdout/stderr
#      POST /jobs              {cmd, timeout, cwd} -> {job_id} (async)
#      GET  /jobs              list jobs        GET /jobs/<id>  one job
#      POST /jobs/<id>/kill    stop a job
#      GET  /files?path=...    download a file under $HOME (base64 JSON)
#      POST /files             {path, content_base64} upload under $HOME
#    Confirm with the user before anything destructive or sensitive.
# 6. If the tunnel drops, the watchdog now detects it by probing the
#    public URL, restarts the tunnel by itself, and writes the new URL
#    to ~/.muse-bridge/url. Ask the user to run: muse-bridge url
# =====================================================================
# Local CLI installed for the user:  muse-bridge status|doctor|url|logs
#                                    muse-bridge exec 'cmd' | jobs | update
# Stop everything with:  muse-bridge stop   (or: pkill -f muse-bridge)

set -u
VERSION="2.0.0"
DIR="$HOME/.muse-bridge"
PORT="${MUSE_BRIDGE_PORT:-8765}"
mkdir -p "$DIR" "$HOME/.local/bin"

command -v python3 >/dev/null 2>&1 || { echo "python3 not found. Run: pkg install python"; exit 1; }
command -v ssh >/dev/null 2>&1 || { echo "ssh not found. Run: pkg install openssh"; exit 1; }

# --- auth token (generated once on this phone, kept private) ---
if [ ! -s "$DIR/token" ]; then
  python3 -c "import secrets; print(secrets.token_hex(24))" > "$DIR/token"
fi
chmod 600 "$DIR/token"
TOKEN="$(cat "$DIR/token")"
echo "$VERSION" > "$DIR/version"

# --- server ---
cat > "$DIR/server.py" <<'PYEOF'
# SHEN Muse-Termux Bridge server v2.0.0 - original SHEN implementation.
import base64, hmac, json, os, secrets, subprocess, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

DIR = os.path.expanduser("~/.muse-bridge")
HOME = os.path.expanduser("~")
PORT = int(os.environ.get("MUSE_BRIDGE_PORT", "8765"))
VERSION = "2.0.0"
START = time.time()
with open(os.path.join(DIR, "token")) as f:
    TOKEN = f.read().strip()

JOBS = {}
JOBS_LOCK = threading.Lock()
MAX_BODY = 32 * 1024 * 1024
MAX_FILE = 10 * 1024 * 1024

def log(msg):
    try:
        p = os.path.join(DIR, "bridge.log")
        if os.path.exists(p) and os.path.getsize(p) > 2 * 1024 * 1024:
            os.replace(p, p + ".1")
        with open(p, "a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")
    except OSError:
        pass

def tunnel_url():
    try:
        with open(os.path.join(DIR, "url")) as f:
            return f.read().strip() or None
    except OSError:
        return None

def run_job(job):
    try:
        p = subprocess.Popen(["bash", "-lc", job["cmd"]], cwd=job["cwd"],
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        job["pid"] = p.pid
        try:
            out, err = p.communicate(timeout=job["timeout"])
            job["exit_code"] = p.returncode
            job["status"] = "killed" if job.get("kill") else "done"
        except subprocess.TimeoutExpired:
            p.kill()
            out, err = p.communicate()
            job["exit_code"] = None
            job["status"] = "timeout"
        job["stdout"] = (out or "")[-200000:]
        job["stderr"] = (err or "")[-200000:]
    except Exception as e:
        job["status"] = "error"
        job["stderr"] = str(e)
    job["finished"] = int(time.time())

def public_job(job):
    return {k: job.get(k) for k in
            ("id", "cmd", "status", "exit_code", "started", "finished", "stdout", "stderr")}

def safe_path(rel):
    p = os.path.realpath(os.path.join(HOME, rel.lstrip("/")))
    if p != HOME and not p.startswith(HOME + os.sep):
        raise ValueError("path escapes home")
    return p

class H(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _authed(self):
        got = self.headers.get("Authorization", "")
        return hmac.compare_digest(got, "Bearer " + TOKEN)

    def _body(self):
        n = int(self.headers.get("Content-Length", 0))
        if n > MAX_BODY:
            raise ValueError("body too large")
        return json.loads(self.rfile.read(n) or b"{}")

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/health":
            return self._send(200, {"ok": True, "service": "shen-muse-bridge",
                                    "version": VERSION, "time": int(time.time()),
                                    "uptime": int(time.time() - START)})
        if not self._authed():
            return self._send(401, {"ok": False, "error": "unauthorized"})
        if u.path == "/status":
            with JOBS_LOCK:
                jobs = list(JOBS.values())
            return self._send(200, {"ok": True, "service": "shen-muse-bridge",
                                    "version": VERSION, "uptime": int(time.time() - START),
                                    "tunnel_url": tunnel_url(),
                                    "jobs_total": len(jobs),
                                    "jobs_running": sum(1 for j in jobs if j["status"] == "running")})
        if u.path == "/jobs":
            with JOBS_LOCK:
                jobs = sorted(JOBS.values(), key=lambda j: j["started"], reverse=True)[:50]
            return self._send(200, {"ok": True, "jobs": [public_job(j) for j in jobs]})
        if u.path.startswith("/jobs/"):
            with JOBS_LOCK:
                job = JOBS.get(u.path.split("/")[2])
            if not job:
                return self._send(404, {"ok": False, "error": "no such job"})
            return self._send(200, {"ok": True, "job": public_job(job)})
        if u.path == "/files":
            try:
                p = safe_path(parse_qs(u.query).get("path", [""])[0])
                if os.path.getsize(p) > MAX_FILE:
                    return self._send(413, {"ok": False, "error": "file too large"})
                with open(p, "rb") as f:
                    data = f.read()
                return self._send(200, {"ok": True, "path": os.path.relpath(p, HOME),
                                        "size": len(data),
                                        "content_base64": base64.b64encode(data).decode()})
            except Exception as e:
                return self._send(400, {"ok": False, "error": str(e)})
        return self._send(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        u = urlparse(self.path)
        if not self._authed():
            log("REJECTED unauthenticated " + u.path + " from " + self.client_address[0])
            return self._send(401, {"ok": False, "error": "unauthorized"})
        try:
            if u.path in ("/exec", "/jobs"):
                data = self._body()
                cmd = data["cmd"]
                timeout = min(int(data.get("timeout", 120)), 3600)
                cwd = data.get("cwd") or HOME
                log(("EXEC: " if u.path == "/exec" else "JOB: ") + cmd)
                if u.path == "/exec":
                    try:
                        p = subprocess.run(["bash", "-lc", cmd], cwd=cwd,
                                           timeout=min(timeout, 600),
                                           capture_output=True, text=True)
                        return self._send(200, {"ok": True, "exit_code": p.returncode,
                                                "stdout": p.stdout[-200000:],
                                                "stderr": p.stderr[-200000:]})
                    except subprocess.TimeoutExpired as e:
                        out = e.stdout.decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
                        return self._send(200, {"ok": False, "error": "timeout", "stdout": out[-50000:]})
                job = {"id": secrets.token_hex(6), "cmd": cmd, "cwd": cwd,
                       "timeout": timeout, "status": "running",
                       "started": int(time.time()), "finished": None,
                       "exit_code": None, "stdout": "", "stderr": "", "pid": None}
                with JOBS_LOCK:
                    JOBS[job["id"]] = job
                    while len(JOBS) > 100:
                        JOBS.pop(next(iter(JOBS)))
                threading.Thread(target=run_job, args=(job,), daemon=True).start()
                return self._send(200, {"ok": True, "job_id": job["id"]})
            if u.path.startswith("/jobs/") and u.path.endswith("/kill"):
                with JOBS_LOCK:
                    job = JOBS.get(u.path.split("/")[2])
                if not job:
                    return self._send(404, {"ok": False, "error": "no such job"})
                job["kill"] = True
                if job.get("pid"):
                    try:
                        os.kill(job["pid"], 15)
                    except OSError:
                        pass
                return self._send(200, {"ok": True, "job_id": job["id"], "status": "killing"})
            if u.path == "/files":
                data = self._body()
                raw = base64.b64decode(data["content_base64"])
                if len(raw) > MAX_FILE:
                    return self._send(413, {"ok": False, "error": "file too large"})
                p = safe_path(data["path"])
                os.makedirs(os.path.dirname(p), exist_ok=True)
                with open(p, "wb") as f:
                    f.write(raw)
                log("UPLOAD: " + os.path.relpath(p, HOME) + " (%d bytes)" % len(raw))
                return self._send(200, {"ok": True, "path": os.path.relpath(p, HOME), "size": len(raw)})
        except Exception as e:
            return self._send(400, {"ok": False, "error": str(e)})
        return self._send(404, {"ok": False, "error": "not found"})

    def log_message(self, *a):
        pass

log("server v%s starting on 127.0.0.1:%d" % (VERSION, PORT))
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
PYEOF

# --- local CLI: muse-bridge ---
cat > "$HOME/.local/bin/muse-bridge" <<'CLIEOF'
#!/data/data/com.termux/files/usr/bin/env python3
# SHEN muse-bridge CLI - manage your own Muse<->Termux bridge from Termux.
import json, os, subprocess, sys, urllib.request

DIR = os.path.expanduser("~/.muse-bridge")
PORT = os.environ.get("MUSE_BRIDGE_PORT", "8765")
BASE = "http://127.0.0.1:" + PORT
INSTALL = "curl -fsSL https://raw.githubusercontent.com/shervinofpersia/muse-termux-bridge/main/install.sh | bash"

def token():
    try:
        with open(os.path.join(DIR, "token")) as f:
            return f.read().strip()
    except OSError:
        return ""

def call(method, path, body=None, timeout=30):
    req = urllib.request.Request(BASE + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + token(),
                 "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())

def show(obj):
    print(json.dumps(obj, indent=2, ensure_ascii=False))

def main(argv):
    cmd = argv[1] if len(argv) > 1 else "status"
    rest = argv[2:]
    try:
        if cmd in ("status", "health"):
            show(call("GET", "/" + cmd, timeout=5))
        elif cmd == "url":
            p = os.path.join(DIR, "url")
            print(open(p).read().strip() if os.path.exists(p) else "(no tunnel url yet)")
        elif cmd == "exec":
            r = call("POST", "/exec", {"cmd": " ".join(rest)}, timeout=620)
            sys.stdout.write(r.get("stdout", ""))
            sys.stderr.write(r.get("stderr", ""))
            return r.get("exit_code") or 0
        elif cmd == "run":
            r = call("POST", "/jobs", {"cmd": " ".join(rest)})
            show(r)
        elif cmd == "jobs":
            show(call("GET", "/jobs"))
        elif cmd == "job":
            show(call("GET", "/jobs/" + rest[0]))
        elif cmd == "kill":
            show(call("POST", "/jobs/" + rest[0] + "/kill", {}))
        elif cmd == "logs":
            n = rest[0] if rest else "30"
            subprocess.run(["tail", "-n", n, os.path.join(DIR, "bridge.log")])
        elif cmd == "doctor":
            checks = {}
            checks["python3"] = bool(subprocess.run(["sh", "-c", "command -v python3"],
                                        capture_output=True).stdout)
            checks["ssh"] = bool(subprocess.run(["sh", "-c", "command -v ssh"],
                                        capture_output=True).stdout)
            tp = os.path.join(DIR, "token")
            checks["token_mode_600"] = os.path.exists(tp) and oct(os.stat(tp).st_mode)[-3:] == "600"
            try:
                checks["local_health"] = call("GET", "/health", timeout=5).get("ok", False)
            except Exception:
                checks["local_health"] = False
            url = ""
            up = os.path.join(DIR, "url")
            if os.path.exists(up):
                url = open(up).read().strip()
            checks["tunnel_url"] = url or None
            try:
                with urllib.request.urlopen(url + "/health", timeout=6) as r:
                    checks["tunnel_health"] = json.loads(r.read().decode()).get("ok", False)
            except Exception:
                checks["tunnel_health"] = False
            show({"ok": all(v for k, v in checks.items() if k != "tunnel_url"),
                  "checks": checks})
        elif cmd == "update":
            return subprocess.run(["bash", "-lc", INSTALL]).returncode
        elif cmd == "stop":
            subprocess.run(["bash", "-lc", "pkill -f muse-bridge; pkill -f localhost.run"])
            print("stopped")
        elif cmd == "start":
            subprocess.run(["bash", "-lc",
                "nohup bash ~/.muse-bridge/run.sh >> ~/.muse-bridge/watchdog.log 2>&1 &"])
            print("starting; check: muse-bridge status")
        elif cmd == "rotate-token":
            os.remove(os.path.join(DIR, "token"))
            print("token deleted; run the installer again to mint a new one:")
            print(INSTALL)
        elif cmd == "version":
            p = os.path.join(DIR, "version")
            print("shen-muse-bridge " + (open(p).read().strip() if os.path.exists(p) else "?"))
        else:
            print(__doc__)
            print("commands: status health url exec run jobs job kill logs doctor update start stop rotate-token version")
            return 2
    except Exception as e:
        show({"ok": False, "error": str(e),
              "hint": "is the bridge running? try: muse-bridge start"})
        return 1
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv))
CLIEOF
chmod +x "$HOME/.local/bin/muse-bridge"

# --- agent skill (so other agents can drive the bridge) ---
SKILL_DIR="$HOME/.agents/skills/muse-termux-bridge"
mkdir -p "$SKILL_DIR"
cat > "$SKILL_DIR/SKILL.md" <<'SKEOF'
---
name: muse-termux-bridge
description: SHEN Muse-Termux Bridge - run commands in the user's own Termux through their authenticated bridge, check status, manage async jobs and files.
---

# ☬ SHΞN™ Muse ↔ Termux Bridge

The bridge exposes the user's own Termux over an HTTPS tunnel. The token is
generated on the user's phone; store it only in secure credential storage,
never in memory, files, or chat.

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
SKEOF

# --- watchdog: server + tunnel, with real tunnel health probing ---
cat > "$DIR/run.sh" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
# SHEN muse-bridge watchdog v$VERSION
DIR="\$HOME/.muse-bridge"
export MUSE_BRIDGE_PORT="$PORT"
command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
FAIL=0
probe() {
  python3 - "\$1" <<'PYEOF2'
import json, sys, urllib.request
try:
    with urllib.request.urlopen(sys.argv[1] + "/health", timeout=6) as r:
        sys.exit(0 if json.loads(r.read().decode()).get("ok") else 1)
except Exception:
    sys.exit(1)
PYEOF2
}
while true; do
  if ! pgrep -f "muse-bridge/server.py" >/dev/null 2>&1; then
    echo "--- server start \$(date) ---" >> "\$DIR/watchdog.log"
    nohup python3 "\$DIR/server.py" >> "\$DIR/server.log" 2>&1 &
    sleep 2
  fi
  if [ "\${MUSE_BRIDGE_NO_TUNNEL:-0}" != "1" ]; then
    if ! pgrep -f "localhost.run" >/dev/null 2>&1; then
      echo "--- tunnel start \$(date) ---" >> "\$DIR/tunnel.log"
      nohup ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \\
        -o ServerAliveInterval=15 -o ServerAliveCountMax=3 \\
        -o ExitOnForwardFailure=yes -o TCPKeepAlive=yes \\
        -o ConnectTimeout=15 \\
        -R 80:localhost:$PORT nokey@localhost.run >> "\$DIR/tunnel.log" 2>&1 &
      FAIL=0
      sleep 5
    fi
    URL="\$(grep -Eo 'https://[a-z0-9.-]+\\.lhr\\.life' "\$DIR/tunnel.log" 2>/dev/null | tail -1)"
    if [ -n "\$URL" ]; then
      [ "\$(cat "\$DIR/url" 2>/dev/null)" = "\$URL" ] || echo "\$URL" > "\$DIR/url"
      if probe "\$URL"; then
        FAIL=0
      else
        FAIL=\$((FAIL + 1))
        echo "--- tunnel probe failed (\$FAIL/3) \$(date) ---" >> "\$DIR/watchdog.log"
        if [ "\$FAIL" -ge 3 ]; then
          echo "--- tunnel dead, restarting \$(date) ---" >> "\$DIR/watchdog.log"
          pkill -f "localhost.run" 2>/dev/null
          FAIL=0
          sleep 3
        fi
      fi
    fi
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
for i in $(seq 1 40); do
  [ "${MUSE_BRIDGE_NO_TUNNEL:-0}" = "1" ] && break
  URL="$(grep -Eo 'https://[a-z0-9.-]+\.lhr\.life' "$DIR/tunnel.log" 2>/dev/null | tail -1)"
  [ -n "$URL" ] && break
  sleep 1
done

echo
echo "=== ☬ SHΞN™ Muse bridge v$VERSION ==="
if [ -n "$URL" ]; then
  echo "URL:   $URL"
else
  echo "URL:   (tunnel not up yet - watchdog keeps retrying; run: muse-bridge url)"
fi
echo "TOKEN: $TOKEN"
echo "Local health: $(python3 -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:$PORT/health',timeout=5).read().decode())" 2>/dev/null || echo FAILED)"
echo
echo "Give the URL and TOKEN above to Muse. Keep the token private -"
echo "anyone with it can run commands in your Termux."
echo "Manage locally: muse-bridge status | doctor | url | logs | update | stop"
