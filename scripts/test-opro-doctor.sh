#!/usr/bin/env bash
# Hermetic regression checks for `opro doctor`'s standalone desktop integration audit.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d /tmp/opro-doctor-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

FAKE_HOME="$TMP/home"
MOCK_BIN="$TMP/bin"
BASE_BIN="$TMP/base-bin"
PORTALS_DIR="$TMP/portals"
LIBEXEC_DIR="$TMP/libexec"
POLKIT_DIR="$TMP/polkit"
BT_SYSFS="$TMP/bluetooth"
SYSTEMD_RUN="$TMP/systemd-run"
DESKTOP_DIR="$TMP/applications"

mkdir -p "$FAKE_HOME" "$MOCK_BIN" "$BASE_BIN" "$PORTALS_DIR" "$LIBEXEC_DIR" "$POLKIT_DIR" "$BT_SYSFS/hci0" "$SYSTEMD_RUN" "$DESKTOP_DIR"

# Build a minimal utility PATH so host desktop binaries cannot leak into missing-binary tests.
for util in bash sh env jq grep awk sed tr dirname basename head tail cat sort cut wc mkdir mktemp rm mv cp ln chmod install touch readlink find ls id python3 sha256sum date; do
  if p="$(command -v "$util" 2>/dev/null)"; then
    ln -sf "$p" "$BASE_BIN/$util"
  fi
done

make_stub() {
  local dir="$1" name="$2" body="${3:-exit 0}"
  cat > "$dir/$name" <<EOF
#!/usr/bin/env bash
$body
EOF
  chmod +x "$dir/$name"
}

# Install Opro once into FAKE_HOME using --no-build --yes.
HOME="$FAKE_HOME" \
  XDG_CONFIG_HOME="$FAKE_HOME/.config" \
  XDG_DATA_HOME="$FAKE_HOME/.local/share" \
  XDG_STATE_HOME="$FAKE_HOME/.local/state" \
  XDG_CACHE_HOME="$FAKE_HOME/.cache" \
  OPRO_NO_LIVE_SESSION=1 \
  OPRO_PRESET_NO_RELOAD=1 \
  OPRO_THEME_NO_APPLY=1 \
  OPRO_SKIP_SYSTEM_SESSION=1 \
  OPRO_SKIP_FONT_DOWNLOAD=1 \
  OPRO_SKIP_QUICKSHELL_APPIMAGE=1 \
  bash "$REPO_DIR/install.sh" --no-build --yes >/dev/null

# Prepare healthy fixture files and stub binaries.
touch "$PORTALS_DIR/hyprland.portal" "$PORTALS_DIR/gtk.portal"
make_stub "$LIBEXEC_DIR" xdg-desktop-portal "exit 0"
make_stub "$POLKIT_DIR" hyprpolkitagent "exit 0"
cat > "$DESKTOP_DIR/firefox.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Firefox
Exec=firefox %u
EOF
cat > "$DESKTOP_DIR/nautilus.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Files
Exec=nautilus %U
EOF
cat > "$DESKTOP_DIR/editor.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Editor
Exec=editor %F
EOF

for bin in pkexec pipewire wireplumber wpctl nmcli bluetoothctl firefox foot xdg-open; do
  make_stub "$MOCK_BIN" "$bin" "exit 0"
done

make_stub "$MOCK_BIN" systemctl '
if [[ "${1:-}" == "--user" ]]; then
  shift
  case "${1:-}" in
    show-environment) exit 0 ;;
    is-active) exit 0 ;;
  esac
else
  case "${1:-}" in
    is-active) exit 0 ;;
  esac
fi
exit 0
'
make_stub "$MOCK_BIN" xdg-settings '
if [[ "${1:-}" == "get" && "${2:-}" == "default-web-browser" ]]; then
  echo "firefox.desktop"
  exit 0
fi
exit 1
'
make_stub "$MOCK_BIN" xdg-mime '
if [[ "${1:-}" == "query" && "${2:-}" == "default" ]]; then
  case "${3:-}" in
    x-scheme-handler/http|x-scheme-handler/https) echo "firefox.desktop" ;;
    inode/directory) echo "nautilus.desktop" ;;
    text/plain) echo "editor.desktop" ;;
  esac
  exit 0
fi
exit 1
'

