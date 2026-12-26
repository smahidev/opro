#!/bin/bash
# Non-destructive, interactive or scriptable installer for omarchy-pro.
# Strictly writes to ~/.config/ and ~/.local/ — NEVER modifies /usr/share/omarchy/.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
LOCAL_BIN="${HOME}/.local/bin"
LOCAL_SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-pro"

PRESET=""
THEME=""
BUILD_APP=true
ASSUME_YES=false
LAUNCH_WELCOME=false

usage() {
  cat <<USAGE
Usage: ./install.sh [options]

Options:
  --preset <hybrid|macos|windows>   Desktop layout preset (default: hybrid)
  --theme <slug>                    Initial theme slug (default: pro-glass-dark)
  --no-build                        Skip building/installing standalone prosettings app
  --welcome                         Launch the 3-step Welcome Wizard after install
  --yes                             Do not prompt for confirmation
  -h, --help                        Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --preset) PRESET="${2:?--preset needs a value}"; shift 2 ;;
    --theme) THEME="${2:?--theme needs a value}"; shift 2 ;;
    --no-build) BUILD_APP=false; shift ;;
    --welcome) LAUNCH_WELCOME=true; shift ;;
    --yes|-y) ASSUME_YES=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown option '$1'" >&2; usage >&2; exit 1 ;;
  esac
done

# Interactive guided setup when run directly in a terminal without flags.
if [[ "$ASSUME_YES" != true && -t 0 && -z "$PRESET" && -z "$THEME" ]]; then
  echo "=== omarchy-pro setup ==="
  echo "Choose your desktop layout preset:"
  echo "  1) Hybrid      (top glassy bar + auto-hide dock + Win/Mac shortcuts)"
  echo "  2) macOS       (top glassy bar + always-visible dock)"
  echo "  3) Windows 11  (unified bottom taskbar + Start menu + bottom-right clock)"
  read -r -p "Preset [1-3, default 1]: " pchoice
  case "${pchoice:-1}" in
    2) PRESET="macos" ;;
    3) PRESET="windows" ;;
    *) PRESET="hybrid" ;;
  esac

  echo
  echo "Choose your starting theme:"
  echo "  1) pro-glass-dark     (Frosted Glass Dark)"
  echo "  2) pro-glass-light    (Frosted Glass Light)"
  echo "  3) pro-minimal-dark   (Minimal Pro Dark)"
  echo "  4) pro-minimal-light  (Minimal Pro Light)"
  read -r -p "Theme [1-4, default 1]: " tchoice
  case "${tchoice:-1}" in
    2) THEME="pro-glass-light" ;;
    3) THEME="pro-minimal-dark" ;;
    4) THEME="pro-minimal-light" ;;
    *) THEME="pro-glass-dark" ;;
  esac

  echo
  read -r -p "Build standalone Pro Settings app (prosettings)? [Y/n]: " bchoice
  [[ "${bchoice:-Y}" =~ ^[Nn]$ ]] && BUILD_APP=false
fi

PRESET="${PRESET:-hybrid}"
THEME="${THEME:-pro-glass-dark}"

case "$PRESET" in
  hybrid|macos|windows) ;;
  *) echo "install.sh: invalid preset '$PRESET' (expected hybrid, macos, or windows)" >&2; exit 1 ;;
esac

if [[ ! -d "$REPO_DIR/themes/$THEME" ]]; then
  echo "install.sh: theme not found in repo: $THEME" >&2
  exit 1
fi

