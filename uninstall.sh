#!/bin/bash
# Clean rollback / uninstaller for opro.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XDG_CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_ST="${XDG_STATE_HOME:-$HOME/.local/state}"
CONFIG_DIR="${XDG_CFG}/opro"
OPRO_CONFIG_DIR="$CONFIG_DIR"
HYPR_DIR="${XDG_CFG}/hypr"
STATE_DIR="${XDG_ST}/opro"
OPRO_STATE_DIR="$STATE_DIR"
LOCAL_BIN="${HOME}/.local/bin"
LOCAL_SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/opro"
USER_WAYLAND_SESSIONS="${XDG_DATA_HOME:-$HOME/.local/share}/wayland-sessions"
ASSUME_YES=false
RESTORE_BACKUP=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes|-y) ASSUME_YES=true; shift ;;
    --restore-backup) RESTORE_BACKUP=true; shift ;;
    -h|--help)
      echo "Usage: ./uninstall.sh [--yes] [--restore-backup]"
      exit 0
      ;;
    *) echo "uninstall.sh: unknown option '$1'" >&2; exit 1 ;;
  esac
done

if [[ "$ASSUME_YES" != true ]]; then
  echo "This will remove opro plugins, themes, preset CLI, hypr overrides, Opro Settings, Opro Store, Opro Devices, Opro Monitor, Opro Backup, Opro Network, Opro Disks, Opro Audio, and Opro Files."
  [[ "$RESTORE_BACKUP" == true ]] && echo "The most recent config backups (*.bak.*) will also be restored."
  read -r -p "Continue? [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

# 1. Remove opro.* (and any leftover legacy pro.*) plugins.
for pdir in "$CONFIG_DIR/plugins"; do
  for id in opro.bar opro.system-menu opro.window-controls opro.workspace-pills opro.control-center opro.ai-quota opro.updates opro.taskbar-apps opro.clock opro.osd opro.dock opro.lock opro.launcher opro.switcher opro.overview opro.drawer opro.snap opro.power opro.clipboard opro.image-picker opro.capture opro.desktop-menu opro.shortcuts opro.emojis opro.tray opro.notifications opro.polkit opro.desktop-widgets \
            pro.bar pro.system-menu pro.window-controls pro.workspace-pills pro.control-center pro.taskbar-apps pro.clock pro.osd pro.dock pro.lock pro.launcher pro.switcher pro.overview pro.drawer pro.snap pro.power pro.clipboard; do
    rm -rf "$pdir/$id"
  done
done

# 2. Remove opro-* themes (flagship, ported, and any leftover legacy pro-* themes).
for tdir in "$CONFIG_DIR/themes"; do
  for slug in opro-glass-dark opro-glass-light opro-aurora opro-aurora-light opro-sunset opro-sunset-light opro-minimal-dark opro-minimal-light opro-custom opro-custom-dark opro-custom-light \
              anduril-bluechip catppuccin catppuccin-latte ethereal everforest flexoki-light gruvbox hackerman jade-horse kanagawa last-horizon lumon lupine matte-black miasma nord retro-82 ristretto rose-pine solitude starship tokyo-night vantablack white \
              pro-glass-dark pro-glass-light pro-minimal-dark pro-minimal-light pro-custom; do
    rm -rf "$tdir/$slug"
  done
done

# 3. Remove our global shell.toml.tpl only if it carries our marker, and revert Opro branding if uncustomized.
if [[ -f "$CONFIG_DIR/themed/shell.toml.tpl" ]] && grep -q "Opro global shell template" "$CONFIG_DIR/themed/shell.toml.tpl"; then
  rm -f "$CONFIG_DIR/themed/shell.toml.tpl"
fi
FASTFETCH_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/config.jsonc"
if [[ -f "$FASTFETCH_CONFIG" ]] && grep -q "Managed by Opro" "$FASTFETCH_CONFIG" 2>/dev/null; then
  rm -f "$FASTFETCH_CONFIG" "${FASTFETCH_CONFIG}.bak."*
fi

# 4. Remove preset state, adaptive schedule, CLI tools, and shared data.
if command -v systemctl >/dev/null 2>&1; then
  systemctl --user disable --now opro-auto-theme.timer >/dev/null 2>&1 || true
fi
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/opro-auto-theme.service" \
      "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/opro-auto-theme.timer"
rm -f "$CONFIG_DIR/opro-preset" "$CONFIG_DIR/opro-auto-theme.json" "$CONFIG_DIR/opro-nightlight.json" "$CONFIG_DIR/opro-features.json" \
      "$CONFIG_DIR/opro-defaults.json" "$CONFIG_DIR/language" "$CONFIG_DIR/shell.json" \
      "$CONFIG_DIR/pro-preset" "$CONFIG_DIR/pro-auto-theme.json" "$CONFIG_DIR/pro-features.json" \
      "$STATE_DIR/opro-launcher-recents.json" \
      "$STATE_DIR/opro-drawer-notes.txt" \
      "$STATE_DIR/opro-clipboard-pins.json" \
      "$STATE_DIR/opro-emoji-recents.json" \
      "$STATE_DIR/opro-reminders.json" \
      "$STATE_DIR/pro-launcher-recents.json" \
      "$STATE_DIR/pro-drawer-notes.txt" \
      "$STATE_DIR/pro-clipboard-pins.json"
