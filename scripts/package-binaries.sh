#!/usr/bin/env bash
# Build all Opro Qt apps and package a prebuilt, zero-compile bundle:
#   opro-bin-<ver>-x86_64.tar.gz  (usr/bin, usr/share/{applications,icons,licenses,opro})
# Usage: package-binaries.sh [tag] [outdir] [--no-build]

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_VER="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo 2.0.0)"
TAG="${1:-v${DEFAULT_VER}}"
VER="${TAG#v}"
OUT_DIR="${2:-$ROOT_DIR/dist}"
NO_BUILD=false
[[ "${3:-}" == "--no-build" ]] && NO_BUILD=true
ARCH="${OPRO_BIN_ARCH:-x86_64}"
ARCHIVE="opro-bin-${VER}-${ARCH}.tar.gz"
APPS=(opro-settings opro-store opro-devices opro-monitor opro-backup opro-network opro-disks opro-audio opro-files opro-installer)

STAGE_PARENT="$(mktemp -d)"
STAGE="$STAGE_PARENT/opro-bin-${VER}"
trap 'rm -rf "$STAGE_PARENT"' EXIT
mkdir -p "$OUT_DIR" "$STAGE/usr"

for app in "${APPS[@]}"; do
  dir="$ROOT_DIR/apps/$app"
  [[ -d "$dir" ]] || { echo "package-binaries: missing $dir" >&2; exit 1; }
  if [[ "$NO_BUILD" != true ]]; then
    (cd "$dir" && ./bin/build)
  fi
  cmake --install "$dir/build" --prefix "$STAGE/usr" >/dev/null
done
if [[ -d "$ROOT_DIR/apps/opro-probe" ]]; then
  if [[ "$NO_BUILD" != true ]]; then
    (cd "$ROOT_DIR/apps/opro-probe" && ./bin/build)
  fi
  cmake --install "$ROOT_DIR/apps/opro-probe/build" --prefix "$STAGE/usr" >/dev/null
fi

SHARE="$STAGE/usr/share/opro"
mkdir -p "$SHARE" "$STAGE/usr/bin"
for item in bin lib shell greeter wayland-sessions plymouth presets themes themed plugins branding; do
  [[ -d "$ROOT_DIR/$item" ]] && cp -a "$ROOT_DIR/$item" "$SHARE/$item"
done
find "$SHARE/bin" -maxdepth 1 -type f -exec chmod 755 {} + 2>/dev/null || true
find "$SHARE" -name '__pycache__' -prune -exec rm -rf {} + 2>/dev/null || true
cp "$ROOT_DIR/VERSION" "$SHARE/VERSION"
cp "$ROOT_DIR/install.sh" "$ROOT_DIR/uninstall.sh" "$SHARE/"
for tool in opro opro-preset opro-theme opro-theme-helper opro-exec opro-input-method opro-shell opro-shell-ipc opro-ai-quota opro-updates opro-greeter opro-session opro-plymouth; do
  [[ -f "$ROOT_DIR/bin/$tool" ]] && install -m755 "$ROOT_DIR/bin/$tool" "$STAGE/usr/bin/$tool"
done
[[ -f "$ROOT_DIR/wayland-sessions/opro.desktop" ]] && install -Dm644 "$ROOT_DIR/wayland-sessions/opro.desktop" "$STAGE/usr/share/wayland-sessions/opro.desktop"

tar -C "$STAGE_PARENT" -czf "$OUT_DIR/$ARCHIVE" "opro-bin-${VER}"

(
  cd "$OUT_DIR"
  touch SHA256SUMS
  grep -v " ${ARCHIVE}\$" SHA256SUMS > SHA256SUMS.tmp || true
  sha256sum "$ARCHIVE" >> SHA256SUMS.tmp
  mv SHA256SUMS.tmp SHA256SUMS
  sha256sum -c --ignore-missing SHA256SUMS
)
echo "Packaged $OUT_DIR/$ARCHIVE"
