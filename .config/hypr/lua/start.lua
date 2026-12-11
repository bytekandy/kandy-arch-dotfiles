-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/Configuring/Basics/Autostart/

-- Autostart necessary processes (like notifications daemons, status bars, etc.)
-- Or execute your favorite apps at launch like this:
--
hl.on("hyprland.start", function()
    -- Initialize the wallpaper daemon
    hl.exec_cmd("awww-daemon")
    -- Re-paint the last wallpaper (waits for the daemon to come up)
    hl.exec_cmd("~/.config/hypr/scripts/theme.sh --restore")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("waybar")
    -- Keep a permanent log of every notification
    hl.exec_cmd("~/.config/dunst/notif-logger.sh")
end)
