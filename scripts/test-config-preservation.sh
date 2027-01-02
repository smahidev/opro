#!/usr/bin/env bash
# End-to-end regression suite for Opro config preservation, theme pairing, auto-theme, and nightlight.

set -euo pipefail
export OPRO_NO_LIVE_SESSION=1
export OPRO_SKIP_FONT_DOWNLOAD=1
export OPRO_SKIP_QUICKSHELL_APPIMAGE=1
export OPRO_SKIP_SYSTEM_SESSION=1

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRESET_CLI="$ROOT_DIR/bin/opro-preset"
HELPER="$ROOT_DIR/bin/opro-theme-helper"
OPRO_CLI="$ROOT_DIR/bin/opro"

TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TMP_HOME"' EXIT

export HOME="$TMP_HOME/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
export OPRO_PRESET_NO_RELOAD=1
export OPRO_AUTO_THEME_NO_SYSTEMD=1
export OPRO_AUTO_THEME_DRY_RUN=1
export OPRO_NIGHTLIGHT_NO_RELOAD=1
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY || true

mkdir -p "$HOME/.local/bin" "$XDG_CONFIG_HOME/opro" "$XDG_CONFIG_HOME/hypr" \
         "$XDG_DATA_HOME/opro/presets"

export PATH="$HOME/.local/bin:$PATH"

assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL: $msg (expected='$expected', actual='$actual')" >&2
    exit 1
  fi
}

assert_true() {
  local cond="$1" msg="$2"
  if ! eval "$cond"; then
    echo "FAIL: $msg" >&2
    exit 1
  fi
}

# 1. Preset preservation: use24h, extra non-Opro plugins, disabledPlugins, --keep-layout, and backup pruning
cp -r "$ROOT_DIR/presets/." "$XDG_DATA_HOME/opro/presets/"
SHELL_JSON="$XDG_CONFIG_HOME/opro/shell.json"

"$PRESET_CLI" apply hybrid >/dev/null
printf 'ORIGINAL-PRE-OPRO\n' > "${SHELL_JSON}.pre-opro"

jq '.bar.position = "bottom"
    | .bar.background = "opaque"
    | .bar.layout.center |= map(if .id == "opro.clock" then . + {use24h: false} else . end)
    | .plugins += [{"id": "custom.weather"}]
    | .disabledPlugins += ["custom.blocked"]' \
  "$SHELL_JSON" > "$SHELL_JSON.edit" && mv "$SHELL_JSON.edit" "$SHELL_JSON"

"$PRESET_CLI" apply macos >/dev/null
assert_eq "false" "$(jq -r '[.bar.layout[]?[]? | select(.id? == "opro.clock") | .use24h] | first' "$SHELL_JSON")" "hybrid -> macos preserves clock use24h=false"
assert_eq "true" "$(jq -r '.plugins | any(.id == "custom.weather")' "$SHELL_JSON")" "hybrid -> macos preserves custom non-Opro plugin"
assert_eq "true" "$(jq -r '.disabledPlugins | index("custom.blocked") != null' "$SHELL_JSON")" "hybrid -> macos preserves extra disabledPlugins"

# Apply --keep-layout on top of customized bar/dock
jq '.bar.position = "bottom" | .bar.background = "solid" | .dock.position = "left"' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_eq "bottom" "$(jq -r '.bar.position' "$SHELL_JSON")" "--keep-layout preserves custom bar.position"
assert_eq "solid" "$(jq -r '.bar.background' "$SHELL_JSON")" "--keep-layout preserves custom bar.background"
assert_eq "left" "$(jq -r '.dock.position' "$SHELL_JSON")" "--keep-layout preserves custom dock.position"

# Regression: --keep-layout merges missing opro.ai-quota right before opro.control-center
jq '.bar.layout.right |= map(select(.id? != "opro.ai-quota"))' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_eq "bottom" "$(jq -r '.bar.position' "$SHELL_JSON")" "--keep-layout keeps bar.position when restoring opro.ai-quota"
assert_eq "solid" "$(jq -r '.bar.background' "$SHELL_JSON")" "--keep-layout keeps bar.background when restoring opro.ai-quota"
assert_true 'jq -e '\''(.bar.layout.right | map(.id?)) as $ids | ($ids | index("opro.ai-quota")) != null and ($ids | index("opro.control-center")) != null and ($ids | index("opro.ai-quota")) == (($ids | index("opro.control-center")) - 1)'\'' "$SHELL_JSON" >/dev/null' "--keep-layout restores opro.ai-quota immediately before opro.control-center"

