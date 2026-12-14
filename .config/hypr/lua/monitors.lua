------------------
---- MONITORS ----
------------------

-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
hl.monitor({
    output   = "eDP-1",
    mode     = "1920x1080@144.00",
    position = "0x0",
    scale    = "1",
})

hl.monitor({
    output = "HDMI-A-5",
    mode = "maxwidth",
    position = "auto-left",
    scale = "2.0",
--    mirror = "eDP-1"
})

hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = "auto",
    mirror = "eDP-1"
})

hl.on("monitor.added", function()
    -- Grab the current wallpaper from the cache file we created and paint it instantly
    hl.exec_cmd("sh -c 'awww img $(cat ~/.cache/current_wallpaper) --transition-type none'")
    -- docking with the lid closed: the panel has to go off now
    hl.exec_cmd("~/.config/hypr/scripts/caffeine.sh lid sync")
end)

-- unplugging the dock with the lid closed: the panel comes back, or the laptop suspends if it is alone
hl.on("monitor.removed", function()
    hl.exec_cmd("~/.config/hypr/scripts/caffeine.sh lid sync")
end)
