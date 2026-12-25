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

-- CustomNotch (unified shell: NotificationServer, Wallpaper, PowerNotch, CalendarNotch, Switchers, MusicSparks, Shortcuts) + Idle autostart
hl.on("hyprland.start", function ()
    hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/custom-notch")
    hl.exec_cmd("hypridle")
end)
