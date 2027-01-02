#!/bin/bash
# Non-destructive, interactive or scriptable installer for opro.
# Installs Opro into ~/.config and ~/.local without touching other desktops.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OPRO_REPO_DIR="$REPO_DIR"
# shellcheck source=lib/opro-platform.sh
source "$REPO_DIR/lib/opro-platform.sh"

REQUESTED_MODE="${OPRO_MODE:-auto}"
INSTALL_DEPS=false
PRESET=""
THEME=""
THEME_EXPLICIT=false
PRESET_EXPLICIT=false
BUILD_APP=true
PREBUILT_DIR=""
OPRO_APP_DIRS="opro-settings opro-store opro-devices opro-monitor opro-backup opro-network opro-disks opro-audio opro-files opro-installer"
ASSUME_YES=false
LAUNCH_WELCOME=false
FASTFETCH_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/config.jsonc"
START_TS="$(date +%s)"

if [[ "$(findmnt -no FSTYPE / 2>/dev/null || true)" == "overlay" ]] && grep -q '/\.snapshots/' /proc/cmdline 2>/dev/null; then
  echo "WARNING: Booted into a Snapper snapshot with an overlay root: changes to /etc and /usr" >&2
  echo "         are discarded on reboot. Boot the normal writable root entry to keep Opro's login screen." >&2
fi

C_ACCENT=""
C_OK=""
C_DIM=""
C_RESET=""
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_ACCENT=$'\033[1;36m'
  C_OK=$'\033[1;32m'
  C_DIM=$'\033[2m'
  C_RESET=$'\033[0m'
fi

opro_emit_progress() {
  local pct="$1" phase="$2" msg="$3"
  if [[ "${OPRO_PROGRESS_EVENTS:-0}" == "1" ]]; then
    printf '@@OPRO_PROGRESS %s %s %s\n' "$pct" "$phase" "$msg"
  fi
}

opro_step() {
  local idx="$1" total="$2" phase="$3" msg="$4"
  local pct=$(( (idx - 1) * 100 / total ))
  (( pct < 5 )) && pct=5
  printf '%s[%s/%s]%s %s\n' "$C_ACCENT" "$idx" "$total" "$C_RESET" "$msg"
  opro_emit_progress "$pct" "$phase" "$msg"
}

opro_elapsed_str() {
  local now secs
  now="$(date +%s)"
  secs=$(( now - START_TS ))
  (( secs < 0 )) && secs=0
  if (( secs >= 60 )); then
    printf '%dm %02ds' $((secs / 60)) $((secs % 60))
  else
    printf '%ds' "$secs"
  fi
}

prune_backups() {
  local base_path="$1"
  local keep="${2:-5}"
  local dir name
  dir="$(dirname "$base_path")"
  name="$(basename "$base_path")"
  local -a files=()
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(find "$dir" -maxdepth 1 -type f -name "${name}.bak.*" -print0 2>/dev/null || true)

  if (( ${#files[@]} <= keep )); then
    return 0
  fi

  local idx=0 sorted_file
  while IFS= read -r sorted_file; do
    [[ -z "$sorted_file" ]] && continue
    idx=$((idx + 1))
    (( idx > keep )) && rm -f "$sorted_file"
  done < <(printf '%s\n' "${files[@]}" | LC_ALL=C sort -r)
}

usage() {
  cat <<USAGE
Usage: ./install.sh [options]

Options:
  --install-deps                    Install missing system packages (pacman, dnf, apt, or zypper)
  --preset <hybrid|macos|windows>   Desktop layout preset (default: hybrid)
  --theme <slug>                    Initial theme slug (default: opro-glass-dark)
  --language <code>                 Interface language (en, fr, es, da, ar)
  --prebuilt <dir>                  Install precompiled apps from an extracted opro-bin tarball (no compiler needed)
  --no-build                        Skip building/installing standalone apps (opro-settings, opro-store, opro-devices, opro-monitor, opro-backup, opro-network, opro-disks, opro-audio, opro-files)
  --welcome                         Launch the 4-step Welcome Wizard after install
  --yes                             Do not prompt for confirmation
  -h, --help                        Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) shift 2 ;;
    --mode=*) shift ;;
    --install-deps) INSTALL_DEPS=true; shift ;;
    --full-desktop) export OPRO_FULL_DESKTOP=1; shift ;;
    --preset) PRESET="${2:?--preset needs a value}"; PRESET_EXPLICIT=true; shift 2 ;;
    --theme) THEME="${2:?--theme needs a value}"; THEME_EXPLICIT=true; shift 2 ;;
    --language) OPRO_LANGUAGE="${2:?--language needs a value}"; shift 2 ;;
    --prebuilt) PREBUILT_DIR="${2:?--prebuilt needs a directory}"; shift 2 ;;
    --no-build) BUILD_APP=false; shift ;;
    --welcome) LAUNCH_WELCOME=true; shift ;;
    --yes|-y) ASSUME_YES=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown option '$1'" >&2; usage >&2; exit 1 ;;
  esac
done

atomic_install_bin() {
  local src="$1" dst="$2" tmp
  mkdir -p "$(dirname "$dst")"
  tmp="$(mktemp "${dst}.tmp.XXXXXX")"
  cp "$src" "$tmp"
  chmod 755 "$tmp"
  mv -f "$tmp" "$dst"
}

atomic_sync_dir() {
  local src="$1" dst="$2" parent base stage old
  parent="$(dirname "$dst")"
  base="$(basename "$dst")"
  mkdir -p "$parent"
  # Leading dot keeps shell/shell.qml's glob('opro.*') from scanning staging dirs.
  stage="${parent}/.${base}.stage.$$"
  old="${parent}/.${base}.old.$$"
  rm -rf "$stage" "$old"
  mkdir -p "$stage"
  cp -a "$src/." "$stage/"
  if [[ -e "$dst" ]]; then
    mv "$dst" "$old"
  fi
  mv "$stage" "$dst"
  rm -rf "$old"
}

render_wayland_session_entry() {
  local launcher="$1" out="$2" line
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == Exec=* ]]; then
      printf 'Exec=%s\n' "$launcher"
    else
      printf '%s\n' "$line"
    fi
  done < "$REPO_DIR/wayland-sessions/opro.desktop" > "$out"
}

write_user_wayland_session() {
  [[ -f "$REPO_DIR/wayland-sessions/opro.desktop" ]] || return 0
  local sessions_dir tmp
  sessions_dir="$(dirname "$LOCAL_SHARE")/wayland-sessions"
  mkdir -p "$sessions_dir"
  tmp="$(mktemp "$sessions_dir/.opro.desktop.XXXXXX")"
  render_wayland_session_entry "$LOCAL_BIN/opro-session" "$tmp"
  chmod 644 "$tmp"
  mv -f "$tmp" "$sessions_dir/opro.desktop"
}

