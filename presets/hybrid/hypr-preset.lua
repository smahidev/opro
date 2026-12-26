-- omarchy-pro: Hybrid preset (top glassy bar + auto-hide dock + Win/Mac ergonomics)
-- Loaded safely via pcall(require, "hypr.omarchy-pro") from ~/.config/hypr/hyprland.lua.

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
    active_opacity = 0.98,
    inactive_opacity = 0.94,

    shadow = {
      enabled = true,
      range = 18,
      render_power = 3,
    },

    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      vibrancy = 0.2,
    },
  },

  input = {
    touchpad = {
      natural_scroll = true,
      ["tap-to-click"] = true,
    },
  },
})

-- Familiar Windows & macOS shortcuts (using o.rebind where overriding defaults)
o.bind("SUPER + I", "Pro Settings", { launch = "prosettings", focus = "^prosettings$" })
o.bind("SUPER + COMMA", "Pro Settings", { launch = "prosettings", focus = "^prosettings$" })
o.rebind("SUPER + E", "Files", { omarchy = "files" })
o.rebind("SUPER + L", "Lock screen", "omarchy-system-lock")
o.rebind("SUPER + ALT + L", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
o.rebind("SUPER + SHIFT + S", "Screenshot region", "omarchy capture screenshot")
o.bind("CTRL + SHIFT + ESCAPE", "System monitor", { tui = "btop", focus = true })
