#!/usr/bin/env bash
# Package Opro Qt 6 apps + CLI helpers + themes into a Fedora/openSUSE .rpm artifact.
# Usage: package-rpm.sh [tag] [outdir] [--no-build]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_VER="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo 2.3.0)"
TAG="${1:-v${DEFAULT_VER}}"
VER="${TAG#v}"
OUT_DIR="${2:-$ROOT_DIR/dist}"
NO_BUILD=false
[[ "${3:-}" == "--no-build" ]] && NO_BUILD=true
RPM_ARCH="${OPRO_RPM_ARCH:-x86_64}"
APPS=(opro-settings opro-store opro-devices opro-monitor opro-backup opro-network opro-disks opro-audio opro-files opro-installer)

command -v rpmbuild >/dev/null 2>&1 || { echo "package-rpm: rpmbuild not installed" >&2; exit 1; }

TOPDIR="$(mktemp -d)"
STAGE="$TOPDIR/STAGE"
trap 'rm -rf "$TOPDIR"' EXIT
mkdir -p "$OUT_DIR" "$TOPDIR"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} "$STAGE/usr/bin" "$STAGE/usr/share/opro"

for app in "${APPS[@]}"; do
  dir="$ROOT_DIR/apps/$app"
  [[ -d "$dir" ]] || { echo "package-rpm: missing $dir" >&2; exit 1; }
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

cat > "$TOPDIR/SPECS/opro-apps.spec" <<EOF
%global debug_package %{nil}
Name:           opro-apps
Version:        ${VER}
Release:        1
Summary:        Opro frosted-glass Qt 6 desktop utility suite and themes
License:        MIT
URL:            https://github.com/smahidev/opro
BuildArch:      ${RPM_ARCH}
Requires:       libQt6Core.so.6()(64bit), libQt6Gui.so.6()(64bit), libQt6Qml.so.6()(64bit), libQt6Quick.so.6()(64bit), libQt6Svg.so.6()(64bit), jq, python3, curl, polkit

%description
Includes Opro Settings, Store, Devices, Monitor, Backup, Network, Disks,
Audio, Files, and Opro Setup/Updater along with 32 themes (8 flagship + 24 ports).

%install
mkdir -p "%{buildroot}"
cp -a "${STAGE}/." "%{buildroot}/"

%files
/usr/bin/*
/usr/share/opro/*
/usr/share/applications/*
/usr/share/icons/*
/usr/share/licenses/*
/usr/share/wayland-sessions/*
EOF

rpmbuild --define "_topdir $TOPDIR" --define "_build_id_links none" -bb "$TOPDIR/SPECS/opro-apps.spec"
cp "$TOPDIR/RPMS/${RPM_ARCH}"/opro-apps-*.rpm "$OUT_DIR/"
echo "Packaged RPM in $OUT_DIR/"
