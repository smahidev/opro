-- omarchy-pro: Windows 11 preset (unified bottom taskbar + no dock + Windows ergonomics)
-- Loaded safely via pcall(require, "hypr.omarchy-pro") from ~/.config/hypr/hyprland.lua.

hl.config({
  general = {
    gaps_in = 5,
    gaps_out = 8,
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 10,
    hover_icon_on_border = true,
  },

  decoration = {
    rounding = 10,
    active_opacity = 0.99,
    inactive_opacity = 0.96,

    shadow = {
      enabled = true,
      range = 16,
      render_power = 3,
    },

    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      vibrancy = 0.18,
    },
  },

  input = {
    touchpad = {
      natural_scroll = false,
      ["tap-to-click"] = true,
    },
  },
})

-- Windows 11-inspired shortcuts
o.bind("SUPER + I", "Pro Settings", { launch = "prosettings", focus = "^prosettings$" })
o.rebind("SUPER + E", "File Explorer", { omarchy = "files" })
o.rebind("SUPER + L", "Lock screen", "omarchy-system-lock")
o.rebind("SUPER + ALT + L", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
o.rebind("SUPER + UP", "Maximize window", hl.dsp.window.fullscreen({ mode = "maximized" }))
o.rebind("SUPER + SHIFT + S", "Snipping screenshot", "omarchy capture screenshot")
o.bind("CTRL + SHIFT + ESCAPE", "Task Manager", { tui = "btop", focus = true })
