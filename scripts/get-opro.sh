#!/usr/bin/env bash
# Opro web installer: auto-detects your Linux distro, downloads the right
# release artifact (prebuilt bundle on Arch x86_64, source tarball on
# other distros or architectures), verifies SHA-256, and opens Opro Setup or
# runs a headless install.
#   curl -fsSL https://raw.githubusercontent.com/smahidev/opro/master/scripts/get-opro.sh | bash
# Options: --version <tag>  --cli  --dry-run  --no-deps  --no-build

set -euo pipefail

main() {
local REPO="${OPRO_REPO_SLUG:-smahidev/opro}"
local API_BASE="${OPRO_API_BASE:-https://api.github.com}"
local DL_BASE="${OPRO_DL_BASE:-https://github.com}"
local TAG=""
local FORCE_CLI=false
local DRY_RUN=false
local INSTALL_DEPS=true
local NO_BUILD=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) shift 2 ;;
    --mode=*) shift ;;
    --version) TAG="${2:?--version needs a tag}"; shift 2 ;;
    --cli) FORCE_CLI=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    --no-deps) INSTALL_DEPS=false; shift ;;
    --no-build) NO_BUILD=true; shift ;;
    -h|--help)
      cat <<'EOF'
Opro web installer: auto-detects your Linux distro, downloads the right
release artifact (prebuilt bundle on Arch x86_64, source tarball on
other distros or architectures), verifies SHA-256, and opens Opro Setup or
runs a headless install.
  curl -fsSL https://raw.githubusercontent.com/smahidev/opro/master/scripts/get-opro.sh | bash
Options: --version <tag>  --cli  --dry-run  --no-deps  --no-build
EOF
      exit 0
      ;;
    *) echo "get-opro: unknown option '$1'" >&2; exit 1 ;;
  esac
done

C_ACCENT=""
C_DIM=""
C_OK=""
C_RESET=""
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_ACCENT=$'\033[1;36m'
  C_DIM=$'\033[2m'
  C_OK=$'\033[1;32m'
  C_RESET=$'\033[0m'
fi

step_msg() {
  local idx="$1" total="$2" text="$3"
  printf '%s[%s/%s]%s %s\n' "$C_ACCENT" "$idx" "$total" "$C_RESET" "$text"
}

