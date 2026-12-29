#!/bin/bash
# Standalone clipboard paste/copy helper for opro.clipboard.
# Usage:
#   paste.sh [--copy-only] text --history-index <N>
#   paste.sh [--copy-only] image <mime> <path>

set -euo pipefail

COPY_ONLY=false
if [[ "${1:-}" == "--copy-only" ]]; then
  COPY_ONLY=true
  shift
fi

KIND="${1:-}"
shift || true

STATE_DIR="${OPRO_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/omarchy}"
HISTORY_FILE="$STATE_DIR/clipboard-history.json"

case "$KIND" in
  text)
    IDX=""
    if [[ "${1:-}" == "--history-index" && -n "${2:-}" ]]; then
      IDX="$2"
    fi
    [[ -n "$IDX" && -f "$HISTORY_FILE" ]] || exit 1
    python3 - "$HISTORY_FILE" "$IDX" <<'PY' | wl-copy --type text/plain
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
idx = int(sys.argv[2])
if 0 <= idx < len(data):
    sys.stdout.write(str(data[idx].get("text", "")))
PY
    ;;
  image)
    MIME="${1:-image/png}"
    PATH_ARG="${2:-}"
    [[ -r "$PATH_ARG" ]] || exit 1
    wl-copy --type "$MIME" < "$PATH_ARG"
    ;;
  *)
    echo "Usage: paste.sh [--copy-only] <text --history-index N | image MIME PATH>" >&2
    exit 1
    ;;
esac

if [[ "$COPY_ONLY" == false ]] && command -v wtype >/dev/null 2>&1; then
  sleep 0.08
  wtype -M shift -k Insert -m shift >/dev/null 2>&1 || true
else
  command -v notify-send >/dev/null 2>&1 && notify-send -t 1400 "Clipboard" "Copied to clipboard" || true
fi
