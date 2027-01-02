-- opro: Windows 11 preset for Vanilla Hyprland 0.57+ (pure hl.* Lua API)
-- Loaded safely via pcall(require, "opro") from ~/.config/hypr/hyprland.lua.

local home = os.getenv("HOME") or ""
local local_bin = home .. "/.local/bin"
local cur_path = os.getenv("PATH") or "/usr/local/bin:/usr/bin:/bin"

local function opro_app(name, args)
  local candidate = local_bin .. "/" .. name
  local f = io.open(candidate, "r")
  local bin = name
  if f then
    f:close()
    bin = candidate
  end
  if args and args ~= "" then
    return bin .. " " .. args
  end
  return bin
end

-- Per-monitor workspace blocks (workspace 1-10 on each monitor).
package.loaded["opro-monitor-workspaces"] = nil
pcall(require, "opro-monitor-workspaces")
if not cur_path:find(local_bin, 1, true) then
  hl.env("PATH", local_bin .. ":" .. cur_path)
end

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

  misc = {
    disable_hyprland_logo = true,
    force_default_wallpaper = 0,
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

-- Frosted glass blur behind Opro & shell surfaces
hl.layer_rule({
  match = { namespace = "^opro-.*$" },
  blur = true,
  ignore_alpha = 0.25,
})

-- Hotkey window transparency opt-in tag
hl.window_rule({
  match = { tag = "opro-transparent" },
  opacity = "0.85 0.80",
})

-- Autostart standalone Opro Quickshell host, active wallpaper, idle locker & notifications
hl.on("hyprland.start", function()
  hl.exec_cmd(local_bin .. "/opro-shell start")
  hl.exec_cmd(local_bin .. "/opro-theme apply-current")
  hl.exec_cmd("command -v hypridle >/dev/null 2>&1 && (pgrep -x hypridle >/dev/null || hypridle)")
end)

-- Opro's standalone gesture map (clamped to the focused monitor's workspace block).
hl.gesture({ fingers = 3, direction = "left", action = function() if opro_workspaces and opro_workspaces.step then opro_workspaces.step(-1)() else hl.dispatch(hl.dsp.focus({ workspace = "r-1" })) end end })
hl.gesture({ fingers = 3, direction = "right", action = function() if opro_workspaces and opro_workspaces.step then opro_workspaces.step(1)() else hl.dispatch(hl.dsp.focus({ workspace = "r+1" })) end end })
hl.gesture({ fingers = 3, direction = "up", action = function() hl.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.overview") end })
hl.gesture({ fingers = 3, direction = "down", action = function() hl.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.launcher") end })
hl.gesture({ fingers = 4, direction = "left", action = function() if opro_workspaces and opro_workspaces.move_window_step then opro_workspaces.move_window_step(-1)() else hl.dispatch(hl.dsp.window.move({ workspace = "r-1" })) end end })
hl.gesture({ fingers = 4, direction = "right", action = function() if opro_workspaces and opro_workspaces.move_window_step then opro_workspaces.move_window_step(1)() else hl.dispatch(hl.dsp.window.move({ workspace = "r+1" })) end end })
hl.gesture({ fingers = 4, direction = "up", action = function() hl.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.drawer") end })
hl.gesture({ fingers = 4, direction = "down", action = "fullscreen" })

-- Windows 11-inspired shortcuts
-- Workspace switching uses physical number-row keycodes so it works on
-- non-US layouts (AZERTY etc.) where "1".."0" need Shift. Clear legacy
-- keysym and generated keycode binds first so each key runs only once.
for i = 1, 10 do
  local num = i % 10
  local code = "code:" .. tostring(i + 9)
  hl.unbind("SUPER + " .. num)
  hl.unbind("SUPER + SHIFT + " .. num)
  hl.unbind("SUPER + SHIFT + ALT + " .. num)
  hl.unbind("SUPER + " .. code)
  hl.unbind("SUPER + SHIFT + " .. code)
  hl.unbind("SUPER + SHIFT + ALT + " .. code)
  if opro_workspaces and opro_workspaces.focus then
    hl.bind("SUPER + " .. code, opro_workspaces.focus(i))
    hl.bind("SUPER + SHIFT + " .. code, opro_workspaces.move_window(i))
    hl.bind("SUPER + SHIFT + ALT + " .. code, opro_workspaces.move_window(i, false))
  else
    hl.bind("SUPER + " .. code, hl.dsp.focus({ workspace = i }))
    hl.bind("SUPER + SHIFT + " .. code, hl.dsp.window.move({ workspace = i }))
    hl.bind("SUPER + SHIFT + ALT + " .. code, hl.dsp.window.move({ workspace = i, follow = false }))
  end
end

-- Super+M is advertised as minimize-to-dock; replace the base exit bind.
hl.unbind("SUPER + M")
hl.bind("SUPER + M", hl.dsp.exec_cmd(local_bin .. "/opro-exec minimize"))

-- Map familiar Super clipboard shortcuts to native Ctrl shortcuts.
-- Clear overlapping base binds first so each key runs only once.
hl.unbind("SUPER + Return")
hl.unbind("SUPER + Q")
hl.unbind("SUPER + C")
hl.unbind("SUPER + V")
hl.unbind("SUPER + E")
hl.unbind("SUPER + J")
hl.unbind("SUPER + S")
hl.unbind("SUPER + SHIFT + S")

local opro_terminal_classes = {
  foot = true, footex = true, kitty = true, alacritty = true,
  ghostty = true, ["com.mitchellh.ghostty"] = true, wezterm = true,
  ["org.wezfurlong.wezterm"] = true, konsole = true,
  ["gnome-terminal"] = true, ["xfce4-terminal"] = true, tilix = true,
  terminator = true, xterm = true, urxvt = true,
}
local function opro_active_is_terminal()
  local window = hl.get_active_window()
  return window ~= nil and opro_terminal_classes[string.lower(window.class or "")] == true
end
local function opro_send_clipboard_shortcut(key)
  return function()
    local mods = opro_active_is_terminal() and "CTRL SHIFT" or "CTRL"
    hl.dispatch(hl.dsp.send_shortcut({ mods = mods, key = key }))
  end
end
hl.bind("SUPER + C", opro_send_clipboard_shortcut("C"))
hl.bind("SUPER + V", opro_send_clipboard_shortcut("V"))

hl.bind("SUPER + Return", hl.dsp.exec_cmd(local_bin .. "/opro-exec terminal"))
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER + F", hl.dsp.window.fullscreen())
hl.bind("SUPER + T", hl.dsp.window.float({ action = "toggle" }))
hl.bind("SUPER + J", hl.dsp.layout("togglesplit"))
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd(local_bin .. "/opro-exec browser"))
hl.bind("SUPER + SHIFT + ALT + B", hl.dsp.exec_cmd(local_bin .. "/opro-exec browser --private"))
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
hl.bind("SUPER + SHIFT + V", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.clipboard"))
hl.bind("SUPER + I", hl.dsp.exec_cmd(opro_app("opro-settings")))
hl.bind("SUPER + CTRL + A", hl.dsp.exec_cmd(opro_app("opro-audio")))
hl.bind("SUPER + CTRL + B", hl.dsp.exec_cmd(opro_app("opro-devices", "--bluetooth")))
hl.bind("SUPER + CTRL + D", hl.dsp.exec_cmd(opro_app("opro-settings", "--displays")))
hl.bind("SUPER + CTRL + N", hl.dsp.exec_cmd(opro_app("opro-network")))
hl.bind("SUPER + CTRL + H", hl.dsp.exec_cmd(opro_app("opro-devices")))
hl.bind("SUPER + E", hl.dsp.exec_cmd(local_bin .. "/opro-exec files"))
hl.bind("SUPER + L", hl.dsp.exec_cmd(local_bin .. "/opro-exec lock"))
hl.bind("SUPER + BACKSPACE", hl.dsp.exec_cmd(local_bin .. "/opro-exec window-transparency"))
hl.bind("SUPER + SHIFT + BACKSPACE", hl.dsp.exec_cmd(local_bin .. "/opro-exec window-gaps"))
hl.bind("SUPER + CTRL + BACKSPACE", hl.dsp.exec_cmd(local_bin .. "/opro-exec window-square-aspect"))
hl.bind("SUPER + S", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind("SUPER + ALT + S", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
hl.bind("SUPER + code:49", hl.dsp.workspace.toggle_special("qconsole"))
hl.bind("SUPER + SHIFT + code:49", hl.dsp.window.move({ workspace = "special:qconsole", follow = false }))
hl.bind("SUPER + ALT + I", hl.dsp.exec_cmd(local_bin .. "/opro-exec input-method cycle"))
hl.bind("SUPER + ALT + SHIFT + I", hl.dsp.exec_cmd(local_bin .. "/opro-exec input-method cycle back"))
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid close"), { locked = true })
hl.bind("switch:off:Lid Switch", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid open"), { locked = true })
hl.bind("switch:on:Apple SMC power/lid events", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid close"), { locked = true })
hl.bind("switch:off:Apple SMC power/lid events", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid open"), { locked = true })
hl.bind("switch:on:cros_ec_buttons", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid close"), { locked = true })
hl.bind("switch:off:cros_ec_buttons", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid open"), { locked = true })
hl.bind("switch:on:gpio-keys", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid close"), { locked = true })
hl.bind("switch:off:gpio-keys", hl.dsp.exec_cmd(local_bin .. "/opro-exec lid open"), { locked = true })
hl.bind("SUPER + ALT + L", hl.dsp.exec_cmd(local_bin .. "/opro-exec layout-toggle"))
hl.unbind("SUPER + UP")
hl.bind("SUPER + UP", hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.capture"))
hl.bind("PRINT", hl.dsp.exec_cmd(local_bin .. "/opro-exec capture fullscreen"))
hl.bind("SHIFT + PRINT", hl.dsp.exec_cmd(local_bin .. "/opro-exec capture region"))
hl.bind("CTRL + PRINT", hl.dsp.exec_cmd(local_bin .. "/opro-exec capture window"))
hl.bind("SUPER + K", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.shortcuts"))
hl.bind("SUPER + PERIOD", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.emojis"))
hl.bind("SUPER + CTRL + SPACE", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell summon opro.image-picker '{\"source\":\"backgrounds\"}'"))
hl.bind("SUPER + CTRL + T", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell summon opro.image-picker '{\"source\":\"themes\"}'"))
hl.bind("SUPER + SHIFT + comma", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc notifications dismissAll"))
hl.bind("SUPER + CTRL + ALT + comma", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc notifications toggleDnd"))
hl.bind("XF86PowerOff", hl.dsp.exec_cmd(local_bin .. "/opro-shell-ipc shell toggle opro.power"))
hl.unbind("XF86AudioRaiseVolume")
hl.unbind("XF86AudioLowerVolume")
hl.unbind("XF86AudioMute")
hl.unbind("XF86AudioMicMute")
hl.unbind("XF86MonBrightnessUp")
hl.unbind("XF86MonBrightnessDown")
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(local_bin .. "/opro-exec osd-volume up"), { locked = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(local_bin .. "/opro-exec osd-volume down"), { locked = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(local_bin .. "/opro-exec osd-volume mute"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd(local_bin .. "/opro-exec osd-volume mic-mute"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(local_bin .. "/opro-exec osd-brightness up"), { locked = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(local_bin .. "/opro-exec osd-brightness down"), { locked = true })
hl.bind("CTRL + SHIFT + ESCAPE", hl.dsp.exec_cmd(opro_app("opro-monitor")))

-- Generated theme accent colors, effects, and night light overrides
-- Load opro-qconsole before opro-effects so user effects overrides take precedence.
for _, mod in ipairs({ "opro-colors", "opro-qconsole", "opro-effects", "opro-monitors", "opro-nightlight", "opro-gestures", "opro-workspace-layouts", "opro-no-gaps", "opro-square-aspect" }) do
  package.loaded[mod] = nil
  pcall(require, mod)
end
