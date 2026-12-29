#!/usr/bin/env bash
# Offline end-to-end test for `opro update` (check, download, SHA-256 verify,
# in-place upgrade preserving preset & theme, and tampered checksum rejection).

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT

# Build a minimal valid release tarball for v9.9.9
REL_ROOT="$TMP/srv/smahidev/opro/releases/download/v9.9.9"
API_ROOT="$TMP/srv/repos/smahidev/opro/releases"
mkdir -p "$REL_ROOT" "$API_ROOT" "$TMP/pkg/opro-9.9.9/bin" "$TMP/pkg/opro-9.9.9/lib"

printf '9.9.9\n' > "$TMP/pkg/opro-9.9.9/VERSION"
cp "$REPO_DIR/bin/opro" "$TMP/pkg/opro-9.9.9/bin/opro"
cp "$REPO_DIR/lib/opro-platform.sh" "$TMP/pkg/opro-9.9.9/lib/opro-platform.sh"
cat > "$TMP/pkg/opro-9.9.9/install.sh" <<'INSTALL_EOF'
#!/usr/bin/env bash
set -euo pipefail
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/opro"
BIN="$HOME/.local/bin"
mkdir -p "$SHARE/lib" "$BIN"
cp "$SRC_DIR/VERSION" "$SHARE/VERSION"
cp "$SRC_DIR/bin/opro" "$BIN/opro"
chmod +x "$BIN/opro"
cp "$SRC_DIR/lib/opro-platform.sh" "$SHARE/lib/opro-platform.sh"
echo "MOCK_INSTALL_ARGS=$*"
INSTALL_EOF
chmod +x "$TMP/pkg/opro-9.9.9/install.sh" "$TMP/pkg/opro-9.9.9/bin/opro"

tar -C "$TMP/pkg" -czf "$REL_ROOT/opro-9.9.9.tar.gz" "opro-9.9.9"
(cd "$REL_ROOT" && sha256sum opro-9.9.9.tar.gz > SHA256SUMS)

cat > "$API_ROOT/latest" <<'JSON_EOF'
{
  "tag_name": "v9.9.9",
  "html_url": "https://github.com/smahidev/opro/releases/tag/v9.9.9",
  "published_at": "2026-12-29T18:00:00Z",
  "body": "### Highlights\n- Seamless built-in updates for existing installs"
}
JSON_EOF

# Start ephemeral local HTTP server on a random free port
PORT_FILE="$TMP/port"
python3 - "$TMP/srv" "$PORT_FILE" <<'PY' &
import functools, http.server, socketserver, sys
root, port_file = sys.argv[1], sys.argv[2]
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass
handler = functools.partial(QuietHandler, directory=root)
with socketserver.TCPServer(("127.0.0.1", 0), handler) as httpd:
    open(port_file, "w").write(str(httpd.server_address[1]))
    httpd.serve_forever()
PY
SERVER_PID=$!
for _ in $(seq 1 50); do
  [[ -s "$PORT_FILE" ]] && break
  sleep 0.05
done
PORT="$(cat "$PORT_FILE")"

# Set up throwaway HOME with fake older v2.1.3 install (forced non-Arch so source tarball path runs)
FAKE_HOME="$TMP/home"
mkdir -p "$FAKE_HOME/.local/bin" "$FAKE_HOME/.local/share/opro/lib" "$FAKE_HOME/.config/opro" "$FAKE_HOME/.local/state/opro/current"
printf '2.1.3\n' > "$FAKE_HOME/.local/share/opro/VERSION"
printf 'apps-only\n' > "$FAKE_HOME/.local/share/opro/mode"
printf 'macos\n' > "$FAKE_HOME/.config/opro/opro-preset"
printf 'opro-aurora\n' > "$FAKE_HOME/.local/state/opro/current/theme.name"
cp "$REPO_DIR/bin/opro" "$FAKE_HOME/.local/bin/opro"
cp "$REPO_DIR/lib/opro-platform.sh" "$FAKE_HOME/.local/share/opro/lib/opro-platform.sh"
chmod +x "$FAKE_HOME/.local/bin/opro"

cat > "$TMP/fake-os-release" <<'OS_EOF'
ID=fedora
PRETTY_NAME="Fedora Linux Test"
OS_EOF

export HOME="$FAKE_HOME"
export XDG_CONFIG_HOME="$FAKE_HOME/.config"
export XDG_DATA_HOME="$FAKE_HOME/.local/share"
export XDG_STATE_HOME="$FAKE_HOME/.local/state"
export OPRO_FORCE_NO_OMARCHY=1
export OPRO_OS_RELEASE="$TMP/fake-os-release"
export OPRO_API_BASE="http://127.0.0.1:$PORT"
export OPRO_DL_BASE="http://127.0.0.1:$PORT"
export OPRO_REPO_SLUG="smahidev/opro"

echo "[1/4] Checking update detection JSON (v2.1.3 -> v9.9.9)..."
CHECK_OUT="$("$FAKE_HOME/.local/bin/opro" update --check --json)"
python3 - "$CHECK_OUT" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["currentVersion"] == "2.1.3", d
assert d["latestVersion"] == "9.9.9", d
assert d["updateAvailable"] is True, d
assert d["releaseNotes"], d
PY

echo "[2/4] Running in-place update from mock release server..."
UPD_OUT="$(OPRO_PROGRESS_EVENTS=1 "$FAKE_HOME/.local/bin/opro" update --from-release --no-build --yes)"
grep -q "Opro updated cleanly to v9.9.9" <<<"$UPD_OUT"
grep -q "@@OPRO_PROGRESS 100 refresh" <<<"$UPD_OUT"
[[ "$(tr -d '[:space:]' < "$FAKE_HOME/.local/share/opro/VERSION")" == "9.9.9" ]]
[[ "$(tr -d '[:space:]' < "$FAKE_HOME/.config/opro/opro-preset")" == "macos" ]]
[[ "$(tr -d '[:space:]' < "$FAKE_HOME/.local/state/opro/current/theme.name")" == "opro-aurora" ]]

echo "[3/4] Confirming check now reports up to date..."
CHECK_AFTER="$("$FAKE_HOME/.local/bin/opro" update --check --json)"
python3 - "$CHECK_AFTER" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["currentVersion"] == "9.9.9", d
assert d["updateAvailable"] is False, d
PY

echo "[4/4] Confirming tampered SHA256SUMS is rejected..."
printf '0000000000000000000000000000000000000000000000000000000000000000  opro-9.9.9.tar.gz\n' > "$REL_ROOT/SHA256SUMS"
set +e
BAD_OUT="$("$FAKE_HOME/.local/bin/opro" update --from-release --force --no-build --yes 2>&1)"
BAD_RC=$?
set -e
[[ $BAD_RC -ne 0 ]] || { echo "FAIL: tampered archive should fail!"; exit 1; }
grep -qi "checksum" <<<"$BAD_OUT" || { echo "FAIL: missing checksum error: $BAD_OUT"; exit 1; }

echo "PASS: Opro self-updater checks, verifies SHA-256, updates in-place, preserves config, and rejects tampered downloads."
