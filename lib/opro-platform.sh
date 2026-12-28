#!/bin/bash
# Shared platform detection, mode resolution, and path helpers for Opro.
# Source this file from install.sh, uninstall.sh, and bin/opro* scripts.

OPRO_PLATFORM_LIB_LOADED=1

opro_detect_distro() {
  local omarchy_root="${OPRO_OMARCHY_ROOT:-/usr/share/omarchy}"
  if [[ "${OPRO_FORCE_NO_OMARCHY:-0}" != "1" && -d "$omarchy_root" ]]; then
    printf '%s\n' "omarchy"
    return 0
  fi

  local os_release="${OPRO_OS_RELEASE:-/etc/os-release}"
  local id="" id_like=""
  if [[ -f "$os_release" ]]; then
    id="$(awk -F= '/^ID=/{gsub(/"/,"",$2); print tolower($2); exit}' "$os_release")"
    id_like="$(awk -F= '/^ID_LIKE=/{gsub(/"/,"",$2); print tolower($2); exit}' "$os_release")"
  fi

  case "$id" in
    arch|cachyos|endeavouros|garuda|manjaro|arcolinux|artix|rebornos|xerolinux|archcraft)
      printf '%s\n' "arch"
      return 0
      ;;
    fedora|nobara|bazzite|silverblue|kinoite)
      printf '%s\n' "fedora"
      return 0
      ;;
    ubuntu|debian|pop|linuxmint|elementary|zorin|kali|neon)
      printf '%s\n' "debian"
      return 0
      ;;
    opensuse*|suse*)
      printf '%s\n' "opensuse"
      return 0
      ;;
  esac

  case " $id_like " in
    *" arch "*) printf '%s\n' "arch" ;;
    *" fedora "*|*" rhel "*) printf '%s\n' "fedora" ;;
    *" debian "*|*" ubuntu "*) printf '%s\n' "debian" ;;
    *" suse "*|*" opensuse "*) printf '%s\n' "opensuse" ;;
    *) printf '%s\n' "unknown" ;;
  esac
}

opro_distro_pretty() {
  local os_release="${OPRO_OS_RELEASE:-/etc/os-release}"
  local pretty=""
  if [[ -f "$os_release" ]]; then
    pretty="$(awk -F= '/^PRETTY_NAME=/{sub(/^PRETTY_NAME=/,""); gsub(/^"|"$/,""); print; exit}' "$os_release")"
  fi
  if [[ -n "$pretty" ]]; then
    printf '%s\n' "$pretty"
  else
    opro_detect_distro
  fi
}

opro_detect_session() {
  local desktop="${XDG_CURRENT_DESKTOP:-}"
  desktop="$(printf '%s' "$desktop" | tr '[:upper:]' '[:lower:]')"
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" || "$desktop" == *"hyprland"* ]]; then
    printf '%s\n' "hyprland"
  elif [[ "$desktop" == *"kde"* || "$desktop" == *"plasma"* ]]; then
    printf '%s\n' "kde"
  elif [[ "$desktop" == *"gnome"* ]]; then
    printf '%s\n' "gnome"
  elif [[ "$desktop" == *"sway"* ]]; then
    printf '%s\n' "sway"
  elif [[ "$desktop" == *"niri"* ]]; then
    printf '%s\n' "niri"
  elif [[ "$desktop" == *"xfce"* ]]; then
    printf '%s\n' "xfce"
  elif [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    printf '%s\n' "wayland"
  elif [[ -n "${DISPLAY:-}" ]]; then
    printf '%s\n' "x11"
  else
    printf '%s\n' "tty"
  fi
}

opro_installed_mode() {
  local share_dir="${XDG_DATA_HOME:-$HOME/.local/share}/opro"
  if [[ -f "$share_dir/mode" ]]; then
    local saved
    saved="$(tr -d '[:space:]' < "$share_dir/mode" 2>/dev/null || true)"
    case "$saved" in
      omarchy|standalone|apps-only)
        printf '%s\n' "$saved"
        return 0
        ;;
    esac
  fi
  return 1
}

opro_detect_mode() {
  local requested="${1:-${OPRO_MODE:-auto}}"
  case "$requested" in
    omarchy|standalone|apps-only)
      printf '%s\n' "$requested"
      return 0
      ;;
  esac

  local saved=""
  if saved="$(opro_installed_mode)"; then
    printf '%s\n' "$saved"
    return 0
  fi

  local distro session
  distro="$(opro_detect_distro)"
  session="$(opro_detect_session)"
  if [[ "$distro" == "omarchy" ]]; then
    printf '%s\n' "omarchy"
  elif [[ "$session" == "hyprland" ]] || command -v hyprctl >/dev/null 2>&1 || command -v Hyprland >/dev/null 2>&1; then
    printf '%s\n' "standalone"
  else
    printf '%s\n' "apps-only"
  fi
}

