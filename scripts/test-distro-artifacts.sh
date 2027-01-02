#!/usr/bin/env bash
# Install/upgrade/uninstall end-to-end checks for the native distro artifacts.
# Run as root inside a disposable distro container:
#   scripts/test-distro-artifacts.sh <arch|fedora|debian|opensuse>
#
# Arch tests the prebuilt opro-bin bundle (the artifact used by get-opro.sh).
# Fedora/openSUSE test the .rpm built by package-rpm.sh.
# Debian/Ubuntu test the .deb built by package-deb.sh.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${1:-}"
case "$TARGET" in
  arch|fedora|debian|opensuse) ;;
  *)
    echo "Usage: $0 <arch|fedora|debian|opensuse>" >&2
    exit 1
    ;;
esac

if [[ $EUID -ne 0 ]]; then
  echo "test-distro-artifacts: must run as root inside a disposable container" >&2
  exit 1
fi

unset OPRO_MODE OPRO_CONFIG_DIR OPRO_STATE_DIR OPRO_HYPR_DIR OPRO_LOCAL_BIN \
  OPRO_LOCAL_SHARE OPRO_THEMES_DIR OPRO_PLUGINS_DIR OPRO_SHELL_DIR \
  OPRO_ACTIVE_MODE OPRO_SKIP_SYSTEM_SESSION OPRO_SKIP_GREETER OPRO_LANGUAGE \
  OPRO_FORCE_BUILD OPRO_FORCE_GREETER OPRO_PRESET OPRO_THEME
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DISPLAY
export OPRO_NO_LIVE_SESSION=1
export OPRO_PRESET_NO_RELOAD=1
export OPRO_THEME_NO_APPLY=1
export OPRO_SKIP_FONT_DOWNLOAD=1
export OPRO_SKIP_QUICKSHELL_APPIMAGE=1
export DEBIAN_FRONTEND=noninteractive

WORK="$(mktemp -d /tmp/opro-artifacts.XXXXXX)"
DIST="$WORK/dist"
H_PKG="$WORK/package-home"
H_BUNDLE="$WORK/bundle-home"
EMPTY_HOME="$WORK/empty-home"
mkdir -p "$DIST" "$H_PKG" "$H_BUNDLE" "$EMPTY_HOME"

cleanup() {
  rm -f /usr/local/bin/opro-session /usr/local/share/wayland-sessions/opro.desktop 2>/dev/null || true
  if command -v dpkg >/dev/null 2>&1 && dpkg -s opro-apps >/dev/null 2>&1; then
    apt-get purge -y opro-apps >/dev/null 2>&1 || true
  fi
  if command -v rpm >/dev/null 2>&1 && rpm -q opro-apps >/dev/null 2>&1; then
    if command -v dnf >/dev/null 2>&1; then
      dnf remove -y opro-apps >/dev/null 2>&1 || true
    elif command -v zypper >/dev/null 2>&1; then
      zypper --non-interactive remove opro-apps >/dev/null 2>&1 || true
    fi
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local got="$1" want="$2" msg="$3"
  if [[ "$got" != "$want" ]]; then
    fail "$msg (got='$got', want='$want')"
  fi
}

assert_file() {
  [[ -f "$1" ]] || fail "expected file missing: $1"
}

assert_exec() {
  [[ -x "$1" ]] || fail "expected executable missing: $1"
}

assert_no_exists() {
  [[ ! -e "$1" ]] || fail "expected path to be absent: $1"
}

files_equal() {
  local a="$1" b="$2" ha hb
  [[ -f "$a" && -f "$b" ]] || return 1
  ha="$(sha256sum "$a")" || return 1
  hb="$(sha256sum "$b")" || return 1
  ha="${ha%% *}"; ha="${ha#\\}"
  hb="${hb%% *}"; hb="${hb#\\}"
  [[ -n "$ha" && "$ha" == "$hb" ]]
}

home_env() {
  local home="$1"
  shift
  env HOME="$home" \
    XDG_CONFIG_HOME="$home/.config" \
    XDG_DATA_HOME="$home/.local/share" \
    XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" \
    PATH="$home/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    "$@"
}