# Regression: --keep-layout respects disabledPlugins opt-out for opro.ai-quota
jq '.bar.layout.right |= map(select(.id? != "opro.ai-quota")) | .disabledPlugins = ((.disabledPlugins // []) + ["opro.ai-quota"] | unique)' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_eq "false" "$(jq -r '[.bar.layout[]? | select(type == "array") | .[]? | select(.id? == "opro.ai-quota")] | length > 0' "$SHELL_JSON")" "--keep-layout does not re-add opro.ai-quota when disabledPlugins opts out"
jq '.disabledPlugins |= map(select(. != "opro.ai-quota"))' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"

# Regression: --keep-layout restores missing opro.updates and respects disabledPlugins opt-out
jq '.bar.layout.centerEnd = []' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_true 'jq -e '\''.bar.layout.centerEnd | any(.id? == "opro.updates")'\'' "$SHELL_JSON" >/dev/null' "--keep-layout restores missing opro.updates in centerEnd"

jq '.bar.layout.centerEnd = [] | .disabledPlugins = ((.disabledPlugins // []) + ["opro.updates"] | unique)' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_eq "false" "$(jq -r '[.bar.layout[]? | select(type == "array") | .[]? | select(.id? == "opro.updates")] | length > 0' "$SHELL_JSON")" "--keep-layout does not re-add opro.updates when disabledPlugins opts out"
jq '.disabledPlugins |= map(select(. != "opro.updates"))' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"

# Trigger 7 sequential applies and verify backups are pruned to <= 5 while keeping .pre-opro intact
for _ in 1 2 3 4 5 6 7; do
  "$PRESET_CLI" apply hybrid >/dev/null
done
bak_count="$(find "$XDG_CONFIG_HOME/opro" -maxdepth 1 -type f -name 'shell.json.bak.*' | wc -l | tr -d '[:space:]')"
assert_true '(( bak_count <= 5 ))' "shell.json.bak.* pruned to <= 5 (found $bak_count)"
assert_eq "ORIGINAL-PRE-OPRO" "$(cat "${SHELL_JSON}.pre-opro")" ".pre-opro backup untouched by pruning"

# 2. opro-theme-helper family, ensure-mode companion synthesis, and switch-mode --dry-run
MOCK_STOCK="$TMP_HOME/stock-themes"
MOCK_USER="$XDG_CONFIG_HOME/opro/themes"
mkdir -p "$MOCK_STOCK/ocean-noir/backgrounds" "$MOCK_STOCK/catppuccin/backgrounds" "$MOCK_STOCK/catppuccin-latte/backgrounds" \
         "$MOCK_USER" "$XDG_STATE_HOME/opro/current"
cp -r "$ROOT_DIR/themes/opro-aurora" "$MOCK_USER/opro-aurora"
cp -r "$ROOT_DIR/themes/opro-aurora-light" "$MOCK_USER/opro-aurora-light"

cat > "$MOCK_STOCK/catppuccin/colors.toml" <<'TOML'
mode = "dark"
accent = "#cba6f7"
background = "#1e1e2e"
foreground = "#cdd6f4"
TOML
cat > "$MOCK_STOCK/catppuccin-latte/colors.toml" <<'TOML'
mode = "light"
accent = "#8839ef"
background = "#eff1f5"
foreground = "#4c4f69"
TOML
touch "$MOCK_STOCK/catppuccin-latte/light.mode"

cat > "$MOCK_STOCK/ocean-noir/colors.toml" <<'TOML'
mode = "dark"
accent = "#44aaff"
background = "#101622"
foreground = "#e6edf8"
TOML
printf 'stub' > "$MOCK_STOCK/ocean-noir/backgrounds/wave.jpg"

AUR_FAM="$("$HELPER" family opro-aurora-light --user-themes "$MOCK_USER" --stock-themes "$MOCK_STOCK" | jq -r '[.familyId, .darkSlug, .lightSlug] | join("|")')"
assert_eq "opro-aurora|opro-aurora|opro-aurora-light" "$AUR_FAM" "family lookup resolves opro-aurora-light"

CAT_FAM="$("$HELPER" family catppuccin-latte --user-themes "$MOCK_USER" --stock-themes "$MOCK_STOCK" | jq -r '[.familyId, .darkSlug, .lightSlug] | join("|")')"
assert_eq "catppuccin|catppuccin|catppuccin-latte" "$CAT_FAM" "family lookup resolves catppuccin pair"

