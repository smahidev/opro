#!/usr/bin/env bash
# End-to-end regression suite for Opro config preservation, theme pairing, auto-theme, and nightlight.

set -euo pipefail
export OPRO_SKIP_FONT_DOWNLOAD=1
export OPRO_SKIP_QUICKSHELL_APPIMAGE=1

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

mkdir -p "$HOME/.local/bin" "$XDG_CONFIG_HOME/omarchy" "$XDG_CONFIG_HOME/hypr" \
         "$XDG_CONFIG_HOME/omarchy/branding" "$XDG_DATA_HOME/opro/presets"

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
SHELL_JSON="$XDG_CONFIG_HOME/omarchy/shell.json"

"$PRESET_CLI" apply hybrid >/dev/null
printf 'ORIGINAL-PRE-OPRO\n' > "${SHELL_JSON}.pre-opro"

jq '.bar.position = "bottom"
    | .bar.background = "opaque"
    | .bar.layout.center |= map(if .id == "opro.clock" then . + {use24h: false} else . end)
    | .plugins += [{"id": "custom.weather"}]
    | .disabledPlugins += ["omarchy.weather"]' \
  "$SHELL_JSON" > "$SHELL_JSON.edit" && mv "$SHELL_JSON.edit" "$SHELL_JSON"

"$PRESET_CLI" apply macos >/dev/null
assert_eq "false" "$(jq -r '[.bar.layout[]?[]? | select(.id? == "opro.clock") | .use24h] | first' "$SHELL_JSON")" "hybrid -> macos preserves clock use24h=false"
assert_eq "true" "$(jq -r '.plugins | any(.id == "custom.weather")' "$SHELL_JSON")" "hybrid -> macos preserves custom non-Opro plugin"
assert_eq "true" "$(jq -r '.disabledPlugins | index("omarchy.weather") != null' "$SHELL_JSON")" "hybrid -> macos preserves extra disabledPlugins"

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

# Regression: --keep-layout migrates omarchy.system-update -> opro.updates in place and disables stock widget
jq '.bar.layout.centerEnd = [{"id": "omarchy.system-update"}] | .disabledPlugins |= map(select(. != "omarchy.system-update"))' "$SHELL_JSON" > "$SHELL_JSON.edit"
mv "$SHELL_JSON.edit" "$SHELL_JSON"
"$PRESET_CLI" apply macos --keep-layout >/dev/null
assert_true 'jq -e '\''.bar.layout.centerEnd | any(.id? == "opro.updates")'\'' "$SHELL_JSON" >/dev/null' "--keep-layout migrates omarchy.system-update to opro.updates"
assert_eq "false" "$(jq -r '[.bar.layout[]? | select(type == "array") | .[]? | select(.id? == "omarchy.system-update")] | length > 0' "$SHELL_JSON")" "--keep-layout removes duplicate omarchy.system-update"
assert_eq "true" "$(jq -r '.disabledPlugins | index("omarchy.system-update") != null' "$SHELL_JSON")" "--keep-layout disables omarchy.system-update"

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
bak_count="$(find "$XDG_CONFIG_HOME/omarchy" -maxdepth 1 -type f -name 'shell.json.bak.*' | wc -l | tr -d '[:space:]')"
assert_true '(( bak_count <= 5 ))' "shell.json.bak.* pruned to <= 5 (found $bak_count)"
assert_eq "ORIGINAL-PRE-OPRO" "$(cat "${SHELL_JSON}.pre-opro")" ".pre-opro backup untouched by pruning"

# 2. opro-theme-helper family, ensure-mode companion synthesis, and switch-mode --dry-run
MOCK_STOCK="$TMP_HOME/stock-themes"
MOCK_USER="$XDG_CONFIG_HOME/omarchy/themes"
mkdir -p "$MOCK_STOCK/ocean-noir/backgrounds" "$MOCK_STOCK/catppuccin/backgrounds" "$MOCK_STOCK/catppuccin-latte/backgrounds" \
         "$MOCK_USER" "$XDG_STATE_HOME/omarchy/current"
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

