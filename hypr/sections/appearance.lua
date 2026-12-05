-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Refer to https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        gaps_in  = 1,
        gaps_out = 5,

        border_size = 0,

        col = {
            active_border   = { colors = {"rgba(74c69dee)", "rgba(2d6a4fee)"}, angle = 45 },
            inactive_border = "rgba(1a241faa)",
        },

        -- Set to true to enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = false,

        -- Please see https://wiki.hypr.land/configuring/extra/tearing/ before you turn this on
        allow_tearing = false,

        layout = "dwindle",
    },

    decoration = {
        rounding       = 10,
        rounding_power = 2,

        -- Frosted glass opacity across all apps (with Hyprland blur)
        active_opacity   = 0.88,
        inactive_opacity = 0.82,

        shadow = {
            enabled      = true,
            range        = 12,
            render_power = 3,
            color        = 0x55000000,
        },

        blur = {
            enabled  = true,
            size     = 6,
            passes   = 3,
            vibrancy = 0.28,
        },
    },

    animations = {
        enabled = true,
    },
})

-- Sleek fluid curves and animations
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })
hl.curve("fluidOut",       { type = "bezier", points = { {0.16, 1},    {0.3, 1}     } })
hl.curve("fluidInOut",     { type = "bezier", points = { {0.22, 1},    {0.36, 1}    } })

-- Smooth critically-damped spring
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 260, damping = 26 })

hl.animation({ leaf = "global",        enabled = true,  speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 5.0,  bezier = "fluidOut" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.6,  bezier = "fluidInOut" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 3.8,  bezier = "fluidOut",     style = "popin 82%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 2.6,  bezier = "fluidOut",     style = "popin 84%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 3.2,  bezier = "fluidOut" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 2.6,  bezier = "fluidOut" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 3.2,  bezier = "fluidOut" })
hl.animation({ leaf = "layers",        enabled = true,  speed = 3.8,  bezier = "fluidOut" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 3.6,  bezier = "fluidOut",     style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 2.4,  bezier = "fluidOut",     style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 2.8,  bezier = "fluidOut" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 2.2,  bezier = "fluidOut" })
hl.animation({ leaf = "workspaces",    enabled = true,  speed = 2.8,  bezier = "fluidInOut",   style = "slidefade 12%" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = 2.8,  bezier = "fluidInOut",   style = "slidefade 12%" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = 2.8,  bezier = "fluidInOut",   style = "slidefade 12%" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 6.5,  bezier = "fluidOut" })

-- Ref https://wiki.hypr.land/configuring/core/rules/workspace-rules/
-- "Smart gaps" / "No gaps when only"
-- uncomment all if you wish to use that.
-- hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
-- Fill screen completely when a window is fullscreen
hl.workspace_rule({ workspace = "f[1]", gaps_out = 0, gaps_in = 0 })
-- hl.window_rule({
--     name  = "no-gaps-wtv1",
--     match = { float = false, workspace = "w[tv1]" },
--     border_size = 0,
--     rounding    = 0,
-- })
-- hl.window_rule({
--     name  = "no-gaps-f1",
--     match = { float = false, workspace = "f[1]" },
--     border_size = 0,
--     rounding    = 0,
-- })
