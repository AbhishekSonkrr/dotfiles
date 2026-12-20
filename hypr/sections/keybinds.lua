---------------------
---- KEYBINDINGS ----
---------------------

local programs = require("sections.programs")
local mainMod = "SUPER" -- Sets "Windows" key as main modifier

-- Example binds, see https://wiki.hypr.land/configuring/core/binds/ for more
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(programs.terminal))
local closeWindowBind = hl.bind(mainMod .. " + C", hl.dsp.window.close())
-- closeWindowBind:set_enabled(false)
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(programs.fileManager))
hl.bind(mainMod .. " + V",         hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F",         hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind(mainMod .. " + L",         hl.dsp.exec_cmd("qs -c CustomNotch ipc call customNotch lock || pidof hyprlock || hyprlock"))
hl.bind("Print",                   hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot full"))
hl.bind(mainMod .. " + Print",     hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot area"))
hl.bind(mainMod .. " + F11",       hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot full"))
hl.bind(mainMod .. " + CTRL + S",  hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot area"))
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("qs --config CustomNotch ipc call customNotch clipboard"))
hl.bind(mainMod .. " + R",         hl.dsp.exec_cmd(programs.menu))
hl.bind(mainMod .. " + Super_L",   hl.dsp.exec_cmd(programs.menu), { release = true })
hl.bind(mainMod .. " + N",         hl.dsp.exec_cmd("qs --config CustomNotch ipc call customNotch toggle"))
hl.bind(mainMod .. " + K",         hl.dsp.exec_cmd("qs --config CustomNotch ipc call customNotch calendar"))
hl.bind(mainMod .. " + W",         hl.dsp.exec_cmd("qs -p " .. os.getenv("HOME") .. "/.config/quickshell/wallpaper-switcher ipc call wallpaperSwitcher toggle"))
hl.bind(mainMod .. " + Tab",       hl.dsp.exec_cmd("qs -p " .. os.getenv("HOME") .. "/.config/quickshell/app-switcher ipc call appSwitcher toggle"))
hl.bind("Alt + Tab",               hl.dsp.exec_cmd("qs -p " .. os.getenv("HOME") .. "/.config/quickshell/app-switcher ipc call appSwitcher toggle"))
hl.bind(mainMod .. " + X",         hl.dsp.exec_cmd("qs --config CustomNotch ipc call customNotch power"))
hl.bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd("qs --config CustomNotch ipc call customNotch batterySaver"))
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))    -- dwindle only

-- Move focus with mainMod + ALT + arrow keys
hl.bind(mainMod .. " + ALT + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + ALT + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + ALT + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + ALT + down",  hl.dsp.focus({ direction = "down" }))

-- Switch existing workspaces with mainMod + left/right arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ workspace = "e+1" }))

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,             hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key,     hl.dsp.window.move({ workspace = i }))
end

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Toggle window blur on/off
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd('sh -c "hyprctl getoption decoration:blur:enabled -j | grep -q \'\\"int\\": 1\' && hyprctl keyword decoration:blur:enabled false || hyprctl keyword decoration:blur:enabled true"'))

-- Show keybindings cheatsheet notch
hl.bind(mainMod .. " + slash", hl.dsp.exec_cmd("qs -p " .. os.getenv("HOME") .. "/.config/quickshell/ShortcutsNotch ipc call shortcutsNotch toggle"))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Increase/decrease active window size with mainMod + =/- and directional resize with mainMod + CTRL + arrows
hl.bind(mainMod .. " + equal",      hl.dsp.window.resize({ x = 40,  y = 40,  relative = true }), { repeating = true })
hl.bind(mainMod .. " + minus",      hl.dsp.window.resize({ x = -40, y = -40, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + left",  hl.dsp.window.resize({ x = -40, y = 0,   relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + right", hl.dsp.window.resize({ x = 40,  y = 0,   relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }), { repeating = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true, dont_inhibit = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true, dont_inhibit = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true, dont_inhibit = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true, dont_inhibit = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"),                  { locked = true, repeating = true, dont_inhibit = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"),                  { locked = true, repeating = true, dont_inhibit = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true, dont_inhibit = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, dont_inhibit = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, dont_inhibit = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true, dont_inhibit = true })
