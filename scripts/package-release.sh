#!/usr/bin/env bash
# Package a clean, reproducible opro release tarball + SHA256SUMS.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_VER="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo 2.0.0)"
TAG="${1:-v${DEFAULT_VER}}"
VER="${TAG#v}"
OUT_DIR="${2:-$ROOT_DIR/dist}"
ARCHIVE_NAME="opro-${VER}.tar.gz"
STAGE_PARENT="$(mktemp -d)"
STAGE_DIR="${STAGE_PARENT}/opro-${VER}"

trap 'rm -rf "$STAGE_PARENT"' EXIT

mkdir -p "$OUT_DIR" "$STAGE_DIR"

tar -C "$ROOT_DIR" \
  --exclude='.git' \
  --exclude='.gitignore' \
  --exclude='apps/opro-settings/build' \
  --exclude='apps/opro-settings/CMakeFiles' \
  --exclude='apps/opro-store/build' \
  --exclude='apps/opro-store/CMakeFiles' \
  --exclude='apps/opro-devices/build' \
  --exclude='apps/opro-devices/CMakeFiles' \
  --exclude='apps/opro-monitor/build' \
  --exclude='apps/opro-monitor/CMakeFiles' \
  --exclude='apps/opro-backup/build' \
  --exclude='apps/opro-backup/CMakeFiles' \
  --exclude='apps/opro-network/build' \
  --exclude='apps/opro-network/CMakeFiles' \
  --exclude='apps/opro-disks/build' \
  --exclude='apps/opro-disks/CMakeFiles' \
  --exclude='apps/opro-audio/build' \
  --exclude='apps/opro-audio/CMakeFiles' \
  --exclude='apps/opro-files/build' \
  --exclude='apps/opro-files/CMakeFiles' \
  --exclude='apps/opro-installer/build' \
  --exclude='apps/opro-installer/CMakeFiles' \
  --exclude='apps/opro-probe/build' \
  --exclude='apps/opro-probe/CMakeFiles' \
  --exclude='__pycache__' \
  --exclude='*.pyc' \
  --exclude='.DS_Store' \
  --exclude='dist' \
  --exclude='*.bak.*' \
  --exclude='*.tmp' \
  -cf - . | tar -C "$STAGE_DIR" -xf -

tar -C "$STAGE_PARENT" -czf "$OUT_DIR/$ARCHIVE_NAME" "opro-${VER}"

(
  cd "$OUT_DIR"
  sha256sum "$ARCHIVE_NAME" > SHA256SUMS
  sha256sum -c SHA256SUMS
)

echo "Packaged $OUT_DIR/$ARCHIVE_NAME"
