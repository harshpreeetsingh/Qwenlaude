#!/usr/bin/env bash
# Smoke tests that do not need a GPU, Ollama, Claude Code, or a model download.
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
agent=$root/local-agent
fail=0

pass() { printf 'ok  %s\n' "$1"; }
bad() { printf 'not ok  %s\n' "$1"; fail=1; }

[[ -x "$agent" ]] || { printf 'local-agent is not executable\n' >&2; exit 1; }

help_out=$("$agent" --help)
if printf '%s\n' "$help_out" | grep -q 'Usage: local-agent' \
  && printf '%s\n' "$help_out" | grep -q 'doctor'; then
  pass '--help prints usage'
else
  bad '--help prints usage'
fi

if "$agent" -h >/dev/null; then
  pass '-h exits 0'
else
  bad '-h exits 0'
fi

dry_out=$("$agent" --dry-run)
if printf '%s\n' "$dry_out" | grep -q '^model=qwen3.5:9b$' \
  && printf '%s\n' "$dry_out" | grep -q '^base_url=http://127.0.0.1:11434$' \
  && printf '%s\n' "$dry_out" | grep -q 'permission-mode default'; then
  pass '--dry-run prints default launch settings'
else
  bad '--dry-run prints default launch settings'
  printf '%s\n' "$dry_out"
fi

dry_doctor=$("$agent" --dry-run doctor)
if printf '%s\n' "$dry_doctor" | grep -q -- '--tools'; then
  pass '--dry-run doctor prints the tools-off check'
else
  bad '--dry-run doctor prints the tools-off check'
fi

custom=$(LOCAL_MODEL='custom:tag' OLLAMA_HOST='127.0.0.1:11435' "$agent" --dry-run)
if printf '%s\n' "$custom" | grep -q '^model=custom:tag$' \
  && printf '%s\n' "$custom" | grep -q '^base_url=http://127.0.0.1:11435$'; then
  pass 'LOCAL_MODEL and OLLAMA_HOST override dry-run output'
else
  bad 'LOCAL_MODEL and OLLAMA_HOST override dry-run output'
fi

rewritten=$(OLLAMA_HOST='0.0.0.0:11434' "$agent" --dry-run)
if printf '%s\n' "$rewritten" | grep -q '^base_url=http://127.0.0.1:11434$'; then
  pass 'OLLAMA_HOST 0.0.0.0 is rewritten to loopback'
else
  bad 'OLLAMA_HOST 0.0.0.0 is rewritten to loopback'
fi

if "$agent" --dry-run -p 'hello' | grep -q -- '-p hello'; then
  pass '--dry-run forwards Claude Code arguments'
else
  bad '--dry-run forwards Claude Code arguments'
fi

set +e
err=$("$agent" doctor 2>&1)
status=$?
set -e
if [[ $status -ne 0 ]] && printf '%s\n' "$err" | grep -Eq 'Missing |Cannot reach Ollama|Ollama returned|Missing local model'; then
  pass 'doctor fails cleanly without a live stack'
else
  bad 'doctor fails cleanly without a live stack'
  printf 'status=%s\n%s\n' "$status" "$err"
fi

if "$agent" doctor extra >/dev/null 2>&1; then
  bad 'doctor rejects extra arguments'
else
  # May fail earlier if claude/ollama are missing; only assert when doctor is reached.
  extra_err=$("$agent" doctor extra 2>&1 || true)
  if printf '%s\n' "$extra_err" | grep -Eq 'doctor does not take extra arguments|Missing |Cannot reach Ollama|Missing local model'; then
    pass 'doctor rejects extra arguments or fails before launch'
  else
    bad 'doctor rejects extra arguments or fails before launch'
    printf '%s\n' "$extra_err"
  fi
fi

if DOCTOR_TIMEOUT=abc "$agent" --dry-run >/dev/null 2>&1; then
  bad 'invalid DOCTOR_TIMEOUT is rejected'
else
  pass 'invalid DOCTOR_TIMEOUT is rejected'
fi

if "$agent" --dry-run doctor extra >/dev/null 2>&1; then
  bad 'dry-run doctor rejects extra arguments'
else
  pass 'dry-run doctor rejects extra arguments'
fi

mockdir=$(mktemp -d)
portfile=$mockdir/port
cleanup() {
  if [[ -n "${mockpid:-}" ]]; then
    kill "$mockpid" >/dev/null 2>&1 || true
    wait "$mockpid" >/dev/null 2>&1 || true
  fi
  rm -rf "$mockdir"
}
trap cleanup EXIT

cat > "$mockdir/claude" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "${ANTHROPIC_AUTH_TOKEN:-}" == ollama ]] || exit 11
[[ -z "${ANTHROPIC_API_KEY:-}" ]] || exit 12
[[ "${ANTHROPIC_MODEL:-}" == "${LOCAL_MODEL:-qwen3.5:9b}" ]] || exit 13
printf 'LOCAL_OK\n'
EOF
chmod +x "$mockdir/claude"

python3 - "$portfile" "$mockdir/tags.json" <<'PY' &
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

portfile, tagsfile = sys.argv[1], sys.argv[2]

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/api/tags":
            self.send_error(404)
            return
        with open(tagsfile, "rb") as fh:
            body = fh.read()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        return

httpd = HTTPServer(("127.0.0.1", 0), Handler)
with open(portfile, "w", encoding="utf-8") as fh:
    fh.write(str(httpd.server_address[1]))
httpd.serve_forever()
PY
mockpid=$!

for _ in 1 2 3 4 5 6 7 8 9 10; do
  [[ -s "$portfile" ]] && break
  sleep 0.1
done
[[ -s "$portfile" ]] || { printf 'mock Ollama did not start\n' >&2; exit 1; }
port=$(cat "$portfile")

printf '%s\n' '{"models":[{"name":"qwen3.5:9b","model":"qwen3.5:9b"}]}' > "$mockdir/tags.json"
if PATH="$mockdir:$PATH" OLLAMA_HOST="127.0.0.1:$port" "$agent" doctor | grep -qx 'LOCAL_OK'; then
  pass 'doctor succeeds against a mock Ollama and Claude Code'
else
  bad 'doctor succeeds against a mock Ollama and Claude Code'
fi

printf '%s\n' '{"models":[{"name":"other:tag","model":"other:tag"}]}' > "$mockdir/tags.json"
set +e
miss=$({ PATH="$mockdir:$PATH" OLLAMA_HOST="127.0.0.1:$port" "$agent" doctor; } 2>&1)
miss_status=$?
set -e
if [[ $miss_status -ne 0 ]] && printf '%s\n' "$miss" | grep -q 'Missing local model' \
  && printf '%s\n' "$miss" | grep -q 'other:tag'; then
  pass 'missing model error lists installed tags'
else
  bad 'missing model error lists installed tags'
  printf '%s\n' "$miss"
fi

printf '%s\n' 'not-json' > "$mockdir/tags.json"
set +e
badjson=$({ PATH="$mockdir:$PATH" OLLAMA_HOST="127.0.0.1:$port" "$agent" doctor; } 2>&1)
badjson_status=$?
set -e
if [[ $badjson_status -ne 0 ]] && printf '%s\n' "$badjson" | grep -q 'not JSON'; then
  pass 'invalid Ollama JSON fails cleanly'
else
  bad 'invalid Ollama JSON fails cleanly'
  printf '%s\n' "$badjson"
fi

if [[ $fail -ne 0 ]]; then
  printf 'smoke tests failed\n' >&2
  exit 1
fi
printf 'all smoke tests passed\n'