if [[ "$ASSUME_YES" != true ]]; then
  echo
  echo "Summary:"
  echo "  Preset: $PRESET"
  echo "  Theme:  $THEME"
  echo "  App:    $([[ "$BUILD_APP" == true ]] && echo "build & install prosettings" || echo "skip")"
  echo "  Paths:  $CONFIG_DIR, $HYPR_DIR, $LOCAL_BIN, $LOCAL_SHARE"
  read -r -p "Proceed? [Y/n] " reply
  [[ "${reply:-Y}" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

STAMP="$(date +%s)"
mkdir -p "$CONFIG_DIR/themes" "$CONFIG_DIR/themed" "$CONFIG_DIR/plugins" "$CONFIG_DIR/extensions" \
         "$HYPR_DIR" "$LOCAL_BIN" "$LOCAL_SHARE/presets"

echo "[1/6] Backing up existing user configs..."
for file in "$CONFIG_DIR/shell.json" "$CONFIG_DIR/extensions/omarchy-menu.jsonc" "$HYPR_DIR/hyprland.lua"; do
  if [[ -f "$file" ]]; then
    cp "$file" "${file}.bak.${STAMP}"
    [[ -f "${file}.pre-omarchy-pro" ]] || cp "$file" "${file}.pre-omarchy-pro"
  fi
done

echo "[2/6] Installing themes and global shell template..."
cp -r "$REPO_DIR/themes/." "$CONFIG_DIR/themes/"
cp "$REPO_DIR/themed/shell.toml.tpl" "$CONFIG_DIR/themed/shell.toml.tpl"

echo "[3/6] Installing shell plugins..."
for plugin in "$REPO_DIR"/plugins/pro.*; do
  [[ -d "$plugin" ]] || continue
  target="$CONFIG_DIR/plugins/$(basename "$plugin")"
  rm -rf "$target"
  cp -r "$plugin" "$target"
done

echo "[4/6] Installing menu extension, presets, and CLI tools..."
cp "$REPO_DIR/extensions/omarchy-menu.jsonc" "$CONFIG_DIR/extensions/omarchy-menu.jsonc"
rm -rf "$LOCAL_SHARE/presets"
mkdir -p "$LOCAL_SHARE/presets"
cp -r "$REPO_DIR/presets/." "$LOCAL_SHARE/presets/"
cp "$REPO_DIR/uninstall.sh" "$LOCAL_SHARE/uninstall.sh"
chmod +x "$LOCAL_SHARE/uninstall.sh"
printf '%s\n' "$REPO_DIR" > "$LOCAL_SHARE/repo-dir"
cp "$REPO_DIR/bin/omarchy-pro-preset" "$LOCAL_BIN/omarchy-pro-preset"
cp "$REPO_DIR/bin/omarchy-pro" "$LOCAL_BIN/omarchy-pro"
chmod +x "$LOCAL_BIN/omarchy-pro-preset" "$LOCAL_BIN/omarchy-pro"

if [[ ! -f "$HYPR_DIR/hyprland.lua" && -f /usr/share/omarchy/config/hypr/hyprland.lua ]]; then
  cp /usr/share/omarchy/config/hypr/hyprland.lua "$HYPR_DIR/hyprland.lua"
fi
if [[ -f "$HYPR_DIR/hyprland.lua" ]] && ! grep -q "omarchy-pro" "$HYPR_DIR/hyprland.lua"; then
  cat >> "$HYPR_DIR/hyprland.lua" <<'LUA'

-- omarchy-pro overrides (managed by install.sh / uninstall.sh)
pcall(require, "hypr.omarchy-pro")
LUA
fi

if [[ "$BUILD_APP" == true && -d "$REPO_DIR/apps/prosettings" ]]; then
  echo "[5/6] Building and installing Pro Settings app..."
  (cd "$REPO_DIR/apps/prosettings" && ./bin/build && cmake --install build --prefix "$HOME/.local")
else
  echo "[5/6] Skipping Pro Settings build (--no-build)."
fi

echo "[6/6] Applying preset '$PRESET' and theme '$THEME'..."
"$LOCAL_BIN/omarchy-pro-preset" apply "$PRESET"
if command -v omarchy >/dev/null 2>&1; then
  omarchy theme set "$THEME" >/dev/null 2>&1 || echo "Note: theme '$THEME' copied; run 'omarchy theme set $THEME' inside your desktop session to apply."
fi
if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  if hyprctl reload >/dev/null 2>&1; then
    errs="$(hyprctl configerrors 2>/dev/null || true)"
    if [[ -n "$(printf '%s' "$errs" | tr -d '[:space:]')" ]]; then
      echo "Warning: Hyprland reported config errors: $errs" >&2
    fi
  fi
fi

if [[ "$LAUNCH_WELCOME" == true && -n "${WAYLAND_DISPLAY:-}" ]]; then
  if [[ -x "$LOCAL_BIN/prosettings" ]]; then
    nohup "$LOCAL_BIN/prosettings" --welcome >/dev/null 2>&1 &
  elif command -v prosettings >/dev/null 2>&1; then
    nohup prosettings --welcome >/dev/null 2>&1 &
  fi
fi

echo
echo "omarchy-pro installed successfully!"
echo "  Manage anytime:   omarchy-pro status | doctor | settings | welcome | update | preset <mode> | theme <slug>"
echo "  Uninstall anytime: omarchy-pro uninstall [--restore-backup]"
