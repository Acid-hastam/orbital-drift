-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false
--
-- Disable Omarchy's default touchpad gestures. Add your own in hypr/input.lua.
-- omarchy_default_gestures = false

-- Load Omarchy defaults.
require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- Prevent TeamSpeak 3 from stealing focus / switching workspaces on incoming messages.
o.window("^TeamSpeak 3$", { focus_on_activate = false })

-- Open btop slightly larger while keeping it a centered floating window.
-- Remove the default floating-window tag so its 875x600 rule doesn't override our size.
o.window("^org\\.omarchy\\.btop$", { tag = "-floating-window", float = true, center = true, size = { 1200, 760 } })

-- Open VODKA (GTA VI) launcher as a centered floating window.
o.window("^(vodka-launcher|app\\.skuza\\.vodka)$", { float = true, center = true, size = { 1280, 760 } })

-- Open PengVIn Launcher as a compact centered floating window (without floating the game window).
o.window("^pengvin$", { float = true, center = true, size = { 1100, 700 } })

-- Open Orbital Icon Maker as a tiny centered floating utility (never tiles).
o.window("^chrome-.*orbital-icon-maker\\.html.*$", { tag = "-floating-window", float = true, center = true, size = { 470, 510 } })

-- Inside Alacritty terminals (including btop and TUIs), zoom font size in/out with Ctrl + Scroll
-- without hijacking Ctrl + Scroll in other apps.
local function exec_home(rel)
  return (os.getenv("HOME") or "") .. rel
end

local terminal_zoom_binds = {
  hl.bind("CTRL + mouse_up", hl.dsp.exec_cmd(exec_home("/.local/bin/btop-zoom 0.5"))),
  hl.bind("CTRL + mouse_down", hl.dsp.exec_cmd(exec_home("/.local/bin/btop-zoom -0.5"))),
}

local function is_alacritty_terminal(window)
  if window == nil or not o.has_tag(window, "terminal") then
    return false
  end
  return window.class == "Alacritty"
    or window.initial_class == "Alacritty"
    or window.initial_title == "Alacritty"
end

local function update_terminal_zoom_binds(window)
  local active = is_alacritty_terminal(window)
  for _, kb in ipairs(terminal_zoom_binds) do
    if kb ~= nil and tostring(kb) ~= "HL.Keybind(expired)" then
      kb:set_enabled(active)
    end
  end
end

hl.on("window.active", update_terminal_zoom_binds)
hl.on("config.reloaded", function()
  update_terminal_zoom_binds(hl.get_active_window())
end)
update_terminal_zoom_binds(hl.get_active_window())

-- Disable omarchy-hyprland-titlebars across all windows (must run after default.hypr.toggles).
local function disable_titlebars()
  if not (hl.plugin and hl.plugin.hyprbars) then return end
  hl.config({
    plugin = {
      hyprbars = {
        enabled = false,
      },
    },
  })
end
hl.on("config.reloaded", disable_titlebars)
disable_titlebars()

-- Orbital Drift 4A pixel cursor theme persistence.
hl.env("XCURSOR_THEME", "Orbital-Pixel-Cursor")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "Orbital-Pixel-Cursor")
hl.env("HYPRCURSOR_SIZE", "24")
hl.on("config.reloaded", function()
  hl.exec_cmd("hyprctl setcursor Orbital-Pixel-Cursor 24")
end)