detect_distro() {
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

detect_distro_pretty() {
  local distro="$1"
  local os_release="${OPRO_OS_RELEASE:-/etc/os-release}"
  if [[ -f "$os_release" ]]; then
    local pretty
    pretty="$(awk -F= '/^PRETTY_NAME=/{sub(/^PRETTY_NAME=/,""); gsub(/^"|"$/,""); print; exit}' "$os_release")"
    if [[ -n "$pretty" ]]; then
      printf '%s\n' "$pretty"
      return 0
    fi
  fi
  printf '%s\n' "$distro"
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
DISTRO_PRETTY="$(detect_distro_pretty "$DISTRO")"

step_msg 1 3 "Detecting system & latest Opro release..."
if [[ -z "$TAG" ]]; then
  TAG="$(curl -fsSL "$API_BASE/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
  [[ -n "$TAG" ]] || { echo "get-opro: could not resolve the latest release" >&2; exit 1; }
fi
if [[ ! "$TAG" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
  echo "get-opro: invalid version tag '$TAG'" >&2
  exit 1
fi
VER="${TAG#v}"

USE_PREBUILT=false
if [[ "$DISTRO" == "arch" && "$ARCH" == "x86_64" ]]; then
  USE_PREBUILT=true
  ARCHIVE="opro-bin-${VER}-${ARCH}.tar.gz"
else
  ARCHIVE="opro-${VER}.tar.gz"
fi

URL="$DL_BASE/$REPO/releases/download/$TAG/$ARCHIVE"
SUMS_URL="$DL_BASE/$REPO/releases/download/$TAG/SHA256SUMS"

printf '  %sOpro %s · %s (%s, auto-detected)%s\n' "$C_OK" "$TAG" "$DISTRO_PRETTY" "$ARCH" "$C_RESET"
printf '  %sartifact:  %s%s\n' "$C_DIM" "$URL" "$C_RESET"
printf '  %schecksums: %s%s\n' "$C_DIM" "$SUMS_URL" "$C_RESET"
if [[ "$DRY_RUN" == true ]]; then
  echo "(dry run: nothing downloaded)"
  exit 0
fi

step_msg 2 3 "Downloading & verifying SHA-256..."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
curl -fL --progress-bar -o "$WORK/$ARCHIVE" "$URL"
curl -fsSL -o "$WORK/SHA256SUMS" "$SUMS_URL"
(cd "$WORK" && awk -v f="$ARCHIVE" '$2 == f { found=1; print } END { exit !found }' SHA256SUMS | sha256sum -c -) || { echo "get-opro: checksum verification FAILED" >&2; exit 1; }

KEEP="${XDG_DATA_HOME:-$HOME/.local/share}/opro/bundle"
rm -rf "$KEEP"
mkdir -p "$(dirname "$KEEP")"

install_args=(--yes)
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
    echo "  Installing Qt 6 runtime for Opro Setup..."
    if run_privileged pacman -Syu --needed --noconfirm qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-5compat qt6-wayland ttf-jetbrains-mono-nerd; then
      LIBS_OK=true
      if command -v ldd >/dev/null 2>&1 && ldd "$KEEP/usr/bin/opro-installer" 2>/dev/null | grep -q "not found"; then
        LIBS_OK=false
      fi
    fi
  fi

  if [[ "$FORCE_CLI" != true && "$LIBS_OK" == true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) && -x "$KEEP/usr/bin/opro-installer" ]]; then
    step_msg 3 3 "Launching Opro Setup..."
    rm -rf "$WORK"
    trap - EXIT
    exec "$KEEP/usr/bin/opro-installer" --repo "$KEEP/usr/share/opro"
  fi

  step_msg 3 3 "Installing Opro ($DISTRO_PRETTY)..."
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

if [[ "$ARCH" == "x86_64" && "$NO_BUILD" != true ]]; then
  PKG_FILE=""
  if [[ "$DISTRO" == "fedora" || "$DISTRO" == "opensuse" ]]; then
    CAND_PKG="opro-apps-${VER}-1.x86_64.rpm"
    if awk -v f="$CAND_PKG" '$2 == f { found=1 } END { exit !found }' "$WORK/SHA256SUMS" 2>/dev/null; then
      PKG_FILE="$CAND_PKG"
    fi
  elif [[ "$DISTRO" == "debian" ]]; then
    CAND_PKG="opro-apps_${VER}_amd64.deb"
    if awk -v f="$CAND_PKG" '$2 == f { found=1 } END { exit !found }' "$WORK/SHA256SUMS" 2>/dev/null; then
      PKG_FILE="$CAND_PKG"
    fi
  fi
  if [[ -n "$PKG_FILE" ]]; then
    echo "  Downloading prebuilt native package ${PKG_FILE}..."
    if curl -fL --progress-bar -o "$WORK/$PKG_FILE" "$DL_BASE/$REPO/releases/download/$TAG/$PKG_FILE" \
      && (cd "$WORK" && awk -v f="$PKG_FILE" '$2 == f { found=1; print } END { exit !found }' SHA256SUMS | sha256sum -c -); then
      if [[ "$DISTRO" == "fedora" ]]; then
        run_privileged dnf install -y "$WORK/$PKG_FILE" || echo "Note: native RPM install failed; will fall back to building from source."
      elif [[ "$DISTRO" == "opensuse" ]]; then
        run_privileged zypper --non-interactive install --allow-unsigned-rpm "$WORK/$PKG_FILE" || echo "Note: native RPM install failed; will fall back to building from source."
      elif [[ "$DISTRO" == "debian" ]]; then
        # apt drops privileges to _apt while opening local package files.
        # mktemp creates WORK as 0700, so expose only this verified public
        # release artifact to apt's sandbox.
        chmod 755 "$WORK"
        chmod 644 "$WORK/$PKG_FILE"
        run_privileged apt-get update -qq || true
        run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y "$WORK/$PKG_FILE" || echo "Note: native DEB install failed; will fall back to building from source."
      fi
    else
      echo "Note: could not verify ${PKG_FILE}; will fall back to building from source."
    fi
  fi
fi

if [[ "$FORCE_CLI" != true && "$NO_BUILD" != true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) ]]; then
  if [[ -x /usr/bin/opro-installer ]]; then
    step_msg 3 3 "Launching Opro Setup..."
    rm -rf "$WORK"
    trap - EXIT
    exec /usr/bin/opro-installer --repo "$KEEP/src"
  fi
  step_msg 3 3 "Launching Opro Setup..."
  prep_args=(--no-build --yes)
  [[ "$INSTALL_DEPS" == true ]] && prep_args+=(--install-deps)
  bash "$KEEP/src/install.sh" "${prep_args[@]}"
  if (cd "$KEEP/src/apps/opro-installer" && ./bin/build) && [[ -x "$KEEP/src/apps/opro-installer/build/opro-installer" ]]; then
    rm -rf "$WORK"
    trap - EXIT
    exec "$KEEP/src/apps/opro-installer/build/opro-installer" --repo "$KEEP/src"
  fi
  echo "Note: could not launch Opro Setup GUI; falling back to headless install."
fi
step_msg 3 3 "Installing Opro ($DISTRO_PRETTY)..."
rm -rf "$WORK"
trap - EXIT
exec bash "$KEEP/src/install.sh" "${install_args[@]}"
}

main "$@"