run_doctor() {
  local extra_path="$1"
  local polkit_paths="$2"
  local mode="${3:-standalone}"
  env -i \
    HOME="$FAKE_HOME" \
    XDG_CONFIG_HOME="$FAKE_HOME/.config" \
    XDG_DATA_HOME="$FAKE_HOME/.local/share" \
    XDG_DATA_DIRS="$TMP" \
    XDG_STATE_HOME="$FAKE_HOME/.local/state" \
    XDG_CACHE_HOME="$FAKE_HOME/.cache" \
    WAYLAND_DISPLAY="wayland-1" \
    PATH="$FAKE_HOME/.local/bin:$extra_path:$BASE_BIN" \
    OPRO_MODE="$mode" \
    OPRO_PORTALS_DIR="$PORTALS_DIR" \
    OPRO_PORTAL_LIBEXEC_DIRS="$LIBEXEC_DIR" \
    OPRO_POLKIT_AGENT_PATHS="$polkit_paths" \
    OPRO_BLUETOOTH_SYSFS="$BT_SYSFS" \
    OPRO_SYSTEMD_RUN_DIR="$SYSTEMD_RUN" \
    OPRO_DESKTOP_DIRS="$DESKTOP_DIR" \
    OPRO_GREETD_CONF="$TMP/no-greetd.toml" \
    OPRO_SYSTEM_VERSION_FILE="${OPRO_SYSTEM_VERSION_FILE:-$TMP/no-sys-version}" \
    bash "$FAKE_HOME/.local/bin/opro" doctor
}

extract_integration() {
  awk '/^--- Desktop integration ---$/{flag=1} /^--- Theme validation ---$/{flag=0} flag'
}

echo "[1/4] Healthy live standalone desktop..."
OUT_HEALTHY="$(run_doctor "$MOCK_BIN" "$POLKIT_DIR/hyprpolkitagent")"
INT_HEALTHY="$(printf '%s\n' "$OUT_HEALTHY" | extract_integration)"
[[ -n "$INT_HEALTHY" ]] || fail "missing Desktop integration section"
! grep -q '^\[WARN\]' <<<"$INT_HEALTHY" || fail "unexpected [WARN] in healthy integration section:\n$INT_HEALTHY"
! grep -q '^\[FAIL\]' <<<"$INT_HEALTHY" || fail "unexpected [FAIL] in healthy integration section:\n$INT_HEALTHY"
grep -q '\[OK\]   pkexec available' <<<"$INT_HEALTHY" || fail "missing pkexec OK"
grep -q '\[OK\]   Polkit agent: opro.polkit (built-in' <<<"$INT_HEALTHY" || fail "missing opro.polkit OK"
grep -q '\[OK\]   user service xdg-desktop-portal-hyprland.service is active' <<<"$INT_HEALTHY" || fail "missing live portal OK"
grep -q '\[OK\]   PipeWire and WirePlumber user services active' <<<"$INT_HEALTHY" || fail "missing live audio OK"
grep -q '\[OK\]   NetworkManager.service is active' <<<"$INT_HEALTHY" || fail "missing NetworkManager OK"
grep -q '\[OK\]   Bluetooth service active (bluetoothctl)' <<<"$INT_HEALTHY" || fail "missing Bluetooth OK"
grep -q '\[OK\]   default browser: firefox.desktop' <<<"$INT_HEALTHY" || fail "missing browser OK"
grep -q '\[OK\]   MIME x-scheme-handler/https -> firefox.desktop' <<<"$INT_HEALTHY" || fail "missing HTTPS MIME OK"
grep -q '\[OK\]   MIME text/plain -> editor.desktop' <<<"$INT_HEALTHY" || fail "missing text/plain MIME OK"
grep -qE '^Summary: [0-9]+ passed, [0-9]+ warnings, 0 failed, 0 needs repair$' <<<"$OUT_HEALTHY" || fail "unexpected summary:\n$OUT_HEALTHY"

echo "[2/4] Degraded standalone desktop (advisory warnings, exit 0)..."
BAD_BIN="$TMP/bad-bin"
mkdir -p "$BAD_BIN"
for bin in pipewire wpctl nmcli bluetoothctl foot xdg-open; do
  make_stub "$BAD_BIN" "$bin" "exit 0"
done
make_stub "$BAD_BIN" systemctl '
if [[ "${1:-}" == "--user" ]]; then
  shift
  [[ "${1:-}" == "show-environment" ]] && exit 0
  exit 3
fi
exit 3
'
make_stub "$BAD_BIN" xdg-settings 'exit 1'
make_stub "$BAD_BIN" xdg-mime '
if [[ "${1:-}" == "query" && "${2:-}" == "default" ]]; then
  case "${3:-}" in
    x-scheme-handler/https) echo "missing-browser.desktop" ;;
    inode/directory) echo "" ;;
  esac
  exit 0
