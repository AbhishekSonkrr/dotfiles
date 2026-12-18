# dotfiles
setup: Hyprland (modular Lua) + Quickshell desktop configuration on Arch Linux.

## [Hyprland](hypr/)
- **Modular Lua Configuration** ([hyprland.lua](hypr/hyprland.lua))
  - Uses a cache-busting `load_section()` helper (`package.loaded[mod] = nil`) so edits to any module reload cleanly on `hyprctl reload`.
  - [sections](hypr/sections/):
    - [monitors](hypr/sections/monitors.lua) — display & scaling configuration
    - [programs](hypr/sections/programs.lua) — default apps (`kitty`, `dolphin` with custom frost QSS, `CustomNotch` launcher)
    - [autostart](hypr/sections/autostart.lua) — launches wallpaper, `CustomNotch`, and `wallpaper-switcher`
    - [env](hypr/sections/env.lua) — cursor size & Qt platform theme (`qt5ct`)
    - [appearance](hypr/sections/appearance.lua) — reads `~/.cache/quickshell_theme` (`dark-frost` | `neobrutalism-light`) and `~/.cache/quickshell_palette.json` to dynamically switch gaps (`1/5` vs `5/10`), border width (`2px` green gradient vs `3px` solid black), blur, and animations
    - [layout](hypr/sections/layout.lua) — dwindle/master tiling layout
    - [input](hypr/sections/input.lua) — keyboard & touchpad settings
    - [keybinds](hypr/sections/keybinds.lua) — shortcuts, workspace binds, resize/drag, media & brightness keys
    - [rules](hypr/sections/rules.lua) — window rules & `no_screen_share` layer rules for all notches
- **Lock, Idle & Portal:** [hyprlock.conf](hypr/hyprlock.conf), [hypridle.conf](hypr/hypridle.conf), [xdph.conf](hypr/xdph.conf)

---

## features

> [!NOTE]
> Some features and widgets are still a work in progress and actively being refined.

1. Quickshell notches:

| [custom-notch](quickshell/CustomNotch/) | [calendar-notch](quickshell/CustomNotch/) | [power-notch](quickshell/PowerNotch/) |
| --- | --- | --- |
| ![Custom Notch](assets/dark/tab-home.png) | ![Calendar Notch](assets/calendar-notch.png) | ![Power Notch](assets/power-notch.png) |

2. Automatically hides all notch overlays (`custom-notch`, `calendar-notch`, `power-notch`) while recording or screen sharing (e.g. OBS) via `no_screen_share` in [rules.lua](hypr/sections/rules.lua#L81-L86).
3. Dual-theme sync (**Dark Frost** & **Neobrutalism Light**) across Quickshell and Hyprland borders/gaps via [theme_sync.py](quickshell/CustomNotch/theme_sync.py) and [appearance.lua](hypr/sections/appearance.lua).
4. **Dynamic Color Picker & Accent Text Color:** Extracts accent colors from the active wallpaper (`accentColor`) and album art (`extractArtAccent()`) in [NotchState.qml](quickshell/CustomNotch/NotchState.qml), and adapts `accentText` / `textOnAccent` in [NotchWindow.qml](quickshell/CustomNotch/NotchWindow.qml#L325) for readable contrast in both Dark Frost and Neobrutalism Light.
5. Google Calendar `.ics` sync ([gcal_sync.py](quickshell/CustomNotch/gcal_sync.py)) & real-time audio visualizer ([audio_viz.py](quickshell/CustomNotch/audio_viz.py)).

### quickshell widgets
- expandable top notch with multiple tabs (**Dark Frost** & **Neobrutalism Light**)

![Quickshell Showcase](assets/showcase.gif)

[Full-resolution video (MP4)](assets/showcase.mp4)

| Tab | Dark Frost | Neobrutalism Light |
| --- | --- | --- |
| **Home** | ![Home Dark](assets/dark/tab-home.png) | ![Home Light](assets/light/tab-home.png) |
| **Media** | ![Media Dark](assets/dark/tab-media.png) | ![Media Light](assets/light/tab-media.png) |
| **Apps** | ![Apps Dark](assets/dark/tab-apps.png) | ![Apps Light](assets/light/tab-apps.png) |
| **Clipboard** | ![Clipboard Dark](assets/dark/tab-clipboard.png) | ![Clipboard Light](assets/light/tab-clipboard.png) |
| **Calendar** | ![Calendar Dark](assets/dark/tab-calendar.png) | ![Calendar Light](assets/light/tab-calendar.png) |
| **Wallpaper** | ![Wallpaper Dark](assets/dark/tab-wallpaper.png) | ![Wallpaper Light](assets/light/tab-wallpaper.png) |
| **Wi-Fi** | ![Wi-Fi Dark](assets/dark/tab-wifi.png) | ![Wi-Fi Light](assets/light/tab-wifi.png) |
| **Bluetooth** | ![Bluetooth Dark](assets/dark/tab-bt.png) | ![Bluetooth Light](assets/light/tab-bt.png) |
| **Notifications** | ![Notifications Dark](assets/dark/tab-notifs.png) | ![Notifications Light](assets/light/tab-notifs.png) |
| **Settings** | ![Settings Dark](assets/dark/tab-settings.png) | ![Settings Light](assets/light/tab-settings.png) |

---

## Keybinds

| Shortcut | Action |
| --- | --- |
| `SUPER + Q` | Open terminal (`kitty`) |
| `SUPER + E` | Open file manager (`dolphin`) |
| `SUPER + R` / `SUPER` | Open `CustomNotch` app launcher |
| `SUPER + N` | Toggle `CustomNotch` |
| `SUPER + K` | Open Calendar tab |
| `SUPER + SHIFT + V` | Open Clipboard history tab |
| `SUPER + X` / `SUPER + SHIFT + B` | Power menu / Battery Saver |
| `SUPER + W` | Toggle Wallpaper Switcher |
| `SUPER + Tab` / `Alt + Tab` | Toggle App Switcher |
| `SUPER + /` | Toggle Shortcuts cheatsheet notch |
| `SUPER + B` | Toggle window blur live |
| `SUPER + L` | Lock screen (`hyprlock`) |
| `SUPER + S` / `SUPER + SHIFT + S` | Toggle / move to `magic` scratchpad |
| `Print` / `SUPER + CTRL + S` | Full / area screenshot |

---

## Dependencies

- `hyprland`, `hyprlock`, `hypridle`, `xdg-desktop-portal-hyprland`
- `quickshell`
- `kitty`, `dolphin`, `python3`, `wl-clipboard`, `playerctl`, `brightnessctl`, `wpctl`

---

## Troubleshooting & Notes

> [!NOTE]
> - **Hybrid GPU Battery Drain:** See [battery_drain_report.md](hypr/battery_drain_report.md) for diagnostics and fixes on AMD iGPU + NVIDIA RTX 3050 Mobile (`AQ_DRM_DEVICES`, `NVreg_DynamicPowerManagement`, blur/opacity tuning).
> - **Lua Reload Gotcha:** Solved cached `require()` modules in [hyprland.lua](hypr/hyprland.lua#L6-L11) by clearing `package.loaded[mod] = nil` inside `load_section()`.

---

## References

- [Hyprland Wiki](https://wiki.hypr.land/) — modular Lua configuration, environment variables, keybinds, and layer rules
- [Quickshell](https://quickshell.outfoxxed.me/) — QML widgets, Wayland layer-shell notches, and IPC handlers

> [!WARNING]
> All configuration files and scripts in this repository were AI-generated/AI-assisted. They are safe to use, but please review hardware-specific settings (monitors, GPU, paths, and keybinds) before applying them on your own system.
