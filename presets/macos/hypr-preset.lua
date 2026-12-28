-- opro: macOS preset (top glassy bar + always-visible dock + fluid animations + macOS ergonomics)
-- Loaded safely via pcall(require, "hypr.opro") from ~/.config/hypr/hyprland.lua.

hl.config({
  general = {
    gaps_in = 10,
    gaps_out = 14,
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 10,
    hover_icon_on_border = true,
  },

  decoration = {
    rounding = 16,
    active_opacity = 0.97,
    inactive_opacity = 0.93,

    shadow = {
      enabled = true,
      range = 28,
      render_power = 3,
    },

    blur = {
      enabled = true,
      size = 7,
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
})

-- Fluid macOS-inspired motion curves
hl.curve("proSpring", { type = "bezier", points = { { 0.16, 1 }, { 0.3, 1 } } })
hl.curve("proSmooth", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
hl.curve("proExit", { type = "bezier", points = { { 0.4, 0 }, { 1, 1 } } })

hl.animation({ leaf = "global", enabled = true, speed = 5.5, bezier = "proSmooth" })
hl.animation({ leaf = "border", enabled = true, speed = 3.5, bezier = "proSmooth" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.4, bezier = "proSpring" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.2, bezier = "proSpring", style = "popin 88%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.0, bezier = "proExit", style = "popin 92%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.4, bezier = "proSpring" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 2.2, bezier = "proSmooth" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.6, bezier = "proExit" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2.4, bezier = "proSmooth" })
hl.animation({ leaf = "layers", enabled = true, speed = 3.0, bezier = "proSpring" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.8, bezier = "proSpring", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.8, bezier = "proExit", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3.2, bezier = "proSmooth", style = "slide" })

-- Frosted glass blur behind Omarchy shell surfaces
hl.layer_rule({
  match = { namespace = "^(omarchy-bar|omarchy-dock|omarchy-menu|omarchy-notifications|omarchy-osd|omarchy-launcher|omarchy-switcher|omarchy-overview|omarchy-drawer|omarchy-snap|omarchy-power|omarchy-polkit|omarchy-reminders|omarchy-clipboard|omarchy-emojis|omarchy-capture|omarchy-shortcuts|omarchy-desktop-menu|omarchy-image-selector|omarchy-keyboard-panel|omarchy-network-qr)$" },
  blur = true,
  ignore_alpha = 0.25,
})

local ok_kb, keyboard = pcall(require, "default.hypr.keyboard")
local function kb_key(k)
  return (ok_kb and keyboard and type(keyboard.key) == "function") and keyboard.key(k) or k
end

-- macOS-inspired shortcuts (SUPER+Q close and SUPER+M minimize are already defaults)
o.rebind("SUPER + SPACE", "Opro Launcher", "omarchy-shell shell toggle opro.launcher")
o.bind("SUPER + ALT + SPACE", "Omarchy menu", { menu = "root" })
o.rebind("ALT + TAB", "Live window switcher", "omarchy-shell ipc call switcher next")
o.rebind("ALT + SHIFT + TAB", "Live window switcher (previous)", "omarchy-shell ipc call switcher prev")
o.rebind("SUPER + TAB", "Mission Control overview", "omarchy-shell shell toggle opro.overview")
o.rebind("SUPER + N", "Notifications & Widgets Drawer", "omarchy-shell shell toggle opro.drawer")
o.rebind("SUPER + Z", "Snap Layouts HUD", "omarchy-shell shell toggle opro.snap")
o.rebind("SUPER + ESCAPE", "Power & Session HUD", "omarchy-shell shell toggle opro.power")
o.rebind("SUPER + CTRL + V", "Visual Clipboard Manager", "omarchy-shell shell toggle opro.clipboard")
o.bind("SUPER + SHIFT + V", "Visual Clipboard Manager", "omarchy-shell shell toggle opro.clipboard")
o.bind("SUPER + COMMA", "Opro Settings", { launch = "opro-settings", focus = "^opro-settings$" })
o.bind("SUPER + I", "Opro Settings", { launch = "opro-settings", focus = "^opro-settings$" })
o.rebind("SUPER + E", "Files", { omarchy = "files" })
o.rebind("SUPER + L", "Lock screen", "omarchy-system-lock")
o.rebind("SUPER + ALT + L", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
o.rebind("SUPER + SHIFT + S", "Capture Studio", "omarchy-shell shell toggle opro.capture")
o.bind("SUPER + SHIFT + 5", "Capture Studio", "omarchy-shell shell toggle opro.capture")
o.rebind("SUPER + " .. kb_key("SLASH"), "Keyboard Shortcuts", "omarchy-shell shell toggle opro.shortcuts")
o.rebind("SUPER + K", "Keyboard Shortcuts", "omarchy-shell shell toggle opro.shortcuts")
o.bind("SUPER + " .. kb_key("PERIOD"), "Emoji & Symbol Studio", "omarchy-shell shell toggle omarchy.emojis")
o.bind("CTRL + SHIFT + ESCAPE", "Opro Monitor", { launch = "opro-monitor", focus = "^opro-monitor$" })

-- Suppress duplicate floating window titlebars (hyprbars) while Opro Bar provides
-- unified app identity and window controls in the top bar.
if hl.plugin and hl.plugin.hyprbars then
  hl.config({
    plugin = {
      hyprbars = {
        enabled = false,
      },
    },
  })
  hl.window_rule({ match = { class = ".*" }, ["hyprbars:no_bar"] = true })
end

-- Optional user tweaks written by Opro Settings -> Effects & Motion
pcall(require, "hypr.opro-effects")

-- Optional Night Light schedule autostart written by `opro nightlight` / Opro Settings
pcall(require, "hypr.opro-nightlight")
