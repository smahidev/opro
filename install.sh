#!/bin/bash
# Non-destructive, interactive or scriptable installer for opro.
# Strictly writes to ~/.config/ and ~/.local/ — NEVER modifies /usr/share/omarchy/.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy"
LOCAL_BIN="${HOME}/.local/bin"
LOCAL_SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/opro"
LEGACY_SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-pro"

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
  --theme <slug>                    Initial theme slug (default: opro-glass-dark)
  --no-build                        Skip building/installing standalone apps (opro-settings, opro-store, opro-devices, opro-monitor, opro-backup, opro-network, opro-disks, opro-audio)
  --welcome                         Launch the 4-step Welcome Wizard after install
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
  echo "=== opro setup ==="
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
  echo "  1) opro-glass-dark     (Opro Glass Dark — Frosted Sapphire Night)"
  echo "  2) opro-glass-light    (Opro Glass Light — Frosted Alpine Day)"
  echo "  3) opro-aurora         (Opro Aurora — Nordic Obsidian & Emerald)"
  echo "  4) opro-sunset         (Opro Sunset — Warm Obsidian & Coral-Amber)"
  echo "  5) opro-minimal-dark   (Minimal Opro Dark — Matte Charcoal)"
  echo "  6) opro-minimal-light  (Minimal Opro Light — Matte Porcelain)"
  read -r -p "Theme [1-6, default 1]: " tchoice
  case "${tchoice:-1}" in
    2) THEME="opro-glass-light" ;;
    3) THEME="opro-aurora" ;;
    4) THEME="opro-sunset" ;;
    5) THEME="opro-minimal-dark" ;;
    6) THEME="opro-minimal-light" ;;
    *) THEME="opro-glass-dark" ;;
  esac

  echo
  read -r -p "Build standalone Opro apps (opro-settings, opro-store, opro-devices, opro-monitor, opro-backup, opro-network, opro-disks, opro-audio)? [Y/n]: " bchoice
  [[ "${bchoice:-Y}" =~ ^[Nn]$ ]] && BUILD_APP=false

  if [[ "$BUILD_APP" == true && "$LAUNCH_WELCOME" != true ]]; then
    echo
    read -r -p "Launch guided 4-step Opro Welcome Tour after install? [Y/n]: " wchoice
    [[ ! "${wchoice:-Y}" =~ ^[Nn]$ ]] && LAUNCH_WELCOME=true
  fi
fi

