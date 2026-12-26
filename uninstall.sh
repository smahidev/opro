#!/bin/bash
# Clean rollback / uninstaller for omarchy-pro.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
LOCAL_BIN="${HOME}/.local/bin"
LOCAL_SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-pro"
ASSUME_YES=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes|-y) ASSUME_YES=true; shift ;;
    -h|--help)
      echo "Usage: ./uninstall.sh [--yes]"
      exit 0
      ;;
    *) echo "uninstall.sh: unknown option '$1'" >&2; exit 1 ;;
  esac
done

if [[ "$ASSUME_YES" != true ]]; then
  echo "This will remove omarchy-pro plugins, themes, preset CLI, hypr override, and Pro Settings app."
  read -r -p "Continue? [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

# 1. Remove pro.* plugins.
for id in pro.bar pro.system-menu pro.window-controls pro.workspace-pills pro.control-center; do
  rm -rf "$CONFIG_DIR/plugins/$id"
done

# 2. Remove pro-* themes.
for slug in pro-glass-dark pro-glass-light pro-minimal-dark pro-minimal-light; do
  rm -rf "$CONFIG_DIR/themes/$slug"
done

# 3. Remove our global shell.toml.tpl only if it carries our marker.
if [[ -f "$CONFIG_DIR/themed/shell.toml.tpl" ]] && grep -q "Omarchy Pro global shell template" "$CONFIG_DIR/themed/shell.toml.tpl"; then
  rm -f "$CONFIG_DIR/themed/shell.toml.tpl"
fi

# 4. Remove preset state, CLI, and shared presets.
rm -f "$CONFIG_DIR/pro-preset"
rm -f "$LOCAL_BIN/omarchy-pro-preset"
rm -rf "$LOCAL_SHARE"

# 5. Remove hypr/omarchy-pro.lua and guarded require line from hyprland.lua.
rm -f "$HYPR_DIR/omarchy-pro.lua"
if [[ -f "$HYPR_DIR/hyprland.lua" ]]; then
  sed -i '/-- omarchy-pro overrides/d;/pcall(require, "hypr\.omarchy-pro")/d' "$HYPR_DIR/hyprland.lua"
fi

# 6. Remove prosettings installed files if present.
if [[ -f "$REPO_DIR/apps/prosettings/build/install_manifest.txt" ]]; then
  while IFS= read -r installed_path; do
    [[ -n "$installed_path" ]] && rm -f "$installed_path"
  done < "$REPO_DIR/apps/prosettings/build/install_manifest.txt"
fi
rm -f "$HOME/.local/bin/prosettings" \
      "$HOME/.local/share/applications/prosettings.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/prosettings.svg"

# 7. Restore Omarchy's default bar/shell if running inside a desktop session.
if command -v omarchy >/dev/null 2>&1 && pgrep -x quickshell >/dev/null 2>&1; then
  omarchy bar reset >/dev/null 2>&1 || true
  omarchy refresh shell >/dev/null 2>&1 || true
fi
if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  hyprctl reload >/dev/null 2>&1 || true
fi

echo "omarchy-pro uninstalled cleanly."
