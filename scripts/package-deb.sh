#!/usr/bin/env bash
# Package Opro Qt 6 apps + CLI helpers + themes into a Debian/Ubuntu .deb artifact.
# Usage: package-deb.sh [tag] [outdir] [--no-build]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_VER="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo 2.3.0)"
TAG="${1:-v${DEFAULT_VER}}"
VER="${TAG#v}"
OUT_DIR="${2:-$ROOT_DIR/dist}"
NO_BUILD=false
[[ "${3:-}" == "--no-build" ]] && NO_BUILD=true
DEB_ARCH="${OPRO_DEB_ARCH:-amd64}"
PKG_NAME="opro-apps_${VER}_${DEB_ARCH}.deb"
APPS=(opro-settings opro-store opro-devices opro-monitor opro-backup opro-network opro-disks opro-audio opro-files opro-installer)

command -v dpkg-deb >/dev/null 2>&1 || { echo "package-deb: dpkg-deb not installed" >&2; exit 1; }

STAGE_PARENT="$(mktemp -d)"
STAGE="$STAGE_PARENT/opro-apps_${VER}_${DEB_ARCH}"
trap 'rm -rf "$STAGE_PARENT"' EXIT
mkdir -p "$OUT_DIR" "$STAGE/DEBIAN" "$STAGE/usr/bin" "$STAGE/usr/share/opro"

for app in "${APPS[@]}"; do
  dir="$ROOT_DIR/apps/$app"
  [[ -d "$dir" ]] || { echo "package-deb: missing $dir" >&2; exit 1; }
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

for item in lib themes themed branding plymouth; do
  [[ -d "$ROOT_DIR/$item" ]] && cp -a "$ROOT_DIR/$item" "$STAGE/usr/share/opro/$item"
done
printf '%s\n' "$VER" > "$STAGE/usr/share/opro/VERSION"
for tool in opro opro-theme opro-theme-helper opro-exec opro-input-method opro-ai-quota opro-updates opro-session opro-plymouth; do
  [[ -f "$ROOT_DIR/bin/$tool" ]] && install -m755 "$ROOT_DIR/bin/$tool" "$STAGE/usr/bin/$tool"
done
install -Dm644 "$ROOT_DIR/wayland-sessions/opro.desktop" "$STAGE/usr/share/wayland-sessions/opro.desktop"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: opro-apps
Version: ${VER}
Section: utils
Priority: optional
Architecture: ${DEB_ARCH}
Maintainer: Opro Contributors <dev.smahi@gmail.com>
Depends: libqt6core6t64 | libqt6core6, libqt6gui6t64 | libqt6gui6, libqt6dbus6t64 | libqt6dbus6, libqt6network6t64 | libqt6network6, libqt6qml6, libqt6quick6, libqt6quickcontrols2-6, libqt6svg6, qt6-wayland, qt6-image-formats-plugins, qml6-module-qtquick-controls, qml6-module-qtquick-layouts, qml6-module-qtquick-templates, qml6-module-qtquick-window, qml6-module-qtqml-workerscript, jq, python3, curl, pkexec | policykit-1
Homepage: https://github.com/smahidev/opro
Description: Opro frosted-glass Qt 6 desktop utility suite and themes
 Includes Opro Settings, Store, Devices, Monitor, Backup, Network, Disks,
 Audio, Files, and Opro Setup/Updater along with 32 themes (8 flagship + 24 ports).
EOF

dpkg-deb --build --root-owner-group "$STAGE" "$OUT_DIR/$PKG_NAME"
echo "Packaged $OUT_DIR/$PKG_NAME"