PRESET="${PRESET:-hybrid}"
THEME="${THEME:-opro-glass-dark}"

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
  echo "  Apps:   $([[ "$BUILD_APP" == true ]] && echo "build & install opro-settings + opro-store + opro-devices + opro-monitor + opro-backup + opro-network + opro-disks + opro-audio" || echo "skip")"
  echo "  Paths:  $CONFIG_DIR, $HYPR_DIR, $LOCAL_BIN, $LOCAL_SHARE"
  read -r -p "Proceed? [Y/n] " reply
  [[ "${reply:-Y}" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

STAMP="$(date +%s)"
mkdir -p "$CONFIG_DIR/themes" "$CONFIG_DIR/themed" "$CONFIG_DIR/plugins" "$CONFIG_DIR/extensions" \
         "$HYPR_DIR" "$STATE_DIR" "$LOCAL_BIN" "$LOCAL_SHARE/presets"

# Migrate any prior omarchy-pro installation cleanly into opro without losing backups or user settings.
for file in "$CONFIG_DIR/shell.json" "$CONFIG_DIR/extensions/omarchy-menu.jsonc" "$HYPR_DIR/hyprland.lua"; do
  if [[ -f "${file}.pre-omarchy-pro" ]]; then
    if [[ ! -f "${file}.pre-opro" ]]; then
      mv "${file}.pre-omarchy-pro" "${file}.pre-opro"
    else
      rm -f "${file}.pre-omarchy-pro"
    fi
  fi
done

migrate_file() {
  local src="$1" dst="$2"
  if [[ -f "$src" ]]; then
    if [[ ! -e "$dst" ]]; then
      mv "$src" "$dst"
    else
      rm -f "$src"
    fi
  fi
}

migrate_file "$CONFIG_DIR/pro-preset" "$CONFIG_DIR/opro-preset"
migrate_file "$CONFIG_DIR/pro-features.json" "$CONFIG_DIR/opro-features.json"
if [[ -f "$CONFIG_DIR/pro-auto-theme.json" ]]; then
  if [[ ! -e "$CONFIG_DIR/opro-auto-theme.json" ]]; then
    sed -e 's/pro-glass-/opro-glass-/g' \
        -e 's/pro-minimal-/opro-minimal-/g' \
        -e 's/pro-custom/opro-custom/g' \
        "$CONFIG_DIR/pro-auto-theme.json" > "$CONFIG_DIR/opro-auto-theme.json"
  fi
  rm -f "$CONFIG_DIR/pro-auto-theme.json"
fi
migrate_file "$HYPR_DIR/omarchy-pro-effects.json" "$HYPR_DIR/opro-effects.json"
migrate_file "$HYPR_DIR/omarchy-pro-effects.lua" "$HYPR_DIR/opro-effects.lua"
migrate_file "$STATE_DIR/pro-launcher-recents.json" "$STATE_DIR/opro-launcher-recents.json"
migrate_file "$STATE_DIR/pro-drawer-notes.txt" "$STATE_DIR/opro-drawer-notes.txt"
migrate_file "$STATE_DIR/pro-clipboard-pins.json" "$STATE_DIR/opro-clipboard-pins.json"

if [[ -d "$CONFIG_DIR/themes/pro-custom" ]]; then
  if [[ ! -e "$CONFIG_DIR/themes/opro-custom" ]]; then
    mv "$CONFIG_DIR/themes/pro-custom" "$CONFIG_DIR/themes/opro-custom"
  else
    rm -rf "$CONFIG_DIR/themes/pro-custom"
  fi
fi

if command -v systemctl >/dev/null 2>&1; then
  systemctl --user disable --now omarchy-pro-auto-theme.timer >/dev/null 2>&1 || true
fi
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/omarchy-pro-auto-theme.service" \
      "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/omarchy-pro-auto-theme.timer"

for old_plugin in pro.bar pro.system-menu pro.window-controls pro.workspace-pills pro.control-center pro.taskbar-apps pro.clock pro.osd pro.dock pro.lock pro.launcher pro.switcher pro.overview pro.drawer pro.snap pro.power pro.clipboard; do
  rm -rf "$CONFIG_DIR/plugins/$old_plugin"
done
for old_theme in pro-glass-dark pro-glass-light pro-minimal-dark pro-minimal-light; do
  rm -rf "$CONFIG_DIR/themes/$old_theme"
done
rm -f "$LOCAL_BIN/omarchy-pro" "$LOCAL_BIN/omarchy-pro-preset" "$LOCAL_BIN/prosettings" \
      "${XDG_DATA_HOME:-$HOME/.local/share}/applications/prosettings.desktop" \
      "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps/prosettings.svg" \
      "$HYPR_DIR/omarchy-pro.lua"
rm -rf "$LEGACY_SHARE"
if [[ -f "$HYPR_DIR/hyprland.lua" ]]; then
  sed -i '/-- omarchy-pro overrides/d;/pcall(require, "hypr\.omarchy-pro")/d' "$HYPR_DIR/hyprland.lua"
fi

echo "[1/6] Backing up existing user configs..."
for file in "$CONFIG_DIR/shell.json" "$CONFIG_DIR/extensions/omarchy-menu.jsonc" "$HYPR_DIR/hyprland.lua"; do
  if [[ -f "$file" ]]; then
    cp "$file" "${file}.bak.${STAMP}"
    [[ -f "${file}.pre-opro" ]] || cp "$file" "${file}.pre-opro"
  fi
done

echo "[2/6] Installing themes and global shell template..."
for theme_dir in "$REPO_DIR"/themes/opro-*; do
  [[ -d "$theme_dir" ]] || continue
  target="$CONFIG_DIR/themes/$(basename "$theme_dir")"
  rm -rf "$target"
  cp -r "$theme_dir" "$target"
done
cp "$REPO_DIR/themed/shell.toml.tpl" "$CONFIG_DIR/themed/shell.toml.tpl"

echo "[3/6] Installing shell plugins..."
for plugin in "$REPO_DIR"/plugins/opro.*; do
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
cp "$REPO_DIR/bin/opro-preset" "$LOCAL_BIN/opro-preset"
cp "$REPO_DIR/bin/opro" "$LOCAL_BIN/opro"
chmod +x "$LOCAL_BIN/opro-preset" "$LOCAL_BIN/opro"

if [[ ! -f "$HYPR_DIR/hyprland.lua" && -f /usr/share/omarchy/config/hypr/hyprland.lua ]]; then
  cp /usr/share/omarchy/config/hypr/hyprland.lua "$HYPR_DIR/hyprland.lua"
fi
if [[ -f "$HYPR_DIR/hyprland.lua" ]] && ! grep -q "hypr\.opro" "$HYPR_DIR/hyprland.lua"; then
  cat >> "$HYPR_DIR/hyprland.lua" <<'LUA'

-- opro overrides (managed by install.sh / uninstall.sh)
pcall(require, "hypr.opro")
LUA
fi

if [[ "$BUILD_APP" == true ]]; then
  echo "[5/6] Building and installing standalone Opro apps..."
  for app_dir in opro-settings opro-store opro-devices opro-monitor opro-backup opro-network opro-disks opro-audio; do
    if [[ -d "$REPO_DIR/apps/$app_dir" ]]; then
      (cd "$REPO_DIR/apps/$app_dir" && ./bin/build && cmake --install build --prefix "$HOME/.local")
    fi
  done
else
  echo "[5/6] Skipping standalone app builds (--no-build)."
fi

echo "[6/6] Applying preset '$PRESET' and theme '$THEME'..."
"$LOCAL_BIN/opro-preset" apply "$PRESET"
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
  if [[ -x "$LOCAL_BIN/opro-settings" ]]; then
    nohup "$LOCAL_BIN/opro-settings" --welcome >/dev/null 2>&1 &
  elif command -v opro-settings >/dev/null 2>&1; then
    nohup opro-settings --welcome >/dev/null 2>&1 &
  fi
fi

echo
echo "opro installed successfully!"
echo "  Manage anytime:   opro status | doctor | settings | store | devices | monitor | backup | network | disks | audio | welcome | update | preset <mode> | theme <slug>"
echo "  Uninstall anytime: opro uninstall [--restore-backup]"