SYNTH_SLUG="$("$HELPER" ensure-mode ocean-noir light --user-themes "$MOCK_USER" --stock-themes "$MOCK_STOCK")"
assert_eq "ocean-noir-light" "$SYNTH_SLUG" "ensure-mode synthesizes ocean-noir-light slug"
assert_true '[[ -f "$MOCK_USER/ocean-noir-light/colors.toml" && -f "$MOCK_USER/ocean-noir-light/light.mode" ]]' "synthesized light companion has colors.toml & light.mode"
assert_true '[[ ! -f "$MOCK_USER/ocean-noir-light/shell.toml" ]]' "synthesized companion omits stale shell.toml so shell.toml.tpl applies"
assert_true '[[ -e "$MOCK_USER/ocean-noir-light/backgrounds/wave.jpg" ]]' "synthesized companion preserves/links wallpaper"

printf 'ocean-noir\n' > "$XDG_STATE_HOME/opro/current/theme.name"
DRY_TARGET="$("$HELPER" switch-mode light --dry-run --user-themes "$MOCK_USER" --stock-themes "$MOCK_STOCK" --state-dir "$XDG_STATE_HOME/opro")"
assert_eq "ocean-noir-light" "$DRY_TARGET" "switch-mode --dry-run resolves companion"

# 3. Follow-current auto-theme & scheduled nightlight
printf 'opro-aurora\n' > "$XDG_STATE_HOME/opro/current/theme.name"

"$OPRO_CLI" auto-theme enable --day-hour 7 --night-hour 20 >/dev/null
assert_eq "follow-current" "$(jq -r '.mode' "$XDG_CONFIG_HOME/opro/opro-auto-theme.json")" "auto-theme defaults to follow-current mode"
assert_eq "7" "$(jq -r '.dayStartHour' "$XDG_CONFIG_HOME/opro/opro-auto-theme.json")" "auto-theme saves dayStartHour=7"
assert_eq "20" "$(jq -r '.nightStartHour' "$XDG_CONFIG_HOME/opro/opro-auto-theme.json")" "auto-theme saves nightStartHour=20"
DAY_OUT="$(OPRO_AUTO_THEME_TEST_HOUR=10 "$OPRO_CLI" auto-theme apply)"
assert_true '[[ "$DAY_OUT" == *"target=opro-aurora-light"* ]]' "auto-theme day resolves opro-aurora-light ($DAY_OUT)"
NIGHT_OUT="$(OPRO_AUTO_THEME_TEST_HOUR=22 "$OPRO_CLI" auto-theme apply)"
assert_true '[[ "$NIGHT_OUT" == *"target=opro-aurora"* && "$NIGHT_OUT" != *"opro-aurora-light"* ]]' "auto-theme night resolves opro-aurora ($NIGHT_OUT)"
"$OPRO_CLI" auto-theme disable >/dev/null

printf 'profile {\n    time = 06:00\n    temperature = 6500\n}\n' > "$XDG_CONFIG_HOME/hypr/hyprsunset.conf"
"$OPRO_CLI" nightlight enable --start 18 --end 6 --temp 3800 >/dev/null
assert_eq "true" "$(jq -r '.scheduled' "$XDG_CONFIG_HOME/opro/opro-nightlight.json")" "nightlight enables schedule JSON"
assert_eq "18" "$(jq -r '.startHour' "$XDG_CONFIG_HOME/opro/opro-nightlight.json")" "nightlight saves startHour=18"
assert_eq "6" "$(jq -r '.endHour' "$XDG_CONFIG_HOME/opro/opro-nightlight.json")" "nightlight saves endHour=6"
assert_eq "3800" "$(jq -r '.temperature' "$XDG_CONFIG_HOME/opro/opro-nightlight.json")" "nightlight saves temperature=3800"
assert_true 'grep -q "temperature = 3800" "$XDG_CONFIG_HOME/hypr/hyprsunset.conf"' "nightlight writes hyprsunset.conf"
assert_true 'grep -q "hl.exec_cmd(\"hyprsunset\")" "$XDG_CONFIG_HOME/hypr/opro-nightlight.lua"' "nightlight writes opro-nightlight.lua"
assert_true 'grep -q "temperature = 6500" "$XDG_CONFIG_HOME/hypr/hyprsunset.conf.pre-opro"' "nightlight saves hyprsunset.conf.pre-opro"
"$OPRO_CLI" nightlight disable >/dev/null

