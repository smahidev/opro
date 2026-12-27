#!/usr/bin/env bash
# Package a clean, reproducible omarchy-pro release tarball + SHA256SUMS.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:-v1.6.0}"
VER="${TAG#v}"
OUT_DIR="${2:-$ROOT_DIR/dist}"
ARCHIVE_NAME="omarchy-pro-${VER}.tar.gz"
STAGE_PARENT="$(mktemp -d)"
STAGE_DIR="${STAGE_PARENT}/omarchy-pro-${VER}"

trap 'rm -rf "$STAGE_PARENT"' EXIT

mkdir -p "$OUT_DIR" "$STAGE_DIR"

tar -C "$ROOT_DIR" \
  --exclude='.git' \
  --exclude='.gitignore' \
  --exclude='apps/prosettings/build' \
  --exclude='apps/prosettings/CMakeFiles' \
  --exclude='dist' \
  --exclude='*.bak.*' \
  --exclude='*.tmp' \
  -cf - . | tar -C "$STAGE_DIR" -xf -

tar -C "$STAGE_PARENT" -czf "$OUT_DIR/$ARCHIVE_NAME" "omarchy-pro-${VER}"

(
  cd "$OUT_DIR"
  sha256sum "$ARCHIVE_NAME" > SHA256SUMS
  sha256sum -c SHA256SUMS
)

echo "Packaged $OUT_DIR/$ARCHIVE_NAME"
