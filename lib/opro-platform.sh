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

  local distro
  distro="$(opro_detect_distro)"
  if [[ "$distro" == "omarchy" ]]; then
    printf '%s\n' "omarchy"
  else
    printf '%s\n' "standalone"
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

# Distro-specific package names. Every supported distro installs the full standalone Opro desktop by default.
opro_packages() {
  local distro="${1:-arch}" mode="${2:-standalone}"
  case "$distro" in
    arch|omarchy)
      printf '%s\n' qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-5compat qt6-wayland jq python cmake ninja make gcc
      if [[ "$mode" == "standalone" ]]; then
        printf '%s\n' hyprland quickshell hyprpaper swaybg foot ghostty starship fastfetch nautilus hypridle greetd brightnessctl wireplumber pipewire pipewire-pulse pipewire-alsa playerctl upower xdg-desktop-portal-hyprland xdg-desktop-portal-gtk hyprpolkitagent grim slurp wl-clipboard hyprlock libnotify mako adwaita-icon-theme papirus-icon-theme noto-fonts noto-fonts-emoji ttf-jetbrains-mono-nerd
      fi
      ;;
    fedora)
      printf '%s\n' qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtsvg-devel qt6-qtimageformats qt6-qt5compat-devel qt6-qtwayland jq python3 cmake ninja-build gcc-c++
      if [[ "$mode" == "standalone" ]]; then
        printf '%s\n' dnf-plugins-core hyprland quickshell hyprpaper swaybg foot starship fastfetch nautilus hypridle greetd brightnessctl wireplumber pipewire pipewire-pulseaudio playerctl upower xdg-desktop-portal-hyprland xdg-desktop-portal-gtk grim slurp wl-clipboard hyprlock libnotify adwaita-icon-theme papirus-icon-theme google-noto-sans-fonts google-noto-emoji-fonts jetbrains-mono-fonts
      fi
      ;;
    debian)
      printf '%s\n' qt6-base-dev qt6-declarative-dev qt6-svg-dev qt6-image-formats-plugins qt6-5compat-dev qt6-wayland qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-templates qml6-module-qtquick-window qml6-module-qtqml-workerscript fonts-dejavu-core jq python3 cmake ninja-build g++
      if [[ "$mode" == "standalone" ]]; then
        printf '%s\n' software-properties-common ca-certificates gnupg curl hyprland quickshell swaybg foot nautilus brightnessctl wireplumber pipewire pipewire-pulse playerctl upower xdg-desktop-portal-hyprland xdg-desktop-portal-gtk grim slurp wl-clipboard libnotify-bin greetd hyprpaper hypridle hyprlock fastfetch adwaita-icon-theme papirus-icon-theme fonts-noto-core fonts-noto-color-emoji fonts-jetbrains-mono
      fi
      ;;
    opensuse)
      printf '%s\n' qt6-base-devel qt6-declarative-devel qt6-svg-devel qt6-imageformats qt6-qt5compat-devel qt6-wayland jq python3 cmake ninja gcc-c++
      if [[ "$mode" == "standalone" ]]; then
        printf '%s\n' hyprland quickshell hyprpaper swaybg foot starship fastfetch nautilus hypridle greetd brightnessctl wireplumber pipewire pipewire-pulseaudio-compat playerctl upower xdg-desktop-portal-hyprland xdg-desktop-portal-gtk grim slurp wl-clipboard hyprlock libnotify-tools adwaita-icon-theme papirus-icon-theme noto-sans-fonts noto-coloremoji-fonts jetbrains-mono-fonts
      fi
      ;;
  esac
}

opro_pkg_manager() {
  case "${1:-arch}" in
    arch|omarchy) printf '%s\n' pacman ;;
    fedora) printf '%s\n' dnf ;;
    debian) printf '%s\n' apt ;;
    opensuse) printf '%s\n' zypper ;;
    *) printf '\n' ;;
  esac
}

# Prints the install command (as separate lines of argv) for the given distro.
opro_pkg_install_argv() {
  case "${1:-arch}" in
    arch|omarchy) printf '%s\n' pacman -S --needed --noconfirm ;;
    fedora) printf '%s\n' dnf install -y ;;
    debian) printf '%s\n' apt-get install -y ;;
    opensuse) printf '%s\n' zypper --non-interactive install --force-resolution ;;
  esac
}

opro_pkg_is_installed() {
  local distro="$1" pkg="$2"
  case "$distro" in
    arch|omarchy) command -v pacman >/dev/null 2>&1 && pacman -Qi "$pkg" >/dev/null 2>&1 ;;
    fedora|opensuse) command -v rpm >/dev/null 2>&1 && rpm -q "$pkg" >/dev/null 2>&1 ;;
    debian) command -v dpkg >/dev/null 2>&1 && dpkg -s "$pkg" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

opro_missing_packages() {
  local distro="${1:-arch}" mode="${2:-standalone}" pkg
  local pm
  pm="$(opro_pkg_manager "$distro")"
  [[ -n "$pm" ]] && command -v "$pm" >/dev/null 2>&1 || [[ "$distro" == "debian" && -n "$(command -v dpkg)" ]] || return 0

  local -a required=()
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] && required+=("$pkg")
  done < <(opro_packages "$distro" "$mode")
  (( ${#required[@]} > 0 )) || return 0

  local batch_out=""
  case "$distro" in
    arch|omarchy)
      command -v pacman >/dev/null 2>&1 && batch_out="$(pacman -Qq 2>/dev/null || true)"
      ;;
    fedora|opensuse)
      command -v rpm >/dev/null 2>&1 && batch_out="$(rpm -qa --qf '%{NAME}\n' 2>/dev/null || true)"
      ;;
    debian)
      command -v dpkg-query >/dev/null 2>&1 && batch_out="$(dpkg-query -W -f='${Status}\t${Package}\n' 2>/dev/null | awk -F'\t' '$1 ~ / installed$/{print $2}' || true)"
      ;;
  esac

  if [[ -n "$batch_out" ]]; then
    declare -A installed=()
    local line
    while IFS= read -r line; do
      [[ -n "$line" ]] && installed["$line"]=1
    done <<< "$batch_out"
    for pkg in "${required[@]}"; do
      [[ -n "${installed[$pkg]:-}" ]] || printf '%s\n' "$pkg"
    done
    return 0
  fi

  for pkg in "${required[@]}"; do
    opro_pkg_is_installed "$distro" "$pkg" || printf '%s\n' "$pkg"
  done
}

# Backward-compatible wrappers.
opro_arch_packages() { opro_packages arch "${1:-standalone}"; }
opro_missing_arch_packages() { opro_missing_packages arch "${1:-standalone}"; }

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
  if [[ "$distro" != "unknown" ]]; then
    local -a missing=()
    while IFS= read -r p; do
      [[ -n "$p" ]] && missing+=("$p")
    done < <(opro_missing_packages "$distro" "$detected")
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