# 4. install.sh --no-build --yes preservation across first install and upgrade
mkdir -p "$XDG_CONFIG_HOME/opro/themes/opro-custom" \
         "$XDG_CONFIG_HOME/opro/themes/opro-glass-dark/backgrounds" \
         "$XDG_CONFIG_HOME/fastfetch"
printf 'USER-CUSTOM-FASTFETCH\n' > "$XDG_CONFIG_HOME/fastfetch/config.jsonc"
cat > "$XDG_CONFIG_HOME/hypr/opro-effects.json" <<'JSON'
{"gapsIn": 12}
JSON
printf 'accent = "#123456"\n' > "$XDG_CONFIG_HOME/opro/themes/opro-custom/colors.toml"
printf 'user-wallpaper\n' > "$XDG_CONFIG_HOME/opro/themes/opro-glass-dark/backgrounds/user-wall.jpg"
printf 'catppuccin\n' > "$XDG_STATE_HOME/opro/current/theme.name"

bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_eq "catppuccin" "$(cat "$XDG_STATE_HOME/opro/current/theme.name")" "install.sh preserves active theme when --theme omitted"
assert_eq "USER-CUSTOM-FASTFETCH" "$(cat "$XDG_CONFIG_HOME/fastfetch/config.jsonc")" "install.sh does not overwrite custom fastfetch config"
assert_eq "#123456" "$(grep -o '#123456' "$XDG_CONFIG_HOME/opro/themes/opro-custom/colors.toml")" "install.sh preserves opro-custom theme"
assert_eq "user-wallpaper" "$(cat "$XDG_CONFIG_HOME/opro/themes/opro-glass-dark/backgrounds/user-wall.jpg")" "install.sh preserves user wallpaper inside flagship theme"
assert_eq "12" "$(jq -r '.gapsIn' "$XDG_CONFIG_HOME/hypr/opro-effects.json")" "install.sh preserves opro-effects.json"

# Customize bar position, then re-run install.sh -> preserve bar.position via --keep-layout
jq '.bar.position = "bottom"' "$SHELL_JSON" > "$SHELL_JSON.edit" && mv "$SHELL_JSON.edit" "$SHELL_JSON"
bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_eq "bottom" "$(jq -r '.bar.position' "$SHELL_JSON")" "install.sh re-run preserves bar.position via --keep-layout"

# 5. Monitor persistence across install.sh and opro-preset
MOCK_HYPR_BIN="$TMP_HOME/mock-hypr-bin"
mkdir -p "$MOCK_HYPR_BIN"
cat > "$MOCK_HYPR_BIN/hyprctl" <<'MOCK_HYPR'
#!/usr/bin/env bash
if [[ "${1:-}" == "-j" && "${2:-}" == "monitors" && "${3:-}" == "all" ]]; then
  cat <<'JSON'
[{"name":"eDP-1","width":1920,"height":1080,"refreshRate":60.01,"x":0,"y":0,"scale":1.25,"transform":0}]
JSON
  exit 0
fi
if [[ "${1:-}" == "eval" ]]; then
  exit 0
fi
exit 0
MOCK_HYPR
chmod +x "$MOCK_HYPR_BIN/hyprctl"

OPRO_HYPR_DIR="$XDG_CONFIG_HOME/hypr" PATH="$MOCK_HYPR_BIN:$PATH" "$ROOT_DIR/bin/opro-exec" monitor scaling eDP-1 1.5 >/dev/null
assert_eq "1.5" "$(jq -r '."eDP-1".scale' "$XDG_CONFIG_HOME/hypr/opro-monitors.json")" "opro-exec persists monitor scale to opro-monitors.json"
assert_true 'grep -qF "output = \"eDP-1\"" "$XDG_CONFIG_HOME/hypr/opro-monitors.lua" && grep -qF "scale = 1.5" "$XDG_CONFIG_HOME/hypr/opro-monitors.lua"' "opro-exec writes eDP-1 scale 1.5 to opro-monitors.lua"
if command -v luac >/dev/null 2>&1; then
  luac -p "$XDG_CONFIG_HOME/hypr/opro-monitors.lua"
fi
assert_true 'grep -qF "monitor = eDP-1, 1920x1080@60.01, 0x0, 1.5" "$XDG_CONFIG_HOME/hypr/opro-monitors.conf"' "opro-exec writes eDP-1 scale 1.5 to opro-monitors.conf"

