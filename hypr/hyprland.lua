-- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --
-- HYPRLAND MODULAR CONFIG ENTRY POINT                   --
-- Split into sections under ~/.config/hypr/sections/    --
-- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --

-- Helper so editing any file under sections/ always re-runs on hyprctl reload
local function load_section(name)
	local mod = "sections." .. name
	package.loaded[mod] = nil
	return require(mod)
end

load_section("monitors")
load_section("programs")
load_section("autostart")
load_section("env")
load_section("appearance")
load_section("layout")
load_section("input")
load_section("keybinds")
load_section("rules")