opro_resolve_paths() {
  local mode="${1:-}"
  mode="$(opro_detect_mode "$mode")"

  local xdg_config="${XDG_CONFIG_HOME:-$HOME/.config}"
  local xdg_state="${XDG_STATE_HOME:-$HOME/.local/state}"
  local xdg_data="${XDG_DATA_HOME:-$HOME/.local/share}"

  export OPRO_ACTIVE_MODE="$mode"
  export OPRO_HYPR_DIR="${xdg_config}/hypr"
  export OPRO_LOCAL_BIN="${HOME}/.local/bin"
  export OPRO_LOCAL_SHARE="${xdg_data}/opro"

  if [[ "$mode" == "omarchy" ]]; then
    export OPRO_CONFIG_DIR="${xdg_config}/omarchy"
    export OPRO_STATE_DIR="${xdg_state}/omarchy"
  else
    export OPRO_CONFIG_DIR="${xdg_config}/opro"
    export OPRO_STATE_DIR="${xdg_state}/opro"
  fi

  export OPRO_THEMES_DIR="${OPRO_CONFIG_DIR}/themes"
  export OPRO_PLUGINS_DIR="${OPRO_CONFIG_DIR}/plugins"

  if [[ -d "${OPRO_LOCAL_SHARE}/shell" ]]; then
    export OPRO_SHELL_DIR="${OPRO_LOCAL_SHARE}/shell"
  elif [[ -n "${OPRO_REPO_DIR:-}" && -d "${OPRO_REPO_DIR}/shell" ]]; then
    export OPRO_SHELL_DIR="${OPRO_REPO_DIR}/shell"
  elif [[ -d "/usr/share/opro/shell" ]]; then
    export OPRO_SHELL_DIR="/usr/share/opro/shell"
  else
    export OPRO_SHELL_DIR="${OPRO_LOCAL_SHARE}/shell"
  fi
}

opro_arch_packages() {
  local mode="${1:-standalone}"
  local base=(qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-5compat jq python cmake ninja gcc)
  if [[ "$mode" == "standalone" ]]; then
    printf '%s\n' "${base[@]}" hyprland quickshell swww grim slurp wl-clipboard hyprlock libnotify ttf-jetbrains-mono-nerd
  else
    printf '%s\n' "${base[@]}"
  fi
}

opro_missing_arch_packages() {
  local mode="${1:-standalone}"
  local pkg
  while IFS= read -r pkg; do
    [[ -z "$pkg" ]] && continue
    if command -v pacman >/dev/null 2>&1; then
      if ! pacman -Qi "$pkg" >/dev/null 2>&1; then
        printf '%s\n' "$pkg"
      fi
    fi
  done < <(opro_arch_packages "$mode")
}

opro_platform_json() {
  local distro pretty session detected installed has_omarchy has_hyprland has_quickshell
  distro="$(opro_detect_distro)"
  pretty="$(opro_distro_pretty)"
  session="$(opro_detect_session)"
  detected="$(opro_detect_mode auto)"
  installed="$(opro_installed_mode || true)"
  opro_resolve_paths "$detected"

  [[ "$distro" == "omarchy" ]] && has_omarchy="true" || has_omarchy="false"
  if command -v hyprctl >/dev/null 2>&1 || command -v Hyprland >/dev/null 2>&1; then
    has_hyprland="true"
  else
    has_hyprland="false"
  fi
  if command -v qs >/dev/null 2>&1 || command -v quickshell >/dev/null 2>&1; then
    has_quickshell="true"
  else
    has_quickshell="false"
  fi

  local missing_json="[]"
  if [[ "$distro" == "arch" || "$distro" == "omarchy" ]]; then
    local -a missing=()
    while IFS= read -r p; do
      [[ -n "$p" ]] && missing+=("$p")
    done < <(opro_missing_arch_packages "$detected")
    if (( ${#missing[@]} > 0 )) && command -v jq >/dev/null 2>&1; then
      missing_json="$(printf '%s\n' "${missing[@]}" | jq -R . | jq -s .)"
    fi
  fi

  if command -v jq >/dev/null 2>&1; then
    jq -n \
      --arg distro "$distro" \
      --arg distroPretty "$pretty" \
      --arg session "$session" \
      --arg detectedMode "$detected" \
      --arg installedMode "$installed" \
      --arg configDir "$OPRO_CONFIG_DIR" \
      --arg stateDir "$OPRO_STATE_DIR" \
      --argjson hasOmarchy "$has_omarchy" \
      --argjson hasHyprland "$has_hyprland" \
      --argjson hasQuickshell "$has_quickshell" \
      --argjson missingPackages "$missing_json" \
      '{
        distro: $distro,
        distroPretty: $distroPretty,
        session: $session,
        detectedMode: $detectedMode,
        installedMode: $installedMode,
        configDir: $configDir,
        stateDir: $stateDir,
        hasOmarchy: $hasOmarchy,
        hasHyprland: $hasHyprland,
        hasQuickshell: $hasQuickshell,
        missingPackages: $missingPackages
      }'
  else
    printf '{"distro":"%s","distroPretty":"%s","session":"%s","detectedMode":"%s","installedMode":"%s","configDir":"%s","stateDir":"%s","hasOmarchy":%s,"hasHyprland":%s,"hasQuickshell":%s,"missingPackages":%s}\n' \
      "$distro" "$pretty" "$session" "$detected" "$installed" "$OPRO_CONFIG_DIR" "$OPRO_STATE_DIR" \
      "$has_omarchy" "$has_hyprland" "$has_quickshell" "$missing_json"
  fi
}
