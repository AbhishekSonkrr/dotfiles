-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/configuring/core/environment-variables/

hl.env("XCURSOR_SIZE", "20")
hl.env("HYPRCURSOR_SIZE", "20")
hl.env("QT_QPA_PLATFORMTHEME", "qt5ct")

local qmlImportPath = (os.getenv("HOME") or "") .. "/.local/lib/qt6/qml"
local existingQmlImportPath = os.getenv("QML2_IMPORT_PATH") or ""
if not existingQmlImportPath:find(qmlImportPath, 1, true) then
    existingQmlImportPath = qmlImportPath
        .. (existingQmlImportPath ~= "" and ":" .. existingQmlImportPath or "")
end
hl.env("QML2_IMPORT_PATH", existingQmlImportPath)
-----------------------
----- PERMISSIONS -----
-----------------------

-- See https://wiki.hypr.land/configuring/core/advanced-configuration/permissions/
-- Please note permission changes here require a Hyprland restart and are not applied on-the-fly
-- for security reasons

-- hl.config({
--   ecosystem = {
--     enforce_permissions = true,
--   },
-- })

-- hl.permission("/usr/(bin|local/bin)/grim", "screencopy", "allow")
-- hl.permission("/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/hyprpm", "plugin", "allow")
