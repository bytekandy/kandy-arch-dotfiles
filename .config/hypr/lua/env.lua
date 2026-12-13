-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Environment-variables/

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- Hyprland & Aquamarine Env --
hl.env("HYPRLAND_NO_SD_NOTIFY", "1")
hl.env("HYPRLAND_CONFIG", os.getenv("HOME") .. "/.config/hypr/hyprland.lua")
hl.env("HYPRLAND_TRACE", "0")
hl.env("AQ_TRACE", "0")
hl.env("AQ_DRM_DEVICES",
    os.getenv("HOME") .. "/.config/hypr/intel-gpu:" .. os.getenv("HOME") .. "/.config/hypr/nvidia-gpu")
hl.env("AQ_MGPU_NO_EXPLICIT", "0")
hl.env("AQ_FORCE_LINEAR_BLIT", "0")

-- Toolkit Backend --
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("SDL_VIDEODRIVER", "wayland,x11")
hl.env("CLUTTER_BACKEND", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-- QT Vars --
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct:qt5ct")

-- XDG Specs --
-- GTK apps ask the portal for file dialogs, so they open yazi (xdg-desktop-portal-termfilechooser)
hl.env("GTK_USE_PORTAL", "1")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")
hl.env("XDG_DATA_DIRS",
    os.getenv("HOME") .. "/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share")

-- Nvidia Specs --
-- hl.env("GBM_BACKEND", "nvidia-drm")
-- hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
-- hl.env("NVD_BACKEND", "direct")
hl.env("__GL_MaxFramesAllowed", "1")
