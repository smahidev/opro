-- Minimal Hyprland 0.57+ Lua config for the Opro frosted-glass login greeter.

hl.config({
  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    background_color = "rgb(0b101c)",
    force_default_wallpaper = 0,
    disable_watchdog_warning = true,
  },

  animations = {
    enabled = false,
  },

  cursor = {
    inactive_timeout = 5,
  },

  ecosystem = {
    no_update_news = true,
    no_donation_nag = true,
  },
})

hl.on("hyprland.start", function()
  hl.exec_cmd("QT_QPA_PLATFORM=wayland quickshell --path /usr/share/opro/greeter/greeter.qml; hyprctl dispatch 'hl.dsp.exit()'")
end)