assert_session_entry() {
  local file="$1" exec_line="$2"
  assert_file "$file"
  grep -qx 'Type=Application' "$file" || fail "$file missing Type=Application"
  grep -qx 'Name=Opro' "$file" || fail "$file missing Name=Opro"
  grep -qxF "Exec=$exec_line" "$file" || fail "$file missing Exec=$exec_line"
  grep -qE '^DesktopNames=.*Hyprland' "$file" || fail "$file missing DesktopNames Hyprland"
}

assert_package_files() {
  local version="$1"
  assert_exec /usr/bin/opro
  assert_exec /usr/bin/opro-session
  assert_exec /usr/bin/opro-settings
  assert_exec /usr/bin/opro-probe
  assert_session_entry /usr/share/wayland-sessions/opro.desktop opro-session
  assert_file /usr/share/opro/VERSION
  assert_eq "$(tr -d '[:space:]' < /usr/share/opro/VERSION)" "$version" "package VERSION"
}

assert_package_removed() {
  local path
  for path in \
    /usr/bin/opro \
    /usr/bin/opro-session \
    /usr/bin/opro-settings \
    /usr/bin/opro-probe \
    /usr/share/wayland-sessions/opro.desktop \
    /usr/share/opro/VERSION; do
    assert_no_exists "$path"
  done
}

build_apps() {
  local app dir gen_args=()
  echo "=== Building Qt apps once for $TARGET artifact tests ==="
  for app in \
    opro-settings opro-store opro-devices opro-monitor opro-backup \
    opro-network opro-disks opro-audio opro-files opro-installer opro-probe; do
    dir="$REPO_DIR/apps/$app"
    printf '  building %s...\n' "$app"
    gen_args=()
    if [[ ! -f "$dir/build/CMakeCache.txt" ]] && command -v ninja >/dev/null 2>&1; then
      gen_args=(-G Ninja)
    fi
    cmake -S "$dir" -B "$dir/build" "${gen_args[@]}" -DCMAKE_BUILD_TYPE=Release >/dev/null
    cmake --build "$dir/build" --parallel --target "$app"
  done
}

install_pkg() {
  local kind="$1" pkg="$2"
  case "$kind" in
    deb) apt-get install -y "$pkg" ;;
    rpm)
      if [[ "$TARGET" == "fedora" ]]; then
        dnf install -y "$pkg"
      else
        zypper --non-interactive install --allow-unsigned-rpm "$pkg"
      fi
      ;;
  esac
}

upgrade_pkg() {
  local kind="$1" pkg="$2"
  case "$kind" in
    deb) apt-get install -y "$pkg" ;;
    rpm)
      if [[ "$TARGET" == "fedora" ]]; then
        dnf upgrade -y "$pkg"
      else
        zypper --non-interactive install --allow-unsigned-rpm "$pkg"
      fi
      ;;
  esac
}

remove_pkg() {
  local kind="$1"
  case "$kind" in
    deb) apt-get purge -y opro-apps ;;
    rpm)
      if [[ "$TARGET" == "fedora" ]]; then
        dnf remove -y opro-apps
      else
        zypper --non-interactive remove opro-apps
      fi
      ;;
  esac
}

pkg_version() {
  local kind="$1"
  case "$kind" in
    deb) dpkg-query -W -f='${Version}' opro-apps ;;
    rpm) rpm -q --qf '%{VERSION}' opro-apps ;;
  esac
}

pkg_installed() {
  local kind="$1"
  case "$kind" in
    deb) dpkg -s opro-apps >/dev/null 2>&1 ;;
    rpm) rpm -q opro-apps >/dev/null 2>&1 ;;
  esac
}

run_source_install_for_package() {
  local log="$1"
  home_env "$H_PKG" env OPRO_USE_SYSTEM_APPS=1 bash "$REPO_DIR/install.sh" --yes > "$log" 2>&1
  local app
  for app in \
    opro-settings opro-store opro-devices opro-monitor opro-backup \
    opro-network opro-disks opro-audio opro-files opro-installer; do
    grep -qF "Using preinstalled /usr/bin/$app" "$log" \
      || fail "source install did not reuse package binary /usr/bin/$app (see $log)"
  done
  if grep -qE '(^|[[:space:]])Building opro-(settings|store|devices|monitor|backup|network|disks|audio|files|installer|probe)' "$log"; then
    fail "source install rebuilt apps despite installed package (see $log)"
  fi
}

