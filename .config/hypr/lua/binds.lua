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
-- hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + A", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
-- Reload waybar (new config/CSS without a full restart; style.css edits apply instantly, config.jsonc needs this)
hl.bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd("pkill -SIGUSR2 -x waybar"), {
    description = "Reload waybar"
})
-- hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + backslash", hl.dsp.layout("togglesplit"), { description = "Toggle split direction" }) -- dwindle only
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }), { description = "Fullscreen" })
-- Floating a tiled window would give it its own default size, which is the whole monitor (over the bar, off the
-- screen). So it gets 75% of the size it had while tiled, centred in the free area under the bar.
local function toggle_float()
    local w = hl.get_active_window()
    if not w then return end
    if w.floating then
        hl.dispatch(hl.dsp.window.float({ action = "disable" }))
        return
    end
    local sx, sy = w.size.x, w.size.y
    hl.dispatch(hl.dsp.window.float({ action = "enable" }))
    hl.dispatch(hl.dsp.window.resize({
        x = math.max(400, math.floor(sx * 0.75)),
        y = math.max(300, math.floor(sy * 0.75)),
        relative = false,
    }))
    hl.dispatch(hl.dsp.window.center())
end
hl.bind(mainMod .. " + SHIFT + F", toggle_float, { description = "Toggle floating" })

-- Move and resize windows from the keyboard (hold to repeat).
-- Super+Shift+hjkl move: a tiled window swaps places, a floating one slides.
-- Super+Ctrl+hjkl resize: a tiled window shifts its split, a floating one grows or shrinks.
local STEP = 40
local function move_window(dir, dx, dy)
    return function()
        local w = hl.get_active_window()
        if w and w.floating then
            hl.dispatch(hl.dsp.window.move({ x = dx, y = dy, relative = true }))
        else
            hl.dispatch(hl.dsp.window.move({ direction = dir }))
        end
    end
end
hl.bind(mainMod .. " + SHIFT + h", move_window("left", -STEP, 0), { repeating = true, description = "Move window left" })
hl.bind(mainMod .. " + SHIFT + l", move_window("right", STEP, 0), { repeating = true, description = "Move window right" })
hl.bind(mainMod .. " + SHIFT + k", move_window("up", 0, -STEP), { repeating = true, description = "Move window up" })
hl.bind(mainMod .. " + SHIFT + j", move_window("down", 0, STEP), { repeating = true, description = "Move window down" })
hl.bind(mainMod .. " + CTRL + h", hl.dsp.window.resize({ x = -STEP, y = 0, relative = true }), { repeating = true, description = "Shrink window width" })
hl.bind(mainMod .. " + CTRL + l", hl.dsp.window.resize({ x = STEP, y = 0, relative = true }), { repeating = true, description = "Grow window width" })
hl.bind(mainMod .. " + CTRL + k", hl.dsp.window.resize({ x = 0, y = -STEP, relative = true }), { repeating = true, description = "Shrink window height" })
hl.bind(mainMod .. " + CTRL + j", hl.dsp.window.resize({ x = 0, y = STEP, relative = true }), { repeating = true, description = "Grow window height" })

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
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl mute"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("~/.local/bin/vol_ctrl mic"), { locked = true, repeating = true })

hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("~/.local/bin/bright_ctrl up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.local/bin/bright_ctrl down"), { locked = true, repeating = true }) -- Requires playerctl

hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- Wallpaper picker (thumbnail grid). Picking one re-themes the whole system.
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/theme menu"), {
    description = "Pick wallpaper"
})
-- Pick a theme (a folder of wallpapers)
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd("~/.config/hypr/scripts/theme menu themes"), {
    description = "Pick theme"
})
-- Jump straight to the next wallpaper
hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/theme"), {
    description = "Next wallpaper"
})

-- Notification history (dunst)
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown notif"), {
    description = "Notification history"
})

-- Power menu (lock, logout, suspend, reboot, shutdown)
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown power"), {
    description = "Power menu"
})

-- Removable drives
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown disks"), {
    description = "Drives"
})

-- Clipboard history (cliphist): copy, delete, star, wipe
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("~/.config/waybar/bin/dropdown clip"), {
    description = "Clipboard history"
})

-- Task manager and network manager in floating windows (same windows as the waybar clicks)
hl.bind(mainMod .. " + SHIFT + Escape",
    hl.dsp.exec_cmd("~/.config/waybar/scripts/float-app.sh float-btop kitty --class float-btop -e btop"), {
        description = "Task manager (btop)"
    })
hl.bind(mainMod .. " + SHIFT + N",
    hl.dsp.exec_cmd("~/.config/waybar/scripts/float-app.sh float-nmtui kitty --class float-nmtui --title nmtui -e ~/.config/waybar/scripts/nmtui.sh"), {
        description = "Network manager (nmtui)"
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

-- hyprlock: Super+X, then L (power menu)

-- Keep awake: the screen goes dark and the laptop does not suspend on AC. Waybar shows a cup while it is on.
-- Press again to turn it off. Everything that decides about sleep is in scripts/caffeine.sh.
hl.bind(mainMod .. " + O", hl.dsp.exec_cmd("~/.config/hypr/scripts/caffeine.sh awake"), {
    locked = true,
    description = "Keep awake, screen off"
})

-- Lid: with an external screen the panel goes off and the session carries on there, alone it locks and suspends.
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("~/.config/hypr/scripts/caffeine.sh lid close"), {
    locked = true
})

hl.bind("switch:off:Lid Switch", hl.dsp.exec_cmd("~/.config/hypr/scripts/caffeine.sh lid open"), {
    locked = true
})
