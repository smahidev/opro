#!/usr/bin/env bash
# Isolated fake-$HOME regression tests for Opro's 3 install modes:
#   1. omarchy mode (backward compatibility)
#   2. standalone Arch mode (Hyprland .conf + opro-shell + opro-theme)
#   3. apps-only mode (KDE/GNOME/XFCE safe — zero Hyprland/Omarchy edits)

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

assert_eq() {
  local got="$1" want="$2" msg="$3"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $msg (got='$got', want='$want')" >&2
    exit 1
  fi
}

assert_file() {
  [[ -f "$1" ]] || { echo "FAIL: expected file missing: $1" >&2; exit 1; }
}

assert_not_exists() {
  [[ ! -e "$1" ]] || { echo "FAIL: expected path to not exist: $1" >&2; exit 1; }
}

echo "=== [1/5] Testing omarchy mode round-trip ==="
H1="$TMP_ROOT/omarchy-home"
mkdir -p "$H1/omarchy-root" "$H1/.config/omarchy/branding" "$H1/.config/hypr" "$H1/.config/omarchy/extensions" "$H1/.local/state/omarchy/current"
echo '{"bar":{"id":"omarchy.bar","position":"top"},"dock":{"pinned":["my-app"]}}' > "$H1/.config/omarchy/shell.json"
echo '-- user hypr' > "$H1/.config/hypr/hyprland.lua"
echo 'STOCK_ABOUT' > "$H1/.config/omarchy/branding/about.txt"
env HOME="$H1" XDG_CONFIG_HOME="$H1/.config" XDG_DATA_HOME="$H1/.local/share" XDG_STATE_HOME="$H1/.local/state" \
  OPRO_OMARCHY_ROOT="$H1/omarchy-root" OPRO_MODE=omarchy OPRO_PRESET_NO_RELOAD=1 bash "$REPO_DIR/install.sh" --mode omarchy --no-build --yes >/dev/null
assert_eq "$(jq -r '.dock.pinned[0]' "$H1/.config/omarchy/shell.json")" "my-app" "omarchy mode preserves pinned app"
assert_eq "$(ls -1 "$H1/.config/omarchy/plugins" | wc -l)" "23" "omarchy mode installs 23 plugins"
assert_eq "$(cat "$H1/.local/share/opro/mode")" "omarchy" "omarchy mode persisted"
env HOME="$H1" XDG_CONFIG_HOME="$H1/.config" XDG_DATA_HOME="$H1/.local/share" XDG_STATE_HOME="$H1/.local/state" \
  bash "$H1/.local/share/opro/uninstall.sh" --yes --restore-backup >/dev/null
assert_eq "$(jq -r '.bar.id' "$H1/.config/omarchy/shell.json")" "omarchy.bar" "omarchy uninstall restores shell.json"
assert_eq "$(cat "$H1/.config/omarchy/branding/about.txt")" "STOCK_ABOUT" "omarchy uninstall restores about.txt"

echo "=== [2/5] Testing standalone Arch mode round-trip ==="
H2="$TMP_ROOT/standalone-home"
ARCH_OS="$TMP_ROOT/arch-os-release"
printf 'ID=arch\nPRETTY_NAME="Arch Linux"\n' > "$ARCH_OS"
mkdir -p "$H2/.config/hypr"
printf '# user hyprland.conf\nmonitor=,preferred,auto,1\n' > "$H2/.config/hypr/hyprland.conf"
env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_OS_RELEASE="$ARCH_OS" OPRO_MODE=standalone OPRO_FORCE_NO_OMARCHY=1 OPRO_PRESET_NO_RELOAD=1 OPRO_THEME_NO_APPLY=1 \
  bash "$REPO_DIR/install.sh" --mode standalone --no-build --yes --preset macos --theme opro-glass-dark >/dev/null

assert_eq "$(cat "$H2/.local/share/opro/mode")" "standalone" "standalone mode persisted"
assert_file "$H2/.config/opro/shell.json"
assert_eq "$(ls -1 "$H2/.config/opro/plugins" | wc -l)" "23" "standalone installs 23 plugins"
assert_eq "$(ls -1 "$H2/.config/opro/themes" | wc -l)" "8" "standalone installs 8 flagship themes"
assert_file "$H2/.local/share/opro/shell/shell.qml"
assert_file "$H2/.local/share/opro/shell/Commons/qmldir"
assert_file "$H2/.local/share/opro/shell/Ui/qmldir"
assert_file "$H2/.config/hypr/opro.conf"
assert_file "$H2/.config/hypr/opro-colors.conf"
assert_file "$H2/.config/hypr/opro-effects.conf"
grep -q 'source = ~/.config/hypr/opro.conf' "$H2/.config/hypr/hyprland.conf" || { echo "FAIL: missing source line in hyprland.conf" >&2; exit 1; }
assert_not_exists "$H2/.config/omarchy"

# Verify standalone theme switching updates symlink, theme.name, and Hyprland border color
env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_MODE=standalone OPRO_FORCE_NO_OMARCHY=1 OPRO_THEME_NO_APPLY=1 \
  "$H2/.local/bin/opro-theme" set opro-aurora --standalone >/dev/null