test_native_package() {
  local kind="$1" pkg1="$2" pkg2="$3"
  local doctor_log="$WORK/$kind-doctor.log"
  local source_log="$WORK/$kind-source-install.log"
  local source_upgrade_log="$WORK/$kind-source-upgrade.log"
  local sentinel="$H_PKG/.config/opro/artifact-upgrade-sentinel"
  local language="$H_PKG/.config/opro/language"
  local shell_json="$H_PKG/.config/opro/shell.json"
  local theme_name="$H_PKG/.local/state/opro/current/theme.name"
  local shell_sha theme_before

  echo
  echo "=== Native $kind package: install 0.0.1 -> source setup -> upgrade 0.0.2 -> uninstall ==="
  install_pkg "$kind" "$pkg1"
  assert_eq "$(pkg_version "$kind")" "0.0.1" "$kind package version after install"
  assert_package_files "0.0.1"
  assert_eq "$(home_env "$EMPTY_HOME" /usr/bin/opro version)" "0.0.1" "package opro version 0.0.1"
  assert_no_exists /usr/local/share/wayland-sessions/opro.desktop
  assert_no_exists /usr/local/bin/opro-session

  run_source_install_for_package "$source_log"
  assert_eq "$(cat "$H_PKG/.local/share/opro/mode")" "standalone" "source install mode with package"
  assert_exec "$H_PKG/.local/bin/opro-session"
  assert_session_entry "$H_PKG/.local/share/wayland-sessions/opro.desktop" "$H_PKG/.local/bin/opro-session"
  assert_no_exists /usr/local/share/wayland-sessions/opro.desktop
  assert_no_exists /usr/local/bin/opro-session
  home_env "$H_PKG" "$H_PKG/.local/bin/opro" doctor > "$doctor_log" 2>&1 \
    || { cat "$doctor_log" >&2; fail "doctor failed after package + source install"; }

  printf 'preserve-me\n' > "$sentinel"
  printf 'fr\n' > "$language"
  home_env "$H_PKG" "$H_PKG/.local/bin/opro-theme" set opro-aurora --standalone >/dev/null
  assert_eq "$(cat "$theme_name")" "opro-aurora" "theme set before package upgrade"
  shell_sha="$(sha256sum "$shell_json" | awk '{print $1}')"
  theme_before="$(cat "$theme_name")"

  upgrade_pkg "$kind" "$pkg2"
  assert_eq "$(pkg_version "$kind")" "0.0.2" "$kind package version after upgrade"
  assert_package_files "0.0.2"
  assert_eq "$(home_env "$EMPTY_HOME" /usr/bin/opro version)" "0.0.2" "package opro version 0.0.2"
  assert_eq "$(cat "$sentinel")" "preserve-me" "package upgrade preserved custom user file"
  assert_eq "$(cat "$language")" "fr" "package upgrade preserved language setting"
  assert_eq "$(cat "$theme_name")" "$theme_before" "package upgrade preserved active theme"
  assert_eq "$(sha256sum "$shell_json" | awk '{print $1}')" "$shell_sha" "package upgrade preserved shell.json"
  assert_no_exists /usr/local/share/wayland-sessions/opro.desktop
  assert_no_exists /usr/local/bin/opro-session
  home_env "$H_PKG" "$H_PKG/.local/bin/opro" doctor > "$doctor_log" 2>&1 \
    || { cat "$doctor_log" >&2; fail "doctor failed after package upgrade"; }

  run_source_install_for_package "$source_upgrade_log"
  assert_eq "$(cat "$sentinel")" "preserve-me" "source reinstall preserved custom user file"
  assert_eq "$(cat "$language")" "fr" "source reinstall preserved language setting"
  assert_eq "$(cat "$theme_name")" "$theme_before" "source reinstall preserved active theme"
  home_env "$H_PKG" "$H_PKG/.local/bin/opro" doctor > "$doctor_log" 2>&1 \
    || { cat "$doctor_log" >&2; fail "doctor failed after source reinstall"; }

  echo "  [uninstall] removing user files, then the $kind package..."
  home_env "$H_PKG" bash "$H_PKG/.local/share/opro/uninstall.sh" --yes > "$WORK/$kind-user-uninstall.log" 2>&1
  assert_no_exists "$H_PKG/.local/bin/opro"
  assert_no_exists "$H_PKG/.local/bin/opro-session"
  assert_no_exists "$H_PKG/.local/share/wayland-sessions/opro.desktop"
  assert_no_exists "$H_PKG/.local/share/opro"
  assert_no_exists "$H_PKG/.config/opro/plugins"
  assert_no_exists "$shell_json"
  assert_package_files "0.0.2"

  remove_pkg "$kind"
  if pkg_installed "$kind"; then
    fail "$kind package is still registered after removal"
  fi
  assert_package_removed
  assert_no_exists /usr/local/share/wayland-sessions/opro.desktop
  assert_no_exists /usr/local/bin/opro-session
  echo "PASS: $kind package install/upgrade/remove on $TARGET"
}

