#!/bin/bash
# Non-destructive installer for omarchy-pro.
# Strictly writes to ~/.config/ and ~/.local/ — NEVER modifies /usr/share/omarchy/.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
LOCAL_BIN="${HOME}/.local/bin"
LOCAL_SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-pro"

PRESET="hybrid"
THEME="pro-glass-dark"
BUILD_APP=true
ASSUME_YES=false

usage() {
  cat <<USAGE
Usage: ./install.sh [options]

Options:
  --preset <hybrid|macos|windows>   Desktop layout preset (default: hybrid)
  --theme <slug>                    Initial theme slug (default: pro-glass-dark)
  --no-build                        Skip building/installing standalone prosettings app
  --yes                             Do not prompt for confirmation
  -h, --help                        Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --preset) PRESET="${2:?--preset needs a value}"; shift 2 ;;
    --theme) THEME="${2:?--theme needs a value}"; shift 2 ;;
    --no-build) BUILD_APP=false; shift ;;
    --yes|-y) ASSUME_YES=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown option '$1'" >&2; usage >&2; exit 1 ;;
  esac
done

case "$PRESET" in
  hybrid|macos|windows) ;;
  *) echo "install.sh: invalid preset '$PRESET' (expected hybrid, macos, or windows)" >&2; exit 1 ;;
esac

if [[ ! -d "$REPO_DIR/themes/$THEME" ]]; then
  echo "install.sh: theme not found in repo: $THEME" >&2
  exit 1
fi

if [[ "$ASSUME_YES" != true ]]; then
  echo "This will install omarchy-pro into:"
  echo "  - $CONFIG_DIR (themes, themed template, plugins, menu extension, shell.json)"
  echo "  - $HYPR_DIR/omarchy-pro.lua (guarded require appended to hyprland.lua)"
  echo "  - $LOCAL_BIN/omarchy-pro-preset & $LOCAL_SHARE/presets/"
  if [[ "$BUILD_APP" == true ]]; then
    echo "  - $HOME/.local/ (prosettings standalone app)"
  fi
  echo "Preset: $PRESET | Theme: $THEME"
  read -r -p "Continue? [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

STAMP="$(date +%s)"
mkdir -p "$CONFIG_DIR/themes" "$CONFIG_DIR/themed" "$CONFIG_DIR/plugins" "$CONFIG_DIR/extensions" \
         "$HYPR_DIR" "$LOCAL_BIN" "$LOCAL_SHARE/presets"

# 1. Back up existing user configs cleanly.
for file in "$CONFIG_DIR/shell.json" "$CONFIG_DIR/extensions/omarchy-menu.jsonc" "$HYPR_DIR/hyprland.lua"; do
  if [[ -f "$file" ]]; then
    cp "$file" "${file}.bak.${STAMP}"
  fi
done

# 2. Install themes and global shell.toml.tpl.
cp -r "$REPO_DIR/themes/." "$CONFIG_DIR/themes/"
cp "$REPO_DIR/themed/shell.toml.tpl" "$CONFIG_DIR/themed/shell.toml.tpl"

# 3. Install shell plugins.
for plugin in "$REPO_DIR"/plugins/pro.*; do
  [[ -d "$plugin" ]] || continue
  target="$CONFIG_DIR/plugins/$(basename "$plugin")"
  rm -rf "$target"
  cp -r "$plugin" "$target"
done

# 4. Install menu extensions, presets, and preset switcher CLI.
cp "$REPO_DIR/extensions/omarchy-menu.jsonc" "$CONFIG_DIR/extensions/omarchy-menu.jsonc"
rm -rf "$LOCAL_SHARE/presets"
mkdir -p "$LOCAL_SHARE/presets"
cp -r "$REPO_DIR/presets/." "$LOCAL_SHARE/presets/"
cp "$REPO_DIR/bin/omarchy-pro-preset" "$LOCAL_BIN/omarchy-pro-preset"
chmod +x "$LOCAL_BIN/omarchy-pro-preset"

# 5. Ensure ~/.config/hypr/hyprland.lua exists and loads omarchy-pro safely.
if [[ ! -f "$HYPR_DIR/hyprland.lua" && -f /usr/share/omarchy/config/hypr/hyprland.lua ]]; then
  cp /usr/share/omarchy/config/hypr/hyprland.lua "$HYPR_DIR/hyprland.lua"
fi
if [[ -f "$HYPR_DIR/hyprland.lua" ]]; then
  if ! grep -q "omarchy-pro" "$HYPR_DIR/hyprland.lua"; then
    cat >> "$HYPR_DIR/hyprland.lua" <<'LUA'

-- omarchy-pro overrides (managed by install.sh / uninstall.sh)
pcall(require, "hypr.omarchy-pro")
LUA
  fi
fi

# 6. Build and install standalone Pro Settings app if requested.
if [[ "$BUILD_APP" == true && -d "$REPO_DIR/apps/prosettings" ]]; then
  echo "Building Pro Settings app..."
  (cd "$REPO_DIR/apps/prosettings" && ./bin/build && cmake --install build --prefix "$HOME/.local")
fi

# 7. Apply preset and theme (safe in headless environments).
"$LOCAL_BIN/omarchy-pro-preset" apply "$PRESET"
if command -v omarchy >/dev/null 2>&1; then
  omarchy theme set "$THEME" >/dev/null 2>&1 || echo "Note: theme '$THEME' copied; run 'omarchy theme set $THEME' inside your desktop session to apply."
fi

echo
echo "omarchy-pro installed successfully!"
echo "  Preset: $PRESET (switch anytime with: omarchy-pro-preset apply <hybrid|macos|windows>)"
echo "  Theme:  $THEME (switch anytime with: omarchy theme set <name>)"
if [[ "$BUILD_APP" == true ]]; then
  echo "  App:    prosettings (launch from app menu or Super+I)"
fi
