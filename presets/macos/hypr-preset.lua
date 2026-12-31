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

-- Frosted glass blur behind Opro shell surfaces
hl.layer_rule({
  match = { namespace = "^opro-.*$" },
  blur = true,
  ignore_alpha = 0.25,
})

local ok_kb, keyboard = pcall(require, "default.hypr.keyboard")
local function kb_key(k)
  return (ok_kb and keyboard and type(keyboard.key) == "function") and keyboard.key(k) or k
end

-- Opro unified touchpad gestures (replace any existing gestures)
hl.gesture({ fingers = 3, direction = "up", action = "unset" })
hl.gesture({ fingers = 3, direction = "down", action = "unset" })
hl.gesture({ fingers = 3, direction = "up", action = function() hl.exec_cmd("opro-shell-ipc shell toggle opro.overview") end })
hl.gesture({ fingers = 3, direction = "down", action = function() hl.exec_cmd("opro-shell-ipc shell toggle opro.launcher") end })
hl.gesture({ fingers = 4, direction = "up", action = function() hl.exec_cmd("opro-shell-ipc shell toggle opro.drawer") end })

-- macOS-inspired shortcuts (SUPER+Q close and SUPER+M minimize are already defaults)
o.rebind("SUPER + SPACE", "Opro Launcher", "opro-shell-ipc shell toggle opro.launcher")
o.rebind("SUPER + ALT + SPACE", "Opro Launcher", "opro-shell-ipc shell toggle opro.launcher")
o.rebind("SUPER + SHIFT + code:201", "Opro Launcher", "opro-shell-ipc shell toggle opro.launcher")
o.rebind("ALT + TAB", "Live window switcher", "opro-shell-ipc switcher next")
o.rebind("ALT + SHIFT + TAB", "Live window switcher (previous)", "opro-shell-ipc switcher prev")
o.rebind("SUPER + TAB", "Mission Control overview", "opro-shell-ipc shell toggle opro.overview")
o.rebind("SUPER + N", "Notifications & Widgets Drawer", "opro-shell-ipc shell toggle opro.drawer")
o.rebind("SUPER + Z", "Snap Layouts HUD", "opro-shell-ipc shell toggle opro.snap")
o.rebind("SUPER + ESCAPE", "Power & Session HUD", "opro-shell-ipc shell toggle opro.power")
o.rebind("XF86PowerOff", "Power & Session HUD", "opro-shell-ipc shell toggle opro.power")
o.rebind("SUPER + CTRL + P", "Power & Session HUD", "opro-shell-ipc shell toggle opro.power")
o.rebind("SUPER + CTRL + V", "Visual Clipboard Manager", "opro-shell-ipc shell toggle opro.clipboard")
o.bind("SUPER + SHIFT + V", "Visual Clipboard Manager", "opro-shell-ipc shell toggle opro.clipboard")
o.bind("SUPER + COMMA", "Opro Settings", { launch = "opro-settings", focus = "^opro-settings$" })
o.bind("SUPER + I", "Opro Settings", { launch = "opro-settings", focus = "^opro-settings$" })
o.rebind("SUPER + CTRL + O", "Opro Settings", { launch = "opro-settings", focus = "^opro-settings$" })
o.rebind("SUPER + CTRL + A", "Opro Audio", { launch = "opro-audio", focus = "^opro-audio$" })
o.rebind("SUPER + CTRL + B", "Opro Bluetooth & Devices", { launch = "opro-devices --bluetooth", focus = "^opro-devices$" })
o.rebind("SUPER + CTRL + D", "Display Arrangement", { launch = "opro-settings --displays", focus = "^opro-settings$" })
o.rebind("SUPER + CTRL + N", "Opro Network", { launch = "opro-network", focus = "^opro-network$" })
o.rebind("SUPER + CTRL + H", "Opro Devices", { launch = "opro-devices", focus = "^opro-devices$" })
o.rebind("SUPER + SHIFT + T", "Opro Monitor", { launch = "opro-monitor", focus = "^opro-monitor$" })
o.rebind("SUPER + E", "Opro Files", { launch = "opro-files", focus = "^opro-files$" })
o.rebind("SUPER + L", "Lock screen", "opro-exec lock")
o.rebind("SUPER + ALT + L", "Cycle workspace layout", "opro-exec layout-toggle")
o.rebind("SUPER + SHIFT + S", "Capture Studio", "opro-shell-ipc shell toggle opro.capture")
o.bind("SUPER + SHIFT + 5", "Capture Studio", "opro-shell-ipc shell toggle opro.capture")
o.rebind("SUPER + CTRL + C", "Capture Studio", "opro-shell-ipc shell toggle opro.capture")
o.rebind("ALT + PRINT", "Capture Studio", "opro-shell-ipc shell toggle opro.capture")
o.rebind("SUPER + " .. kb_key("SLASH"), "Keyboard Shortcuts", "opro-shell-ipc shell toggle opro.shortcuts")
o.rebind("SUPER + K", "Keyboard Shortcuts", "opro-shell-ipc shell toggle opro.shortcuts")
o.rebind("SUPER + CTRL + E", "Emoji & Symbol Studio", "opro-shell-ipc shell toggle opro.emojis")
o.bind("SUPER + " .. kb_key("PERIOD"), "Emoji & Symbol Studio", "opro-shell-ipc shell toggle opro.emojis")
o.rebind("SUPER + CTRL + SPACE", "Wallpapers Gallery", "opro-shell-ipc shell summon opro.image-picker '{\"source\":\"backgrounds\"}'")
o.rebind("SUPER + CTRL + W", "Wallpapers Gallery", "opro-shell-ipc shell summon opro.image-picker '{\"source\":\"backgrounds\"}'")
o.rebind("SUPER + CTRL + T", "Themes Gallery", "opro-shell-ipc shell summon opro.image-picker '{\"source\":\"themes\"}'")
o.rebind("SUPER + SHIFT + CTRL + SPACE", "Themes Gallery", "opro-shell-ipc shell summon opro.image-picker '{\"source\":\"themes\"}'")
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

-- Optional custom touchpad gestures & shortcuts written by Opro Settings -> Input & Shortcuts
pcall(require, "hypr.opro-gestures")