install_system_wayland_session() {
  [[ "${OPRO_SKIP_SYSTEM_SESSION:-0}" != "1" ]] || return 0
  [[ -f "$REPO_DIR/wayland-sessions/opro.desktop" && -f "$REPO_DIR/bin/opro-session" ]] || return 0
  [[ -f /usr/share/wayland-sessions/opro.desktop ]] && return 0

  local -a priv=()
  if [[ $EUID -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null || return 0
    priv=(sudo -n)
  fi

  local tmp_entry
  tmp_entry="$(mktemp "${TMPDIR:-/tmp}/opro.desktop.XXXXXX")" || return 0
  render_wayland_session_entry /usr/local/bin/opro-session "$tmp_entry"
  if "${priv[@]}" install -d -m 755 /usr/local/bin /usr/local/share/wayland-sessions 2>/dev/null \
    && "${priv[@]}" install -m 755 "$REPO_DIR/bin/opro-session" /usr/local/bin/opro-session 2>/dev/null \
    && "${priv[@]}" install -m 644 "$tmp_entry" /usr/local/share/wayland-sessions/opro.desktop 2>/dev/null; then
    echo "  Installed system Wayland session: /usr/local/share/wayland-sessions/opro.desktop"
  else
    echo "Note: could not install system-wide Opro session; user-local entry remains available."
  fi
  rm -f "$tmp_entry"
}

system_opro_matches_repo() {
  [[ "${OPRO_USE_SYSTEM_APPS:-0}" == "1" ]] && return 0
  local repo_ver_file="$REPO_DIR/VERSION"
  local sys_ver_file="${OPRO_SYSTEM_VERSION_FILE:-/usr/share/opro/VERSION}"
  [[ -f "$repo_ver_file" && -f "$sys_ver_file" ]] || return 1
  local repo_ver sys_ver
  repo_ver="$(tr -d '[:space:]' < "$repo_ver_file" 2>/dev/null || true)"
  sys_ver="$(tr -d '[:space:]' < "$sys_ver_file" 2>/dev/null || true)"
  [[ -n "$repo_ver" && -n "$sys_ver" && "$sys_ver" == "$repo_ver" ]]
}

configure_default_mimes() {
  [[ "$INSTALL_MODE" == "standalone" ]] || return 0
  [[ "${OPRO_SKIP_MIME_DEFAULTS:-0}" != "1" ]] || return 0
  command -v xdg-mime >/dev/null 2>&1 || return 0
  local user_apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  local sys_apps="${OPRO_SYS_APPS_DIR:-/usr/share/applications}"
  _desktop_exists() {
    [[ -f "$user_apps/$1" || -f "$sys_apps/$1" ]]
  }
  if _desktop_exists "opro-files.desktop"; then
    local cur_dir
    cur_dir="$(xdg-mime query default inode/directory 2>/dev/null | head -n1 | tr -d '\r' || true)"
    case "$cur_dir" in
      ""|kitty-open.desktop|kitty.desktop|foot.desktop|org.codeberg.dnkl.foot.desktop|ghostty.desktop|com.mitchellh.ghostty.desktop|alacritty.desktop)
        xdg-mime default opro-files.desktop inode/directory >/dev/null 2>&1 || true
        ;;
    esac
  fi
  local browser_desktop="" cand scheme cur_handler
  for cand in firefox.desktop firefox_firefox.desktop chromium.desktop chromium-browser.desktop google-chrome.desktop brave-browser.desktop librewolf.desktop zen.desktop org.gnome.Epiphany.desktop; do
    if _desktop_exists "$cand"; then
      browser_desktop="$cand"
      break
    fi
  done
  if [[ -n "$browser_desktop" ]]; then
    for scheme in x-scheme-handler/http x-scheme-handler/https; do
      cur_handler="$(xdg-mime query default "$scheme" 2>/dev/null | head -n1 | tr -d '\r' || true)"
      if [[ -z "$cur_handler" ]]; then
        xdg-mime default "$browser_desktop" "$scheme" >/dev/null 2>&1 || true
      fi
    done
  fi
}

install_apps() {
  local base_pct="${1:-68}" span_pct="${2:-20}"
  local -a apps=()
  read -r -a apps <<< "$OPRO_APP_DIRS"
  local total="${#apps[@]}" idx=0 app pct

  # Running from an extracted opro-bin bundle (no apps/ sources): use its prebuilt binaries.
  if [[ -z "$PREBUILT_DIR" && ! -d "$REPO_DIR/apps" && -x "$REPO_DIR/../../bin/opro-settings" ]]; then
    PREBUILT_DIR="$(cd "$REPO_DIR/../.." && pwd)"
  fi
  if [[ -n "$PREBUILT_DIR" ]]; then
    local root="$PREBUILT_DIR"
    [[ -d "$root/usr" ]] && root="$root/usr"
    if [[ ! -d "$root/bin" ]]; then
      echo "install.sh: --prebuilt directory has no bin/: $PREBUILT_DIR" >&2
      exit 1
    fi
    mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/scalable/apps" "$HOME/.local/share/licenses"
    for app in "${apps[@]}"; do
      idx=$((idx + 1))
      pct=$(( base_pct + (idx * span_pct) / total ))
      opro_emit_progress "$pct" "apps" "Installing $app ($idx/$total)..."
      [[ -x "$root/bin/$app" ]] && atomic_install_bin "$root/bin/$app" "$HOME/.local/bin/$app"
      [[ -f "$root/share/applications/$app.desktop" ]] && install -m644 "$root/share/applications/$app.desktop" "$HOME/.local/share/applications/$app.desktop"
      [[ -f "$root/share/icons/hicolor/scalable/apps/$app.svg" ]] && install -m644 "$root/share/icons/hicolor/scalable/apps/$app.svg" "$HOME/.local/share/icons/hicolor/scalable/apps/$app.svg"
      if [[ -f "$root/share/licenses/$app/LICENSE" ]]; then
        mkdir -p "$HOME/.local/share/licenses/$app"
        install -m644 "$root/share/licenses/$app/LICENSE" "$HOME/.local/share/licenses/$app/LICENSE"
      fi
    done
    return 0
  fi
  local app_dir sys_bin="${OPRO_SYS_BIN_DIR:-/usr/bin}" repo_ver=""
  [[ -f "$REPO_DIR/VERSION" ]] && repo_ver="$(tr -d '[:space:]' < "$REPO_DIR/VERSION" 2>/dev/null || true)"
  for app_dir in "${apps[@]}"; do
    idx=$((idx + 1))
    pct=$(( base_pct + (idx * span_pct) / total ))
    if [[ "${OPRO_FORCE_BUILD:-0}" != "1" && -x "$sys_bin/$app_dir" ]] && system_opro_matches_repo; then
      opro_emit_progress "$pct" "apps" "Using preinstalled $app_dir ($idx/$total)..."
      printf '  %s✓ Using preinstalled %s/%s (%s/%s)%s\n' "$C_DIM" "$sys_bin" "$app_dir" "$idx" "$total" "$C_RESET"
      continue
    fi
    if [[ -d "$REPO_DIR/apps/$app_dir" ]]; then
      if command -v cmake >/dev/null 2>&1 \
        && (command -v g++ >/dev/null 2>&1 || command -v c++ >/dev/null 2>&1 || command -v clang++ >/dev/null 2>&1); then
        opro_emit_progress "$pct" "apps" "Building $app_dir ($idx/$total)..."
        printf '  %s→ Building %s (%s/%s)...%s\n' "$C_DIM" "$app_dir" "$idx" "$total" "$C_RESET"
        (cd "$REPO_DIR/apps/$app_dir" && ./bin/build && cmake --install build --prefix "$HOME/.local")
      elif [[ -x "$sys_bin/$app_dir" ]]; then
        echo "Note: $sys_bin/$app_dir does not match v${repo_ver:-unknown} and build tools are unavailable; upgrade the opro-apps package to update it."
      fi
    fi
  done
}

opro_resolve_paths "$REQUESTED_MODE"
INSTALL_MODE="$OPRO_ACTIVE_MODE"
CONFIG_DIR="$OPRO_CONFIG_DIR"
HYPR_DIR="$OPRO_HYPR_DIR"
STATE_DIR="$OPRO_STATE_DIR"
LOCAL_BIN="$OPRO_LOCAL_BIN"
LOCAL_SHARE="$OPRO_LOCAL_SHARE"

DISTRO_PRETTY="$(opro_distro_pretty)"

# Interactive guided setup when run directly in a terminal without flags.
if [[ "$ASSUME_YES" != true && -t 0 && -z "$PRESET" && -z "$THEME" ]]; then
  echo "=== Opro Setup ==="
  echo "Detected system: $DISTRO_PRETTY (automatic setup)"
  echo
  if [[ "$INSTALL_MODE" != "apps-only" ]]; then
    echo "Choose your desktop layout preset:"
    echo "  1) Hybrid      (top glassy bar + auto-hide dock + Win/Mac shortcuts)"
    echo "  2) macOS       (top glassy bar + always-visible dock)"
    echo "  3) Windows 11  (unified bottom taskbar + Start menu + bottom-right clock)"
    read -r -p "Preset [1-3, default 1]: " pchoice
    PRESET_EXPLICIT=true
    case "${pchoice:-1}" in
      2) PRESET="macos" ;;
      3) PRESET="windows" ;;
      *) PRESET="hybrid" ;;
    esac
    echo
  fi

  echo "Choose your starting theme:"
  echo "  1) opro-glass-dark     (Opro Glass Dark — Frosted Sapphire Night)"
  echo "  2) opro-glass-light    (Opro Glass Light — Frosted Alpine Day)"
  echo "  3) opro-aurora         (Opro Aurora Dark — Nordic Obsidian & Emerald)"
  echo "  4) opro-aurora-light   (Opro Aurora Light — Frosted Seafoam & Jade)"
  echo "  5) opro-sunset         (Opro Sunset Dark — Warm Obsidian & Coral-Amber)"
  echo "  6) opro-sunset-light   (Opro Sunset Light — Warm Porcelain & Terracotta)"
  echo "  7) opro-minimal-dark   (Minimal Opro Dark — Matte Charcoal)"
  echo "  8) opro-minimal-light  (Minimal Opro Light — Matte Porcelain)"
  read -r -p "Theme [1-8, default 1]: " tchoice
  THEME_EXPLICIT=true
  case "${tchoice:-1}" in
    2) THEME="opro-glass-light" ;;
    3) THEME="opro-aurora" ;;
    4) THEME="opro-aurora-light" ;;
    5) THEME="opro-sunset" ;;
    6) THEME="opro-sunset-light" ;;
    7) THEME="opro-minimal-dark" ;;
    8) THEME="opro-minimal-light" ;;
    *) THEME="opro-glass-dark" ;;
  esac

  if [[ "$INSTALL_MODE" != "apps-only" && "$BUILD_APP" == true && "$LAUNCH_WELCOME" != true ]]; then
    echo
    read -r -p "Launch guided 4-step Opro Welcome Tour after install? [Y/n]: " wchoice
    [[ ! "${wchoice:-Y}" =~ ^[Nn]$ ]] && LAUNCH_WELCOME=true
  fi
fi

