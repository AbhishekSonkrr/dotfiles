-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/configuring/core/autostart/

-- Autostart necessary processes (like notifications daemons, status bars, etc.)
-- Or execute your favorite apps at launch like this:
--
-- local programs = require("sections.programs")
-- hl.on("hyprland.start", function ()
--   hl.exec_cmd(programs.terminal)
--   hl.exec_cmd("nm-applet")
--   hl.exec_cmd("waybar & hyprpaper & firefox")
-- end)

-- CustomNotch (with built-in NotificationServer) + Wallpaper + Idle autostart
hl.on("hyprland.start", function ()
    hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/wallpaper-green")
    hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/custom-notch")
    hl.exec_cmd("quickshell -p " .. os.getenv("HOME") .. "/.config/quickshell/wallpaper-switcher")
    hl.exec_cmd("quickshell -p " .. os.getenv("HOME") .. "/.config/quickshell/app-switcher")
    hl.exec_cmd("quickshell -p " .. os.getenv("HOME") .. "/.config/quickshell/MusicSparks")
    hl.exec_cmd("quickshell -p " .. os.getenv("HOME") .. "/.config/quickshell/CalendarNotch")
    hl.exec_cmd("quickshell -p " .. os.getenv("HOME") .. "/.config/quickshell/PowerNotch")
    hl.exec_cmd("hypridle")
end)
