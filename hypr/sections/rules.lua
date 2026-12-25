--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/configuring/core/rules/

-- Example window rules that are useful

local suppressMaximizeRule = hl.window_rule({
    -- Ignore maximize requests from all apps. You'll probably like this.
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})
-- suppressMaximizeRule:set_enabled(false)

hl.window_rule({
    -- Fix some dragging issues with XWayland
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Layer rules also return a handle.
-- local overlayLayerRule = hl.layer_rule({
--     name  = "no-anim-overlay",
--     match = { namespace = "^my-overlay$" },
--     no_anim = true,
-- })
-- overlayLayerRule:set_enabled(false)

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

local function is_dark_frost_mode()
    local f = io.open((os.getenv("HOME") or "") .. "/.cache/quickshell_theme", "r")
    if not f then return true end
    local content = (f:read("*a") or ""):gsub("%s+", "")
    f:close()
    return content ~= "neobrutalism-light"
end

if is_dark_frost_mode() then
    -- Keep Kitty text 100% crisp (Kitty handles its own 0.72 frosted background)
    hl.window_rule({
        name    = "kitty-crisp-text",
        match   = { class = "^kitty$" },
        opacity = "1.0 0.94",
    })

    -- Deeper dark frost for Dolphin file manager
    hl.window_rule({
        name    = "frosted-dolphin",
        match   = { class = "^org\\.kde\\.dolphin$" },
        opacity = "0.72 0.66",
    })

    -- Keep video/media apps and fullscreen windows opaque so media doesn't wash out
    hl.window_rule({
        name    = "opaque-media-apps",
        match   = { class = "^(mpv|vlc|com\\.obsproject\\.Studio)$" },
        opacity = "1.0 1.0",
    })

    hl.window_rule({
        name    = "opaque-fullscreen",
        match   = { fullscreen = true },
        opacity = "1.0 1.0",
    })

    -- Enable Hyprland frosted blur on all Quickshell notches & switchers
    _G.quickshellGlassRule = hl.layer_rule({
        name         = "quickshell-dark-frost-glass",
        match        = { namespace = "^(quickshell:(custom-notch|power-notch|app-switcher|wallpaper-switcher|shortcuts-notch)|calendar-notch)$" },
        blur         = true,
        ignore_alpha = 0.2,
        xray         = false,
    })
end

-- Fill corners completely in fullscreen while keeping frosted glass active
hl.window_rule({
    name     = "fullscreen-corners",
    match    = { fullscreen = true },
    rounding = 0,
})

-- Hide all notches (custom-notch, calendar-notch, power-notch) from OBS / screen sharing
_G.noScreenshareNotchesRule = hl.layer_rule({
    name            = "no-screenshare-notches",
    match           = { namespace = "^(quickshell:custom-notch|calendar-notch|quickshell:power-notch)$" },
    no_screen_share = true,
})
