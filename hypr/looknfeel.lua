-- Change the default Omarchy look'n'feel.

-- Opt another application in to Omarchy's standard transparency.
-- Find its class with: hyprctl clients
-- o.transparent_window("my-app")
-- o.transparent_window("my-app", "0.9 0.85") -- Custom active/inactive opacity.

-- https://wiki.hypr.land/Configuring/Basics/Variables/#general
-- hl.config({
--   general = {
--     -- No gaps between windows or borders.
--     gaps_in = 0,
--     gaps_out = 0,
--     border_size = 0,
--
--     -- Change to niri-like side-scrolling layout.
--     layout = "scrolling",
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#decoration
-- hl.config({
--   decoration = {
--     -- Use round window corners.
--     rounding = 8,
--
--     -- Dim unfocused windows (0.0 = no dim, 1.0 = fully dimmed).
--     dim_inactive = true,
--     dim_strength = 0.15,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#animations
-- hl.config({
--   animations = {
--     -- Disable all animations.
--     enabled = false,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#layout
-- hl.config({
--   layout = {
--     -- Avoid overly wide single-window layouts on wide screens.
--     single_window_aspect_ratio = { 1, 1 },
--   },
-- })

-- https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/
-- hl.config({
--   scrolling = {
--     -- See only one column per screen instead of two.
--     column_width = 0.97,
--   },
-- })

-- Workspace switch animation: brisk start, velvety stop, no overshoot.
hl.curve("wsSmooth", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3.0, bezier = "wsSmooth", style = "slidefade 20%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.0, bezier = "wsSmooth", style = "popin 85%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.2, bezier = "wsSmooth" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.4, bezier = "wsSmooth", style = "popin 95%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.6, bezier = "wsSmooth", style = "fade" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2.2, bezier = "wsSmooth" })

-- Subtle dimming on unfocused windows so fadeSwitch focus transitions feel crisp.
hl.config({
  decoration = {
    dim_inactive = true,
    dim_strength = 0.08,
  },
})
