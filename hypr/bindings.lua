-- Keep only your personal keybinding overrides here. Add new bindings with
-- o.bind or replace defaults with o.rebind.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable only the preinstalled app/webapp bindings, set this in the same
-- place in ~/.config/hypr/hyprland.lua:
--   omarchy_preinstalled_bindings = false

-- Add a new binding. xdg-terminal-exec opens the default terminal.
-- o.bind("SUPER + SHIFT + R", "SSH", "xdg-terminal-exec -e ssh your-server")

-- Change an existing binding. o.rebind takes the same arguments as o.bind.
-- This example replaces the default file manager with Flea.
-- o.rebind("SUPER + SHIFT + F", "File manager", { launch = "flea" })

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, { panel = "omarchy.emojis" })

-- Replace SUPER + SHIFT + S (was: Google Maps) with Screenshot.
o.rebind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")

-- Swap Omarchy menu (was: SUPER + SPACE) and Apps (was: SUPER + ALT + SPACE).
o.rebind("SUPER + SPACE", "Apps", { ipc = "omarchy.dock.apps" })
o.rebind("SUPER + ALT + SPACE", "Omarchy menu", { menu = "root" })

-- Switch input language with Super + Shift (on release, either order / side).
o.bind("SUPER + SHIFT + Shift_L", "Switch input language", "omarchy-input-method cycle", { release = true })
o.bind("SUPER + SHIFT + Shift_R", nil, "omarchy-input-method cycle", { release = true })
o.bind("SUPER + SHIFT + Super_L", nil, "omarchy-input-method cycle", { release = true })
o.bind("SUPER + SHIFT + Super_R", nil, "omarchy-input-method cycle", { release = true })

-- Remove default Super + I / Super + Shift + I input-language bindings.
hl.unbind("SUPER + I")
hl.unbind("SUPER + SHIFT + I")

-- Remove unused AI webapp bindings (ChatGPT and Grok).
hl.unbind("SUPER + SHIFT + A")
hl.unbind("SUPER + SHIFT + ALT + A")

-- Windows-style clipboard shortcuts: disable Super+A/C/X and rebind
-- Super+V (was: Universal paste) to open the Clipboard manager.
hl.unbind("SUPER + A")
hl.unbind("SUPER + C")
hl.unbind("SUPER + X")
o.rebind("SUPER + V", "Clipboard manager", { panel = "omarchy.clipboard" })

-- Replace SUPER + Q (was: Close window) with full application quit
-- so tray-enabled apps (Telegram, TeamSpeak, Steam, etc.) exit completely.
o.rebind("SUPER + Q", "Quit application", os.getenv("HOME") .. "/.local/bin/omarchy-quit-active")

-- Spotify / active media controls via acid.pixel-music ShellIpc (replaces removed io.github.ingermanr.spotify plugin):
-- keyboard knob controls player volume and play/pause, Super + knob controls system volume/mute, Ctrl+Alt+Left/Right/Space controls tracks.
o.rebind("XF86AudioRaiseVolume", "Spotify volume up", { ipc = "acid.pixel-music.volumeUp" }, { locked = true, repeating = true })
o.rebind("XF86AudioLowerVolume", "Spotify volume down", { ipc = "acid.pixel-music.volumeDown" }, { locked = true, repeating = true })
o.rebind("XF86AudioMute", "Spotify play/pause", { ipc = "acid.pixel-music.playPause" }, { locked = true })
o.bind("SUPER + XF86AudioRaiseVolume", "Volume up", { audio = "raise" }, { locked = true, repeating = true })
o.bind("SUPER + XF86AudioLowerVolume", "Volume down", { audio = "lower" }, { locked = true, repeating = true })
o.bind("SUPER + XF86AudioMute", "Mute", { audio = "mute-toggle" }, { locked = true })
o.bind("CTRL + ALT + RIGHT", "Spotify next track", { ipc = "acid.pixel-music.next" }, { locked = true })
o.bind("CTRL + ALT + LEFT", "Spotify previous track", { ipc = "acid.pixel-music.prev" }, { locked = true })
o.bind("CTRL + ALT + SPACE", "Spotify play/pause", { ipc = "acid.pixel-music.playPause" }, { locked = true })
