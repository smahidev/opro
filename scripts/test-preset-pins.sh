#!/usr/bin/env bash
# Regression tests for opro-preset pin & idle preservation across preset switches.

set -euo pipefail
export OPRO_NO_LIVE_SESSION=1

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="$ROOT_DIR/bin/opro-preset"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

export XDG_CONFIG_HOME="$TMP_ROOT/config"
export XDG_DATA_HOME="$TMP_ROOT/share"
export OPRO_PRESET_NO_RELOAD=1
unset HYPRLAND_INSTANCE_SIGNATURE || true

mkdir -p "$XDG_DATA_HOME/opro/presets"
cp -r "$ROOT_DIR/presets/." "$XDG_DATA_HOME/opro/presets/"

SHELL_JSON="$XDG_CONFIG_HOME/opro/shell.json"

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL: $msg (expected='$expected', actual='$actual')" >&2
    exit 1
  fi
}

# 1. Fresh apply hybrid installs preset defaults
"$CLI" apply hybrid >/dev/null
assert_eq "hybrid" "$(jq -r '.bar.style' "$SHELL_JSON")" "fresh hybrid sets bar.style"
assert_eq "$(jq -c '.dock.pinned' "$ROOT_DIR/presets/hybrid/shell.json")" \
          "$(jq -c '.dock.pinned' "$SHELL_JSON")" \
          "fresh hybrid installs default dock.pinned"

# 2. Customize dock.pinned and idle, then switch hybrid -> macos
CUSTOM_PINS='["firefox","code","opro-store","custom-app"]'
CUSTOM_IDLE='{"screensaver":180,"lock":420}'
jq --argjson pinned "$CUSTOM_PINS" --argjson idle "$CUSTOM_IDLE" \
   '.dock.pinned = $pinned | .idle = $idle' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"

"$CLI" apply macos >/dev/null
assert_eq "macos" "$(jq -r '.bar.style' "$SHELL_JSON")" "switch to macos updates bar.style"
assert_eq "always" "$(jq -r '.dock.visibility' "$SHELL_JSON")" "switch to macos sets dock.visibility"
assert_eq "$CUSTOM_PINS" "$(jq -c '.dock.pinned' "$SHELL_JSON")" "hybrid -> macos preserves dock.pinned"
assert_eq "$CUSTOM_IDLE" "$(jq -c '.idle' "$SHELL_JSON")" "hybrid -> macos preserves idle"

# 3. Switch macos -> windows (dock disabled, pins still retained in shell.json)
"$CLI" apply windows >/dev/null
assert_eq "bottom" "$(jq -r '.bar.position' "$SHELL_JSON")" "switch to windows sets bar.position=bottom"
assert_eq "off" "$(jq -r '.dock.visibility' "$SHELL_JSON")" "switch to windows sets dock.visibility=off"
assert_eq "$CUSTOM_PINS" "$(jq -c '.dock.pinned' "$SHELL_JSON")" "macos -> windows preserves dock.pinned"
assert_eq "$CUSTOM_IDLE" "$(jq -c '.idle' "$SHELL_JSON")" "macos -> windows preserves idle"

# 4. Switch windows -> hybrid and verify user's pins return intact
"$CLI" apply hybrid >/dev/null
assert_eq "hybrid" "$(jq -r '.bar.style' "$SHELL_JSON")" "switch back to hybrid sets bar.style"
assert_eq "first-app" "$(jq -r '.dock.visibility' "$SHELL_JSON")" "switch back to hybrid sets dock.visibility"
assert_eq "$CUSTOM_PINS" "$(jq -c '.dock.pinned' "$SHELL_JSON")" "windows -> hybrid restores user's dock.pinned"
assert_eq "$CUSTOM_IDLE" "$(jq -c '.idle' "$SHELL_JSON")" "windows -> hybrid preserves idle"

# 5. --reset-pins resets dock.pinned back to target preset defaults while keeping idle
"$CLI" apply macos --reset-pins >/dev/null
assert_eq "$(jq -c '.dock.pinned' "$ROOT_DIR/presets/macos/shell.json")" \
          "$(jq -c '.dock.pinned' "$SHELL_JSON")" \
          "--reset-pins restores target preset default dock.pinned"
assert_eq "$CUSTOM_IDLE" "$(jq -c '.idle' "$SHELL_JSON")" "--reset-pins keeps valid idle settings"

# 6. Corrupt shell.json falls back cleanly to valid preset shell.json
printf '{broken\n' > "$SHELL_JSON"
"$CLI" apply hybrid >/dev/null
assert_eq "hybrid" "$(jq -r '.bar.style' "$SHELL_JSON")" "corrupt shell.json recovers cleanly"
assert_eq "$(jq -c '.dock.pinned' "$ROOT_DIR/presets/hybrid/shell.json")" \
          "$(jq -c '.dock.pinned' "$SHELL_JSON")" \
          "corrupt shell.json installs valid preset dock.pinned"

echo "PASS: all 6 opro-preset pin & idle preservation checks passed."
