#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

mkdir -p "$TMP/home" "$TMP/bin"
cat > "$TMP/bin/qs" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$HOME/qs-args.log"
SH
chmod +x "$TMP/bin/qs"

export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export OPRO_SHELL_DIR="$HOME/shell"
export PATH="$TMP/bin:/usr/bin:/bin"

payload='{"icon":"audio-volume-high","value":62}'
"$REPO_DIR/bin/opro-shell-ipc" osd show "$payload"
"$REPO_DIR/bin/opro-shell-ipc" osd ping

grep -Fqx -- "-p $REPO_DIR/shell msg osd show $payload" "$HOME/qs-args.log"
grep -Fqx -- "-p $REPO_DIR/shell ipc call osd ping" "$HOME/qs-args.log"
printf 'Opro shell IPC routes argument-bearing calls through Quickshell msg.\n'