extract_bundle() {
  local archive="$1" dest="$2"
  mkdir -p "$dest"
  tar -C "$dest" -xzf "$archive"
}

test_prebuilt_bundle() {
  local arch="${OPRO_BIN_ARCH:-x86_64}"
  local archive1="$DIST/opro-bin-0.0.1-${arch}.tar.gz"
  local archive2="$DIST/opro-bin-0.0.2-${arch}.tar.gz"
  local bundle1_root="$WORK/bundle1"
  local bundle2_root="$WORK/bundle2"
  local bundle1="$bundle1_root/opro-bin-0.0.1"
  local bundle2="$bundle2_root/opro-bin-0.0.2"
  local install1_log="$WORK/bundle-install1.log"
  local install2_log="$WORK/bundle-install2.log"
  local doctor_log="$WORK/bundle-doctor.log"
  local sentinel="$H_BUNDLE/.config/opro/artifact-upgrade-sentinel"
  local language="$H_BUNDLE/.config/opro/language"
  local theme_name="$H_BUNDLE/.local/state/opro/current/theme.name"

  assert_file "$archive1"
  assert_file "$archive2"
  assert_file "$DIST/SHA256SUMS"
  (cd "$DIST" && sha256sum -c SHA256SUMS >/dev/null) || fail "bundle SHA256SUMS verification failed"

  local listing="$WORK/bundle-list.txt"
  tar -tzf "$archive1" > "$listing"
  grep -qxF "opro-bin-0.0.1/usr/bin/opro-settings" "$listing" \
    || fail "bundle v0.0.1 missing usr/bin/opro-settings"
  grep -qxF "opro-bin-0.0.1/usr/bin/opro-session" "$listing" \
    || fail "bundle v0.0.1 missing usr/bin/opro-session"
  grep -qxF "opro-bin-0.0.1/usr/share/opro/install.sh" "$listing" \
    || fail "bundle v0.0.1 missing usr/share/opro/install.sh"
  grep -qxF "opro-bin-0.0.1/usr/share/opro/uninstall.sh" "$listing" \
    || fail "bundle v0.0.1 missing usr/share/opro/uninstall.sh"
  grep -qxF "opro-bin-0.0.1/usr/share/wayland-sessions/opro.desktop" "$listing" \
    || fail "bundle v0.0.1 missing system wayland session entry"
  grep -qxF "opro-bin-0.0.1/usr/share/opro/plugins/opro.bar/manifest.json" "$listing" \
    || fail "bundle v0.0.1 missing plugin assets"

  extract_bundle "$archive1" "$bundle1_root"
  assert_file "$bundle1/usr/share/opro/install.sh"
  assert_eq "$(tr -d '[:space:]' < "$bundle1/usr/share/opro/VERSION")" "0.0.1" "bundle v0.0.1 VERSION"

  echo
  echo "=== Prebuilt bundle: install 0.0.1 -> upgrade 0.0.2 -> uninstall ==="
  home_env "$H_BUNDLE" bash "$bundle1/usr/share/opro/install.sh" \
    --prebuilt "$bundle1" --yes > "$install1_log" 2>&1
  assert_exec "$H_BUNDLE/.local/bin/opro-settings"
  assert_exec "$H_BUNDLE/.local/bin/opro-session"
  assert_file "$H_BUNDLE/.local/share/applications/opro-settings.desktop"
  files_equal "$H_BUNDLE/.local/bin/opro-settings" "$bundle1/usr/bin/opro-settings" \
    || fail "prebuilt install did not copy bundle opro-settings binary"
  assert_eq "$(tr -d '[:space:]' < "$H_BUNDLE/.local/share/opro/VERSION")" "0.0.1" "prebuilt installed VERSION"
  assert_eq "$(home_env "$H_BUNDLE" "$H_BUNDLE/.local/bin/opro" version)" "0.0.1" "prebuilt opro version 0.0.1"
  assert_session_entry "$H_BUNDLE/.local/share/wayland-sessions/opro.desktop" "$H_BUNDLE/.local/bin/opro-session"
  assert_exec /usr/local/bin/opro-session
  grep -qF 'XDG_SESSION_CLASS=user' /usr/local/bin/opro-session \
    || fail "system opro-session missing XDG_SESSION_CLASS=user"
  assert_session_entry /usr/local/share/wayland-sessions/opro.desktop /usr/local/bin/opro-session
  home_env "$H_BUNDLE" "$H_BUNDLE/.local/bin/opro" doctor > "$doctor_log" 2>&1 \
    || { cat "$doctor_log" >&2; fail "doctor failed after prebuilt v0.0.1 install"; }

  printf 'preserve-me\n' > "$sentinel"
  printf 'fr\n' > "$language"
  home_env "$H_BUNDLE" "$H_BUNDLE/.local/bin/opro-theme" set opro-aurora --standalone >/dev/null
  assert_eq "$(cat "$theme_name")" "opro-aurora" "theme set before bundle upgrade"

  extract_bundle "$archive2" "$bundle2_root"
  assert_file "$bundle2/usr/share/opro/install.sh"
  assert_eq "$(tr -d '[:space:]' < "$bundle2/usr/share/opro/VERSION")" "0.0.2" "bundle v0.0.2 VERSION"
  home_env "$H_BUNDLE" bash "$bundle2/usr/share/opro/install.sh" \
    --prebuilt "$bundle2" --yes > "$install2_log" 2>&1
  grep -qF 'Preserved active theme: opro-aurora' "$install2_log" \
    || fail "prebuilt upgrade did not preserve active theme (see $install2_log)"
  assert_eq "$(tr -d '[:space:]' < "$H_BUNDLE/.local/share/opro/VERSION")" "0.0.2" "prebuilt upgraded VERSION"
  assert_eq "$(home_env "$H_BUNDLE" "$H_BUNDLE/.local/bin/opro" version)" "0.0.2" "prebuilt opro version 0.0.2"
  assert_eq "$(cat "$sentinel")" "preserve-me" "bundle upgrade preserved custom user file"
  assert_eq "$(cat "$language")" "fr" "bundle upgrade preserved language setting"
  assert_eq "$(cat "$theme_name")" "opro-aurora" "bundle upgrade preserved active theme"
  files_equal "$H_BUNDLE/.local/bin/opro-settings" "$bundle2/usr/bin/opro-settings" \
    || fail "prebuilt upgrade did not refresh opro-settings binary"
  assert_session_entry "$H_BUNDLE/.local/share/wayland-sessions/opro.desktop" "$H_BUNDLE/.local/bin/opro-session"
  assert_session_entry /usr/local/share/wayland-sessions/opro.desktop /usr/local/bin/opro-session
  home_env "$H_BUNDLE" "$H_BUNDLE/.local/bin/opro" doctor > "$doctor_log" 2>&1 \
    || { cat "$doctor_log" >&2; fail "doctor failed after prebuilt v0.0.2 upgrade"; }

  echo "  [uninstall] removing prebuilt user and /usr/local session files..."
  home_env "$H_BUNDLE" bash "$H_BUNDLE/.local/share/opro/uninstall.sh" --yes > "$WORK/bundle-uninstall.log" 2>&1
  assert_no_exists "$H_BUNDLE/.local/bin/opro"
  assert_no_exists "$H_BUNDLE/.local/bin/opro-session"
  assert_no_exists "$H_BUNDLE/.local/bin/opro-settings"
  assert_no_exists "$H_BUNDLE/.local/share/wayland-sessions/opro.desktop"
  assert_no_exists "$H_BUNDLE/.local/share/opro"
  assert_no_exists "$H_BUNDLE/.config/opro/plugins"
  assert_no_exists "$H_BUNDLE/.config/opro/shell.json"
  assert_no_exists /usr/local/bin/opro-session
  assert_no_exists /usr/local/share/wayland-sessions/opro.desktop
  echo "PASS: prebuilt bundle install/upgrade/uninstall on $TARGET"
}