printf 'ocean-noir\n' > "$XDG_STATE_HOME/omarchy/current/theme.name"
DRY_TARGET="$("$HELPER" switch-mode light --dry-run --user-themes "$MOCK_USER" --stock-themes "$MOCK_STOCK" --state-dir "$XDG_STATE_HOME/omarchy")"
assert_eq "ocean-noir-light" "$DRY_TARGET" "switch-mode --dry-run resolves companion"

# 3. Follow-current auto-theme & scheduled nightlight
printf 'opro-aurora\n' > "$XDG_STATE_HOME/omarchy/current/theme.name"

"$OPRO_CLI" auto-theme enable --day-hour 7 --night-hour 20 >/dev/null
assert_eq "follow-current" "$(jq -r '.mode' "$XDG_CONFIG_HOME/omarchy/opro-auto-theme.json")" "auto-theme defaults to follow-current mode"
assert_eq "7" "$(jq -r '.dayStartHour' "$XDG_CONFIG_HOME/omarchy/opro-auto-theme.json")" "auto-theme saves dayStartHour=7"
assert_eq "20" "$(jq -r '.nightStartHour' "$XDG_CONFIG_HOME/omarchy/opro-auto-theme.json")" "auto-theme saves nightStartHour=20"
DAY_OUT="$(OPRO_AUTO_THEME_TEST_HOUR=10 "$OPRO_CLI" auto-theme apply)"
assert_true '[[ "$DAY_OUT" == *"target=opro-aurora-light"* ]]' "auto-theme day resolves opro-aurora-light ($DAY_OUT)"
NIGHT_OUT="$(OPRO_AUTO_THEME_TEST_HOUR=22 "$OPRO_CLI" auto-theme apply)"
assert_true '[[ "$NIGHT_OUT" == *"target=opro-aurora"* && "$NIGHT_OUT" != *"opro-aurora-light"* ]]' "auto-theme night resolves opro-aurora ($NIGHT_OUT)"
"$OPRO_CLI" auto-theme disable >/dev/null

printf 'profile {\n    time = 06:00\n    temperature = 6500\n}\n' > "$XDG_CONFIG_HOME/hypr/hyprsunset.conf"
"$OPRO_CLI" nightlight enable --start 18 --end 6 --temp 3800 >/dev/null
assert_eq "true" "$(jq -r '.scheduled' "$XDG_CONFIG_HOME/omarchy/opro-nightlight.json")" "nightlight enables schedule JSON"
assert_eq "18" "$(jq -r '.startHour' "$XDG_CONFIG_HOME/omarchy/opro-nightlight.json")" "nightlight saves startHour=18"
assert_eq "6" "$(jq -r '.endHour' "$XDG_CONFIG_HOME/omarchy/opro-nightlight.json")" "nightlight saves endHour=6"
assert_eq "3800" "$(jq -r '.temperature' "$XDG_CONFIG_HOME/omarchy/opro-nightlight.json")" "nightlight saves temperature=3800"
assert_true 'grep -q "temperature = 3800" "$XDG_CONFIG_HOME/hypr/hyprsunset.conf"' "nightlight writes hyprsunset.conf"
assert_true 'grep -q "launch_on_start(\"hyprsunset\")" "$XDG_CONFIG_HOME/hypr/opro-nightlight.lua"' "nightlight writes opro-nightlight.lua"
assert_true 'grep -q "temperature = 6500" "$XDG_CONFIG_HOME/hypr/hyprsunset.conf.pre-opro"' "nightlight saves hyprsunset.conf.pre-opro"
"$OPRO_CLI" nightlight disable >/dev/null