OPRO_HYPR_DIR="$XDG_CONFIG_HOME/hypr" PATH="$MOCK_HYPR_BIN:$PATH" "$ROOT_DIR/bin/opro-exec" monitor internal eDP-1 off >/dev/null
assert_eq "true" "$(jq -r '."eDP-1".disabled' "$XDG_CONFIG_HOME/hypr/opro-monitors.json")" "opro-exec persists internal off to opro-monitors.json"
assert_true 'grep -qF "disabled = true" "$XDG_CONFIG_HOME/hypr/opro-monitors.lua" && grep -qF "monitor = eDP-1, disable" "$XDG_CONFIG_HOME/hypr/opro-monitors.conf"' "opro-exec writes disabled monitor rule"

OPRO_HYPR_DIR="$XDG_CONFIG_HOME/hypr" PATH="$MOCK_HYPR_BIN:$PATH" "$ROOT_DIR/bin/opro-exec" monitor scaling eDP-1 1.5 >/dev/null
bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_eq "1.5" "$(jq -r '."eDP-1".scale' "$XDG_CONFIG_HOME/hypr/opro-monitors.json")" "opro-monitors.json survives install.sh and preset apply"
assert_true 'grep -qF "scale = 1.5" "$XDG_CONFIG_HOME/hypr/opro-monitors.lua" && grep -qF "monitor = eDP-1, 1920x1080@60.01, 0x0, 1.5" "$XDG_CONFIG_HOME/hypr/opro-monitors.conf"' "opro-monitors.lua and .conf survive install.sh and preset apply"
for preset in hybrid macos windows; do
  assert_true 'grep -qF "\"opro-monitors\"" "$ROOT_DIR/presets/$preset/hypr-standalone.lua"' "preset $preset Lua loads opro-monitors"
  assert_true 'grep -qF "source = ~/.config/hypr/opro-monitors.conf" "$ROOT_DIR/presets/$preset/hypr-preset.conf"' "preset $preset Hyprlang sources opro-monitors.conf"
done

# 6. Active wallpaper preserved across opro-theme sync-current and install.sh
printf 'opro-glass-dark\n' > "$XDG_STATE_HOME/opro/current/theme.name"
OPRO_THEME_NO_APPLY=1 "$ROOT_DIR/bin/opro-theme" bg-set "$XDG_CONFIG_HOME/opro/themes/opro-glass-dark/backgrounds/user-wall.jpg" >/dev/null
bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_eq "$(realpath "$XDG_CONFIG_HOME/opro/themes/opro-glass-dark/backgrounds/user-wall.jpg")" "$(realpath "$XDG_STATE_HOME/opro/current/background")" "install.sh sync-current preserves active wallpaper"

# 7. User edits in managed configs (hypridle.conf, ghostty/config) survive install.sh while legacy DPMS migrates
cat > "$XDG_CONFIG_HOME/hypr/hypridle.conf" <<'IDLE'
# Managed by Opro
general {
    lock_cmd = ~/.local/bin/opro-exec lock
    before_sleep_cmd = ~/.local/bin/opro-exec lock
    after_sleep_cmd = hyprctl dispatch dpms on
}

listener {
    timeout = 900
    on-timeout = ~/.local/bin/opro-exec lock
}

listener {
    timeout = 930
    on-timeout = hyprctl dispatch dpms off
    on-resume = hyprctl dispatch dpms on
}
IDLE
cat > "$XDG_CONFIG_HOME/ghostty/config" <<'GHOSTTY'
# Managed by Opro
config-file = ?"~/.local/state/opro/current/ghostty.conf"
font-size = 13
GHOSTTY
bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_true 'grep -qF "timeout = 900" "$XDG_CONFIG_HOME/hypr/hypridle.conf"' "install.sh preserves custom hypridle timeout"
assert_true 'grep -qF "hl.dsp.dpms({ action = \"off\" })" "$XDG_CONFIG_HOME/hypr/hypridle.conf" && grep -qF "hl.dsp.dpms({ action = \"on\" })" "$XDG_CONFIG_HOME/hypr/hypridle.conf"' "install.sh migrates legacy DPMS commands in-place"
assert_true 'grep -qF "font-size = 13" "$XDG_CONFIG_HOME/ghostty/config"' "install.sh preserves custom ghostty font-size"

