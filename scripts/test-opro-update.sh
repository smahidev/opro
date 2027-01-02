#!/usr/bin/env bash
# Offline end-to-end test for `opro update` (check, download, SHA-256 verify,
# in-place upgrade preserving preset & theme, and tampered checksum rejection).

set -euo pipefail
export OPRO_NO_LIVE_SESSION=1

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
SERVER_PID=""
TEST_SHELL_DIR="$TMP/shell-dir"
cleanup() {
  [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" >/dev/null 2>&1 || true
  if [[ -d "$TEST_SHELL_DIR" ]]; then
    OPRO_SHELL_DIR="$TEST_SHELL_DIR" "$REPO_DIR/bin/opro-shell" stop >/dev/null 2>&1 || true
  fi
  if [[ -f "$TMP/shell-bin/state/pids" ]]; then
    while IFS= read -r _p; do
      [[ "$_p" =~ ^[0-9]+$ ]] && kill -9 "$_p" >/dev/null 2>&1 || true
    done < "$TMP/shell-bin/state/pids"
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

# Build a minimal valid release tarball for v9.9.9
REL_ROOT="$TMP/srv/smahidev/opro/releases/download/v9.9.9"
API_ROOT="$TMP/srv/repos/smahidev/opro/releases"
mkdir -p "$REL_ROOT" "$API_ROOT" "$TMP/pkg/opro-9.9.9/bin" "$TMP/pkg/opro-9.9.9/lib"

printf '9.9.9\n' > "$TMP/pkg/opro-9.9.9/VERSION"
cp "$REPO_DIR/bin/opro" "$TMP/pkg/opro-9.9.9/bin/opro"
# Pad the new bin/opro well beyond the old size to catch non-atomic self-overwrite bugs
python3 - "$TMP/pkg/opro-9.9.9/bin/opro" <<'PAD_EOF'
import sys
p = sys.argv[1]
with open(p, "a", encoding="utf-8") as f:
    f.write("\n" + "\n".join(f"# padding line {i} to test atomic inode swap" for i in range(250)) + "\n")
PAD_EOF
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
if [[ "${OPRO_DEFER_SHELL_RESTART:-0}" != "1" && "${OPRO_NO_LIVE_SESSION:-0}" != "1" && -x "$BIN/opro-shell" ]]; then
  "$BIN/opro-shell" restart >/dev/null 2>&1 || true
fi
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
export OPRO_OS_RELEASE="$TMP/fake-os-release"
export OPRO_API_BASE="http://127.0.0.1:$PORT"
export OPRO_DL_BASE="http://127.0.0.1:$PORT"
export OPRO_REPO_SLUG="smahidev/opro"
export OPRO_GREETD_CONF="$TMP/etc/greetd/config.toml"

echo "[1/8] Checking update detection JSON (v2.1.3 -> v9.9.9)..."
CHECK_OUT="$("$FAKE_HOME/.local/bin/opro" update --check --json)"
python3 - "$CHECK_OUT" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["currentVersion"] == "2.1.3", d
assert d["latestVersion"] == "9.9.9", d
assert d["updateAvailable"] is True, d
assert d["releaseNotes"], d
PY

echo "[2/8] Running in-place update from mock release server..."
UPD_OUT="$(OPRO_PROGRESS_EVENTS=1 "$FAKE_HOME/.local/bin/opro" update --from-release --no-build --yes)"
grep -q "Opro updated cleanly to v9.9.9" <<<"$UPD_OUT"
grep -q "@@OPRO_PROGRESS 100 refresh" <<<"$UPD_OUT"
[[ "$(tr -d '[:space:]' < "$FAKE_HOME/.local/share/opro/VERSION")" == "9.9.9" ]]
[[ "$(tr -d '[:space:]' < "$FAKE_HOME/.config/opro/opro-preset")" == "macos" ]]
[[ "$(tr -d '[:space:]' < "$FAKE_HOME/.local/state/opro/current/theme.name")" == "opro-aurora" ]]

echo "[3/8] Confirming check now reports up to date..."
CHECK_AFTER="$("$FAKE_HOME/.local/bin/opro" update --check --json)"
python3 - "$CHECK_AFTER" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["currentVersion"] == "9.9.9", d
assert d["updateAvailable"] is False, d
PY

echo "[4/8] Confirming updates fail when configured root greeter files are stale..."
mkdir -p "$(dirname "$OPRO_GREETD_CONF")"
printf '[default_session]\ncommand = "/usr/share/opro/greeter/launch-greeter"\n' > "$OPRO_GREETD_CONF"
export OPRO_GREETER_DEST="$TMP/greeter"
set +e
VERIFY_OUT="$("$FAKE_HOME/.local/bin/opro" update --from-release --force --no-build --yes 2>&1)"
VERIFY_RC=$?
set -e
[[ $VERIFY_RC -ne 0 ]] || { echo "FAIL: stale root greeter files should fail opro update"; exit 1; }
grep -q "root-owned login screen files did not update" <<<"$VERIFY_OUT" || {
  echo "FAIL: missing stale greeter failure: $VERIFY_OUT"
  exit 1
}
rm -f "$OPRO_GREETD_CONF"

echo "[5/8] Confirming tampered SHA256SUMS is rejected..."
printf '0000000000000000000000000000000000000000000000000000000000000000  opro-9.9.9.tar.gz\n' > "$REL_ROOT/SHA256SUMS"
set +e
BAD_OUT="$("$FAKE_HOME/.local/bin/opro" update --from-release --force --no-build --yes 2>&1)"
BAD_RC=$?
set -e
[[ $BAD_RC -ne 0 ]] || { echo "FAIL: tampered archive should fail!"; exit 1; }
grep -qi "checksum" <<<"$BAD_OUT" || { echo "FAIL: missing checksum error: $BAD_OUT"; exit 1; }

echo "[6/8] Testing opro-updates --gui-stream PTY password prompt & progress..."
MOCK_BIN="$TMP/mock-bin"
ARCH_OS="$TMP/arch-os-release"
mkdir -p "$MOCK_BIN"
printf 'ID=arch\nPRETTY_NAME="Arch Linux Test"\n' > "$ARCH_OS"
cat > "$MOCK_BIN/pacman" <<'MOCK_PACMAN'
#!/bin/bash
exit 0
MOCK_PACMAN
cat > "$MOCK_BIN/sudo" <<'MOCK_SUDO'
#!/bin/bash
printf '[sudo] password for test: '
IFS= read -r pw
if [[ "$pw" != "secret123" ]]; then
  echo "Sorry, try again."
  exit 1
fi
printf 'SUDO_ARGS:%s\n' "$*"
echo "Creating system snapshot..."
echo "Synchronizing package databases..."
echo "Starting full system upgrade..."
echo "Verifying boot image..."
MOCK_SUDO
chmod +x "$MOCK_BIN/pacman" "$MOCK_BIN/sudo"
GUI_OUT="$(printf 'secret123\n' | env OPRO_OS_RELEASE="$ARCH_OS" OPRO_UPDATES_PATH="$MOCK_BIN" XDG_CACHE_HOME="$FAKE_HOME/.cache" \
  python3 "$REPO_DIR/bin/opro-updates" --run-system --gui-stream)"
grep -q "SUDO_ARGS:pacman -Syu --noconfirm" <<<"$GUI_OUT" || { echo "FAIL: missing SUDO_ARGS:pacman -Syu --noconfirm: $GUI_OUT"; exit 1; }
grep -q "@@OPRO_AUTH_PROMPT" <<<"$GUI_OUT" || { echo "FAIL: missing @@OPRO_AUTH_PROMPT: $GUI_OUT"; exit 1; }
grep -q "@@OPRO_PROGRESS 100 done" <<<"$GUI_OUT" || { echo "FAIL: missing @@OPRO_PROGRESS 100 done: $GUI_OUT"; exit 1; }
if grep -q "secret123" <<<"$GUI_OUT"; then
  echo "FAIL: password leaked into stdout!"
  exit 1
fi
python3 - "$FAKE_HOME/.cache/opro/update-progress.json" <<'PROG_EOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["running"] is False and d["phase"] == "done" and d["percent"] == 100, d
PROG_EOF

# Verify --gui-stream invokes yay non-interactively and still handles PTY sudo prompts without leaking passwords.
MOCK_YAY_BIN="$TMP/mock-yay-bin"
mkdir -p "$MOCK_YAY_BIN"
cp "$MOCK_BIN/sudo" "$MOCK_YAY_BIN/sudo"
cat > "$MOCK_YAY_BIN/yay" <<'MOCK_YAY'
#!/bin/bash
printf 'YAY_ARGS:%s\n' "$*"
[[ " $* " == *" --noconfirm "* ]] || { echo "FAIL: missing --noconfirm"; exit 2; }
[[ " $* " == *" --answerdiff None "* ]] || { echo "FAIL: missing --answerdiff None"; exit 2; }
[[ " $* " == *" --answerclean None "* ]] || { echo "FAIL: missing --answerclean None"; exit 2; }
[[ " $* " == *" --answeredit None "* ]] || { echo "FAIL: missing --answeredit None"; exit 2; }
[[ " $* " == *" --answerupgrade None "* ]] || { echo "FAIL: missing --answerupgrade None"; exit 2; }
exec sudo -v
MOCK_YAY
chmod +x "$MOCK_YAY_BIN/yay"
YAY_GUI_OUT="$(printf 'secret123\n' | env OPRO_OS_RELEASE="$ARCH_OS" OPRO_UPDATES_PATH="$MOCK_YAY_BIN" XDG_CACHE_HOME="$FAKE_HOME/.cache" \
  python3 "$REPO_DIR/bin/opro-updates" --run-system --gui-stream)"
grep -q "YAY_ARGS:.*--noconfirm" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing --noconfirm: $YAY_GUI_OUT"; exit 1; }
grep -q "YAY_ARGS:.*--answerdiff None" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing --answerdiff None: $YAY_GUI_OUT"; exit 1; }
grep -q "YAY_ARGS:.*--answerclean None" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing --answerclean None: $YAY_GUI_OUT"; exit 1; }
grep -q "YAY_ARGS:.*--answeredit None" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing --answeredit None: $YAY_GUI_OUT"; exit 1; }
grep -q "YAY_ARGS:.*--answerupgrade None" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing --answerupgrade None: $YAY_GUI_OUT"; exit 1; }
grep -q "@@OPRO_AUTH_PROMPT" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing @@OPRO_AUTH_PROMPT: $YAY_GUI_OUT"; exit 1; }
grep -q "@@OPRO_PROGRESS 100 done" <<<"$YAY_GUI_OUT" || { echo "FAIL: yay missing @@OPRO_PROGRESS 100 done: $YAY_GUI_OUT"; exit 1; }
if grep -q "secret123" <<<"$YAY_GUI_OUT"; then
  echo "FAIL: password leaked into yay stdout!"
  exit 1
fi

# Verify Omarchy pacman guard bypass runs pacman with OMARCHY_ALLOW_DIRECT_PACMAN=1 followed by yay -Sua.
GUARD_GUI_OUT="$(printf 'secret123\nsecret123\n' | env OPRO_OS_RELEASE="$ARCH_OS" OPRO_UPDATES_PATH="$MOCK_YAY_BIN" OPRO_OMARCHY_PACMAN_GUARD=1 XDG_CACHE_HOME="$FAKE_HOME/.cache" \
  python3 "$REPO_DIR/bin/opro-updates" --run-system --gui-stream)"
grep -q "SUDO_ARGS:env OMARCHY_ALLOW_DIRECT_PACMAN=1 pacman -Syu --noconfirm" <<<"$GUARD_GUI_OUT" || { echo "FAIL: missing Omarchy guard bypass: $GUARD_GUI_OUT"; exit 1; }
grep -q "YAY_ARGS:-Sua --noconfirm --answerdiff None --answerclean None --answeredit None --answerupgrade None" <<<"$GUARD_GUI_OUT" || { echo "FAIL: missing yay -Sua non-interactive args: $GUARD_GUI_OUT"; exit 1; }
grep -q "@@OPRO_AUTH_PROMPT" <<<"$GUARD_GUI_OUT" || { echo "FAIL: guard missing @@OPRO_AUTH_PROMPT: $GUARD_GUI_OUT"; exit 1; }
grep -q "@@OPRO_PROGRESS 100 done" <<<"$GUARD_GUI_OUT" || { echo "FAIL: guard missing @@OPRO_PROGRESS 100 done: $GUARD_GUI_OUT"; exit 1; }
if grep -q "secret123" <<<"$GUARD_GUI_OUT"; then
  echo "FAIL: password leaked into guard stdout!"
  exit 1
fi

echo "[7/8] Confirming local-repo update handles pull.rebase=true with unstaged edits..."
GIT_REMOTE="$TMP/origin.git"
DIRTY_REPO="$TMP/dirty-repo"
git init --bare "$GIT_REMOTE" >/dev/null
git clone "$GIT_REMOTE" "$DIRTY_REPO" >/dev/null 2>&1
git -C "$DIRTY_REPO" config user.email "test@example.com"
git -C "$DIRTY_REPO" config user.name "Test User"
printf '#!/usr/bin/env bash\nexit 0\n' > "$DIRTY_REPO/install.sh"
chmod +x "$DIRTY_REPO/install.sh"
printf 'tracked\n' > "$DIRTY_REPO/notes.txt"
git -C "$DIRTY_REPO" add install.sh notes.txt
git -C "$DIRTY_REPO" commit -m "init" >/dev/null
git -C "$DIRTY_REPO" push -u origin HEAD:master >/dev/null 2>&1
git -C "$DIRTY_REPO" config pull.rebase true
printf 'local edit\n' >> "$DIRTY_REPO/notes.txt"
set +e
REBASE_OUT="$(OPRO_GREETD_CONF="$TMP/no-greetd.toml" "$FAKE_HOME/.local/bin/opro" update --repo "$DIRTY_REPO" --no-build --yes 2>&1)"
REBASE_RC=$?
set -e
[[ $REBASE_RC -eq 0 ]] || { echo "FAIL: pull.rebase=true with unstaged edit failed (rc=$REBASE_RC): $REBASE_OUT"; exit 1; }
grep -q "notes.txt" <<<"$(git -C "$DIRTY_REPO" status -s)" || { echo "FAIL: local edit was lost during update"; exit 1; }

echo "[8/8] Testing detached shell restart, restart signals, and deferred single restart..."
# 8a. Isolated opro-shell lifecycle with a mock qs that kills its child on SIGTERM.
mkdir -p "$TMP/shell-bin/state" "$TEST_SHELL_DIR"
: > "$TEST_SHELL_DIR/shell.qml"
cat > "$TMP/shell-bin/qs" <<'MOCK_QS'
#!/usr/bin/env bash
state_dir="$(dirname "$0")/state"
mkdir -p "$state_dir"
echo "$$" >> "$state_dir/pids"
ps -o sid= -p "$$" | tr -d '[:space:]' > "$state_dir/sid.$$"
child_pid=""
cleanup_qs() {
  if [[ -n "$child_pid" ]]; then
    kill -TERM "$child_pid" >/dev/null 2>&1 || true
  fi
  exit 0
}
trigger_restart() {
  OPRO_NO_LIVE_SESSION=0 OPRO_SHELL_DIR="$OPRO_SHELL_DIR" PATH="$(dirname "$0"):$PATH" "$OPRO_SHELL_BIN" restart &
  child_pid=$!
}
trap cleanup_qs TERM INT
trap trigger_restart USR1
while true; do
  sleep 0.1
done
MOCK_QS
chmod +x "$TMP/shell-bin/qs"

wait_for_pids_count() {
  local want="$1" _i
  for _i in $(seq 1 60); do
    local cnt=0
    [[ -f "$TMP/shell-bin/state/pids" ]] && cnt="$(wc -l < "$TMP/shell-bin/state/pids" | tr -d '[:space:]')"
    [[ "$cnt" -ge "$want" ]] && return 0
    sleep 0.1
  done
  return 1
}

OPRO_NO_LIVE_SESSION=0 OPRO_SHELL_DIR="$TEST_SHELL_DIR" OPRO_SHELL_BIN="$REPO_DIR/bin/opro-shell" \
  PATH="$TMP/shell-bin:$PATH" "$REPO_DIR/bin/opro-shell" start
wait_for_pids_count 1 || { echo "FAIL: mock qs #1 did not start"; exit 1; }
PID1="$(sed -n '1p' "$TMP/shell-bin/state/pids")"
SID1="$(cat "$TMP/shell-bin/state/sid.${PID1}")"
[[ "$SID1" == "$PID1" ]] || { echo "FAIL: mock qs #1 not session leader (pid=$PID1 sid=$SID1)"; exit 1; }

# Simulate old BarWidget.qml invoking `opro-shell restart` directly as a child of qs.
kill -USR1 "$PID1"
wait_for_pids_count 2 || { echo "FAIL: auto-detached restart from inside qs did not launch mock qs #2"; exit 1; }
PID2="$(sed -n '2p' "$TMP/shell-bin/state/pids")"
SID2="$(cat "$TMP/shell-bin/state/sid.${PID2}")"
[[ "$PID2" != "$PID1" ]] || { echo "FAIL: mock qs PID did not change"; exit 1; }
[[ "$SID2" == "$PID2" ]] || { echo "FAIL: mock qs #2 not session leader (pid=$PID2 sid=$SID2)"; exit 1; }
sleep 0.2
! kill -0 "$PID1" >/dev/null 2>&1 || { echo "FAIL: mock qs #1 still alive after restart"; exit 1; }
kill -0 "$PID2" >/dev/null 2>&1 || { echo "FAIL: mock qs #2 died after restart"; exit 1; }
STATUS2="$(OPRO_SHELL_DIR="$TEST_SHELL_DIR" "$REPO_DIR/bin/opro-shell" status)"
grep -q "^running " <<<"$STATUS2" || { echo "FAIL: expected running status, got: $STATUS2"; exit 1; }

OPRO_NO_LIVE_SESSION=0 OPRO_SHELL_DIR="$TEST_SHELL_DIR" OPRO_SHELL_BIN="$REPO_DIR/bin/opro-shell" \
  PATH="$TMP/shell-bin:$PATH" "$REPO_DIR/bin/opro-shell" restart --detached
wait_for_pids_count 3 || { echo "FAIL: restart --detached did not launch mock qs #3"; exit 1; }
PID3="$(sed -n '3p' "$TMP/shell-bin/state/pids")"
SID3="$(cat "$TMP/shell-bin/state/sid.${PID3}")"
[[ "$PID3" != "$PID2" && "$SID3" == "$PID3" ]] || { echo "FAIL: mock qs #3 invalid (pid=$PID3 sid=$SID3 prev=$PID2)"; exit 1; }
sleep 0.2
! kill -0 "$PID2" >/dev/null 2>&1 || { echo "FAIL: mock qs #2 still alive after --detached"; exit 1; }
kill -0 "$PID3" >/dev/null 2>&1 || { echo "FAIL: mock qs #3 died after --detached"; exit 1; }

OPRO_SHELL_DIR="$TEST_SHELL_DIR" "$REPO_DIR/bin/opro-shell" stop
for _i in $(seq 1 30); do
  kill -0 "$PID3" >/dev/null 2>&1 || break
  sleep 0.1
done
! kill -0 "$PID3" >/dev/null 2>&1 || { echo "FAIL: mock qs #3 did not stop"; exit 1; }
STATUS_STOP="$(OPRO_SHELL_DIR="$TEST_SHELL_DIR" "$REPO_DIR/bin/opro-shell" status)"
grep -q "^stopped " <<<"$STATUS_STOP" || { echo "FAIL: expected stopped status, got: $STATUS_STOP"; exit 1; }

# 8b. opro-updates emits @@OPRO_SHELL_RESTART_NEEDED for release and local-repo success only.
MOCK_UP_HOME="$TMP/mock-up-home"
mkdir -p "$MOCK_UP_HOME/.local/bin" "$MOCK_UP_HOME/.cache"
run_mock_opro_update() {
  local msg="$1"
  cat > "$MOCK_UP_HOME/.local/bin/opro" <<MOCK_OPRO
#!/usr/bin/env bash
echo "$msg"
MOCK_OPRO
  chmod +x "$MOCK_UP_HOME/.local/bin/opro"
  env HOME="$MOCK_UP_HOME" XDG_CACHE_HOME="$MOCK_UP_HOME/.cache" OPRO_OS_RELEASE="$ARCH_OS" \
    python3 "$REPO_DIR/bin/opro-updates" --run-opro --gui-stream
}
UP_REL_OUT="$(run_mock_opro_update "Opro updated cleanly to v9.9.9 in 1s!")"
grep -q "^@@OPRO_SHELL_RESTART_NEEDED$" <<<"$UP_REL_OUT" || { echo "FAIL: release output missing restart event: $UP_REL_OUT"; exit 1; }
UP_LOCAL_OUT="$(run_mock_opro_update "Opro installed successfully in 2s!")"
grep -q "^@@OPRO_SHELL_RESTART_NEEDED$" <<<"$UP_LOCAL_OUT" || { echo "FAIL: local output missing restart event: $UP_LOCAL_OUT"; exit 1; }
UP_NOOP_OUT="$(run_mock_opro_update "Opro is already up to date (v9.9.9).")"
if grep -q "^@@OPRO_SHELL_RESTART_NEEDED$" <<<"$UP_NOOP_OUT"; then
  echo "FAIL: up-to-date output should not emit restart event: $UP_NOOP_OUT"
  exit 1
fi

# 8c. bin/opro release update respects OPRO_DEFER_SHELL_RESTART and restarts only once otherwise.
(cd "$REL_ROOT" && sha256sum opro-9.9.9.tar.gz > SHA256SUMS)
printf 'standalone\n' > "$FAKE_HOME/.local/share/opro/mode"
RESTART_LOG="$TMP/shell-restart.log"
: > "$RESTART_LOG"
cat > "$FAKE_HOME/.local/bin/opro-shell" <<MOCK_SHELL
#!/usr/bin/env bash
echo "\$*" >> "$RESTART_LOG"
MOCK_SHELL
chmod +x "$FAKE_HOME/.local/bin/opro-shell"
env OPRO_DEFER_SHELL_RESTART=1 OPRO_NO_LIVE_SESSION=0 HYPRLAND_INSTANCE_SIGNATURE=test-sig \
  "$FAKE_HOME/.local/bin/opro" update --from-release --force --no-build --yes >/dev/null
[[ "$(wc -l < "$RESTART_LOG" | tr -d '[:space:]')" == "0" ]] || { echo "FAIL: deferred release update restarted shell: $(cat "$RESTART_LOG")"; exit 1; }
env OPRO_DEFER_SHELL_RESTART=0 OPRO_NO_LIVE_SESSION=0 HYPRLAND_INSTANCE_SIGNATURE=test-sig \
  "$FAKE_HOME/.local/bin/opro" update --from-release --force --no-build --yes >/dev/null
[[ "$(wc -l < "$RESTART_LOG" | tr -d '[:space:]')" == "1" ]] || { echo "FAIL: expected exactly 1 shell restart, got: $(cat "$RESTART_LOG")"; exit 1; }
[[ "$(cat "$RESTART_LOG")" == "restart" ]] || { echo "FAIL: unexpected restart args: $(cat "$RESTART_LOG")"; exit 1; }

# 8d. Static guards for atomic sync, deferred restart, and detached BarWidget restart.
grep -q 'OPRO_DEFER_SHELL_RESTART' "$REPO_DIR/install.sh" || { echo "FAIL: install.sh missing OPRO_DEFER_SHELL_RESTART guard"; exit 1; }
grep -q 'atomic_sync_dir "$plugin" "$target"' "$REPO_DIR/install.sh" || { echo "FAIL: install.sh plugins not using atomic_sync_dir"; exit 1; }
grep -q 'atomic_sync_dir "$REPO_DIR/shell" "$LOCAL_SHARE/shell"' "$REPO_DIR/install.sh" || { echo "FAIL: install.sh shell not using atomic_sync_dir"; exit 1; }
grep -q 'setsid -f' "$REPO_DIR/plugins/opro.updates/BarWidget.qml" || { echo "FAIL: BarWidget.qml missing setsid detached restart"; exit 1; }
grep -q -- '--detached' "$REPO_DIR/plugins/opro.updates/BarWidget.qml" || { echo "FAIL: BarWidget.qml missing --detached fallback"; exit 1; }

echo "PASS: Opro self-updater checks, atomically swaps bin/opro, detects stale greeter files, verifies SHA-256, handles GUI PTY auth without leaking password, handles pull.rebase=true, tests detached shell restarts and deferred single restart, and rejects tampered downloads."
