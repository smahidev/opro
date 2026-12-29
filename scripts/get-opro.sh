#!/usr/bin/env bash
# Opro web installer: detects your Linux distro, downloads the right release
# artifact (prebuilt bundle on Arch/Omarchy x86_64, source tarball on other
# distros or architectures), verifies SHA-256, and opens the GUI wizard or
# runs a headless install.
#   curl -fsSL https://raw.githubusercontent.com/smahidev/opro/master/scripts/get-opro.sh | bash
# Options: --version <tag>  --cli  --dry-run  --mode <auto|omarchy|standalone|apps-only>  --no-deps  --no-build

set -euo pipefail

REPO="${OPRO_REPO_SLUG:-smahidev/opro}"
API_BASE="${OPRO_API_BASE:-https://api.github.com}"
DL_BASE="${OPRO_DL_BASE:-https://github.com}"
TAG=""
FORCE_CLI=false
DRY_RUN=false
MODE="auto"
INSTALL_DEPS=true
NO_BUILD=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) TAG="${2:?--version needs a tag}"; shift 2 ;;
    --cli) FORCE_CLI=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    --mode) MODE="${2:?--mode needs a value}"; shift 2 ;;
    --no-deps) INSTALL_DEPS=false; shift ;;
    --no-build) NO_BUILD=true; shift ;;
    -h|--help)
      sed -n '2,7p' "$0" 2>/dev/null || true
      exit 0
      ;;
    *) echo "get-opro: unknown option '$1'" >&2; exit 1 ;;
  esac
done

detect_distro() {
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
      printf '%s\n' "arch"; return 0 ;;
    fedora|nobara|bazzite|silverblue|kinoite)
      printf '%s\n' "fedora"; return 0 ;;
    ubuntu|debian|pop|linuxmint|elementary|zorin|kali|neon)
      printf '%s\n' "debian"; return 0 ;;
    opensuse*|suse*)
      printf '%s\n' "opensuse"; return 0 ;;
  esac

  case " $id_like " in
    *" arch "*) printf '%s\n' "arch" ;;
    *" fedora "*|*" rhel "*) printf '%s\n' "fedora" ;;
    *" debian "*|*" ubuntu "*) printf '%s\n' "debian" ;;
    *" suse "*|*" opensuse "*) printf '%s\n' "opensuse" ;;
    *) printf '%s\n' "unknown" ;;
  esac
}

need() { command -v "$1" >/dev/null 2>&1 || { echo "get-opro: '$1' is required" >&2; exit 1; }; }
need curl; need tar; need sha256sum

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
    echo "get-opro: need root, sudo, or pkexec to install packages" >&2
    return 1
  fi
}

ARCH="$(uname -m)"
DISTRO="$(detect_distro)"

if [[ -z "$TAG" ]]; then
  TAG="$(curl -fsSL "$API_BASE/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
  [[ -n "$TAG" ]] || { echo "get-opro: could not resolve the latest release" >&2; exit 1; }
fi
VER="${TAG#v}"

USE_PREBUILT=false
if [[ ( "$DISTRO" == "arch" || "$DISTRO" == "omarchy" ) && "$ARCH" == "x86_64" ]]; then
  USE_PREBUILT=true
  ARCHIVE="opro-bin-${VER}-${ARCH}.tar.gz"
  EFFECTIVE_MODE="$MODE"
else
  ARCHIVE="opro-${VER}.tar.gz"
  EFFECTIVE_MODE="apps-only"
fi

URL="$DL_BASE/$REPO/releases/download/$TAG/$ARCHIVE"
SUMS_URL="$DL_BASE/$REPO/releases/download/$TAG/SHA256SUMS"

echo "Opro $TAG (distro: $DISTRO, arch: $ARCH, mode: $EFFECTIVE_MODE)"
echo "  artifact:  $URL"
echo "  checksums: $SUMS_URL"
if [[ "$DRY_RUN" == true ]]; then
  echo "(dry run: nothing downloaded)"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
