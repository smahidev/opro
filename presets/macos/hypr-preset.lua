-- omarchy-pro: macOS preset (top glassy bar + always-visible dock + macOS ergonomics)
-- Loaded safely via pcall(require, "hypr.omarchy-pro") from ~/.config/hypr/hyprland.lua.

hl.config({
  general = {
    gaps_in = 8,
    gaps_out = 12,
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 10,
    hover_icon_on_border = true,
  },

  decoration = {
    rounding = 14,
    active_opacity = 0.98,
    inactive_opacity = 0.95,

    shadow = {
      enabled = true,
      range = 22,
      render_power = 3,
    },

    blur = {
      enabled = true,
      size = 7,
      passes = 3,
      vibrancy = 0.22,
    },
  },

  input = {
    touchpad = {
      natural_scroll = true,
      ["tap-to-click"] = true,
    },
  },
})

-- macOS-inspired shortcuts (SUPER+Q close and SUPER+M minimize are already defaults)
o.bind("SUPER + COMMA", "Pro Settings", { launch = "prosettings", focus = "^prosettings$" })
o.bind("SUPER + I", "Pro Settings", { launch = "prosettings", focus = "^prosettings$" })
o.rebind("SUPER + E", "Files", { omarchy = "files" })
o.rebind("SUPER + L", "Lock screen", "omarchy-system-lock")
o.rebind("SUPER + ALT + L", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
o.rebind("SUPER + SHIFT + S", "Screenshot region", "omarchy capture screenshot")
o.bind("CTRL + SHIFT + ESCAPE", "System monitor", { tui = "btop", focus = true })
