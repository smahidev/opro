#!/usr/bin/env bash
# End-to-end installer verification inside real Linux distro containers
# (Vanilla Arch, Fedora, Ubuntu 24.04, and openSUSE Tumbleweed).
#
# Usage:
#   ./scripts/test-distros-docker.sh [arch|fedora|ubuntu|opensuse|all] [--runtime docker|podman]

set -euo pipefail
export OPRO_NO_LIVE_SESSION=1

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME=""
TARGET="all"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --runtime) RUNTIME="${2:?--runtime needs docker or podman}"; shift 2 ;;
    arch|fedora|ubuntu|opensuse|all) TARGET="$1"; shift ;;
    -h|--help)
      sed -n '2,6p' "$0"
      exit 0
      ;;
    *) echo "test-distros-docker: unknown argument '$1'" >&2; exit 1 ;;
  esac
done

if [[ -z "$RUNTIME" ]]; then
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    RUNTIME="docker"
  elif command -v podman >/dev/null 2>&1; then
    RUNTIME="podman"
  else
    echo "test-distros-docker: need a working docker daemon or podman" >&2
    exit 1
  fi
fi

echo "Using container runtime: $RUNTIME"

run_distro() {
  local name="$1" image="$2" expected_distro="$3" mode="$4"
  echo
  echo "============================================================"
  echo "Testing Opro installer on: $name ($image, mode=$mode)"
  echo "============================================================"
  "$RUNTIME" run --rm \
    -v "$REPO_DIR:/src:ro" \
    -e "EXPECTED_DISTRO=$expected_distro" \
    -e "TEST_MODE=$mode" \
    "$image" \
    bash -euo pipefail -c '
      rm -rf /tmp/opro-src
      cp -a /src /tmp/opro-src
      cd /tmp/opro-src
      rm -rf apps/*/build

      echo "[1/6] Running real install.sh --install-deps --no-build --yes..."
      export OPRO_PRESET_NO_RELOAD=1 OPRO_THEME_NO_APPLY=1 OPRO_SKIP_SYSTEM_SESSION=1
      bash install.sh --install-deps --no-build --yes

      echo "[2/6] Checking opro platform, status, doctor, and opro-ai-quota..."
      PLAT_JSON="$("$HOME/.local/bin/opro" platform --json)"
      echo "$PLAT_JSON"
      GOT_DISTRO="$(printf "%s" "$PLAT_JSON" | jq -r ".distro")"
      GOT_MODE="$(printf "%s" "$PLAT_JSON" | jq -r ".installedMode")"
      test "$GOT_DISTRO" = "$EXPECTED_DISTRO" || { echo "FAIL: distro=$GOT_DISTRO expected=$EXPECTED_DISTRO" >&2; exit 1; }
      test "$GOT_MODE" = "$TEST_MODE" || { echo "FAIL: mode=$GOT_MODE expected=$TEST_MODE" >&2; exit 1; }
      "$HOME/.local/bin/opro" status
      "$HOME/.local/bin/opro" doctor
      test "$("$HOME/.local/bin/opro-ai-quota" --json | jq -r ".providers | length")" -eq 8

      echo "[3/6] Verifying get-opro.sh --dry-run..."
      if command -v curl >/dev/null 2>&1; then
        bash scripts/get-opro.sh --version v2.1.0 --dry-run
      fi

      echo "[4/6] Building and testing opro-installer (offscreen QtTest)..."
      (cd apps/opro-installer && ./bin/build && QT_QPA_PLATFORM=offscreen ./bin/test -V)

      echo "[5/6] Verifying clean uninstall..."
      bash "$HOME/.local/share/opro/uninstall.sh" --yes

      echo "[6/6] Testing native artifact install/upgrade/uninstall..."
      if [[ "$EXPECTED_DISTRO" == "fedora" ]] && ! command -v rpmbuild >/dev/null 2>&1; then
        dnf install -y rpm-build
      elif [[ "$EXPECTED_DISTRO" == "opensuse" ]] && ! command -v rpmbuild >/dev/null 2>&1; then
        zypper --non-interactive install rpm-build
      fi
      bash scripts/test-distro-artifacts.sh "$EXPECTED_DISTRO"
      echo "PASS: $EXPECTED_DISTRO ($TEST_MODE)"
    '
}

case "$TARGET" in
  arch)     run_distro "Vanilla Arch Linux" "docker.io/library/archlinux:latest" "arch" "standalone" ;;
  fedora)   run_distro "Fedora" "docker.io/library/fedora:latest" "fedora" "standalone" ;;
  ubuntu)   run_distro "Ubuntu 24.04" "docker.io/library/ubuntu:24.04" "debian" "standalone" ;;
  opensuse) run_distro "openSUSE Tumbleweed" "registry.opensuse.org/opensuse/tumbleweed:latest" "opensuse" "standalone" ;;
  all)
    run_distro "Vanilla Arch Linux" "docker.io/library/archlinux:latest" "arch" "standalone"
    run_distro "Fedora" "docker.io/library/fedora:latest" "fedora" "standalone"
    run_distro "Ubuntu 24.04" "docker.io/library/ubuntu:24.04" "debian" "standalone"
    run_distro "openSUSE Tumbleweed" "registry.opensuse.org/opensuse/tumbleweed:latest" "opensuse" "standalone"
    ;;
esac
