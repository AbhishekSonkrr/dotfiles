-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Read active theme from ~/.cache/quickshell_theme ("dark-frost" | "neobrutalism-light")
local function read_theme_mode()
    local path = (os.getenv("HOME") or "") .. "/.cache/quickshell_theme"
    local f = io.open(path, "r")
    if not f then return "dark-frost" end
    local content = (f:read("*a") or ""):gsub("%s+", "")
    f:close()
    if content == "neobrutalism-light" then
        return content
    end
    return "dark-frost"
end

local function read_palette_hex(key, fallback)
    local path = (os.getenv("HOME") or "") .. "/.cache/quickshell_palette.json"
    local f = io.open(path, "r")
    if not f then return fallback end
    local content = f:read("*a") or ""
    f:close()
    local hex = content:match('"' .. key .. '"%s*:%s*"#(%x%x%x%x%x%x)"')
    return hex or fallback
end

local theme_mode   = read_theme_mode()
local is_neo_light = (theme_mode == "neobrutalism-light")
local is_neo       = is_neo_light

-- Refer to https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        gaps_in  = is_neo and 5 or 1,
        gaps_out = is_neo and 10 or 5,

        border_size = is_neo_light and 3 or 2,

        col = is_neo_light and {
            active_border   = "rgba(000000ff)",
            inactive_border = "rgba(00000066)",
        } or {
            active_border   = { colors = {"rgba(74c69dee)", "rgba(2d6a4fee)"}, angle = 45 },
            inactive_border = "rgba(1a241faa)",
        },

        -- Set to true to enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = true,

        -- Please see https://wiki.hypr.land/configuring/extra/tearing/ before you turn this on
        allow_tearing = false,

        layout = "dwindle",
    },

    decoration = {
        rounding       = is_neo and 0 or 10,
        rounding_power = 2,

        -- Opaque paper for Neobrutalism, frosted glass for Dark Frost
        active_opacity   = is_neo and 1.0 or 0.82,
        inactive_opacity = is_neo and 1.0 or 0.74,
        dim_inactive     = not is_neo,
        dim_strength     = 0.08,

        shadow = is_neo_light and {
            enabled      = true,
            range        = 0,
            render_power = 1,
            sharp        = true,
            offset       = { 5, 5 },
            color        = 0xff000000,
        } or {
            enabled      = true,
            range        = 12,
            render_power = 3,
            color        = 0x55000000,
        },

        blur = {
            enabled            = not is_neo,
            size               = 10,
            passes             = 4,
            noise              = 0.025,
            contrast           = 0.95,
            brightness         = 0.88,
            vibrancy           = 0.35,
            vibrancy_darkness  = 0.2,
            new_optimizations  = true,
            ignore_opacity     = true,
            popups             = true,
            popups_ignorealpha = 0.2,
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
hl.curve("fluidPop",       { type = "bezier", points = { {0.05, 0.9},  {0.1, 1.03}  } })
hl.curve("smooth",         { type = "bezier", points = { {0.4, 0.0},   {0.2, 1.0}   } })

-- Smooth critically-damped spring
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 260, damping = 26 })

hl.animation({ leaf = "global",        enabled = true,  speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 5.0,  bezier = "fluidOut" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.2,  bezier = "fluidOut" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4.0,  bezier = "fluidPop",     style = "popin 78%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 3.4,  bezier = "fluidOut",     style = "popin 76%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 3.8,  bezier = "fluidOut" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 3.0,  bezier = "fluidOut" })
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
