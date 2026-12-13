--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/Configuring/Basics/Window-Rules/
-- and https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/

-- Example window rules that are useful

local suppressMaximizeRule = hl.window_rule({
    -- Ignore maximize requests from all apps. You'll probably like this.
    name           = "suppress-maximize-events",
    match          = { class = ".*" },

    suppress_event = "maximize",
})
-- suppressMaximizeRule:set_enabled(false)

hl.window_rule({
    -- Fix some dragging issues with XWayland
    name     = "fix-xwayland-drags",
    match    = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Layer rules also return a handle.
-- local overlayLayerRule = hl.layer_rule({
--     name  = "no-anim-overlay",
--     match = { namespace = "^my-overlay$" },
--     no_anim = true,
-- })
-- overlayLayerRule:set_enabled(false)

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

hl.window_rule({
    match = {
        class = "^(factorio\\.exe)$"
    },
    idle_inhibit = "always"
})

-- Ref https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/
-- "Smart gaps" / "No gaps when only"
-- uncomment all if you wish to use that.
-- hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
-- hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
-- hl.window_rule({
--     name  = "no-gaps-wtv1",
--     match = { float = false, workspace = "w[tv1]" },
--     border_size = 0,
--     rounding    = 0,
-- })
-- hl.window_rule({
--     name  = "no-gaps-f1",
--     match = { float = false, workspace = "f[1]" },
--     border_size = 0,
--     rounding    = 0,
-- })

-- Blur the translucent rofi panel so text behind it does not show through
hl.layer_rule({
    name        = "rofi-blur",
    match       = { namespace = "^rofi$" },
    blur        = true,
    ignore_alpha = 0.2,
})

-- No fade-out on the area selection overlay (slurp) or the frozen screen (hyprpicker),
-- or the closing animation ends up in the screenshot
hl.layer_rule({
    name    = "screenshot-selection-no-anim",
    match   = { namespace = "^(selection|hyprpicker)$" },
    no_anim = true,
})

-- yazi/drag (drag files out of yazi with Ctrl+n): a small floating window
hl.window_rule({
    name   = "yazi-drag",
    match  = { class = "^yazi-drag$" },
    float  = true,
    center = true,
})

-- Windows opened from the waybar (scripts/float-app.sh): floating, centred
for _, w in ipairs({
    { class = "float-btop",      size = "1100 720" },
    { class = "float-nmtui",     size = "720 480" },
    { class = "blueman-manager", size = "760 520" },
    { class = "float-yazi",      size = "1100 720" },
}) do
    hl.window_rule({
        name   = "float-" .. w.class,
        match  = { class = "^" .. w.class .. "$" },
        float  = true,
        center = true,
        size   = w.size,
    })
end