curl -fL --progress-bar -o "$WORK/$ARCHIVE" "$URL"
curl -fsSL -o "$WORK/SHA256SUMS" "$SUMS_URL"
(cd "$WORK" && grep " ${ARCHIVE}\$" SHA256SUMS | sha256sum -c -) || { echo "get-opro: checksum verification FAILED" >&2; exit 1; }

KEEP="${XDG_DATA_HOME:-$HOME/.local/share}/opro/bundle"
rm -rf "$KEEP"
mkdir -p "$(dirname "$KEEP")"

install_args=(--mode "$EFFECTIVE_MODE" --yes)
[[ "$INSTALL_DEPS" == true ]] && install_args+=(--install-deps)
[[ "$NO_BUILD" == true ]] && install_args+=(--no-build)

if [[ "$USE_PREBUILT" == true ]]; then
  tar -C "$WORK" -xzf "$WORK/$ARCHIVE"
  BUNDLE="$WORK/opro-bin-${VER}"
  [[ -d "$BUNDLE/usr" ]] || { echo "get-opro: unexpected bundle layout" >&2; exit 1; }
  cp -a "$BUNDLE" "$KEEP"
  INSTALL="$KEEP/usr/share/opro/install.sh"

  LIBS_OK=true
  if command -v ldd >/dev/null 2>&1 && [[ -x "$KEEP/usr/bin/opro-installer" ]]; then
    if ldd "$KEEP/usr/bin/opro-installer" 2>/dev/null | grep -q "not found"; then
      LIBS_OK=false
    fi
  fi

  if [[ "$FORCE_CLI" != true && "$LIBS_OK" != true && "$INSTALL_DEPS" == true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) ]] && command -v pacman >/dev/null 2>&1; then
    echo "Installing Qt 6 runtime for the Opro Setup GUI..."
    if run_privileged pacman -Syu --needed --noconfirm qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-5compat qt6-wayland ttf-jetbrains-mono-nerd; then
      LIBS_OK=true
      if command -v ldd >/dev/null 2>&1 && ldd "$KEEP/usr/bin/opro-installer" 2>/dev/null | grep -q "not found"; then
        LIBS_OK=false
      fi
    fi
  fi

  if [[ "$FORCE_CLI" != true && "$LIBS_OK" == true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) && -x "$KEEP/usr/bin/opro-installer" ]]; then
    echo "Opening the Opro Setup wizard..."
    exec "$KEEP/usr/bin/opro-installer" --repo "$KEEP/usr/share/opro"
  fi

  echo "Running prebuilt install (mode: $EFFECTIVE_MODE)..."
  bash "$INSTALL" --prebuilt "$KEEP" "${install_args[@]}"
  if [[ "$FORCE_CLI" != true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) && -x "$KEEP/usr/bin/opro-installer" ]]; then
    echo "Dependencies ready. Launch 'opro setup' anytime to switch presets or themes."
  fi
  exit 0
fi

tar -C "$WORK" -xzf "$WORK/$ARCHIVE"
SRC="$WORK/opro-${VER}"
[[ -f "$SRC/install.sh" ]] || { echo "get-opro: unexpected source archive layout" >&2; exit 1; }
mkdir -p "$KEEP"
cp -a "$SRC" "$KEEP/src"
if [[ "$FORCE_CLI" != true && "$NO_BUILD" != true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) ]]; then
  echo "Preparing Opro Setup GUI from source (mode: apps-only)..."
  prep_args=(--mode apps-only --no-build --yes)
  [[ "$INSTALL_DEPS" == true ]] && prep_args+=(--install-deps)
  bash "$KEEP/src/install.sh" "${prep_args[@]}"
  if (cd "$KEEP/src/apps/opro-installer" && ./bin/build) && [[ -x "$KEEP/src/apps/opro-installer/build/opro-installer" ]]; then
    echo "Opening the Opro Setup wizard..."
    exec "$KEEP/src/apps/opro-installer/build/opro-installer" --repo "$KEEP/src"
  fi
  echo "Note: could not launch Opro Setup GUI; falling back to headless install."
fi
echo "Building & installing Opro from source (mode: apps-only)..."
exec bash "$KEEP/src/install.sh" "${install_args[@]}"
