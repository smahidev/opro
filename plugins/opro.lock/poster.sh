#!/usr/bin/env bash
set -euo pipefail

source_path="${1:-}"
[[ -n "$source_path" && -f "$source_path" ]] || exit 1
command -v ffmpeg >/dev/null 2>&1 || exit 1

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/opro/lock-posters"
mkdir -p -- "$cache_dir"
source_stamp="$(stat -Lc '%Y:%s:%i' -- "$source_path" 2>/dev/null || true)"
key="$(printf '%s\n%s' "$source_path" "$source_stamp" | sha256sum | cut -d ' ' -f 1)"
poster="$cache_dir/$key.jpg"

if [[ ! -s "$poster" ]]; then
  tmp="$poster.tmp.$$.jpg"
  if ! ffmpeg -nostdin -v error -ss 1 -i "$source_path" -frames:v 1 -vf 'scale=min(1600\,iw):-2' -q:v 3 -y "$tmp" || [[ ! -s "$tmp" ]]; then
    if ! ffmpeg -nostdin -v error -ss 0 -i "$source_path" -frames:v 1 -vf 'scale=min(1600\,iw):-2' -q:v 3 -y "$tmp" || [[ ! -s "$tmp" ]]; then
      rm -f -- "$tmp"
      exit 1
    fi
  fi
  mv -f -- "$tmp" "$poster"
fi
printf '%s\n' "$poster"