assert_eq "$(cat "$H2/.local/state/opro/current/theme.name")" "opro-aurora" "opro-theme writes theme.name"
assert_file "$H2/.local/state/opro/current/theme/colors.toml"
grep -q "2ee6a6" "$H2/.config/hypr/opro-colors.conf" || { echo "FAIL: opro-colors.conf missing aurora accent" >&2; exit 1; }

assert_file "$H2/.local/bin/opro-ai-quota"
aq_json="$(env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_AI_QUOTA_PATH="" OPRO_AI_QUOTA_FAST=1 "$H2/.local/bin/opro-ai-quota" --json)"
assert_eq "$(printf '%s' "$aq_json" | jq -r '.providers | length')" "8" "opro-ai-quota reports 8 providers"

# Verify platform --json, status, and doctor pass in standalone mode
plat_json="$(env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_FORCE_NO_OMARCHY=1 "$H2/.local/bin/opro" platform --json)"
assert_eq "$(printf '%s' "$plat_json" | jq -r '.installedMode')" "standalone" "opro platform reports standalone"
env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_FORCE_NO_OMARCHY=1 "$H2/.local/bin/opro" doctor >/dev/null
status_out="$(env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_FORCE_NO_OMARCHY=1 "$H2/.local/bin/opro" status)"
printf '%s\n' "$status_out" | grep -q "mode: standalone" || { echo "FAIL: opro status missing standalone mode" >&2; exit 1; }

# Verify preset switch writes hypr-preset.conf for windows
env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  OPRO_OS_RELEASE="$ARCH_OS" OPRO_MODE=standalone OPRO_FORCE_NO_OMARCHY=1 OPRO_PRESET_NO_RELOAD=1 \
  "$H2/.local/bin/opro-preset" apply windows >/dev/null
grep -q "SUPER, UP, fullscreen, 1" "$H2/.config/hypr/opro.conf" || { echo "FAIL: windows preset not applied to opro.conf" >&2; exit 1; }

# Uninstall and verify original hyprland.conf is restored cleanly
env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_DATA_HOME="$H2/.local/share" XDG_STATE_HOME="$H2/.local/state" \
  bash "$H2/.local/share/opro/uninstall.sh" --yes --restore-backup >/dev/null
assert_not_exists "$H2/.config/hypr/opro.conf"
assert_not_exists "$H2/.config/opro/plugins"
if grep -q 'opro.conf' "$H2/.config/hypr/hyprland.conf"; then
  echo "FAIL: hyprland.conf still references opro.conf after uninstall" >&2
  exit 1
fi
grep -q 'monitor=,preferred,auto,1' "$H2/.config/hypr/hyprland.conf" || { echo "FAIL: original hyprland.conf content lost" >&2; exit 1; }

echo "=== [3/5] Testing apps-only mode round-trip ==="
H3="$TMP_ROOT/apps-only-home"
mkdir -p "$H3/.config"
env HOME="$H3" XDG_CONFIG_HOME="$H3/.config" XDG_DATA_HOME="$H3/.local/share" XDG_STATE_HOME="$H3/.local/state" \
  OPRO_MODE=apps-only OPRO_FORCE_NO_OMARCHY=1 OPRO_THEME_NO_APPLY=1 \
  bash "$REPO_DIR/install.sh" --mode apps-only --no-build --yes --theme opro-sunset >/dev/null

assert_eq "$(cat "$H3/.local/share/opro/mode")" "apps-only" "apps-only mode persisted"
assert_not_exists "$H3/.config/omarchy"
assert_not_exists "$H3/.config/opro/shell.json"
assert_not_exists "$H3/.config/opro/plugins"
assert_eq "$(cat "$H3/.local/state/opro/current/theme.name")" "opro-sunset" "apps-only sets opro-sunset theme"
env HOME="$H3" XDG_CONFIG_HOME="$H3/.config" XDG_DATA_HOME="$H3/.local/share" XDG_STATE_HOME="$H3/.local/state" \
  OPRO_FORCE_NO_OMARCHY=1 "$H3/.local/bin/opro" doctor >/dev/null
env HOME="$H3" XDG_CONFIG_HOME="$H3/.config" XDG_DATA_HOME="$H3/.local/share" XDG_STATE_HOME="$H3/.local/state" \
  bash "$H3/.local/share/opro/uninstall.sh" --yes >/dev/null
assert_not_exists "$H3/.local/bin/opro"

echo "=== [4/5] Testing prebuilt (zero-compile) bundle install ==="
H4="$TMP_ROOT/prebuilt-home"
BUNDLE="$TMP_ROOT/bundle"
mkdir -p "$H4" "$BUNDLE/usr/bin" "$BUNDLE/usr/share/applications"
for app in opro-settings opro-installer; do
  printf '#!/bin/sh\necho stub-%s\n' "$app" > "$BUNDLE/usr/bin/$app"
  chmod +x "$BUNDLE/usr/bin/$app"
  printf '[Desktop Entry]\nName=%s\n' "$app" > "$BUNDLE/usr/share/applications/$app.desktop"
