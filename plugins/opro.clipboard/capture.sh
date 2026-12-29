#!/bin/bash
# Standalone clipboard entry capture script for opro.clipboard.
# Supports snapshot (no args) and wl-paste --watch stdin modes (text | image/*).

set -o pipefail
umask 077

case "${1:-}" in
  text) source_kind="text" ;;
  image/*) source_kind="image" ;;
  *) source_kind="" ;;
esac

case "${CLIPBOARD_STATE:-}" in
  nil)
    [[ -n $source_kind ]] && printf '{"type":"empty","source":"%s"}\n' "$source_kind"
    exit 0
    ;;
  clear|sensitive)
    [[ -n $source_kind ]] && printf '{"type":"%s"}\n' "$CLIPBOARD_STATE"
    exit 0
    ;;
esac

STATE_DIR="${OPRO_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/omarchy}"
IMAGE_DIR="$STATE_DIR/clipboard-images"
mkdir -p "$IMAGE_DIR"
chmod 700 "$IMAGE_DIR"

types=$(timeout 2s wl-paste --list-types 2>/dev/null || true)

if grep -qx 'x-kde-passwordManagerHint' <<<"$types"; then
  [[ -n $source_kind ]] && printf '{"type":"sensitive"}\n'
  exit 0
fi

tmp=
trap 'rm -f -- "$tmp"' EXIT

read_copy() {
  timeout 2s "$@" >"$tmp" 2>/dev/null && [[ -s $tmp ]]
}

emit_image() {
  local mime="$1"
  shift
  local ext hash file meta inode gen
  ext=${mime#image/}
  [[ $ext == "jpeg" ]] && ext=jpg
  [[ $ext =~ ^[A-Za-z0-9]+$ ]] || return 0

  tmp=$(mktemp --tmpdir="$IMAGE_DIR" clipboard.XXXXXX) || return 0
  read_copy "$@" || return

  hash=$(sha256sum "$tmp" | awk '{print $1}')
  file="$IMAGE_DIR/$hash.$ext"
  meta=$(
    {
      flock 9 || exit 1
      mv -f -- "$tmp" "$file" || exit 1
      gen=0
      [[ -f $IMAGE_DIR/.gen ]] && read -r gen <"$IMAGE_DIR/.gen" || true
      [[ $gen =~ ^[0-9]+$ ]] || gen=0
      gen=$((gen + 1))
      printf '%s\n' "$gen" >"$IMAGE_DIR/.gen"
      printf '%s %s\n' "$(stat -c '%i' -- "$file")" "$gen"
    } 9>"$IMAGE_DIR/.lock"
  ) || return 0
  read -r inode gen <<<"$meta"

  jq -cn --arg mime "$mime" --arg path "$file" --arg inode "$inode" --argjson gen "$gen" \
    --arg captured_at "$(date +'%A %H:%M')" \
    '{type:"image", mime:$mime, path:$path, inode:$inode, gen:$gen, capturedAt:$captured_at}'
}

emit_text() {
  tmp=$(mktemp --tmpdir="$STATE_DIR" clipboard.XXXXXX) || return 0
  read_copy "$@" || return

  python3 - "$tmp" <<'PY'
import json, sys

raw = open(sys.argv[1], "rb").read()
if not raw:
    sys.exit(0)
if raw.startswith((b"\xff\xfe", b"\xfe\xff")):
    text = raw.decode("utf-16", errors="replace")
else:
    text = raw.decode("utf-8", errors="replace")
if not text.strip():
    sys.exit(0)
print(json.dumps({"type": "text", "text": text}, ensure_ascii=False))
PY
}

case "${1:-}" in
  text) emit_text cat || printf '{"type":"disarm"}\n'; exit 0 ;;
  image/*) emit_image "$1" cat || printf '{"type":"disarm"}\n'; exit 0 ;;
esac

for mime in image/png image/jpeg image/webp image/gif image/bmp image/tiff; do
  if grep -qx "$mime" <<<"$types"; then
    emit_image "$mime" wl-paste --type "$mime"
    exit 0
  fi
done

if grep -q '^text/' <<<"$types" || grep -qx 'UTF8_STRING' <<<"$types" || grep -qx 'STRING' <<<"$types"; then
  emit_text wl-paste --type text --no-newline
fi