build_apps

case "$TARGET" in
  debian)
    command -v dpkg-deb >/dev/null 2>&1 || fail "dpkg-deb is required for .deb artifact tests"
    DEB_ARCH="${OPRO_DEB_ARCH:-amd64}"
    bash "$REPO_DIR/scripts/package-deb.sh" v0.0.1 "$DIST" --no-build
    bash "$REPO_DIR/scripts/package-deb.sh" v0.0.2 "$DIST" --no-build
    DEB1="$DIST/opro-apps_0.0.1_${DEB_ARCH}.deb"
    DEB2="$DIST/opro-apps_0.0.2_${DEB_ARCH}.deb"
    assert_file "$DEB1"
    assert_file "$DEB2"
    assert_eq "$(dpkg-deb -f "$DEB1" Version)" "0.0.1" "deb package metadata version"
    assert_eq "$(dpkg-deb -f "$DEB2" Version)" "0.0.2" "deb upgrade metadata version"
    DEB_LIST="$WORK/deb-list.txt"
    dpkg-deb -c "$DEB1" > "$DEB_LIST"
    grep -q '\./usr/bin/opro-session$' "$DEB_LIST" || fail "deb missing opro-session"
    grep -q '\./usr/share/wayland-sessions/opro\.desktop$' "$DEB_LIST" || fail "deb missing wayland session entry"
    grep -q '\./usr/share/opro/VERSION$' "$DEB_LIST" || fail "deb missing VERSION"
    test_native_package deb "$DEB1" "$DEB2"
    ;;
  fedora|opensuse)
    command -v rpmbuild >/dev/null 2>&1 || fail "rpmbuild is required for .rpm artifact tests"
    RPM_ARCH="${OPRO_RPM_ARCH:-x86_64}"
    bash "$REPO_DIR/scripts/package-rpm.sh" v0.0.1 "$DIST" --no-build
    bash "$REPO_DIR/scripts/package-rpm.sh" v0.0.2 "$DIST" --no-build
    RPM1="$DIST/opro-apps-0.0.1-1.${RPM_ARCH}.rpm"
    RPM2="$DIST/opro-apps-0.0.2-1.${RPM_ARCH}.rpm"
    assert_file "$RPM1"
    assert_file "$RPM2"
    assert_eq "$(rpm -qp --qf '%{VERSION}' "$RPM1")" "0.0.1" "rpm package metadata version"
    assert_eq "$(rpm -qp --qf '%{VERSION}' "$RPM2")" "0.0.2" "rpm upgrade metadata version"
    RPM_LIST="$WORK/rpm-list.txt"
    rpm -qlp "$RPM1" > "$RPM_LIST"
    grep -qx '/usr/bin/opro-session' "$RPM_LIST" || fail "rpm missing opro-session"
    grep -qx '/usr/share/wayland-sessions/opro.desktop' "$RPM_LIST" || fail "rpm missing wayland session entry"
    grep -qx '/usr/share/opro/VERSION' "$RPM_LIST" || fail "rpm missing VERSION"
    test_native_package rpm "$RPM1" "$RPM2"
    ;;
  arch)
    bash "$REPO_DIR/scripts/package-binaries.sh" v0.0.1 "$DIST" --no-build
    bash "$REPO_DIR/scripts/package-binaries.sh" v0.0.2 "$DIST" --no-build
    test_prebuilt_bundle
    ;;
esac
