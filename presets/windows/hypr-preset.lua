-- opro: Windows 11 preset (unified bottom taskbar + crisp animations + Windows ergonomics)
-- Loaded safely via pcall(require, "hypr.opro") from ~/.config/hypr/hyprland.lua.

hl.config({
  general = {
    gaps_in = 4,
    gaps_out = 6,
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 10,
    hover_icon_on_border = true,
  },

  decoration = {
    rounding = 8,
    active_opacity = 0.98,
    inactive_opacity = 0.94,

    shadow = {
      enabled = true,
      range = 14,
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
      natural_scroll = false,
    },
  },
})

-- Crisp Windows 11-inspired motion curves
hl.curve("proSpring", { type = "bezier", points = { { 0.16, 1 }, { 0.3, 1 } } })
hl.curve("proSmooth", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
hl.curve("proExit", { type = "bezier", points = { { 0.4, 0 }, { 1, 1 } } })

hl.animation({ leaf = "global", enabled = true, speed = 4.5, bezier = "proSmooth" })
hl.animation({ leaf = "border", enabled = true, speed = 3.0, bezier = "proSmooth" })
hl.animation({ leaf = "windows", enabled = true, speed = 2.8, bezier = "proSpring" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.6, bezier = "proSpring", style = "popin 92%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.5, bezier = "proExit", style = "popin 94%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.8, bezier = "proSpring" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.8, bezier = "proSmooth" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.4, bezier = "proExit" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2.0, bezier = "proSmooth" })
hl.animation({ leaf = "layers", enabled = true, speed = 2.4, bezier = "proSpring" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.2, bezier = "proSpring", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.4, bezier = "proExit", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.8, bezier = "proSmooth", style = "slide" })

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

-- Windows 11-inspired shortcuts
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
o.bind("SUPER + I", "Opro Settings", { launch = "opro-settings", focus = "^opro-settings$" })
o.rebind("SUPER + E", "File Explorer", { omarchy = "files" })
o.rebind("SUPER + L", "Lock screen", "omarchy-system-lock")
o.rebind("SUPER + ALT + L", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
o.rebind("SUPER + UP", "Maximize window", hl.dsp.window.fullscreen({ mode = "maximized" }))
o.rebind("SUPER + SHIFT + S", "Capture Studio", "omarchy-shell shell toggle opro.capture")
o.bind("SUPER + SHIFT + 5", "Capture Studio", "omarchy-shell shell toggle opro.capture")
o.rebind("SUPER + " .. kb_key("SLASH"), "Keyboard Shortcuts", "omarchy-shell shell toggle opro.shortcuts")
o.rebind("SUPER + K", "Keyboard Shortcuts", "omarchy-shell shell toggle opro.shortcuts")
o.bind("SUPER + " .. kb_key("PERIOD"), "Emoji & Symbol Studio", "omarchy-shell shell toggle omarchy.emojis")
o.bind("CTRL + SHIFT + ESCAPE", "Task Manager", { launch = "opro-monitor", focus = "^opro-monitor$" })

-- Optional user tweaks written by Opro Settings -> Effects & Motion
pcall(require, "hypr.opro-effects")

-- Optional Night Light schedule autostart written by `opro nightlight` / Opro Settings
pcall(require, "hypr.opro-nightlight")
