------------------
---- PROGRAMS ----
------------------

local terminal    = "kitty"
local fileManager = "kitty --class float-yazi yazi"
local menu        = "~/.config/rofi/launch.sh -show drun"
local browser     = "zen-browser"

---------------------
---- KEYBINDINGS ----
---------------------

local mainMod     = "SUPER" -- Sets "Windows" key as main modifier

-- Example binds, see https://wiki.hypr.land/Configuring/Basics/Binds/ for more
hl.bind(mainMod .. " + return", hl.dsp.exec_cmd(terminal))
local closeWindowBind = hl.bind(mainMod .. " + Q", hl.dsp.window.close())
-- closeWindowBind:set_enabled(false)
-- hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + A", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
-- hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + SHIFT + J", hl.dsp.layout("togglesplit")) -- dwindle only

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + h", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + l", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + k", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + j", hl.dsp.focus({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Screenshots (~/.local/bin/screenshot): grim + slurp, shots are copied unless the bind says save
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd("~/.local/bin/screenshot area"), {
    description = "Screenshot: area or window, copy"
})
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.exec_cmd("~/.local/bin/screenshot window"), {
    description = "Screenshot: focused window, copy"
})
hl.bind(mainMod .. " + ALT + P", hl.dsp.exec_cmd("~/.local/bin/screenshot -a copysave area"), {
    description = "Screenshot: area, copy and save"
})
hl.bind("Print", hl.dsp.exec_cmd("~/.local/bin/screenshot all"), {
    description = "Screenshot: all screens, copy"
})
hl.bind(mainMod .. " + Print", hl.dsp.exec_cmd("~/.local/bin/screenshot output"), {
    description = "Screenshot: focused screen, copy"
})
hl.bind(mainMod .. " + CTRL + P", hl.dsp.exec_cmd("~/.local/bin/screenshot menu"), {
    description = "Screenshot menu"
})
hl.bind(mainMod .. " + SHIFT + O", hl.dsp.exec_cmd("~/.local/bin/screenshot ocr"), {
    description = "Screenshot: text from area"
})
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd("hyprpicker -a"), {
    description = "Pick color"
})

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl.sh up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl.sh down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl.sh mute"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl.sh mic"), { locked = true, repeating = true })

hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("~/.local/bin/bright_ctrl.sh up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.local/bin/bright_ctrl.sh down"), { locked = true, repeating = true }) -- Requires playerctl

hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- Wallpaper picker (thumbnail grid). Picking one re-themes the whole system.
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/wallpaper-menu.sh"), {
    description = "Pick wallpaper"
})
-- Pick a theme (a folder of wallpapers)
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd("~/.config/hypr/scripts/wallpaper-menu.sh themes"), {
    description = "Pick theme"
})
-- Jump straight to the next wallpaper
hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/theme.sh"), {
    description = "Next wallpaper"
})

-- Notification history (dunst)
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown notif"), {
    description = "Notification history"
})

-- Power menu (lock, logout, suspend, reboot, shutdown)
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown power"), {
    description = "Power menu"
})

-- Removable drives
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown disks"), {
    description = "Drives"
})

-- Clipboard history (cliphist): copy, delete, star, wipe
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown clip"), {
    description = "Clipboard history"
})

-- Rotate the focused screen 90 degrees, or pick which screen to rotate
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("~/.local/bin/screen-rotate next"), {
    description = "Rotate screen"
})
hl.bind(mainMod .. " + ALT + R", hl.dsp.exec_cmd("~/.local/bin/screen-rotate menu"), {
    description = "Rotate a screen (pick which)"
})
hl.bind(mainMod .. " + CTRL + R", hl.dsp.exec_cmd("~/.local/bin/screen-rotate reset"), {
    description = "Reset screen rotation"
})

-- hyprlock
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.exec_cmd("loginctl lock-session"), {
    description = "Lock Session"
})

-- DPMS Toggle
hl.bind(mainMod .. " + O", hl.dsp.exec_cmd("bash ~/.config/hypr/scripts/dpms_toggle.sh"), {
    locked = true,
    description = "Toggle DPMS"
})

-- Smart Lid Switch
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("bash ~/.config/hypr/scripts/smart_lid.sh"), {
    locked = true
})

hl.bind("switch:off:Lid Switch", hl.dsp.dpms({ action = "on" }), {
    locked = true
})