fi
exit 1
'
rm -f "$PORTALS_DIR/hyprland.portal"
cp "$FAKE_HOME/.config/opro/shell.json" "$TMP/shell.json.bak"
jq '(.plugins // []) |= map(if .id == "opro.polkit" then .enabled = false else . end)' "$TMP/shell.json.bak" > "$FAKE_HOME/.config/opro/shell.json"

OUT_DEGRADED="$(run_doctor "$BAD_BIN" "")"
INT_DEGRADED="$(printf '%s\n' "$OUT_DEGRADED" | extract_integration)"
! grep -q '^\[FAIL\]' <<<"$INT_DEGRADED" || fail "integration checks must never emit [FAIL]:\n$INT_DEGRADED"
grep -q '\[WARN\] pkexec not found' <<<"$INT_DEGRADED" || fail "missing pkexec WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] no Polkit authentication agent enabled or installed' <<<"$INT_DEGRADED" || fail "missing polkit agent WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] missing xdg-desktop-portal-hyprland' <<<"$INT_DEGRADED" || fail "missing hyprland.portal WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] missing audio component(s): wireplumber' <<<"$INT_DEGRADED" || fail "missing wireplumber WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] NetworkManager.service is not active' <<<"$INT_DEGRADED" || fail "missing NetworkManager WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] Bluetooth adapter detected but bluetooth.service is inactive' <<<"$INT_DEGRADED" || fail "missing Bluetooth adapter WARN:\n$INT_DEGRADED"
grep -q "default browser 'missing-browser.desktop' not found" <<<"$INT_DEGRADED" || fail "missing broken browser WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] MIME x-scheme-handler/https -> missing-browser.desktop' <<<"$INT_DEGRADED" || fail "missing broken HTTPS MIME WARN:\n$INT_DEGRADED"
grep -q '\[WARN\] MIME inode/directory has no default handler' <<<"$INT_DEGRADED" || fail "missing inode/directory MIME WARN:\n$INT_DEGRADED"

echo "[3/4] No Bluetooth hardware (INFO, no Bluetooth WARN)..."
rm -rf "$BT_SYSFS/hci0"
OUT_NOBT="$(run_doctor "$BAD_BIN" "")"
INT_NOBT="$(printf '%s\n' "$OUT_NOBT" | extract_integration)"
grep -q '\[INFO\] Bluetooth installed (bluetooth.service inactive; no adapter detected)' <<<"$INT_NOBT" || fail "missing no-adapter Bluetooth INFO:\n$INT_NOBT"
! grep -qi '^\[WARN\].*bluetooth' <<<"$INT_NOBT" || fail "unexpected Bluetooth WARN without adapter:\n$INT_NOBT"

echo "[4/4] apps-only mode skips Desktop integration section..."
cp "$TMP/shell.json.bak" "$FAKE_HOME/.config/opro/shell.json"
OUT_APPS="$(run_doctor "$MOCK_BIN" "$POLKIT_DIR/hyprpolkitagent" "apps-only")"
! grep -q '^--- Desktop integration ---$' <<<"$OUT_APPS" || fail "apps-only mode should skip Desktop integration section"
grep -qE '^Summary: [0-9]+ passed, [0-9]+ warnings, 0 failed, 0 needs repair$' <<<"$OUT_APPS" || fail "unexpected apps-only summary:\n$OUT_APPS"

echo "[5/5] Stale system package version emits WARN without failing..."
mkdir -p "$FAKE_HOME/.local/share/opro"
printf '2.4.5\n' > "$FAKE_HOME/.local/share/opro/VERSION"
printf '2.3.5\n' > "$TMP/sys-version"
OUT_STALE="$(OPRO_SYSTEM_VERSION_FILE="$TMP/sys-version" run_doctor "$MOCK_BIN" "$POLKIT_DIR/hyprpolkitagent")"
grep -q '\[WARN\] system package version (2\.3\.5) differs from user install (2\.4\.5)' <<<"$OUT_STALE" || fail "missing stale system version WARN:\n$OUT_STALE"
grep -qE '^Summary: [0-9]+ passed, [0-9]+ warnings, 0 failed, 0 needs repair$' <<<"$OUT_STALE" || fail "stale version WARN should not fail doctor:\n$OUT_STALE"

echo "PASS: opro doctor desktop integration audit checks passed."