# 8. Standalone MIME defaults replace terminal inode/directory & fill unset HTTP/HTTPS, preserving real file managers
MOCK_MIME_BIN="$TMP_HOME/mock-mime-bin"
MOCK_APPS="$XDG_DATA_HOME/applications"
MOCK_SYS_APPS="$TMP_HOME/sys-apps"
MIME_LOG="$TMP_HOME/mime-log.txt"
mkdir -p "$MOCK_MIME_BIN" "$MOCK_APPS" "$MOCK_SYS_APPS"
touch "$MOCK_APPS/opro-files.desktop" "$MOCK_SYS_APPS/firefox.desktop"
cat > "$MOCK_MIME_BIN/xdg-mime" <<'MOCK_MIME'
#!/usr/bin/env bash
if [[ "${1:-}" == "query" && "${2:-}" == "default" ]]; then
  case "${3:-}" in
    inode/directory) printf '%s\n' "${MOCK_INODE_HANDLER:-}" ;;
    x-scheme-handler/http|x-scheme-handler/https) printf '%s\n' "${MOCK_HTTP_HANDLER:-}" ;;
  esac
  exit 0
fi
if [[ "${1:-}" == "default" ]]; then
  printf '%s=%s\n' "$3" "$2" >> "$MIME_LOG"
  exit 0
fi
exit 0
MOCK_MIME
chmod +x "$MOCK_MIME_BIN/xdg-mime"

: > "$MIME_LOG"
MIME_LOG="$MIME_LOG" MOCK_INODE_HANDLER="kitty-open.desktop" MOCK_HTTP_HANDLER="" \
  OPRO_SYS_APPS_DIR="$MOCK_SYS_APPS" PATH="$MOCK_MIME_BIN:$PATH" \
  bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_true 'grep -qxF "inode/directory=opro-files.desktop" "$MIME_LOG"' "install.sh replaces kitty-open.desktop with opro-files.desktop"
assert_true 'grep -qxF "x-scheme-handler/http=firefox.desktop" "$MIME_LOG"' "install.sh sets unset http handler to firefox.desktop"
assert_true 'grep -qxF "x-scheme-handler/https=firefox.desktop" "$MIME_LOG"' "install.sh sets unset https handler to firefox.desktop"

: > "$MIME_LOG"
MIME_LOG="$MIME_LOG" MOCK_INODE_HANDLER="nautilus.desktop" MOCK_HTTP_HANDLER="chromium.desktop" \
  OPRO_SYS_APPS_DIR="$MOCK_SYS_APPS" PATH="$MOCK_MIME_BIN:$PATH" \
  bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_eq "0" "$(wc -l < "$MIME_LOG" | tr -d '[:space:]')" "install.sh preserves existing nautilus.desktop and chromium.desktop MIME defaults"

# 9. Stale /usr/share/opro/VERSION blocks silent reuse of mismatched /usr/bin/opro-* binaries
MOCK_SYS_BIN="$TMP_HOME/mock-sys-bin"
NO_BUILD_BIN="$TMP_HOME/no-build-bin"
mkdir -p "$MOCK_SYS_BIN" "$NO_BUILD_BIN"
printf '#!/usr/bin/env bash\nexit 0\n' > "$MOCK_SYS_BIN/opro-settings"
chmod +x "$MOCK_SYS_BIN/opro-settings"
printf '0.0.1\n' > "$TMP_HOME/stale-sys-version"
for tool in bash sh env cp mv rm mkdir cat grep awk sed tr head tail find chmod chown install ln mktemp mkfifo dirname basename realpath jq python3 date wc sort touch; do
  if p="$(command -v "$tool" 2>/dev/null)"; then
    ln -sf "$p" "$NO_BUILD_BIN/$tool"
  fi
done
STALE_OUT="$(OPRO_SYS_BIN_DIR="$MOCK_SYS_BIN" OPRO_SYSTEM_VERSION_FILE="$TMP_HOME/stale-sys-version" PATH="$NO_BUILD_BIN" bash "$ROOT_DIR/install.sh" --yes 2>&1)"
! grep -qF "Using preinstalled $MOCK_SYS_BIN/opro-settings" <<<"$STALE_OUT" || { echo "FAIL: install.sh reused stale /usr/bin/opro-settings" >&2; exit 1; }
grep -qF "does not match v" <<<"$STALE_OUT" || { echo "FAIL: install.sh did not warn about stale system binary: $STALE_OUT" >&2; exit 1; }

echo "PASS: all Opro config preservation, theme helper, auto-theme, nightlight & install checks passed."