done
env HOME="$H4" XDG_CONFIG_HOME="$H4/.config" XDG_DATA_HOME="$H4/.local/share" XDG_STATE_HOME="$H4/.local/state" \
  OPRO_MODE=apps-only OPRO_FORCE_NO_OMARCHY=1 OPRO_THEME_NO_APPLY=1 \
  bash "$REPO_DIR/install.sh" --mode apps-only --prebuilt "$BUNDLE" --yes >/dev/null
assert_eq "$("$H4/.local/bin/opro-settings")" "stub-opro-settings" "prebuilt installs opro-settings binary"
assert_file "$H4/.local/bin/opro-installer"
assert_file "$H4/.local/share/applications/opro-installer.desktop"
env HOME="$H4" XDG_CONFIG_HOME="$H4/.config" XDG_DATA_HOME="$H4/.local/share" XDG_STATE_HOME="$H4/.local/state" \
  bash "$H4/.local/share/opro/uninstall.sh" --yes >/dev/null
assert_not_exists "$H4/.local/bin/opro-installer"
assert_not_exists "$H4/.local/bin/opro-settings"

echo "=== [5/5] Testing multi-distro detection & apps-only coercion (Fedora & Ubuntu) ==="
FED_OS="$TMP_ROOT/fedora-os-release"
UBU_OS="$TMP_ROOT/ubuntu-os-release"
printf 'ID=fedora\nPRETTY_NAME="Fedora Linux 42"\n' > "$FED_OS"
printf 'ID=ubuntu\nID_LIKE=debian\nPRETTY_NAME="Ubuntu 24.04 LTS"\n' > "$UBU_OS"

(
  # shellcheck source=../lib/opro-platform.sh
  source "$REPO_DIR/lib/opro-platform.sh"
  export OPRO_FORCE_NO_OMARCHY=1 OPRO_MODE=auto
  export OPRO_OS_RELEASE="$FED_OS"
  assert_eq "$(opro_detect_distro)" "fedora" "detects fedora"
  assert_eq "$(opro_detect_mode auto)" "apps-only" "fedora defaults to apps-only"
  opro_packages fedora apps-only | grep -q "qt6-qtbase-devel" || { echo "FAIL: missing qt6-qtbase-devel for fedora" >&2; exit 1; }

  export OPRO_OS_RELEASE="$UBU_OS"
  assert_eq "$(opro_detect_distro)" "debian" "detects ubuntu as debian family"
  assert_eq "$(opro_detect_mode auto)" "apps-only" "ubuntu defaults to apps-only"
  opro_packages debian apps-only | grep -q "qt6-base-dev" || { echo "FAIL: missing qt6-base-dev for debian" >&2; exit 1; }

  # Minimal TTY Vanilla Arch auto-detects standalone; Arch KDE without Hyprland stays apps-only.
  NO_HYPR_BIN="$TMP_ROOT/no-hypr-bin"
  mkdir -p "$NO_HYPR_BIN"
  ln -sf "$(command -v awk)" "$NO_HYPR_BIN/awk"
  ln -sf "$(command -v tr)" "$NO_HYPR_BIN/tr"
  export OPRO_OS_RELEASE="$ARCH_OS" HOME="$TMP_ROOT/empty-arch-home" XDG_DATA_HOME="$TMP_ROOT/empty-arch-home/.local/share"
  export XDG_CURRENT_DESKTOP="" WAYLAND_DISPLAY="" DISPLAY="" HYPRLAND_INSTANCE_SIGNATURE=""
  assert_eq "$(PATH="$NO_HYPR_BIN" opro_detect_mode auto)" "standalone" "minimal TTY vanilla arch defaults to standalone"
  export XDG_CURRENT_DESKTOP="KDE"
  assert_eq "$(PATH="$NO_HYPR_BIN" opro_detect_mode auto)" "apps-only" "arch KDE without hyprland defaults to apps-only"
)

H5="$TMP_ROOT/fedora-home"
mkdir -p "$H5/.config"
env HOME="$H5" XDG_CONFIG_HOME="$H5/.config" XDG_DATA_HOME="$H5/.local/share" XDG_STATE_HOME="$H5/.local/state" \
  OPRO_OS_RELEASE="$FED_OS" OPRO_FORCE_NO_OMARCHY=1 OPRO_THEME_NO_APPLY=1 \
  bash "$REPO_DIR/install.sh" --mode standalone --no-build --yes >/dev/null
assert_eq "$(cat "$H5/.local/share/opro/mode")" "apps-only" "fedora coerces standalone to apps-only"
assert_not_exists "$H5/.config/opro/plugins"
env HOME="$H5" XDG_CONFIG_HOME="$H5/.config" XDG_DATA_HOME="$H5/.local/share" XDG_STATE_HOME="$H5/.local/state" \
  bash "$H5/.local/share/opro/uninstall.sh" --yes >/dev/null
assert_not_exists "$H5/.local/bin/opro"

echo "PASS: all Opro install modes (omarchy, standalone, apps-only, prebuilt, multi-distro) passed round-trip checks."