# 4. install.sh --no-build --yes preservation across first install and upgrade
mkdir -p "$XDG_CONFIG_HOME/omarchy/extensions" "$XDG_CONFIG_HOME/fastfetch"
cat > "$XDG_CONFIG_HOME/omarchy/extensions/omarchy-menu.jsonc" <<'JSONC'
{
  // user menu entry comment
  "setup.user-custom": {
    "label": "My Custom Script",
    "action": "my-script",
  }
}
JSONC
printf 'STOCK-OMARCHY-ABOUT\n' > "$XDG_CONFIG_HOME/omarchy/branding/about.txt"
printf 'USER-CUSTOM-FASTFETCH\n' > "$XDG_CONFIG_HOME/fastfetch/config.jsonc"
cat > "$XDG_CONFIG_HOME/hypr/opro-effects.json" <<'JSON'
{"gapsIn": 12}
JSON
mkdir -p "$XDG_CONFIG_HOME/omarchy/themes/opro-custom" "$XDG_CONFIG_HOME/omarchy/themes/opro-glass-dark/backgrounds"
printf 'accent = "#123456"\n' > "$XDG_CONFIG_HOME/omarchy/themes/opro-custom/colors.toml"
printf 'user-wallpaper\n' > "$XDG_CONFIG_HOME/omarchy/themes/opro-glass-dark/backgrounds/user-wall.jpg"
printf 'catppuccin\n' > "$XDG_STATE_HOME/omarchy/current/theme.name"

bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_eq "catppuccin" "$(cat "$XDG_STATE_HOME/omarchy/current/theme.name")" "install.sh preserves active theme when --theme omitted"

assert_eq "My Custom Script" "$(python3 -c '
import json, re
t = open("'"$XDG_CONFIG_HOME/omarchy/extensions/omarchy-menu.jsonc"'").read()
t = re.sub(r"(?m)^//.*$", "", t)
print(json.loads(t)["setup.user-custom"]["label"])
')" "install.sh preserves user custom omarchy-menu.jsonc entry"
assert_eq "STOCK-OMARCHY-ABOUT" "$(cat "$XDG_CONFIG_HOME/omarchy/branding/about.txt.pre-opro")" "install.sh backs up original branding/about.txt"
assert_eq "USER-CUSTOM-FASTFETCH" "$(cat "$XDG_CONFIG_HOME/fastfetch/config.jsonc")" "install.sh does not overwrite custom fastfetch config"
assert_eq "#123456" "$(grep -o '#123456' "$XDG_CONFIG_HOME/omarchy/themes/opro-custom/colors.toml")" "install.sh preserves opro-custom theme"
assert_eq "user-wallpaper" "$(cat "$XDG_CONFIG_HOME/omarchy/themes/opro-glass-dark/backgrounds/user-wall.jpg")" "install.sh preserves user wallpaper inside flagship theme"
assert_eq "12" "$(jq -r '.gapsIn' "$XDG_CONFIG_HOME/hypr/opro-effects.json")" "install.sh preserves opro-effects.json"

# Customize bar position and simulate user editing branding/about.txt AFTER Opro installed it -> re-running install.sh preserves both!
jq '.bar.position = "bottom"' "$SHELL_JSON" > "$SHELL_JSON.edit" && mv "$SHELL_JSON.edit" "$SHELL_JSON"
printf 'MY-BESPOKE-BRANDING\n' > "$XDG_CONFIG_HOME/omarchy/branding/about.txt"
bash "$ROOT_DIR/install.sh" --no-build --yes >/dev/null
assert_eq "bottom" "$(jq -r '.bar.position' "$SHELL_JSON")" "install.sh re-run preserves bar.position via --keep-layout"
assert_eq "MY-BESPOKE-BRANDING" "$(cat "$XDG_CONFIG_HOME/omarchy/branding/about.txt")" "install.sh SHA-256 tracking preserves user-edited branding on upgrade"

echo "PASS: all Opro config preservation, theme helper, auto-theme, nightlight & install checks passed."
