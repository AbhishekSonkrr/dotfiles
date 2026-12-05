---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
return {
    terminal    = "kitty",
    fileManager = "dolphin -stylesheet " .. os.getenv("HOME") .. "/.config/dolphin-frost.qss",
    menu        = "qs --config CustomNotch ipc call customNotch launcher",
}
