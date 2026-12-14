----------------
---- LAYOUT ----
----------------

-- See https://wiki.hypr.land/Configuring/Layouts/Dwindle-Layout/ for more
hl.config({
    dwindle = {
        preserve_split = true,
    },
})

-- See https://wiki.hypr.land/Configuring/Layouts/Master-Layout/ for more
hl.config({
    master = {
        new_status = "master",
    },
})

-- See https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/ for more
-- Only the scratchpad (special:magic, Super+S) uses it, every other workspace stays on dwindle.
-- Same values as rd's config: his only scrolling setting is this one, the rest is Hyprland's defaults
-- (column_width 0.5, focused column fitted into view).
hl.config({
    scrolling = {
        fullscreen_on_one_column = true,
    },
})
hl.workspace_rule({ workspace = "special:magic", layout = "scrolling" })


