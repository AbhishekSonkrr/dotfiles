---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
return {
    terminal    = "kitty",
    fileManager = "dolphin -stylesheet " .. os.getenv("HOME") .. "/.config/dolphin-frost.qss",
    menu        = os.getenv("HOME") .. "/.local/bin/cn-ipc customNotch launcher",
}
