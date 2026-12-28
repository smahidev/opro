#!/usr/bin/env bash
# Opro web installer: downloads the latest prebuilt release, verifies SHA-256,
# then opens the GUI installer (or runs a headless install).
#   curl -fsSL https://raw.githubusercontent.com/smahidev/opro/master/scripts/get-opro.sh | bash
# Options: --version <tag>  --cli  --dry-run  --mode <omarchy|standalone|apps-only>

set -euo pipefail

REPO="${OPRO_REPO_SLUG:-smahidev/opro}"
API_BASE="${OPRO_API_BASE:-https://api.github.com}"
DL_BASE="${OPRO_DL_BASE:-https://github.com}"
TAG=""
FORCE_CLI=false
DRY_RUN=false
MODE="auto"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) TAG="${2:?--version needs a tag}"; shift 2 ;;
    --cli) FORCE_CLI=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    --mode) MODE="${2:?--mode needs a value}"; shift 2 ;;
    -h|--help)
      sed -n '2,6p' "$0" 2>/dev/null || true
      exit 0
      ;;
    *) echo "get-opro: unknown option '$1'" >&2; exit 1 ;;
  esac
done

need() { command -v "$1" >/dev/null 2>&1 || { echo "get-opro: '$1' is required" >&2; exit 1; }; }
need curl; need tar; need sha256sum

ARCH="$(uname -m)"
[[ "$ARCH" == "x86_64" ]] || { echo "get-opro: prebuilt bundles are x86_64 only (found $ARCH). Build from source instead." >&2; exit 1; }

if [[ -z "$TAG" ]]; then
  TAG="$(curl -fsSL "$API_BASE/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
  [[ -n "$TAG" ]] || { echo "get-opro: could not resolve the latest release" >&2; exit 1; }
fi
VER="${TAG#v}"
ARCHIVE="opro-bin-${VER}-${ARCH}.tar.gz"
URL="$DL_BASE/$REPO/releases/download/$TAG/$ARCHIVE"
SUMS_URL="$DL_BASE/$REPO/releases/download/$TAG/SHA256SUMS"

echo "Opro $TAG"
echo "  bundle:    $URL"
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

tar -C "$WORK" -xzf "$WORK/$ARCHIVE"
BUNDLE="$WORK/opro-bin-${VER}"
[[ -d "$BUNDLE/usr" ]] || { echo "get-opro: unexpected bundle layout" >&2; exit 1; }

# Keep a stable copy so the GUI installer / uninstaller remain available.
KEEP="${XDG_DATA_HOME:-$HOME/.local/share}/opro/bundle"
rm -rf "$KEEP"
mkdir -p "$(dirname "$KEEP")"
cp -a "$BUNDLE" "$KEEP"
INSTALL="$KEEP/usr/share/opro/install.sh"

if [[ "$FORCE_CLI" != true && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) && -x "$KEEP/usr/bin/opro-installer" ]]; then
  echo "Opening the Opro Setup wizard..."
  exec "$KEEP/usr/bin/opro-installer" --repo "$KEEP/usr/share/opro"
fi

echo "Running headless install (mode: $MODE)..."
exec bash "$INSTALL" --mode "$MODE" --prebuilt "$KEEP" --yes
