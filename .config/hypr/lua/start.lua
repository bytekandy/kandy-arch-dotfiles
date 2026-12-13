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
    -- File pickers (uploads, save dialogs) open yazi: portal backend, see xdg-desktop-portal-yazi/backend.py
    hl.exec_cmd("python3 ~/.config/xdg-desktop-portal-yazi/backend.py")
    -- Clipboard history for Super+Shift+V (needs the cliphist package)
    hl.exec_cmd("sh -c 'command -v cliphist >/dev/null && wl-paste --type text --watch cliphist -max-items 500 store'")
    hl.exec_cmd("sh -c 'command -v cliphist >/dev/null && wl-paste --type image --watch cliphist -max-items 500 store'")
end)