rm -rf "$STATE_DIR/monitors" "$STATE_DIR/workspace-layouts" "$STATE_DIR/toggles" "$STATE_DIR/lid" "$OPRO_STATE_DIR/current"
rm -f "$LOCAL_BIN/opro-preset" "$LOCAL_BIN/opro" "$LOCAL_BIN/opro-theme-helper" \
      "$LOCAL_BIN/opro-theme" "$LOCAL_BIN/opro-exec" "$LOCAL_BIN/opro-input-method" \
      "$LOCAL_BIN/opro-shell" "$LOCAL_BIN/opro-shell-ipc" "$LOCAL_BIN/opro-ai-quota" \
      "$LOCAL_BIN/opro-updates" "$LOCAL_BIN/opro-greeter" "$LOCAL_BIN/opro-plymouth" "$LOCAL_BIN/opro-probe" \
      "$LOCAL_BIN/opro-session"
rm -f "$USER_WAYLAND_SESSIONS/opro.desktop"
rmdir "$USER_WAYLAND_SESSIONS" 2>/dev/null || true
rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/opro/ai-quota.json" "${XDG_CACHE_HOME:-$HOME/.cache}/opro/updates.json" "${XDG_CACHE_HOME:-$HOME/.cache}/opro/update-progress.json"
if [[ -f "$CONFIG_DIR/hooks/post-update.d/50-opro-update" ]] && grep -q "Managed by Opro" "$CONFIG_DIR/hooks/post-update.d/50-opro-update" 2>/dev/null; then
  rm -f "$CONFIG_DIR/hooks/post-update.d/50-opro-update"
fi
rm -rf "$OPRO_CONFIG_DIR/themed"
rmdir "$OPRO_CONFIG_DIR/themes" "$OPRO_CONFIG_DIR/plugins" "$OPRO_CONFIG_DIR" "$OPRO_STATE_DIR" 2>/dev/null || true
rm -rf "$LOCAL_SHARE"

# 5. Remove hypr overrides and guarded require/source lines from hyprland.lua / hyprland.conf.
rm -f "$HYPR_DIR/opro.lua" "$HYPR_DIR/opro-colors.lua" "$HYPR_DIR/opro-effects.lua" "$HYPR_DIR/opro-effects.json" "$HYPR_DIR/opro-monitors.lua" "$HYPR_DIR/opro-monitors.conf" "$HYPR_DIR/opro-monitors.json" "$HYPR_DIR/opro-nightlight.lua" \
      "$HYPR_DIR/opro.conf" "$HYPR_DIR/opro-colors.conf" "$HYPR_DIR/opro-effects.conf" "$HYPR_DIR/opro-workspace-layouts.lua" \
      "$HYPR_DIR/opro-monitor-workspaces.lua" "$HYPR_DIR/opro-qconsole.lua" "$HYPR_DIR/opro-no-gaps.lua" "$HYPR_DIR/opro-square-aspect.lua"
if [[ -f "$HYPR_DIR/hyprland.lua" ]]; then
  sed -i '/-- opro overrides/d;/package\.loaded\["opro"\] = nil/d;/pcall(require, "opro")/d;/pcall(require, "hypr\.opro")/d' "$HYPR_DIR/hyprland.lua"
fi
if [[ -f "$HYPR_DIR/hyprland.conf" ]]; then
  sed -i '/# opro overrides/d;/source = ~\/\.config\/hypr\/opro\.conf/d' "$HYPR_DIR/hyprland.conf"
fi
for mcfg in "$XDG_CFG/ghostty/config" "$XDG_CFG/foot/foot.ini" "$XDG_CFG/starship.toml" "$HYPR_DIR/hypridle.conf"; do
  if [[ -f "$mcfg" ]] && grep -q "Managed by Opro" "$mcfg" 2>/dev/null; then
    if [[ "$RESTORE_BACKUP" == true && -f "${mcfg}.pre-opro" ]]; then
      cp "${mcfg}.pre-opro" "$mcfg"
    else
      rm -f "$mcfg"
    fi
  fi
done
if [[ -f "${HOME}/.bashrc" ]]; then
  sed -i '/# >>> opro >>>/,/# <<< opro <<</d' "${HOME}/.bashrc"
fi

# 6. Restore pre-install backups (falling back to latest *.bak.*) when requested.
if [[ "$RESTORE_BACKUP" == true ]]; then
  for file in "$CONFIG_DIR/shell.json" "$HYPR_DIR/hyprland.lua" "$HYPR_DIR/hyprland.conf" "$HYPR_DIR/hyprsunset.conf" "$FASTFETCH_CONFIG"; do
    if [[ -f "${file}.pre-opro" ]]; then
      cp "${file}.pre-opro" "$file"
      echo "Restored pre-install backup: $file"
    else
      latest="$(ls -1t "${file}.bak."* 2>/dev/null | head -n 1 || true)"
      if [[ -n "$latest" && -f "$latest" ]]; then
        cp "$latest" "$file"
        echo "Restored backup: $file <- $(basename "$latest")"
      fi
    fi
  done
