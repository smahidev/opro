-- opro: Hybrid preset for Vanilla Hyprland 0.57+ (pure hl.* Lua API, no Omarchy helpers)
-- Loaded safely via pcall(require, "opro") from ~/.config/hypr/hyprland.lua.

local home = os.getenv("HOME") or ""
local local_bin = home .. "/.local/bin"
local cur_path = os.getenv("PATH") or "/usr/local/bin:/usr/bin:/bin"
if not cur_path:find(local_bin, 1, true) then
  hl.env("PATH", local_bin .. ":" .. cur_path)
end

hl.config({
  general = {
    gaps_in = 6,
    gaps_out = 10,
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 10,
    hover_icon_on_border = true,
  },

  decoration = {
    rounding = 12,
    active_opacity = 0.97,
    inactive_opacity = 0.92,

    shadow = {
      enabled = true,
      range = 20,
      render_power = 3,
    },

    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      new_optimizations = true,
      xray = false,
      contrast = 1.0,
      brightness = 0.85,
      noise = 0.015,
      vibrancy = 0.35,
      vibrancy_darkness = 0.30,
      popups = true,
    },
  },

  animations = {
    enabled = true,
  },

  input = {
    touchpad = {
      natural_scroll = true,
    },
  },

  misc = {
    disable_hyprland_logo = true,
    force_default_wallpaper = 0,
  },
})

-- Fluid macOS/Windows-inspired motion curves
hl.curve("proSpring", { type = "bezier", points = { { 0.16, 1 }, { 0.3, 1 } } })
hl.curve("proSmooth", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
hl.curve("proExit", { type = "bezier", points = { { 0.4, 0 }, { 1, 1 } } })

hl.animation({ leaf = "global", enabled = true, speed = 5, bezier = "proSmooth" })
hl.animation({ leaf = "border", enabled = true, speed = 3.5, bezier = "proSmooth" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.2, bezier = "proSpring" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.0, bezier = "proSpring", style = "popin 90%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.8, bezier = "proExit", style = "popin 92%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.2, bezier = "proSpring" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 2.0, bezier = "proSmooth" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.5, bezier = "proExit" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2.2, bezier = "proSmooth" })
hl.animation({ leaf = "layers", enabled = true, speed = 2.8, bezier = "proSpring" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.6, bezier = "proSpring", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.6, bezier = "proExit", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3.0, bezier = "proSmooth", style = "slide" })

-- Frosted glass blur behind Opro & shell surfaces
hl.layer_rule({
  match = { namespace = "^(omarchy-bar|omarchy-dock|omarchy-menu|omarchy-notifications|omarchy-osd|omarchy-launcher|omarchy-switcher|omarchy-overview|omarchy-drawer|omarchy-snap|omarchy-power|omarchy-polkit|omarchy-reminders|omarchy-clipboard|omarchy-emojis|omarchy-capture|omarchy-shortcuts|omarchy-desktop-menu|omarchy-image-selector|omarchy-keyboard-panel|omarchy-network-qr|opro-.*)$" },
  blur = true,
  ignore_alpha = 0.25,
})

-- Autostart standalone Opro Quickshell host, active wallpaper, idle locker & notifications
hl.on("hyprland.start", function()
  hl.exec_cmd(local_bin .. "/opro-shell start")
  hl.exec_cmd(local_bin .. "/opro-theme apply-current")
  hl.exec_cmd("command -v hypridle >/dev/null 2>&1 && (pgrep -x hypridle >/dev/null || hypridle)")
  hl.exec_cmd("command -v mako >/dev/null 2>&1 && (pgrep -x mako >/dev/null || mako)")
end)

-- Familiar Windows, macOS & Omarchy-parity shortcuts
hl.bind("SUPER + Return", hl.dsp.exec_cmd(local_bin .. "/opro-exec terminal"))
hl.bind("SUPER + W", hl.dsp.window.close())
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER + F", hl.dsp.window.fullscreen())
hl.bind("SUPER + T", hl.dsp.window.float({ action = "toggle" }))
hl.bind("SUPER + J", hl.dsp.layout("togglesplit"))
hl.bind("SUPER + SHIFT + F", hl.dsp.exec_cmd(local_bin .. "/opro-exec files"))
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd(local_bin .. "/opro-exec browser"))
hl.bind("SUPER + SHIFT + left", hl.dsp.window.swap({ direction = "l" }))
hl.bind("SUPER + SHIFT + right", hl.dsp.window.swap({ direction = "r" }))
hl.bind("SUPER + SHIFT + up", hl.dsp.window.swap({ direction = "u" }))
hl.bind("SUPER + SHIFT + down", hl.dsp.window.swap({ direction = "d" }))
hl.bind("SUPER + SPACE", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.launcher"))
hl.bind("ALT + TAB", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc switcher next"))
hl.bind("ALT + SHIFT + TAB", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc switcher prev"))
hl.bind("SUPER + TAB", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.overview"))
hl.bind("SUPER + N", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.drawer"))
hl.bind("SUPER + Z", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.snap"))
hl.bind("SUPER + ESCAPE", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.power"))
hl.bind("SUPER + CTRL + V", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.clipboard"))
hl.bind("SUPER + SHIFT + V", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.clipboard"))
hl.bind("SUPER + I", hl.dsp.exec_cmd(local_bin .. "/opro-settings"))
hl.bind("SUPER + COMMA", hl.dsp.exec_cmd(local_bin .. "/opro-settings"))
hl.bind("SUPER + E", hl.dsp.exec_cmd(local_bin .. "/opro-exec files"))
hl.bind("SUPER + L", hl.dsp.exec_cmd(local_bin .. "/opro-exec lock"))
hl.bind("SUPER + ALT + L", hl.dsp.exec_cmd(local_bin .. "/opro-exec layout-toggle"))
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.capture"))
hl.bind("SUPER + SHIFT + 5", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.capture"))
hl.bind("SUPER + SLASH", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.shortcuts"))
hl.bind("SUPER + K", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.shortcuts"))
hl.bind("SUPER + PERIOD", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.emojis"))
hl.bind("CTRL + SHIFT + ESCAPE", hl.dsp.exec_cmd(local_bin .. "/opro-monitor"))

-- Generated theme accent colors, effects, and night light overrides
for _, mod in ipairs({ "opro-colors", "opro-effects", "opro-nightlight" }) do
  package.loaded[mod] = nil
  pcall(require, mod)
end