PRESET="${PRESET:-$(cat "$CONFIG_DIR/opro-preset" 2>/dev/null | tr -d '[:space:]' || true)}"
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
  echo "  System: $DISTRO_PRETTY (auto-detected)"
  [[ "$INSTALL_MODE" != "apps-only" ]] && echo "  Preset: $PRESET"
  echo "  Theme:  $THEME"
  echo "  Paths:  $CONFIG_DIR, $([[ "$INSTALL_MODE" == "apps-only" ]] && echo "(apps only)" || echo "$HYPR_DIR"), $LOCAL_BIN, $LOCAL_SHARE"
  read -r -p "Proceed? [Y/n] " reply
  [[ "${reply:-Y}" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

distro="$(opro_detect_distro)"

run_privileged() {
  if [[ $EUID -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo -n "$@"
  elif [[ ! -t 0 && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) ]] && command -v pkexec >/dev/null 2>&1; then
    pkexec "$@"
  elif command -v sudo >/dev/null 2>&1; then
    if [[ ! -t 0 && -r /dev/tty ]]; then
      sudo "$@" </dev/tty
    else
      sudo "$@"
    fi
  elif command -v pkexec >/dev/null 2>&1; then
    pkexec "$@"
  else
    echo "install.sh: need root, sudo, or pkexec to install packages" >&2
    return 1
  fi
}

if [[ "$INSTALL_DEPS" == true ]]; then
  pm="$(opro_pkg_manager "$distro")"
  if [[ -z "$pm" ]]; then
    echo "Note: --install-deps is not supported on this distro (detected: $distro)."
  else
    mapfile -t missing_pkgs < <(opro_missing_packages "$distro" "$INSTALL_MODE")
    if (( ${#missing_pkgs[@]} > 0 )); then
      opro_emit_progress 8 "deps" "Installing ${#missing_pkgs[@]} system package(s) via $pm..."
      echo "Installing missing packages with $pm: ${missing_pkgs[*]}"
      case "$pm" in
        pacman)
          run_privileged pacman -Sy --noconfirm >/dev/null
          repo_pkgs=()
          aur_pkgs=()
          for pkg in "${missing_pkgs[@]}"; do
            if pacman -Si "$pkg" >/dev/null 2>&1; then
              repo_pkgs+=("$pkg")
            else
              aur_pkgs+=("$pkg")
            fi
          done
          if (( ${#repo_pkgs[@]} > 0 )); then
            echo "Installing official repository packages: ${repo_pkgs[*]}"
            run_privileged pacman -Syu --needed --noconfirm "${repo_pkgs[@]}"
          fi
          if (( ${#aur_pkgs[@]} > 0 )); then
            if [[ $EUID -eq 0 ]]; then
              echo "Note: running as root — install AUR package(s) as your regular user: yay -S ${aur_pkgs[*]}"
            elif [[ "${OPRO_NO_AUR:-0}" == "1" ]]; then
              echo "Note: skipping AUR install (OPRO_NO_AUR=1). Install later with: yay -S ${aur_pkgs[*]}"
            elif command -v yay >/dev/null 2>&1; then
              echo "Installing AUR packages with yay: ${aur_pkgs[*]}"
              if [[ ! -t 0 && -r /dev/tty ]]; then
                yay -S --needed --noconfirm "${aur_pkgs[@]}" </dev/tty || echo "Note: failed to install AUR package(s): ${aur_pkgs[*]}. Install manually with: yay -S ${aur_pkgs[*]}"
              else
                yay -S --needed --noconfirm "${aur_pkgs[@]}" || echo "Note: failed to install AUR package(s): ${aur_pkgs[*]}. Install manually with: yay -S ${aur_pkgs[*]}"
              fi
            elif command -v paru >/dev/null 2>&1; then
              echo "Installing AUR packages with paru: ${aur_pkgs[*]}"
              if [[ ! -t 0 && -r /dev/tty ]]; then
                paru -S --needed --noconfirm "${aur_pkgs[@]}" </dev/tty || echo "Note: failed to install AUR package(s): ${aur_pkgs[*]}. Install manually with: paru -S ${aur_pkgs[*]}"
              else
                paru -S --needed --noconfirm "${aur_pkgs[@]}" || echo "Note: failed to install AUR package(s): ${aur_pkgs[*]}. Install manually with: paru -S ${aur_pkgs[*]}"
              fi
            else
              echo "Bootstrapping yay-bin from AUR to install: ${aur_pkgs[*]}..."
              aur_tmp="$(mktemp -d)"
              if run_privileged pacman -S --needed --noconfirm git base-devel \
                && git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$aur_tmp/yay-bin"; then
                if [[ ! -t 0 && -r /dev/tty ]]; then
                  (cd "$aur_tmp/yay-bin" && makepkg -si --noconfirm </dev/tty) \
                    && yay -S --needed --noconfirm "${aur_pkgs[@]}" </dev/tty \
                    || echo "Note: could not auto-install AUR package(s): ${aur_pkgs[*]}. Install manually with: yay -S ${aur_pkgs[*]}"
                else
                  (cd "$aur_tmp/yay-bin" && makepkg -si --noconfirm) \
                    && yay -S --needed --noconfirm "${aur_pkgs[@]}" \
                    || echo "Note: could not auto-install AUR package(s): ${aur_pkgs[*]}. Install manually with: yay -S ${aur_pkgs[*]}"
                fi
              else
                echo "Note: could not bootstrap yay-bin. Install AUR package(s) manually: yay -S ${aur_pkgs[*]}"
              fi
              rm -rf "$aur_tmp"
            fi
          fi
          ;;
        apt)
          # Ubuntu cloud images may still be running apt-daily after first boot.
          # Ask apt to wait for its locks instead of failing immediately.
          run_privileged apt-get -o DPkg::Lock::Timeout=300 update -qq
          apt_prep=()
          for p in software-properties-common ca-certificates gnupg curl; do
            if apt-cache show "$p" >/dev/null 2>&1; then
              apt_prep+=("$p")
            fi
          done
          if (( ${#apt_prep[@]} > 0 )); then
            run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y "${apt_prep[@]}" >/dev/null || true
          fi
          if [[ "${OPRO_SKIP_EXTRA_REPOS:-0}" != "1" ]] \
            && [[ -f "${OPRO_OS_RELEASE:-/etc/os-release}" ]] \
            && grep -qiE '^ID=ubuntu|^ID_LIKE=.*ubuntu' "${OPRO_OS_RELEASE:-/etc/os-release}" \
            && command -v add-apt-repository >/dev/null 2>&1; then
            apt_repo_added=false
            if ! apt-cache show quickshell >/dev/null 2>&1; then
              echo "Enabling Ubuntu PPA for Quickshell (ppa:duxlabs/dux-repo)..."
              if run_privileged env DEBIAN_FRONTEND=noninteractive add-apt-repository -y ppa:duxlabs/dux-repo; then
                if run_privileged apt-get -o DPkg::Lock::Timeout=300 update -qq; then
                  apt_repo_added=true
                else
                  echo "Note: ppa:duxlabs/dux-repo has no usable package index for this Ubuntu release; removing it and continuing."
                  run_privileged env DEBIAN_FRONTEND=noninteractive add-apt-repository -r -y ppa:duxlabs/dux-repo >/dev/null 2>&1 || true
                  run_privileged rm -f /etc/apt/sources.list.d/*duxlabs*dux-repo* 2>/dev/null || true
                fi
              else
                echo "Note: ppa:duxlabs/dux-repo is unavailable for this Ubuntu release; removing repo entry and continuing."
                run_privileged env DEBIAN_FRONTEND=noninteractive add-apt-repository -r -y ppa:duxlabs/dux-repo >/dev/null 2>&1 || true
                run_privileged rm -f /etc/apt/sources.list.d/*duxlabs*dux-repo* 2>/dev/null || true
              fi
            fi
            if ! apt-cache show hyprland >/dev/null 2>&1; then
              echo "Enabling Ubuntu PPA for Hyprland (ppa:cppiber/hyprland)..."
              if run_privileged env DEBIAN_FRONTEND=noninteractive add-apt-repository -y ppa:cppiber/hyprland; then
                if run_privileged apt-get -o DPkg::Lock::Timeout=300 update -qq; then
                  apt_repo_added=true
                else
                  echo "Note: ppa:cppiber/hyprland has no usable package index for this Ubuntu release; removing it and continuing."
                  run_privileged env DEBIAN_FRONTEND=noninteractive add-apt-repository -r -y ppa:cppiber/hyprland >/dev/null 2>&1 || true
                  run_privileged rm -f /etc/apt/sources.list.d/*cppiber*hyprland* 2>/dev/null || true
                fi
              else
                echo "Note: could not enable ppa:cppiber/hyprland; removing repo entry and continuing."
                run_privileged env DEBIAN_FRONTEND=noninteractive add-apt-repository -r -y ppa:cppiber/hyprland >/dev/null 2>&1 || true
                run_privileged rm -f /etc/apt/sources.list.d/*cppiber*hyprland* 2>/dev/null || true
              fi
            fi
          fi
          apt_avail=()
          apt_unavail=()
          for pkg in "${missing_pkgs[@]}"; do
            if apt-cache show "$pkg" >/dev/null 2>&1; then
              apt_avail+=("$pkg")
            else
              apt_unavail+=("$pkg")
            fi
          done
          if (( ${#apt_avail[@]} > 0 )); then
            run_privileged env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y "${apt_avail[@]}"
          fi
          if (( ${#apt_unavail[@]} > 0 )); then
            echo "Note: skipped optional package(s) unavailable in configured apt repos: ${apt_unavail[*]}"
          fi
          ;;
        dnf)
          dnf_pkgs=()
          need_quickshell=false
          need_hyprland=false
          need_starship=false
          for pkg in "${missing_pkgs[@]}"; do
            case "$pkg" in
              quickshell) need_quickshell=true ;;
              dnf-plugins-core) run_privileged dnf install -y dnf-plugins-core >/dev/null 2>&1 || true ;;
              hyprland) need_hyprland=true; dnf_pkgs+=("$pkg") ;;
              starship) need_starship=true; dnf_pkgs+=("$pkg") ;;
              *) dnf_pkgs+=("$pkg") ;;
            esac
          done
          if [[ "${OPRO_SKIP_EXTRA_REPOS:-0}" != "1" ]]; then
            if [[ "$need_hyprland" == true ]] && ! dnf info hyprland >/dev/null 2>&1; then
              echo "Enabling Fedora COPR for Hyprland (sdegler/hyprland)..."
              run_privileged dnf copr enable -y sdegler/hyprland 2>/dev/null \
                || run_privileged dnf copr enable -y lionheartp/Hyprland 2>/dev/null \
                || echo "Note: could not enable Fedora Hyprland COPR automatically."
            fi
            if [[ "$need_starship" == true ]] && ! dnf info starship >/dev/null 2>&1; then
              echo "Enabling Fedora COPR for Starship (atim/starship)..."
              run_privileged dnf copr enable -y atim/starship 2>/dev/null || true
            fi
          fi
          if (( ${#dnf_pkgs[@]} > 0 )); then
            dnf_skip_flag=()
            if dnf --version 2>/dev/null | head -n1 | grep -qE 'dnf5|version 5'; then
              dnf_skip_flag=(--skip-unavailable)
            else
              dnf_skip_flag=(--skip-broken)
            fi
            run_privileged dnf install -y "${dnf_skip_flag[@]}" "${dnf_pkgs[@]}"
          fi
          if [[ "$need_quickshell" == true ]]; then
            if run_privileged dnf install -y quickshell 2>/dev/null; then
              :
            elif [[ "${OPRO_SKIP_EXTRA_REPOS:-0}" != "1" ]] \
              && run_privileged dnf copr enable -y errornointernet/quickshell 2>/dev/null \
              && run_privileged dnf install -y quickshell; then
              :
            else
              echo "Note: could not auto-install quickshell on Fedora. Enable COPR 'errornointernet/quickshell' and run: sudo dnf install quickshell"
            fi
          fi
          ;;
        zypper)
          zyp_core=()
          zyp_extra=()
          need_quickshell=false
          for pkg in "${missing_pkgs[@]}"; do
            case "$pkg" in
              quickshell) need_quickshell=true ;;
              qt6-base-devel|qt6-declarative-devel|qt6-svg-devel|qt6-imageformats|qt6-qt5compat-devel|qt6-wayland|jq|python3|cmake|ninja|gcc-c++)
                zyp_core+=("$pkg")
                ;;
              *)
                zyp_extra+=("$pkg")
                ;;
            esac
          done
          if (( ${#zyp_core[@]} > 0 )); then
            run_privileged zypper --non-interactive install --force-resolution "${zyp_core[@]}"
          fi
          if (( ${#zyp_extra[@]} > 0 )); then
            zyp_avail=()
            zyp_unavail=()
            for pkg in "${zyp_extra[@]}"; do
              if zypper --non-interactive se -x "$pkg" >/dev/null 2>&1; then
                zyp_avail+=("$pkg")
              else
                zyp_unavail+=("$pkg")
              fi
            done
            if (( ${#zyp_avail[@]} > 0 )); then
              run_privileged zypper --non-interactive install --force-resolution "${zyp_avail[@]}" || true
            fi
            if (( ${#zyp_unavail[@]} > 0 )); then
              echo "Note: skipped optional package(s) unavailable in configured zypper repos: ${zyp_unavail[*]}"
            fi
          fi
          if [[ "$need_quickshell" == true ]]; then
            if run_privileged zypper --non-interactive install --force-resolution quickshell 2>/dev/null; then
              :
            elif [[ "${OPRO_SKIP_EXTRA_REPOS:-0}" != "1" ]]; then
              suse_repo_target="openSUSE_Tumbleweed"
              os_rel="${OPRO_OS_RELEASE:-/etc/os-release}"
              if [[ -f "$os_rel" ]]; then
                suse_id="$(awk -F= '/^ID=/{gsub(/"/,"",$2); print tolower($2); exit}' "$os_rel")"
                suse_ver="$(awk -F= '/^VERSION_ID=/{gsub(/"/,"",$2); print $2; exit}' "$os_rel")"
                case "$suse_id" in
                  opensuse-leap) suse_repo_target="${suse_ver:-15.6}" ;;
                  opensuse-slowroll) suse_repo_target="openSUSE_Slowroll" ;;
                esac
              fi
              obs_repo="https://download.opensuse.org/repositories/home:/AvengeMedia:/danklinux/${suse_repo_target}/home:AvengeMedia:danklinux.repo"
              echo "Enabling openSUSE OBS repo for Quickshell (home:AvengeMedia:danklinux)..."
              run_privileged zypper --non-interactive --gpg-auto-import-keys addrepo --check --refresh "$obs_repo" >/dev/null 2>&1 || true
              run_privileged zypper --non-interactive --gpg-auto-import-keys refresh >/dev/null 2>&1 || true
              if ! run_privileged zypper --non-interactive install --force-resolution quickshell 2>/dev/null; then
                echo "Note: could not auto-install quickshell from OBS repo. Install it from OBS or build from source."
              fi
            else
              echo "Note: 'quickshell' was not found in configured zypper repositories."
            fi
          fi
          ;;
        *)
          mapfile -t pkg_argv < <(opro_pkg_install_argv "$distro")
          run_privileged "${pkg_argv[@]}" "${missing_pkgs[@]}"
          ;;
      esac
    fi
  fi
fi

ensure_quickshell_appimage() {
  [[ "$INSTALL_MODE" == "standalone" ]] || return 0
  [[ "$INSTALL_DEPS" == true ]] || return 0
  [[ "${OPRO_SKIP_EXTRA_REPOS:-0}" != "1" ]] || return 0
  [[ "${OPRO_SKIP_QUICKSHELL_APPIMAGE:-0}" != "1" ]] || return 0
  if command -v quickshell >/dev/null 2>&1 || command -v qs >/dev/null 2>&1; then
    return 0
  fi
  command -v curl >/dev/null 2>&1 || return 0

  local qs_arch
  case "$(uname -m)" in
    x86_64|amd64) qs_arch="x86_64" ;;
    aarch64|arm64) qs_arch="aarch64" ;;
    *) return 0 ;;
  esac

  echo "Quickshell not found in distro repos; installing extracted Quickshell AppImage (${qs_arch})..."
  local qs_meta qs_url="" qs_sha="" qs_sha_url="" qs_tmp=""
  qs_meta="$(curl -fsSL --retry 2 --connect-timeout 15 \
    "https://api.github.com/repos/pkgforge-dev/Quickshell-AppImage/releases/latest" || true)"
  if [[ -n "$qs_meta" ]] && command -v python3 >/dev/null 2>&1; then
    IFS=$'\t' read -r qs_url qs_sha qs_sha_url < <(python3 - "$qs_arch" <<'PY' "$qs_meta"
import json, re, sys
arch = sys.argv[1]
try:
    data = json.loads(sys.argv[2])
except Exception:
    sys.exit(0)
assets = data.get("assets") or []
pat = re.compile(rf"anylinux-{re.escape(arch)}\.AppImage$")
url = ""
digest = ""
sha_url = ""
for a in assets:
    name = str(a.get("name") or "")
    if pat.search(name):
        url = str(a.get("browser_download_url") or "")
        d = str(a.get("digest") or "")
        if d.startswith("sha256:"):
            digest = d[7:].strip().lower()
    elif name.endswith(f"anylinux-{arch}.AppImage.sha256") or name.endswith(f"anylinux-{arch}.AppImage.sha256sum"):
        sha_url = str(a.get("browser_download_url") or "")
print(f"{url}\t{digest}\t{sha_url}")
PY
    )
  fi
  if [[ -z "$qs_url" ]]; then
    echo "Note: could not resolve Quickshell-AppImage release URL; install Quickshell manually."
    return 0
  fi
  [[ -n "${OPRO_QUICKSHELL_APPIMAGE_SHA256:-}" ]] && qs_sha="$(printf '%s' "$OPRO_QUICKSHELL_APPIMAGE_SHA256" | tr '[:upper:]' '[:lower:]')"

  qs_tmp="$(mktemp -d)"
  trap 'rm -rf -- "${qs_tmp:-}"' RETURN
  if ! curl -fL --retry 2 --connect-timeout 20 -o "$qs_tmp/quickshell.AppImage" "$qs_url"; then
    echo "Note: could not download Quickshell-AppImage; continuing without it."
    return 0
  fi

  if [[ -z "$qs_sha" && -n "$qs_sha_url" ]]; then
    qs_sha="$(curl -fsSL --retry 2 --connect-timeout 15 "$qs_sha_url" 2>/dev/null | awk '{print tolower($1); exit}' || true)"
  fi

  if [[ -n "$qs_sha" && "$qs_sha" =~ ^[0-9a-f]{64}$ ]]; then
    if ! printf '%s  %s\n' "$qs_sha" "$qs_tmp/quickshell.AppImage" | sha256sum -c - >/dev/null 2>&1; then
      echo "Security check failed: Quickshell-AppImage SHA-256 verification failed; refusing to install." >&2
      return 1
    fi
  elif [[ "${OPRO_ALLOW_UNVERIFIED_APPIMAGE:-0}" != "1" ]]; then
    echo "Security check failed: no SHA-256 checksum available for Quickshell-AppImage; install Quickshell from distro repos or set OPRO_QUICKSHELL_APPIMAGE_SHA256." >&2
    return 0
  fi

  if chmod 755 "$qs_tmp/quickshell.AppImage" \
    && (cd "$qs_tmp" && ./quickshell.AppImage --appimage-extract >/dev/null) \
    && [[ -x "$qs_tmp/squashfs-root/AppRun" ]]; then
    run_privileged rm -rf /usr/local/lib/opro-quickshell
    run_privileged install -d -m 755 /usr/local/lib/opro-quickshell /usr/local/bin
    run_privileged cp -a "$qs_tmp/squashfs-root/." /usr/local/lib/opro-quickshell/
    run_privileged chmod -R a+rX /usr/local/lib/opro-quickshell
    run_privileged ln -sf /usr/local/lib/opro-quickshell/AppRun /usr/local/bin/quickshell
    run_privileged ln -sf /usr/local/lib/opro-quickshell/AppRun /usr/local/bin/qs
    if command -v restorecon >/dev/null 2>&1; then
      run_privileged restorecon -RF /usr/local/lib/opro-quickshell /usr/local/bin/quickshell /usr/local/bin/qs 2>/dev/null || true
    fi
    echo "Installed Quickshell to /usr/local/bin/quickshell (no FUSE required)."
  else
    echo "Note: could not extract/install Quickshell-AppImage; continuing without it."
  fi
}
ensure_quickshell_appimage

STAMP="$(date +%s)"

ensure_nerd_font() {
  [[ "${OPRO_SKIP_FONT_DOWNLOAD:-0}" == "1" ]] && return 0
  if command -v fc-list >/dev/null 2>&1 \
    && fc-list : family 2>/dev/null | grep -qiE "JetBrainsMono Nerd Font|JetBrainsMono NF"; then
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
    echo "Note: 'curl' or 'tar' missing; skipping automatic JetBrainsMono Nerd Font install."
    return 0
  fi

  local user_font_dir="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/opro-nerd-fonts"
  local tmp_font_dir
  tmp_font_dir="$(mktemp -d)"
  echo "Installing JetBrainsMono Nerd Font for crisp bar & widget icons..."
  if curl -fsSL --retry 2 --connect-timeout 15 \
      "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz" \
      -o "$tmp_font_dir/JetBrainsMono.tar.xz" \
    && tar -xf "$tmp_font_dir/JetBrainsMono.tar.xz" -C "$tmp_font_dir"; then
    mkdir -p "$user_font_dir"
    local installed_any=false f
    for f in "$tmp_font_dir"/JetBrainsMonoNerdFont-*.ttf; do
      [[ -f "$f" ]] || continue
      case "$(basename "$f")" in *Windows*) continue ;; esac
      install -m 644 "$f" "$user_font_dir/"
      installed_any=true
    done
    if [[ "$installed_any" == true ]]; then
      if command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f "$user_font_dir" >/dev/null 2>&1 || true
      fi
      if [[ "$INSTALL_DEPS" == true || $EUID -eq 0 ]] || (command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null); then
        local sys_font_dir="/usr/local/share/fonts/opro-nerd-fonts"
        if run_privileged install -d -m 755 "$sys_font_dir" 2>/dev/null; then
          for f in "$user_font_dir"/JetBrainsMonoNerdFont-*.ttf; do
            [[ -f "$f" ]] || continue
            run_privileged install -m 644 "$f" "$sys_font_dir/" >/dev/null 2>&1 || true
          done
          if command -v restorecon >/dev/null 2>&1; then
            run_privileged restorecon -RF "$sys_font_dir" >/dev/null 2>&1 || true
          fi
          if command -v fc-cache >/dev/null 2>&1; then
            run_privileged fc-cache -f "$sys_font_dir" >/dev/null 2>&1 || true
          fi
        fi
      fi
    fi
  else
    echo "Note: could not download JetBrainsMono Nerd Font; bar/widget icons may be missing until installed."
  fi
  rm -rf "$tmp_font_dir"
}

mkdir -p "$LOCAL_BIN" "$LOCAL_SHARE/lib" "$LOCAL_SHARE/themes" "$STATE_DIR"
printf '%s\n' "$INSTALL_MODE" > "$LOCAL_SHARE/mode"
cp "$REPO_DIR/lib/opro-platform.sh" "$LOCAL_SHARE/lib/opro-platform.sh"
chmod +x "$LOCAL_SHARE/lib/opro-platform.sh"

# Always install helper CLI tools atomically so a running script keeps its old inode.
for helper in opro opro-theme opro-exec opro-input-method opro-shell-ipc opro-theme-helper opro-ai-quota opro-updates opro-greeter opro-plymouth; do
  if [[ -f "$REPO_DIR/bin/$helper" ]]; then
    atomic_install_bin "$REPO_DIR/bin/$helper" "$LOCAL_BIN/$helper"
  fi
done

install_probe_helper() {
  local pre_root="$PREBUILT_DIR"
  if [[ -z "$pre_root" && ! -d "$REPO_DIR/apps/opro-probe" && -x "$REPO_DIR/../../bin/opro-probe" ]]; then
    pre_root="$(cd "$REPO_DIR/../.." && pwd)"
  fi
  if [[ -n "$pre_root" ]]; then
    [[ -d "$pre_root/usr" ]] && pre_root="$pre_root/usr"
    if [[ -x "$pre_root/bin/opro-probe" ]]; then
      atomic_install_bin "$pre_root/bin/opro-probe" "$LOCAL_BIN/opro-probe"
      return 0
    fi
  fi
  if [[ "${OPRO_FORCE_BUILD:-0}" != "1" && -x "${OPRO_SYS_BIN_DIR:-/usr/bin}/opro-probe" ]] && system_opro_matches_repo; then
    return 0
  fi
  if [[ "$BUILD_APP" != true ]]; then
    return 0
  fi
  if [[ -d "$REPO_DIR/apps/opro-probe" ]] && command -v cmake >/dev/null 2>&1 \
    && (command -v g++ >/dev/null 2>&1 || command -v c++ >/dev/null 2>&1 || command -v clang++ >/dev/null 2>&1); then
    printf '  %s→ Building opro-probe fast helper...%s\n' "$C_DIM" "$C_RESET"
    (cd "$REPO_DIR/apps/opro-probe" && ./bin/build && cmake --install build --prefix "$HOME/.local") >/dev/null 2>&1 \
      || echo "Note: could not build optional opro-probe helper; shell will use parallel fallback."
  fi
}
install_probe_helper
if [[ -d "$REPO_DIR/plymouth" ]]; then
  rm -rf "$LOCAL_SHARE/plymouth"
  cp -a "$REPO_DIR/plymouth" "$LOCAL_SHARE/plymouth"
fi
cp "$REPO_DIR/uninstall.sh" "$LOCAL_SHARE/uninstall.sh"
chmod +x "$LOCAL_SHARE/uninstall.sh"
[[ -f "$REPO_DIR/VERSION" ]] && cp "$REPO_DIR/VERSION" "$LOCAL_SHARE/VERSION"
printf '%s\n' "$REPO_DIR" > "$LOCAL_SHARE/repo-dir"

if [[ "$INSTALL_MODE" == "apps-only" ]]; then
  opro_step 1 3 "themes" "Installing Opro themes for standalone apps..."
  mkdir -p "$CONFIG_DIR/themes"
  for theme_dir in "$REPO_DIR"/themes/*; do
    [[ -d "$theme_dir" ]] || continue
    slug="$(basename "$theme_dir")"
    case "$slug" in opro-custom*) continue ;; esac
    target="$CONFIG_DIR/themes/$slug"
    mkdir -p "$target/backgrounds"
    for meta_file in colors.toml shell.toml dark.mode; do
      [[ -f "$theme_dir/$meta_file" ]] && cp "$theme_dir/$meta_file" "$target/$meta_file"
    done
    if [[ -f "$theme_dir/light.mode" ]]; then
      cp "$theme_dir/light.mode" "$target/light.mode"
    else
      rm -f "$target/light.mode"
    fi
    if [[ -d "$theme_dir/backgrounds" ]]; then
      cp -a "$theme_dir/backgrounds/." "$target/backgrounds/"
    fi
  done

  if [[ "$BUILD_APP" == true ]]; then
    opro_step 2 3 "apps" "Installing standalone Opro apps..."
    install_apps 34 50
  else
    opro_step 2 3 "apps" "Skipping standalone app builds (--no-build)."
  fi

  opro_step 3 3 "apply" "Setting default theme '$THEME'..."
  OPRO_MODE=apps-only OPRO_THEME_NO_APPLY=1 "$LOCAL_BIN/opro-theme" set "$THEME" --standalone >/dev/null || true
  opro_emit_progress 100 "apply" "Opro installed in $(opro_elapsed_str)!"

  echo
  printf '%sOpro installed successfully in %s!%s\n' "$C_OK" "$(opro_elapsed_str)" "$C_RESET"
  echo "  Manage anytime:   opro status | doctor | settings | store | devices | monitor | backup | network | disks | audio | files | theme <slug>"
  echo "  Uninstall anytime: opro uninstall [--restore-backup]"
  exit 0
fi

mkdir -p "$CONFIG_DIR/themes" "$CONFIG_DIR/themed" "$CONFIG_DIR/plugins" \
         "$HYPR_DIR" "$LOCAL_SHARE/presets"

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



for old_plugin in pro.bar pro.system-menu pro.window-controls pro.workspace-pills pro.control-center pro.taskbar-apps pro.clock pro.osd pro.dock pro.lock pro.launcher pro.switcher pro.overview pro.drawer pro.snap pro.power pro.clipboard; do
  rm -rf "$CONFIG_DIR/plugins/$old_plugin"
done
for old_theme in pro-glass-dark pro-glass-light pro-minimal-dark pro-minimal-light; do
  rm -rf "$CONFIG_DIR/themes/$old_theme"
done
rm -f "$LOCAL_BIN/prosettings" \
      "${XDG_DATA_HOME:-$HOME/.local/share}/applications/prosettings.desktop" \
      "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps/prosettings.svg"

opro_step 1 6 "backup" "Backing up existing user configs..."
backup_targets=("$CONFIG_DIR/shell.json" "$HYPR_DIR/hyprland.lua" "$HYPR_DIR/hyprland.conf" "$HYPR_DIR/hyprsunset.conf")
for file in "${backup_targets[@]}"; do
  if [[ -f "$file" ]]; then
    cp "$file" "${file}.bak.${STAMP}"
    prune_backups "$file" 5
    [[ -f "${file}.pre-opro" ]] || cp "$file" "${file}.pre-opro"
  fi
done

opro_step 2 6 "themes" "Installing themes and global shell template..."
for theme_dir in "$REPO_DIR"/themes/*; do
  [[ -d "$theme_dir" ]] || continue
  slug="$(basename "$theme_dir")"
  case "$slug" in opro-custom*) continue ;; esac
  target="$CONFIG_DIR/themes/$slug"
  mkdir -p "$target/backgrounds"
  for meta_file in colors.toml shell.toml dark.mode; do
    [[ -f "$theme_dir/$meta_file" ]] && cp "$theme_dir/$meta_file" "$target/$meta_file"
  done
  if [[ -f "$theme_dir/light.mode" ]]; then
    cp "$theme_dir/light.mode" "$target/light.mode"
  else
    rm -f "$target/light.mode"
  fi
  if [[ -d "$theme_dir/backgrounds" ]]; then
    cp -a "$theme_dir/backgrounds/." "$target/backgrounds/"
  fi
done
cp "$REPO_DIR/themed/shell.toml.tpl" "$CONFIG_DIR/themed/shell.toml.tpl"

opro_step 3 6 "shell" "Installing shell plugins..."
for plugin in "$REPO_DIR"/plugins/opro.*; do
  [[ -d "$plugin" ]] || continue
  target="$CONFIG_DIR/plugins/$(basename "$plugin")"
  atomic_sync_dir "$plugin" "$target"
done

opro_step 4 6 "shell" "Installing presets, branding, and CLI tools..."
rm -rf "$LOCAL_SHARE/presets"
mkdir -p "$LOCAL_SHARE/presets" "$LOCAL_SHARE/branding"
cp -r "$REPO_DIR/presets/." "$LOCAL_SHARE/presets/"
if [[ "$INSTALL_MODE" == "standalone" && -d "$REPO_DIR/shell" ]]; then
  atomic_sync_dir "$REPO_DIR/shell" "$LOCAL_SHARE/shell"
  atomic_install_bin "$REPO_DIR/bin/opro-shell" "$LOCAL_BIN/opro-shell"
fi
if [[ "$INSTALL_MODE" == "standalone" && -d "$REPO_DIR/greeter" ]]; then
  rm -rf "$LOCAL_SHARE/greeter"
  mkdir -p "$LOCAL_SHARE/greeter"
  cp -r "$REPO_DIR/greeter/." "$LOCAL_SHARE/greeter/"
  chmod +x "$LOCAL_SHARE/greeter/launch-greeter" "$LOCAL_SHARE/greeter/session"
  [[ -f "$LOCAL_SHARE/greeter/greetd-login" ]] && chmod +x "$LOCAL_SHARE/greeter/greetd-login"
fi
if [[ "$INSTALL_MODE" == "standalone" && -f "$REPO_DIR/bin/opro-session" ]]; then
  atomic_install_bin "$REPO_DIR/bin/opro-session" "$LOCAL_BIN/opro-session"
  write_user_wayland_session
  install_system_wayland_session
fi
if [[ -d "$REPO_DIR/branding" ]]; then
  cp -r "$REPO_DIR/branding/." "$LOCAL_SHARE/branding/"
  if [[ -f "$REPO_DIR/branding/fastfetch.jsonc" ]]; then
    mkdir -p "$(dirname "$FASTFETCH_CONFIG")"
    if [[ ! -e "$FASTFETCH_CONFIG" ]]; then
      cp "$REPO_DIR/branding/fastfetch.jsonc" "$FASTFETCH_CONFIG"
    else
      echo "  Preserved existing fastfetch config: $FASTFETCH_CONFIG"
    fi
  fi
fi
atomic_install_bin "$REPO_DIR/bin/opro-preset" "$LOCAL_BIN/opro-preset"

  [[ -f "$HYPR_DIR/opro-colors.lua" ]] || printf '%s\n' '-- Generated by opro-theme' > "$HYPR_DIR/opro-colors.lua"
  [[ -f "$HYPR_DIR/opro-effects.lua" ]] || printf '%s\n' '-- Optional Opro effects overrides' > "$HYPR_DIR/opro-effects.lua"
  [[ -f "$HYPR_DIR/opro-monitors.lua" ]] || printf '%s\n' '-- Optional Opro monitor overrides' > "$HYPR_DIR/opro-monitors.lua"
  [[ -f "$HYPR_DIR/opro-colors.conf" ]] || printf '%s\n' '# Generated by opro-theme' > "$HYPR_DIR/opro-colors.conf"
  [[ -f "$HYPR_DIR/opro-effects.conf" ]] || printf '%s\n' '# Optional Opro effects overrides' > "$HYPR_DIR/opro-effects.conf"
  [[ -f "$HYPR_DIR/opro-monitors.conf" ]] || printf '%s\n' '# Optional Opro monitor overrides' > "$HYPR_DIR/opro-monitors.conf"
  if [[ ! -f "$HYPR_DIR/hyprland.lua" ]] || grep -q "AUTOGENERATED HYPRLAND CONFIG" "$HYPR_DIR/hyprland.lua" 2>/dev/null; then
    kb_layouts="us,fr"
    if [[ -f /etc/vconsole.conf ]]; then
      vc_xkb="$(awk -F= '/^XKBLAYOUT=/{gsub(/["'\'']/,"",$2); print $2; exit}' /etc/vconsole.conf 2>/dev/null || true)"
      vc_km="$(awk -F= '/^KEYMAP=/{gsub(/["'\'']/,"",$2); print $2; exit}' /etc/vconsole.conf 2>/dev/null || true)"
      raw_kb="${vc_xkb:-$vc_km}"
      raw_kb="$(printf '%s' "$raw_kb" | tr '[:upper:]' '[:lower:]')"
      case "$raw_kb" in
        fr*|azerty*) kb_layouts="fr,us" ;;
        be*) kb_layouts="be,us,fr" ;;
        de*|qwertz*) kb_layouts="de,us,fr" ;;
        uk|gb*) kb_layouts="gb,us,fr" ;;
        es*) kb_layouts="es,us,fr" ;;
        it*) kb_layouts="it,us,fr" ;;
        pt*|br*) kb_layouts="pt,us,fr" ;;
        ch*) kb_layouts="ch,us,fr" ;;
        ca*) kb_layouts="ca,us,fr" ;;
        dk*) kb_layouts="dk,us,fr" ;;
        se*|sv*) kb_layouts="se,us,fr" ;;
        no*) kb_layouts="no,us,fr" ;;
        us*|qwerty*|"") kb_layouts="us,fr" ;;
      esac
    fi
    cat > "$HYPR_DIR/hyprland.lua" <<LUA
-- Clean Hyprland 0.57+ Lua config generated by Opro standalone installer
hl.config({
  ecosystem = {
    no_update_news = true,
    no_donation_nag = true,
  },
  input = {
    kb_layout = "${kb_layouts}",
    kb_options = "grp:alt_shift_toggle",
  },
})

hl.monitor({
  output   = "",
  mode     = "preferred",
  position = "auto",
  scale    = "auto",
})

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

hl.on("hyprland.start", function()
  hl.exec_cmd("test -x /usr/lib/hyprpolkitagent/hyprpolkitagent && /usr/lib/hyprpolkitagent/hyprpolkitagent")
end)

hl.bind("SUPER + M", hl.dsp.exec_cmd((os.getenv("HOME") or "") .. "/.local/bin/opro-exec minimize"))

hl.bind("SUPER + left",  hl.dsp.focus({ direction = "left" }))
hl.bind("SUPER + right", hl.dsp.focus({ direction = "right" }))
hl.bind("SUPER + up",    hl.dsp.focus({ direction = "up" }))
hl.bind("SUPER + down",  hl.dsp.focus({ direction = "down" }))

for i = 1, 10 do
  local key = "code:" .. tostring(i + 9)
  hl.bind("SUPER + " .. key, hl.dsp.focus({ workspace = i }))
  hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

hl.bind("SUPER + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind("SUPER + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("opro-exec osd-volume up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("opro-exec osd-volume down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("opro-exec osd-volume mute"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("opro-exec osd-volume mic-mute"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("opro-exec osd-brightness up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("opro-exec osd-brightness down"), { locked = true, repeating = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("opro-exec osd-media next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("opro-exec osd-media play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("opro-exec osd-media play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("opro-exec osd-media prev"), { locked = true })

-- opro overrides (managed by install.sh / uninstall.sh)
package.loaded["opro"] = nil
pcall(require, "opro")
LUA
  else
    # Disable stock Hyprland autogenerated warning & welcome screen if present.
    sed -i '/autogenerated[[:space:]]*=[[:space:]]*true/d' "$HYPR_DIR/hyprland.lua"
    if ! grep -qE 'pcall\(require,[[:space:]]*"(hypr\.)?opro"\)' "$HYPR_DIR/hyprland.lua"; then
      cat >> "$HYPR_DIR/hyprland.lua" <<'LUA'

-- opro overrides (managed by install.sh / uninstall.sh)
package.loaded["opro"] = nil
pcall(require, "opro")
LUA
    fi
  fi
  # Migrate configs generated by older Opro releases: layout-independent
  # workspace keycodes, minimize on SUPER+M, and no SUPER+V conflict.
  if [[ -f "$HYPR_DIR/hyprland.lua" ]] && grep -q '^-- Clean Hyprland 0.57+ Lua config generated by Opro standalone installer' "$HYPR_DIR/hyprland.lua"; then
    python3 - "$HYPR_DIR/hyprland.lua" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
orig = p.read_text()
s = orig.replace(
    'hl.bind("SUPER + M", hl.dsp.exit())',
    'hl.bind("SUPER + M", hl.dsp.exec_cmd((os.getenv("HOME") or "") .. "/.local/bin/opro-exec minimize"))',
)
old = """for i = 1, 10 do
  local key = i % 10
  hl.bind("SUPER + " .. key, hl.dsp.focus({ workspace = i }))
  hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end"""
new = """for i = 1, 10 do
  local key = "code:" .. tostring(i + 9)
  hl.bind("SUPER + " .. key, hl.dsp.focus({ workspace = i }))
  hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end"""
s = s.replace(old, new)
if s != orig:
    p.write_text(s)
PY
  fi
  if [[ -f "$HYPR_DIR/hyprland.conf" ]] && grep -q '^# Clean Hyprland (< 0.57) Hyprlang config generated by Opro standalone installer' "$HYPR_DIR/hyprland.conf"; then
    python3 - "$HYPR_DIR/hyprland.conf" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
orig = p.read_text()
s = orig.replace("bind = SUPER, M, exit,", "bind = SUPER, M, exec, ~/.local/bin/opro-exec minimize")
s = s.replace("bind = SUPER, V, togglefloating,", "bind = SUPER, T, togglefloating,")
if "bind = SUPER, W, killactive," not in s:
    s = s.replace("bind = SUPER, Q, killactive,", "bind = SUPER, Q, killactive,\nbind = SUPER, W, killactive,")
if "bind = SUPER, F, fullscreen, 0" not in s:
    s = s.replace("bind = SUPER, T, togglefloating,", "bind = SUPER, T, togglefloating,\nbind = SUPER, F, fullscreen, 0")
for i in range(1, 11):
    num = i % 10
    s = re.sub(rf"^bind = SUPER, {num}, workspace, {i}$", f"bind = SUPER, code:{i + 9}, workspace, {i}", s, flags=re.M)
    s = re.sub(rf"^bind = SUPER SHIFT, {num}, movetoworkspace, {i}$", f"bind = SUPER SHIFT, code:{i + 9}, movetoworkspace, {i}", s, flags=re.M)
if s != orig:
    p.write_text(s)
PY
  fi
  if [[ ! -f "$HYPR_DIR/hyprland.conf" ]] && command -v Hyprland >/dev/null 2>&1; then
    hypr_ver="$(Hyprland --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+' | head -n1 || true)"
    if [[ "$hypr_ver" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
      if (( BASH_REMATCH[1] == 0 && BASH_REMATCH[2] < 57 )); then
        cat > "$HYPR_DIR/hyprland.conf" <<CONF
# Clean Hyprland (< 0.57) Hyprlang config generated by Opro standalone installer
monitor=,preferred,auto,1

input {
    kb_layout = ${kb_layouts:-us,fr}
    kb_options = grp:alt_shift_toggle
}

ecosystem {
    no_update_news = true
    no_donation_nag = true
}

env = XCURSOR_SIZE,24
env = HYPRCURSOR_SIZE,24

exec-once = test -x /usr/lib/hyprpolkitagent/hyprpolkitagent && /usr/lib/hyprpolkitagent/hyprpolkitagent

bind = SUPER, Return, exec, ~/.local/bin/opro-exec terminal
bind = SUPER, Q, killactive,
bind = SUPER, M, exec, ~/.local/bin/opro-exec minimize
bind = SUPER, W, killactive,
bind = SUPER, T, togglefloating,
bind = SUPER, F, fullscreen, 0

bind = SUPER, left, movefocus, l
bind = SUPER, right, movefocus, r
bind = SUPER, up, movefocus, u
bind = SUPER, down, movefocus, d

bind = SUPER, code:10, workspace, 1
bind = SUPER SHIFT, code:10, movetoworkspace, 1
bind = SUPER, code:11, workspace, 2
bind = SUPER SHIFT, code:11, movetoworkspace, 2
bind = SUPER, code:12, workspace, 3
bind = SUPER SHIFT, code:12, movetoworkspace, 3
bind = SUPER, code:13, workspace, 4
bind = SUPER SHIFT, code:13, movetoworkspace, 4
bind = SUPER, code:14, workspace, 5
bind = SUPER SHIFT, code:14, movetoworkspace, 5
bind = SUPER, code:15, workspace, 6
bind = SUPER SHIFT, code:15, movetoworkspace, 6
bind = SUPER, code:16, workspace, 7
bind = SUPER SHIFT, code:16, movetoworkspace, 7
bind = SUPER, code:17, workspace, 8
bind = SUPER SHIFT, code:17, movetoworkspace, 8
bind = SUPER, code:18, workspace, 9
bind = SUPER SHIFT, code:18, movetoworkspace, 9
bind = SUPER, code:19, workspace, 10
bind = SUPER SHIFT, code:19, movetoworkspace, 10

bind = SUPER, mouse_down, workspace, e+1
bind = SUPER, mouse_up, workspace, e-1
bindm = SUPER, mouse:272, movewindow
bindm = SUPER, mouse:273, resizewindow

# opro overrides (managed by install.sh / uninstall.sh)
source = ~/.config/hypr/opro.conf
CONF
      fi
    fi
  fi
  if [[ -f "$HYPR_DIR/hyprland.conf" ]] && ! grep -q "hypr/opro\.conf" "$HYPR_DIR/hyprland.conf"; then
    cat >> "$HYPR_DIR/hyprland.conf" <<'CONF'

# opro overrides (managed by install.sh / uninstall.sh)
source = ~/.config/hypr/opro.conf
CONF
  fi

  # Install managed frosted-glass terminal, prompt, and idle configs (preserving custom user files).
  xdg_cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
  install_managed_cfg() {
    local dst="$1" marker="$2" body="$3"
    mkdir -p "$(dirname "$dst")"
    if [[ ! -e "$dst" ]]; then
      printf '%s\n' "$body" > "$dst"
    fi
  }

  install_managed_cfg "$xdg_cfg/ghostty/config" "Managed by Opro" "# Managed by Opro
config-file = ?\"~/.local/state/opro/current/ghostty.conf\"
font-family = \"JetBrainsMono Nerd Font\"
font-size = 10
window-padding-x = 14
window-padding-y = 14
window-theme = ghostty
confirm-close-surface = false
gtk-toolbar-style = flat"

  install_managed_cfg "$xdg_cfg/foot/foot.ini" "Managed by Opro" "# Managed by Opro
[main]
include=~/.local/state/opro/current/foot.ini
term=xterm-256color
font=JetBrainsMono Nerd Font:size=10
pad=14x14
initial-window-mode=windowed"

  install_managed_cfg "$xdg_cfg/starship.toml" "Managed by Opro" "# Managed by Opro
add_newline = true
command_timeout = 200
format = \"[\$directory\$git_branch\$git_status](\$style)\$character\"

[character]
error_symbol = \"[✗](bold cyan)\"
success_symbol = \"[❯](bold cyan)\"

[directory]
truncation_length = 2
truncation_symbol = \"…/\"
style = \"cyan\"

[git_branch]
format = \"[\$branch](\$style) \"
style = \"italic cyan\"

[git_status]
format = '[\$all_status](\$style)'
style = \"cyan\""

  hypridle_body="$(cat <<'EOF'
# Managed by Opro
general {
    lock_cmd = ~/.local/bin/opro-exec lock
    before_sleep_cmd = ~/.local/bin/opro-exec lock
    after_sleep_cmd = hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'
}

listener {
    timeout = 300
    on-timeout = ~/.local/bin/opro-exec lock
}

listener {
    timeout = 330
    on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = "off" })'
    on-resume = hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'
}
EOF
)"
  install_managed_cfg "$HYPR_DIR/hypridle.conf" "Managed by Opro" "$hypridle_body"
  # Migrate legacy bare DPMS commands in-place without clobbering user timeouts.
  legacy_dpms='hyprctl dispatch '"dpms"
  if [[ -f "$HYPR_DIR/hypridle.conf" ]] && grep -q "Managed by Opro" "$HYPR_DIR/hypridle.conf" 2>/dev/null \
    && grep -qE "${legacy_dpms} (on|off)" "$HYPR_DIR/hypridle.conf" 2>/dev/null; then
    [[ -f "$HYPR_DIR/hypridle.conf.pre-opro" ]] || cp "$HYPR_DIR/hypridle.conf" "$HYPR_DIR/hypridle.conf.pre-opro"
    sed -i \
      -e "s|${legacy_dpms} on|hyprctl dispatch 'hl.dsp.dpms({ action = \"on\" })'|g" \
      -e "s|${legacy_dpms} off|hyprctl dispatch 'hl.dsp.dpms({ action = \"off\" })'|g" \
      "$HYPR_DIR/hypridle.conf"
  fi

  ensure_nerd_font

  if [[ -d /usr/share/icons/Papirus-Dark || -d /usr/share/icons/Papirus ]]; then
    gtk_icon_theme="Papirus-Dark"
    [[ -d /usr/share/icons/Papirus-Dark ]] || gtk_icon_theme="Papirus"
    for gtk_ver in gtk-3.0 gtk-4.0; do
      gtk_ini="$xdg_cfg/$gtk_ver/settings.ini"
      if [[ ! -f "$gtk_ini" ]]; then
        mkdir -p "$(dirname "$gtk_ini")"
        cat > "$gtk_ini" <<GTKEOF
[Settings]
gtk-icon-theme-name=${gtk_icon_theme}
gtk-application-prefer-dark-theme=1
GTKEOF
      fi
    done
    if command -v gsettings >/dev/null 2>&1; then
      cur_icon="$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'" || true)"
      if [[ -z "$cur_icon" || "$cur_icon" == "Adwaita" ]]; then
        gsettings set org.gnome.desktop.interface icon-theme "$gtk_icon_theme" >/dev/null 2>&1 || true
      fi
    fi
  fi

  bashrc="${HOME}/.bashrc"
  if [[ -w "$HOME" ]]; then
    if [[ ! -f "$bashrc" ]]; then
      : > "$bashrc"
    fi
    if ! grep -q "# >>> opro >>>" "$bashrc" 2>/dev/null; then
      cat >> "$bashrc" <<'BASHRC'

# >>> opro >>>
export PATH="$HOME/.local/bin:$PATH"
if command -v starship >/dev/null 2>&1; then
  eval "$(starship init bash)"
fi
# <<< opro <<<
BASHRC
    fi
  fi

if [[ "$BUILD_APP" == true ]]; then
  opro_step 5 6 "apps" "Installing standalone Opro apps..."
  install_apps 68 20
else
  opro_step 5 6 "apps" "Skipping standalone app builds (--no-build)."
fi
configure_default_mimes

if [[ -n "${OPRO_LANGUAGE:-}" ]]; then
  case "${OPRO_LANGUAGE,,}" in
    en|fr|es|da|ar)
      mkdir -p "$CONFIG_DIR"
      printf '%s\n' "${OPRO_LANGUAGE,,}" > "$CONFIG_DIR/language"
      ;;
    *)
      echo "Note: ignoring unsupported language '${OPRO_LANGUAGE}' (supported: en, fr, es, da, ar)" >&2
      ;;
  esac
fi

opro_step 6 6 "apply" "Applying preset '$PRESET' and theme '$THEME'..."
EXISTING_PRESET="$(cat "$CONFIG_DIR/opro-preset" 2>/dev/null | tr -d '[:space:]' || true)"
if [[ -f "$CONFIG_DIR/shell.json" && -n "$EXISTING_PRESET" && "$EXISTING_PRESET" == "$PRESET" ]]; then
  OPRO_MODE="$INSTALL_MODE" "$LOCAL_BIN/opro-preset" apply "$PRESET" --keep-layout
else
  OPRO_MODE="$INSTALL_MODE" "$LOCAL_BIN/opro-preset" apply "$PRESET"
fi
ACTIVE_THEME=""
[[ -f "$STATE_DIR/current/theme.name" ]] && ACTIVE_THEME="$(tr -d '[:space:]' < "$STATE_DIR/current/theme.name" || true)"
if [[ "$THEME_EXPLICIT" == true || -z "$ACTIVE_THEME" ]]; then
  OPRO_MODE="$INSTALL_MODE" "$LOCAL_BIN/opro-theme" set "$THEME" --standalone >/dev/null 2>&1 || echo "Note: theme '$THEME' copied; run 'opro theme $THEME' inside your session."
else
  OPRO_MODE="$INSTALL_MODE" "$LOCAL_BIN/opro-theme" sync-current >/dev/null 2>&1 || true
  echo "  Preserved active theme: $ACTIVE_THEME"
fi
# Repair legacy nightlight Lua that called Omarchy's `o` helper without a guard;
# standalone Hyprland has no global `o` and errors with "attempt to index a nil value".
if [[ -f "$HYPR_DIR/opro-nightlight.lua" ]] \
  && grep -q 'o\.launch_on_start' "$HYPR_DIR/opro-nightlight.lua"; then
  printf '%s\n' '-- Managed by Opro Night Light Schedule' \
    'hl.on("hyprland.start", function() hl.exec_cmd("hyprsunset") end)' \
    > "$HYPR_DIR/opro-nightlight.lua"
fi
if [[ "$INSTALL_MODE" == "standalone" && "${OPRO_SKIP_GREETER:-0}" != "1" && "${OPRO_PRESET_NO_RELOAD:-0}" != "1" && -x "$LOCAL_BIN/opro-greeter" ]] && command -v greetd >/dev/null 2>&1; then
  # Refresh greeter assets and PAM stack when Opro greeter is already configured,
  # explicitly requested via OPRO_FORCE_GREETER=1, or no competing DM is enabled.
  _opro_greeter_args=("${USER:-}")
  _opro_other_dm=false
  if command -v systemctl >/dev/null 2>&1; then
    for _dm in sddm gdm lightdm lxdm ly; do
      if systemctl is-enabled "${_dm}.service" >/dev/null 2>&1; then
        _opro_other_dm=true
        break
      fi
    done
  fi
  if [[ "${OPRO_FORCE_GREETER:-0}" == "1" ]] \
    || { [[ -f /etc/greetd/config.toml ]] && grep -qF '/usr/share/opro/greeter/launch-greeter' /etc/greetd/config.toml 2>/dev/null; } \
    || [[ "$_opro_other_dm" != true ]]; then
    _opro_greeter_args+=(--force)
  fi
  "$LOCAL_BIN/opro-greeter" enable "${_opro_greeter_args[@]}" || echo "Note: enable Opro login screen later with: opro greeter enable --force"
fi
if [[ "${OPRO_NO_LIVE_SESSION:-0}" != "1" ]] && command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  if hyprctl reload >/dev/null 2>&1; then
    errs="$(hyprctl configerrors 2>/dev/null || true)"
    if [[ -n "$(printf '%s' "$errs" | tr -d '[:space:]')" ]]; then
      echo "Warning: Hyprland reported config errors: $errs" >&2
    fi
  fi
  if [[ "$INSTALL_MODE" == "standalone" ]]; then
    if [[ "${OPRO_DEFER_SHELL_RESTART:-0}" != "1" ]]; then
      "$LOCAL_BIN/opro-shell" restart >/dev/null 2>&1 || true
    fi
    "$LOCAL_BIN/opro-theme" apply-current >/dev/null 2>&1 || true
  fi
fi

if [[ "$LAUNCH_WELCOME" == true && -n "${WAYLAND_DISPLAY:-}" ]]; then
  if [[ -x "$LOCAL_BIN/opro-settings" ]]; then
    nohup "$LOCAL_BIN/opro-settings" --welcome >/dev/null 2>&1 &
  elif command -v opro-settings >/dev/null 2>&1; then
    nohup opro-settings --welcome >/dev/null 2>&1 &
  fi
fi

opro_emit_progress 100 "apply" "Opro installed in $(opro_elapsed_str)!"
echo
printf '%sOpro installed successfully in %s!%s\n' "$C_OK" "$(opro_elapsed_str)" "$C_RESET"
if [[ "$INSTALL_MODE" == "standalone" ]]; then
  if [[ -z "${WAYLAND_DISPLAY:-}" && -z "${DISPLAY:-}" ]]; then
    echo "  Minimal TTY detected: run 'opro-session' to launch your Opro desktop."
  fi
  if [[ ! -f /usr/local/share/wayland-sessions/opro.desktop && ! -f /usr/share/wayland-sessions/opro.desktop ]]; then
    echo "  Session entry:    $(dirname "$LOCAL_SHARE")/wayland-sessions/opro.desktop (user-local)"
    echo "                    Install the Opro package or run with root access to add the GDM/SDDM/LightDM entry."
  fi
fi
echo "  Manage anytime:   opro status | doctor | settings | store | devices | monitor | backup | network | disks | audio | files | welcome | update | preset <mode> | theme <slug>"
echo "  Uninstall anytime: opro uninstall [--restore-backup]"