fi

# 7. Remove opro-settings, opro-store, opro-devices, opro-monitor, opro-backup, opro-network, opro-disks, opro-audio, and opro-files installed files if present.
for manifest in "$REPO_DIR/apps/opro-settings/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-store/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-devices/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-monitor/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-backup/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-network/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-disks/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-audio/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-files/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-installer/build/install_manifest.txt" \
                "$REPO_DIR/apps/opro-probe/build/install_manifest.txt"; do
  if [[ -f "$manifest" ]]; then
    while IFS= read -r installed_path; do
      [[ -n "$installed_path" ]] && rm -f "$installed_path"
    done < "$manifest"
  fi
done
rm -f "$HOME/.local/bin/opro-settings" \
      "$HOME/.local/share/applications/opro-settings.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-settings.svg" \
      "$HOME/.local/bin/opro-store" \
      "$HOME/.local/share/applications/opro-store.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-store.svg" \
      "$HOME/.local/bin/opro-devices" \
      "$HOME/.local/share/applications/opro-devices.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-devices.svg" \
      "$HOME/.local/bin/opro-monitor" \
      "$HOME/.local/share/applications/opro-monitor.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-monitor.svg" \
      "$HOME/.local/bin/opro-backup" \
      "$HOME/.local/share/applications/opro-backup.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-backup.svg" \
      "$HOME/.local/bin/opro-network" \
      "$HOME/.local/share/applications/opro-network.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-network.svg" \
      "$HOME/.local/bin/opro-disks" \
      "$HOME/.local/share/applications/opro-disks.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-disks.svg" \
      "$HOME/.local/bin/opro-audio" \
      "$HOME/.local/share/applications/opro-audio.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-audio.svg" \
      "$HOME/.local/bin/opro-files" \
      "$HOME/.local/share/applications/opro-files.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-files.svg" \
      "$OPRO_CONFIG_DIR/files-bookmarks.json" \
      "$OPRO_CONFIG_DIR/files-prefs.json" \
      "$HOME/.local/bin/opro-installer" \
      "$HOME/.local/share/applications/opro-installer.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/opro-installer.svg" \
      "$HOME/.local/bin/prosettings" \
      "$HOME/.local/share/applications/prosettings.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/prosettings.svg"
rm -rf "$HOME/.local/share/licenses/opro-settings" \
       "$HOME/.local/share/licenses/opro-store" \
       "$HOME/.local/share/licenses/opro-devices" \
       "$HOME/.local/share/licenses/opro-monitor" \
       "$HOME/.local/share/licenses/opro-backup" \
       "$HOME/.local/share/licenses/opro-network" \
       "$HOME/.local/share/licenses/opro-disks" \
       "$HOME/.local/share/licenses/opro-audio" \
       "$HOME/.local/share/licenses/opro-files" \
       "$HOME/.local/share/licenses/opro-installer"

if command -v systemctl >/dev/null 2>&1; then
  systemctl --user disable --now opro-backup-auto.timer >/dev/null 2>&1 || true
fi
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/opro-backup-auto.timer" \
      "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/opro-backup-auto.service"

# 8. Stop Opro's shell host and reload the compositor config.
pkill -f "quickshell.*${LOCAL_SHARE}/shell" >/dev/null 2>&1 || true
pkill -f "qs -p ${LOCAL_SHARE}/shell" >/dev/null 2>&1 || true
if [[ "${OPRO_NO_LIVE_SESSION:-0}" != "1" ]] && command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  hyprctl reload >/dev/null 2>&1 || true
fi

if [[ -f /etc/greetd/config.toml ]] && grep -qF '/usr/share/opro/greeter/launch-greeter' /etc/greetd/config.toml 2>/dev/null; then
  echo "Note: /etc/greetd/config.toml still references the Opro login greeter."
  echo "      Run 'opro greeter disable' before removing system packages."
fi

# Remove source-installed /usr/local session files; package-owned /usr/share files
# are left to the package manager.
if [[ "${OPRO_SKIP_SYSTEM_SESSION:-0}" != "1" ]] \
  && [[ -e /usr/local/share/wayland-sessions/opro.desktop || -e /usr/local/bin/opro-session ]]; then
  if [[ $EUID -eq 0 ]]; then
    rm -f /usr/local/bin/opro-session /usr/local/share/wayland-sessions/opro.desktop || true
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo -n rm -f /usr/local/bin/opro-session /usr/local/share/wayland-sessions/opro.desktop || true
  fi
fi
if [[ -e /usr/local/share/wayland-sessions/opro.desktop || -e /usr/local/bin/opro-session ]]; then
  echo "Note: system-wide Opro session files remain in /usr/local; remove them with root privileges."
fi
if [[ -f /usr/share/wayland-sessions/opro.desktop || -x /usr/bin/opro-session ]]; then
  echo "Note: system package files remain (/usr/share/wayland-sessions/opro.desktop, /usr/bin/opro-session); remove the Opro package with your package manager."
fi

echo "opro uninstalled cleanly."
