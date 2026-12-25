#!/usr/bin/env python3
"""Dual-theme manager: preserves wallpaper-synced Dark Frost and adds Neobrutalism (Light)."""

import colorsys
import glob
import json
import os
import pathlib
import re
import subprocess
import sys
from PIL import Image

HOME = pathlib.Path.home()
WALLPAPER_STATE = HOME / ".cache/quickshell_wallpaper"
WALLPAPER_QML = HOME / ".config/quickshell/wallpaper/shell.qml"
THEME_STATE = HOME / ".cache/quickshell_theme"
VALID_THEMES = ("dark-frost", "neobrutalism-light")


def read_active_theme() -> str:
    if THEME_STATE.exists():
        val = THEME_STATE.read_text(encoding="utf-8", errors="replace").strip()
        if val in VALID_THEMES:
            return val
    return "dark-frost"


def write_active_theme(theme: str) -> None:
    THEME_STATE.parent.mkdir(parents=True, exist_ok=True)
    THEME_STATE.write_text(theme + "\n", encoding="utf-8")


def read_active_wallpaper() -> pathlib.Path | None:
    if WALLPAPER_STATE.exists():
        raw = WALLPAPER_STATE.read_text(encoding="utf-8", errors="replace").strip()
        if raw:
            p = pathlib.Path(raw.removeprefix("file://"))
            if p.exists():
                return p
    if not WALLPAPER_QML.exists():
        return None
    text = WALLPAPER_QML.read_text(encoding="utf-8", errors="replace")
    m = re.search(r'source\s*:\s*["\'](?:file://)?([^"\']+)["\']', text)
    if not m:
        return None
    p = pathlib.Path(m.group(1).strip())
    return p if p.exists() else None


def extract_dominant_hsv(img_path: pathlib.Path | None) -> tuple[float, float, bool]:
    if not img_path or not img_path.exists():
        return (0.0, 0.0, True)

    with Image.open(img_path) as im:
        rgb_im = im.convert("RGB").resize((72, 72), Image.Resampling.BILINEAR)
        pixels = list(rgb_im.get_flattened_data() if hasattr(rgb_im, "get_flattened_data") else rgb_im.getdata())

    bins: dict[int, list[float]] = {}
    chromatic_pixels = 0
    for r, g, b in pixels:
        h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
        if v < 0.08 or v > 0.96 or s < 0.14:
            continue
        chromatic_pixels += 1
        bucket = int(h * 36) % 36
        score = (s ** 1.35) * (0.4 + 0.6 * v)
        if bucket not in bins:
            bins[bucket] = [0.0, 0.0, 0.0, 0.0]
        bins[bucket][0] += score
        bins[bucket][1] += h * score
        bins[bucket][2] += s * score
        bins[bucket][3] += v * score

    if not bins or (len(pixels) > 0 and (chromatic_pixels / len(pixels)) < 0.04):
        return (0.0, 0.0, True)

    best = max(bins.values(), key=lambda x: x[0])
    total = best[0]
    return (best[1] / total, best[2] / total, False)


def extract_dark_frost_palette(img_path: pathlib.Path | None) -> dict:
    if not img_path or not img_path.exists():
        return {
            "theme": "dark-frost",
            "wallpaper": str(img_path) if img_path else "",
            "accent": "#5eead4",
            "accentDark": "#1f4f4a",
            "bgHex": "#050708",
            "bgCardHex": "#0a0d0f",
            "accentRgb": [94, 234, 212],
            "accentDarkRgb": [31, 79, 74],
            "bgRgb": [5, 7, 8],
        }

    hue, sat, is_mono = extract_dominant_hsv(img_path)
    if not is_mono:
        acc_s = max(0.52, min(0.86, sat * 1.12))
        acc_v = 0.88
    else:
        hue = 0.52
        acc_s = 0.22
        acc_v = 0.86

    ar, ag, ab = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, acc_s, acc_v)]
    dr, dg, db = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, min(0.76, acc_s + 0.08), 0.34)]
    br, bg, bb = 5, 7, 8

    return {
        "theme": "dark-frost",
        "wallpaper": str(img_path),
        "accent": f"#{ar:02x}{ag:02x}{ab:02x}",
        "accentDark": f"#{dr:02x}{dg:02x}{db:02x}",
        "bgHex": f"#{br:02x}{bg:02x}{bb:02x}",
        "bgCardHex": "#0a0d0f",
        "accentRgb": [ar, ag, ab],
        "accentDarkRgb": [dr, dg, db],
        "bgRgb": [br, bg, bb],
    }


def neobrutalism_light_palette(img_path: pathlib.Path | None) -> dict:
    hue, sat, is_mono = extract_dominant_hsv(img_path)
    if is_mono:
        # Monochrome / black wallpaper: soft warm paper & charcoal palette
        ar, ag, ab = 176, 172, 162
        dr, dg, db = 56, 54, 50
        br, bg, bb = 228, 223, 213
        cr, cg, cb = 236, 232, 223
        wr, wg, wb = 212, 207, 196
        fr, fg, fb = 28, 27, 25
        mr, mg, mb = 74, 71, 66
    else:
        # Vivid wallpaper-driven accent + clearly visible wallpaper-tinted soft paper surfaces
        acc_s = max(0.52, min(0.78, sat * 1.10))
        acc_v = 0.97
        bg_s = max(0.12, min(0.24, sat * 0.30))
        fg_s = max(0.70, min(0.95, sat * 1.15))

        ar, ag, ab = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, acc_s, acc_v)]
        dr, dg, db = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, min(0.92, acc_s + 0.14), 0.76)]
        fr, fg, fb = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, min(0.85, fg_s), 0.16)]
        mr, mg, mb = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, max(0.35, fg_s * 0.65), 0.34)]

        # Blend wallpaper tint strongly with warm soft-white paper base
        t_br, t_bg, t_bb = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, bg_s, 0.93)]
        br = int(round(0.35 * 238 + 0.65 * t_br))
        bg = int(round(0.35 * 234 + 0.65 * t_bg))
        bb = int(round(0.35 * 224 + 0.65 * t_bb))

        t_cr, t_cg, t_cb = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, bg_s * 0.75, 0.96)]
        cr = int(round(0.35 * 244 + 0.65 * t_cr))
        cg = int(round(0.35 * 240 + 0.65 * t_cg))
        cb = int(round(0.35 * 232 + 0.65 * t_cb))

        t_wr, t_wg, t_wb = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, min(0.28, bg_s * 1.25), 0.86)]
        wr = int(round(0.35 * 222 + 0.65 * t_wr))
        wg = int(round(0.35 * 218 + 0.65 * t_wg))
        wb = int(round(0.35 * 208 + 0.65 * t_wb))

    return {
        "theme": "neobrutalism-light",
        "wallpaper": str(img_path) if img_path else "",
        "accent": f"#{ar:02x}{ag:02x}{ab:02x}",
        "accentDark": f"#{dr:02x}{dg:02x}{db:02x}",
        "bgHex": f"#{br:02x}{bg:02x}{bb:02x}",
        "bgCardHex": f"#{cr:02x}{cg:02x}{cb:02x}",
        "bgWarmHex": f"#{wr:02x}{wg:02x}{wb:02x}",
        "fgHex": f"#{fr:02x}{fg:02x}{fb:02x}",
        "fgMutedHex": f"#{mr:02x}{mg:02x}{mb:02x}",
        "accentRgb": [ar, ag, ab],
        "accentDarkRgb": [dr, dg, db],
        "bgRgb": [br, bg, bb],
        "bgCardRgb": [cr, cg, cb],
        "bgWarmRgb": [wr, wg, wb],
        "fgRgb": [fr, fg, fb],
        "fgMutedRgb": [mr, mg, mb],
    }


COLD_DARK_GREEN_TEMPLATE = """[ColorEffects:Disabled]
Color=56,56,56
ColorAmount=0
ColorEffect=0
ContrastAmount=0.65
ContrastEffect=1
IntensityAmount=0.1
IntensityEffect=2

[Colors:Button]
BackgroundAlternate=12,18,15
BackgroundNormal=11,17,14
DecorationFocus=116,198,157
DecorationHover=116,198,157
ForegroundActive=116,198,157
ForegroundInactive=142,160,150
ForegroundLink=116,198,157
ForegroundNegative=224,88,89
ForegroundNeutral=224,180,88
ForegroundNormal=230,240,234
ForegroundPositive=116,198,157
ForegroundVisited=142,160,150

[Colors:Selection]
BackgroundAlternate=45,106,79
BackgroundNormal=45,106,79
DecorationFocus=116,198,157
DecorationHover=116,198,157
ForegroundActive=238,245,240
ForegroundInactive=210,224,216
ForegroundLink=238,245,240
ForegroundNegative=255,140,140
ForegroundNeutral=255,215,130
ForegroundNormal=238,245,240
ForegroundPositive=238,245,240
ForegroundVisited=210,224,216

[Colors:Tooltip]
BackgroundAlternate=10,15,12
BackgroundNormal=6,10,8
DecorationFocus=116,198,157
DecorationHover=116,198,157
ForegroundActive=116,198,157
ForegroundInactive=142,160,150
ForegroundLink=116,198,157
ForegroundNegative=224,88,89
ForegroundNeutral=224,180,88
ForegroundNormal=238,245,240
ForegroundPositive=116,198,157
ForegroundVisited=142,160,150

[Colors:View]
BackgroundAlternate=9,14,11
BackgroundNormal=7,11,9
DecorationFocus=116,198,157
DecorationHover=116,198,157
ForegroundActive=116,198,157
ForegroundInactive=165,182,172
ForegroundLink=116,198,157
ForegroundNegative=224,88,89
ForegroundNeutral=224,180,88
ForegroundNormal=238,245,240
ForegroundPositive=116,198,157
ForegroundVisited=165,182,172

[Colors:Window]
BackgroundAlternate=5,8,6
BackgroundNormal=3,5,4
DecorationFocus=116,198,157
DecorationHover=116,198,157
ForegroundActive=116,198,157
ForegroundInactive=150,168,158
ForegroundLink=116,198,157
ForegroundNegative=224,88,89
ForegroundNeutral=224,180,88
ForegroundNormal=230,240,234
ForegroundPositive=116,198,157
ForegroundVisited=150,168,158

[General]
ColorScheme=ColdDarkGreen
Name=ColdDarkGreen
shadeSortColumn=true

[WM]
activeBackground=3,5,4
activeBlend=230,240,234
activeForeground=230,240,234
inactiveBackground=5,8,6
inactiveBlend=150,168,158
inactiveForeground=150,168,158
"""

NEOBRUTALISM_LIGHT_TEMPLATE = """[Colors:Button]
BackgroundAlternate=235,235,235
BackgroundNormal=245,245,245
DecorationFocus=0,0,0
DecorationHover=59,130,246
ForegroundActive=0,0,0
ForegroundInactive=90,90,90
ForegroundLink=37,99,235
ForegroundNegative=220,38,38
ForegroundNeutral=217,119,6
ForegroundNormal=15,15,15
ForegroundPositive=22,163,74
ForegroundVisited=90,90,90

[Colors:Selection]
BackgroundAlternate=59,130,246
BackgroundNormal=59,130,246
DecorationFocus=0,0,0
DecorationHover=59,130,246
ForegroundActive=0,0,0
ForegroundInactive=15,15,15
ForegroundLink=0,0,0
ForegroundNegative=0,0,0
ForegroundNeutral=0,0,0
ForegroundNormal=0,0,0
ForegroundPositive=0,0,0
ForegroundVisited=0,0,0

[Colors:Tooltip]
BackgroundAlternate=245,245,245
BackgroundNormal=245,245,245
DecorationFocus=0,0,0
DecorationHover=59,130,246
ForegroundActive=0,0,0
ForegroundInactive=90,90,90
ForegroundLink=37,99,235
ForegroundNegative=220,38,38
ForegroundNeutral=217,119,6
ForegroundNormal=15,15,15
ForegroundPositive=22,163,74
ForegroundVisited=90,90,90

[Colors:View]
BackgroundAlternate=238,238,238
BackgroundNormal=245,245,245
DecorationFocus=0,0,0
DecorationHover=59,130,246
ForegroundActive=0,0,0
ForegroundInactive=90,90,90
ForegroundLink=37,99,235
ForegroundNegative=220,38,38
ForegroundNeutral=217,119,6
ForegroundNormal=15,15,15
ForegroundPositive=22,163,74
ForegroundVisited=90,90,90

[Colors:Window]
BackgroundAlternate=230,230,230
BackgroundNormal=238,238,238
DecorationFocus=0,0,0
DecorationHover=59,130,246
ForegroundActive=0,0,0
ForegroundInactive=90,90,90
ForegroundLink=37,99,235
ForegroundNegative=220,38,38
ForegroundNeutral=217,119,6
ForegroundNormal=15,15,15
ForegroundPositive=22,163,74
ForegroundVisited=90,90,90

[General]
ColorScheme=NeobrutalismLight
Name=NeobrutalismLight
shadeSortColumn=true

[WM]
activeBackground=238,238,238
activeBlend=15,15,15
activeForeground=15,15,15
inactiveBackground=230,230,230
inactiveBlend=90,90,90
inactiveForeground=90,90,90
"""


def update_kdeglobals_from_scheme(scheme_path: pathlib.Path, look_and_feel: str, icon_theme: str, use_miracode: bool = False) -> None:
    kdeglobals = HOME / ".config/kdeglobals"
    if not scheme_path.exists():
        return
    scheme_txt = scheme_path.read_text(encoding="utf-8")

    kfile_block = ""
    if kdeglobals.exists():
        existing = kdeglobals.read_text(encoding="utf-8")
        m = re.search(r"(\[KFileDialog Settings\][\s\S]*?)(?=\n\[|\Z)", existing)
        if m:
            kfile_block = m.group(1).strip()

    if use_miracode:
        scheme_txt = re.sub(
            r"(\[General\]\n)",
            r"\g<1>font=Noto Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\nfixed=Noto Sans Mono,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\n",
            scheme_txt,
            count=1,
        )
    scheme_txt = re.sub(
        r"(\[KDE\]\n)",
        rf"\g<1>LookAndFeelPackage={look_and_feel}\n",
        scheme_txt,
        count=1,
    )
    if kfile_block:
        scheme_txt = scheme_txt.rstrip() + "\n\n" + kfile_block + "\n"
    scheme_txt = scheme_txt.rstrip() + f"\n\n[Icons]\nTheme={icon_theme}\n"
    kdeglobals.write_text(scheme_txt, encoding="utf-8")


def update_dolphinrc_scheme(scheme_name: str) -> None:
    dolphinrc = HOME / ".config/dolphinrc"
    if not dolphinrc.exists():
        return
    txt = dolphinrc.read_text(encoding="utf-8")
    if re.search(r"^ColorScheme=", txt, flags=re.M):
        txt = re.sub(r"^ColorScheme=.*$", f"ColorScheme={scheme_name}", txt, flags=re.M)
    elif "[UiSettings]" in txt:
        txt = txt.replace("[UiSettings]\n", f"[UiSettings]\nColorScheme={scheme_name}\n", 1)
    else:
        txt = txt.rstrip() + f"\n\n[UiSettings]\nColorScheme={scheme_name}\n"
    dolphinrc.write_text(txt, encoding="utf-8")


def set_gtk_color_scheme(prefer_dark: bool) -> None:
    val = "prefer-dark" if prefer_dark else "prefer-light"
    try:
        subprocess.run(
            ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme", val],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except Exception:
        pass


def set_fontconfig_miracode(enabled: bool) -> None:
    conf_d = HOME / ".config/fontconfig/conf.d"
    conf_file = conf_d / "99-miracode.conf"
    if enabled:
        conf_d.mkdir(parents=True, exist_ok=True)
        conf_file.write_text(
            '<?xml version="1.0"?>\n'
            '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n'
            '<fontconfig>\n'
            '  <match target="pattern">\n'
            '    <test qual="any" name="family"><string>sans-serif</string></test>\n'
            '    <edit name="family" mode="prepend" binding="strong"><string>Miracode</string></edit>\n'
            '  </match>\n'
            '  <match target="pattern">\n'
            '    <test qual="any" name="family"><string>monospace</string></test>\n'
            '    <edit name="family" mode="prepend" binding="strong"><string>Miracode</string></edit>\n'
            '  </match>\n'
            '</fontconfig>\n',
            encoding="utf-8",
        )
    else:
        if conf_file.exists():
            conf_file.unlink()


def apply_zen_theme(is_light: bool, accent: str, bg_hex: str, bg_card_hex: str, bg_warm_hex: str, fg_hex: str = "#000000") -> None:
    zen_profile = HOME / ".config/zen/y4hb75eo.Default (release)"
    if not zen_profile.exists():
        return

    user_js = zen_profile / "user.js"
    user_js.write_text(
        "// Managed by CustomNotch theme_sync.py (follows live system color-scheme)\n"
        'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);\n'
        f'user_pref("zen.theme.accent-color", "{accent}");\n'
        'user_pref("layout.css.prefers-color-scheme.content-override", 2);\n'
        'user_pref("zen.view.window.scheme", 2);\n'
        'user_pref("extensions.activeThemeID", "default-theme@mozilla.org");\n',
        encoding="utf-8",
    )

    chrome_dir = zen_profile / "chrome"
    chrome_dir.mkdir(parents=True, exist_ok=True)
    user_chrome = chrome_dir / "userChrome.css"
    user_chrome.write_text(
        "/* System-adaptive Zen Browser Theme (managed by theme_sync.py) */\n"
        "@media (prefers-color-scheme: light) {\n"
        "  :root {\n"
        f"    --zen-primary-color: {accent} !important;\n"
        f"    --zen-colors-primary: {bg_hex if is_light else '#e6e7e4'} !important;\n"
        f"    --zen-colors-secondary: {bg_card_hex if is_light else '#eeefec'} !important;\n"
        f"    --zen-colors-tertiary: {bg_warm_hex if is_light else '#d5d7d4'} !important;\n"
        "    --zen-colors-border: #000000 !important;\n"
        f"    --zen-main-browser-background: {bg_hex if is_light else '#e6e7e4'} !important;\n"
        f"    --toolbar-bgcolor: {bg_hex if is_light else '#e6e7e4'} !important;\n"
        f"    --toolbar-color: {fg_hex if is_light else '#000000'} !important;\n"
        f"    --lwt-text-color: {fg_hex if is_light else '#000000'} !important;\n"
        f"    --tab-selected-textcolor: {fg_hex if is_light else '#000000'} !important;\n"
        '    font-family: "Miracode", sans-serif !important;\n'
        "  }\n"
        "  #urlbar-background, .tab-background, #nav-bar, .zen-workspace-button {\n"
        "    border-radius: 0px !important;\n"
        "  }\n"
        "  #urlbar-background {\n"
        f"    background-color: {bg_card_hex if is_light else '#eeefec'} !important;\n"
        "    border: 2px solid #000000 !important;\n"
        "  }\n"
        '  .tab-background[selected="true"] {\n'
        f"    background-color: {accent} !important;\n"
        "    border: 2px solid #000000 !important;\n"
        "  }\n"
        "}\n\n"
        "@media (prefers-color-scheme: dark) {\n"
        "  :root {\n"
        f"    --zen-primary-color: {accent} !important;\n"
        f"    --zen-colors-primary: {bg_hex if not is_light else '#060a09'} !important;\n"
        "    --zen-colors-secondary: #080d0b !important;\n"
        "    --zen-colors-tertiary: #0b120e !important;\n"
        f"    --zen-main-browser-background: {bg_hex if not is_light else '#060a09'} !important;\n"
        f"    --toolbar-bgcolor: {bg_hex if not is_light else '#060a09'} !important;\n"
        "    --toolbar-color: #e6f0ea !important;\n"
        "    --lwt-text-color: #e6f0ea !important;\n"
        "  }\n"
        "  #urlbar-background {\n"
        "    background-color: #090f0c !important;\n"
        "    border-radius: 10px !important;\n"
        "  }\n"
        '  .tab-background[selected="true"] {\n'
        f"    background-color: {bg_card_hex if not is_light else '#0f1714'} !important;\n"
        "    border-radius: 10px !important;\n"
        "  }\n"
        "}\n",
        encoding="utf-8",
    )


def apply_nvim_theme(is_light: bool, fg_hex: str | None = None) -> None:
    """Sync LazyVim colorscheme and live running Neovim instances."""
    scheme = "tokyonight-day" if is_light else "tokyonight"
    bg = "light" if is_light else "dark"

    on_colors_block = ""
    if is_light and fg_hex:
        on_colors_block = (
            "      on_colors = function(colors)\n"
            f'        colors.fg = "{fg_hex}"\n'
            "      end,\n"
        )

    nvim_plugin = HOME / ".config/nvim/lua/plugins/theme_sync.lua"
    try:
        nvim_plugin.parent.mkdir(parents=True, exist_ok=True)
        nvim_plugin.write_text(
            "-- Auto-generated by CustomNotch theme_sync.py\n"
            "return {\n"
            "  {\n"
            '    "folke/tokyonight.nvim",\n'
            "    opts = {\n"
            "      transparent = true,\n"
            "      styles = {\n"
            '        sidebars = "transparent",\n'
            '        floats = "transparent",\n'
            "      },\n"
            f"{on_colors_block}"
            "    },\n"
            "  },\n"
            "  {\n"
            '    "LazyVim/LazyVim",\n'
            "    opts = {\n"
            f'      colorscheme = "{scheme}",\n'
            "    },\n"
            "  },\n"
            "}\n",
            encoding="utf-8",
        )
    except Exception:
        pass

    runtime_dir = pathlib.Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    for sock in glob.glob(str(runtime_dir / "nvim.*.0")):
        try:
            subprocess.run(
                [
                    "nvim",
                    "--server",
                    sock,
                    "--remote-expr",
                    f"execute('set background={bg} | colorscheme {scheme}')",
                ],
                timeout=1.5,
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass


def apply_dark_frost(pal: dict) -> None:
    ar, ag, ab = pal["accentRgb"]
    dr, dg, db = pal["accentDarkRgb"]
    accent = pal["accent"]
    accent_dark = pal["accentDark"]
    bg_hex = pal["bgHex"]
    wall = pal["wallpaper"]

    # 1. Kitty (Cyberpunk UI — #0d0d0d base subtly tinted by wallpaper, wallpaper-synced accent)
    dr, dg, db = pal["accentDarkRgb"]
    term_bg = f"#{max(10, dr // 5):02x}{max(10, dg // 5):02x}{max(12, db // 5):02x}"
    term_tab_bg = f"#{max(18, dr // 2):02x}{max(18, dg // 2):02x}{max(22, db // 2):02x}"
    kitty_conf = HOME / ".config/kitty/kitty.conf"
    kitty_conf.parent.mkdir(parents=True, exist_ok=True)
    kitty_conf.write_text(
        "# Cyberpunk UI terminal theme (wallpaper-synced)\n"
        f"background {term_bg}\n"
        "foreground #e4e8ec\n"
        "background_opacity 1.0\n"
        "background_blur 0\n\n"
        f"cursor {accent}\n"
        f"cursor_text_color {term_bg}\n"
        f"selection_background {accent}\n"
        f"selection_foreground {term_bg}\n"
        f"url_color {accent}\n"
        f"active_tab_background {accent}\n"
        f"active_tab_foreground {term_bg}\n"
        f"inactive_tab_background {term_tab_bg}\n"
        "inactive_tab_foreground #9aa5ad\n\n"
        f"color0 {term_bg}\n"
        "color8 #5b636e\n"
        "color1 #ff2a6d\n"
        "color9 #ff5c8d\n"
        "color2 #00ff66\n"
        "color10 #69ff94\n"
        "color3 #ffd700\n"
        "color11 #ffe55c\n"
        f"color4 {accent}\n"
        f"color12 {accent}\n"
        "color5 #ff00ff\n"
        "color13 #ff66ff\n"
        "color6 #00e5ff\n"
        "color14 #80f0ff\n"
        "color7 #c8d0d8\n"
        "color15 #e4e8ec\n\n"
        "window_padding_width 10\n"
        "confirm_os_window_close 0\n"
        "font_family Adwaita Mono\n"
        "font_size 11.0\n",
        encoding="utf-8",
    )

    # 2. KDE / Dolphin / Gwenview / Okular palette
    cold_scheme = HOME / ".local/share/color-schemes/ColdDarkGreen.colors"
    cold_scheme.parent.mkdir(parents=True, exist_ok=True)
    if not cold_scheme.exists() or cold_scheme.stat().st_size == 0:
        cold_scheme.write_text(COLD_DARK_GREEN_TEMPLATE, encoding="utf-8")
    if cold_scheme.exists():
        txt = cold_scheme.read_text(encoding="utf-8")
        for key in ("DecorationFocus", "DecorationHover", "ForegroundActive", "ForegroundLink", "ForegroundPositive"):
            txt = re.sub(rf"^{key}=\d+,\d+,\d+", f"{key}={ar},{ag},{ab}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:Selection\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{dr},{dg},{db}", txt, flags=re.M)
        cold_scheme.write_text(txt, encoding="utf-8")
        update_kdeglobals_from_scheme(cold_scheme, "org.kde.breezedark.desktop", "Papirus-Dark")
    update_dolphinrc_scheme("ColdDarkGreen")
    set_gtk_color_scheme(True)
    set_fontconfig_miracode(False)

    # 3. Dolphin QSS (full dark-frost coverage so no sub-widgets stay light)
    qss_file = HOME / ".config/dolphin-frost.qss"
    qss_file.write_text(
        "/* Cold dark-green frosted styling inside Dolphin */\n"
        "QMainWindow, QDialog, QWidget {\n    background-color: #030504;\n    color: #e6f0ea;\n}\n\n"
        "QMainWindow::separator {\n    background: #030504;\n    width: 6px;\n    height: 6px;\n}\n\n"
        "QSplitter::handle {\n    background: #030504;\n    width: 6px;\n    height: 6px;\n}\n\n"
        "QDockWidget {\n    background-color: #030504;\n    color: #e6f0ea;\n    border: none;\n"
        "    titlebar-close-icon: none;\n    titlebar-normal-icon: none;\n}\n\n"
        "QDockWidget > QWidget {\n    background-color: #050806;\n    color: #e6f0ea;\n    border: none;\n"
        "    border-radius: 10px;\n    margin: 4px 0px 4px 4px;\n}\n\n"
        "DolphinViewContainer {\n    background-color: #070b09;\n    color: #e6f0ea;\n    border: none;\n"
        "    border-radius: 10px;\n    margin: 4px 4px 4px 0px;\n}\n\n"
        "QListView, QTreeView, QAbstractItemView {\n    background-color: transparent;\n    color: #e6f0ea;\n    border: none;\n"
        f"    selection-background-color: rgba({ar}, {ag}, {ab}, 56);\n"
        "    selection-color: #eef5f0;\n    outline: none;\n}\n\n"
        "QListView::item, QTreeView::item, QAbstractItemView::item {\n    color: #e6f0ea;\n}\n\n"
        "QLabel, QCheckBox, QRadioButton, QStatusBar QLabel {\n    color: #e6f0ea;\n    background: transparent;\n}\n\n"
        "QPushButton, QComboBox {\n    background-color: #0b110e;\n    color: #e6f0ea;\n    border: 1px solid #1e2d26;\n    border-radius: 6px;\n    padding: 4px 10px;\n}\n\n"
        "QTabBar::tab {\n    background-color: #050806;\n    color: #b7c4bd;\n    padding: 5px 12px;\n    border: none;\n}\n\n"
        "QTabBar::tab:selected {\n    background-color: #0b110e;\n    color: #eef5f0;\n}\n\n"
        "KUrlNavigator, KUrlNavigatorButton, KUrlNavigatorButtonBase {\n    color: #e6f0ea;\n    background-color: transparent;\n}\n\n"
        "QHeaderView::section {\n    background-color: #050806;\n    color: #b7c4bd;\n    border: none;\n    padding: 4px 6px;\n}\n\n"
        "QToolBar {\n    background-color: #040705;\n    color: #e6f0ea;\n    border: none;\n    spacing: 4px;\n    padding: 3px 6px;\n}\n\n"
        "QToolButton {\n    background-color: transparent;\n    color: #e6f0ea;\n    border: none;\n    border-radius: 6px;\n    padding: 4px;\n}\n\n"
        "QToolButton:hover {\n    background-color: rgba(255, 255, 255, 0.08);\n}\n\n"
        "QLineEdit {\n    background-color: #070b09;\n    color: #eef5f0;\n    border: 1px solid #1e2d26;\n    border-radius: 6px;\n    padding: 3px 6px;\n}\n\n"
        "QMenu {\n    background-color: #060a08;\n    color: #e6f0ea;\n    border: 1px solid #1e2d26;\n    border-radius: 8px;\n    padding: 4px;\n}\n\n"
        "QMenu::item {\n    color: #e6f0ea;\n    padding: 5px 16px;\n    border-radius: 5px;\n}\n\n"
        f"QMenu::item:selected {{\n    background-color: {accent_dark};\n    color: #eef5f0;\n}}\n\n"
        "QToolTip {\n    background-color: #060a08;\n    color: #eef5f0;\n    border: 1px solid #1e2d26;\n}\n\n"
        "QScrollBar:vertical, QScrollBar:horizontal {\n    background: transparent;\n    width: 6px;\n    height: 6px;\n}\n\n"
        "QScrollBar::handle:vertical, QScrollBar::handle:horizontal {\n    background: rgba(255, 255, 255, 0.16);\n    border-radius: 3px;\n}\n\n"
        "QStatusBar {\n    background-color: #040705;\n    border: none;\n    color: #8ea096;\n}\n",
        encoding="utf-8",
    )

    # 4. GTK3 & GTK4
    gtk3_dir = HOME / ".config/gtk-3.0"
    gtk3_dir.mkdir(parents=True, exist_ok=True)
    (gtk3_dir / "settings.ini").write_text(
        "[Settings]\n"
        "gtk-application-prefer-dark-theme=1\n"
        "gtk-theme-name=Adwaita\n"
        "gtk-icon-theme-name=Papirus-Dark\n",
        encoding="utf-8",
    )
    (gtk3_dir / "gtk.css").write_text(
        "/* Cold dark-green styling for native GTK3 context menus */\n"
        "menu,\n.context-menu,\npopover.background {\n"
        "    background-color: #060a08;\n    color: #e6f0ea;\n    border: none;\n    border-radius: 10px;\n}\n\n"
        "menuitem {\n    color: #e6f0ea;\n    border-radius: 6px;\n}\n\n"
        "menuitem:hover,\nmodelbutton:hover {\n"
        f"    background-color: {accent_dark};\n    color: #eef5f0;\n}}\n",
        encoding="utf-8",
    )

    gtk4_dir = HOME / ".config/gtk-4.0"
    gtk4_dir.mkdir(parents=True, exist_ok=True)
    (gtk4_dir / "settings.ini").write_text(
        "[Settings]\n"
        "gtk-application-prefer-dark-theme=1\n"
        "gtk-theme-name=Adwaita\n"
        "gtk-icon-theme-name=Papirus-Dark\n",
        encoding="utf-8",
    )
    (gtk4_dir / "gtk.css").write_text(
        "/* GTK4 Dark Frost Colors */\n"
        "@define-color accent_color #9bcbfb;\n"
        "@define-color accent_fg_color #003353;\n"
        "@define-color accent_bg_color #9bcbfb;\n"
        "@define-color window_bg_color rgba(0, 0, 0, 1);\n"
        "@define-color window_fg_color #e0e2e8;\n"
        "@define-color headerbar_bg_color rgba(0, 0, 0, 1);\n"
        "@define-color headerbar_fg_color #e0e2e8;\n"
        "@define-color popover_bg_color #161717;\n"
        "@define-color popover_fg_color #e0e2e8;\n"
        "@define-color view_bg_color rgba(0, 0, 0, 1);\n"
        "@define-color view_fg_color #e0e2e8;\n"
        "@define-color card_bg_color #1c2024;\n"
        "@define-color card_fg_color #e0e2e8;\n"
        "@define-color sidebar_bg_color @window_bg_color;\n"
        "@define-color sidebar_fg_color @window_fg_color;\n"
        "@define-color sidebar_border_color @window_bg_color;\n"
        "@define-color sidebar_backdrop_color @window_bg_color;\n",
        encoding="utf-8",
    )

    # 5. Hyprlock
    hyprlock_conf = HOME / ".config/hypr/hyprlock.conf"
    if hyprlock_conf.parent.exists():
        wp_line = wall or "/home/bankai/Pictures/Wallpapers/art-valle-5ymj95.jpg"
        hyprlock_conf.write_text(
            "# Cold Dark-Green Frosted Hyprlock Config\n"
            "general {\n"
            "    hide_cursor = true\n"
            "    ignore_empty_input = true\n"
            "    immediate_render = true\n"
            "}\n\n"
            "background {\n"
            "    monitor =\n"
            f"    path = {wp_line}\n"
            "    blur_passes = 3\n"
            "    blur_size = 6\n"
            "    noise = 0.012\n"
            "    contrast = 0.92\n"
            "    brightness = 0.68\n"
            "    vibrancy = 0.18\n"
            "}\n\n"
            "label {\n"
            "    monitor =\n"
            '    text = cmd[update:1000] echo "$(date +"%H:%M")"\n'
            "    color = rgba(238, 245, 240, 0.95)\n"
            "    font_size = 76\n"
            "    font_family = JetBrainsMono Nerd Font Mono\n"
            "    position = 0, 120\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n\n"
            "label {\n"
            "    monitor =\n"
            '    text = cmd[update:60000] echo "$(date +"%A, %d %B")"\n'
            f"    color = rgba({ar}, {ag}, {ab}, 0.90)\n"
            "    font_size = 16\n"
            "    font_family = DejaVu Sans\n"
            "    position = 0, 48\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n\n"
            "input-field {\n"
            "    monitor =\n"
            "    size = 260, 44\n"
            "    outline_thickness = 0\n"
            "    dots_size = 0.24\n"
            "    dots_spacing = 0.28\n"
            "    dots_center = true\n"
            "    outer_color = rgba(0, 0, 0, 0)\n"
            "    inner_color = rgba(6, 10, 8, 0.72)\n"
            "    font_color = rgb(238, 245, 240)\n"
            "    fade_on_empty = false\n"
            '    placeholder_text = <span foreground="##7f9288">Enter Password...</span>\n'
            "    hide_input = false\n"
            "    rounding = 16\n"
            f"    check_color = rgb({ar}, {ag}, {ab})\n"
            "    fail_color = rgb(239, 68, 68)\n"
            "    fail_text = <i>Wrong password ($ATTEMPTS)</i>\n"
            "    capslock_color = rgb(246, 116, 0)\n"
            "    position = 0, -45\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n",
            encoding="utf-8",
        )

    # 6. Zen Browser
    apply_zen_theme(False, accent, bg_hex, accent_dark, bg_hex)

    # 6. GNOME/GTK gsettings color-scheme
    set_gsettings_theme("prefer-light", "Adwaita", "Papirus-Light")
    apply_nvim_theme(is_light=True)


    # 6. GNOME/GTK gsettings color-scheme
    set_gsettings_theme("prefer-dark", "Adwaita-dark", "Papirus-Dark")
    apply_nvim_theme(is_light=False)


def apply_neobrutalism_light(pal: dict) -> None:
    ar, ag, ab = pal["accentRgb"]
    br, bg, bb = pal["bgRgb"]
    cr, cg, cb = pal["bgCardRgb"]
    wr, wg, wb = pal["bgWarmRgb"]
    fr, fg, fb = pal.get("fgRgb", [0, 0, 0])
    mr, mg, mb = pal.get("fgMutedRgb", [40, 40, 40])
    accent = pal["accent"]
    accent_dark = pal["accentDark"]
    bg_hex = pal["bgHex"]
    bg_card_hex = pal["bgCardHex"]
    bg_warm_hex = pal["bgWarmHex"]
    fg_hex = pal.get("fgHex", "#000000")
    fg_muted_hex = pal.get("fgMutedHex", "#282828")
    wall = pal["wallpaper"]

    sel_luma = 0.299 * ar + 0.587 * ag + 0.114 * ab
    sel_fg = fg_hex if sel_luma > 140 else "#f2efe9"

    # 1. Kitty (soft paper, wallpaper-tinted ink, wallpaper accent selection)
    kitty_conf = HOME / ".config/kitty/kitty.conf"
    kitty_conf.parent.mkdir(parents=True, exist_ok=True)
    kitty_conf.write_text(
        "# Neobrutalism (Light) terminal theme (soft paper, wallpaper-synced)\n"
        "background #dfd7c8\n"
        f"foreground {fg_hex}\n"
        "background_opacity 1.0\n"
        "background_blur 0\n\n"
        f"cursor {accent_dark}\n"
        f"cursor_text_color {bg_hex}\n"
        f"selection_background {accent}\n"
        f"selection_foreground {sel_fg}\n"
        f"url_color {accent_dark}\n"
        f"active_tab_background {accent}\n"
        f"active_tab_foreground {sel_fg}\n"
        "inactive_tab_background #d4ccbc\n"
        f"inactive_tab_foreground {fg_muted_hex}\n\n"
        "# High-contrast light-mode ANSI palette + automatic contrast boost for grey/truecolor text\n"
        "text_fg_override_threshold 4.5 ratio\n"
        "dim_opacity 0.82\n"
        f"color0 {fg_hex}\n"
        f"color8 {fg_muted_hex}\n"
        "color1 #c91c1c\n"
        "color9 #dc2626\n"
        "color2 #0e7a2b\n"
        "color10 #15803d\n"
        "color3 #9a6700\n"
        "color11 #b45309\n"
        "color4 #0969da\n"
        "color12 #1d4ed8\n"
        "color5 #7c3aed\n"
        "color13 #6d28d9\n"
        "color6 #0e7490\n"
        "color14 #0891b2\n"
        f"color7 {fg_muted_hex}\n"
        f"color15 {fg_hex}\n\n"
        "window_padding_width 10\n"
        "confirm_os_window_close 0\n"
        "font_family Adwaita Mono\n"
        "font_size 11.0\n",
        encoding="utf-8",
    )

    # 2. KDE / Dolphin / Gwenview / Okular palette
    neo_scheme = HOME / ".local/share/color-schemes/NeobrutalismLight.colors"
    neo_scheme.parent.mkdir(parents=True, exist_ok=True)
    if not neo_scheme.exists() or neo_scheme.stat().st_size == 0:
        neo_scheme.write_text(NEOBRUTALISM_LIGHT_TEMPLATE, encoding="utf-8")
    if neo_scheme.exists():
        txt = neo_scheme.read_text(encoding="utf-8")
        txt = re.sub(r"^DecorationHover=\d+,\d+,\d+", f"DecorationHover={ar},{ag},{ab}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:Selection\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{ar},{ag},{ab}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:Window\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{br},{bg},{bb}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:Window\][\s\S]*?^BackgroundAlternate=)\d+,\d+,\d+", rf"\g<1>{wr},{wg},{wb}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:View\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{cr},{cg},{cb}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:Button\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{cr},{cg},{cb}", txt, flags=re.M)
        txt = re.sub(r"(\[Colors:Tooltip\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{cr},{cg},{cb}", txt, flags=re.M)
        txt = re.sub(r"^activeBackground=\d+,\d+,\d+", f"activeBackground={br},{bg},{bb}", txt, flags=re.M)
        txt = re.sub(r"^inactiveBackground=\d+,\d+,\d+", f"inactiveBackground={wr},{wg},{wb}", txt, flags=re.M)
        txt = re.sub(r"^ForegroundNormal=\d+,\d+,\d+", f"ForegroundNormal={fr},{fg},{fb}", txt, flags=re.M)
        txt = re.sub(r"^ForegroundInactive=\d+,\d+,\d+", f"ForegroundInactive={mr},{mg},{mb}", txt, flags=re.M)
        neo_scheme.write_text(txt, encoding="utf-8")
        update_kdeglobals_from_scheme(neo_scheme, "org.kde.breeze.desktop", "Papirus-Light", use_miracode=True)
    update_dolphinrc_scheme("NeobrutalismLight")
    set_gtk_color_scheme(False)
    set_fontconfig_miracode(True)

    # 3. Dolphin QSS (Neobrutalism Light: 2px solid #000 borders, 0px radius, Noto Sans font)
    qss_file = HOME / ".config/dolphin-frost.qss"
    qss_file.write_text(
        "/* Neobrutalism (Light) pane styling inside Dolphin (wallpaper-synced) */\n"
        f"QMainWindow, QDialog, QWidget {{\n    background-color: {bg_hex};\n    color: {fg_hex};\n    font-family: \"Noto Sans\";\n}}\n\n"
        f"QMainWindow::separator {{\n    background: {bg_hex};\n    width: 6px;\n    height: 6px;\n}}\n\n"
        f"QSplitter::handle {{\n    background: {bg_hex};\n    width: 6px;\n    height: 6px;\n}}\n\n"
        f"QDockWidget {{\n    background-color: {bg_hex};\n    color: {fg_hex};\n    border: none;\n"
        "    titlebar-close-icon: none;\n    titlebar-normal-icon: none;\n}\n\n"
        f"QDockWidget > QWidget {{\n    background-color: {bg_card_hex};\n    color: {fg_hex};\n"
        "    border: 2px solid #000000;\n    border-radius: 0px;\n    margin: 4px 0px 4px 4px;\n}\n\n"
        f"DolphinViewContainer {{\n    background-color: {bg_card_hex};\n    color: {fg_hex};\n"
        "    border: 2px solid #000000;\n    border-radius: 0px;\n    margin: 4px 4px 4px 0px;\n}\n\n"
        f"QListView, QTreeView, QAbstractItemView {{\n    background-color: transparent;\n    color: {fg_hex};\n    border: none;\n"
        f"    selection-background-color: {accent};\n"
        f"    selection-color: {fg_hex};\n    outline: none;\n}}\n\n"
        f"QListView::item, QTreeView::item, QAbstractItemView::item {{\n    color: {fg_hex};\n}}\n\n"
        f"QLabel, QCheckBox, QRadioButton, QStatusBar QLabel {{\n    color: {fg_hex};\n    background: transparent;\n}}\n\n"
        f"QPushButton, QComboBox {{\n    background-color: {bg_card_hex};\n    color: {fg_hex};\n    border: 2px solid #000000;\n    padding: 4px 10px;\n}}\n\n"
        f"QTabBar::tab {{\n    background-color: {bg_warm_hex};\n    color: {fg_hex};\n    border: 2px solid #000000;\n    padding: 5px 12px;\n}}\n\n"
        f"QTabBar::tab:selected {{\n    background-color: {accent};\n    color: {fg_hex};\n}}\n\n"
        f"KUrlNavigator, KUrlNavigatorButton, KUrlNavigatorButtonBase {{\n    color: {fg_hex};\n    background-color: transparent;\n}}\n\n"
        f"QHeaderView::section {{\n    background-color: {bg_warm_hex};\n    color: {fg_hex};\n    border: none;\n    border-bottom: 2px solid #000000;\n    padding: 4px 6px;\n}}\n\n"
        f"QToolBar {{\n    background-color: {bg_hex};\n    color: {fg_hex};\n"
        "    border-bottom: 2px solid #000000;\n    spacing: 4px;\n    padding: 4px 6px;\n}\n\n"
        f"QToolButton {{\n    background-color: transparent;\n    color: {fg_hex};\n    border: none;\n    padding: 4px;\n}}\n\n"
        f"QToolButton:hover {{\n    background-color: {accent};\n}}\n\n"
        f"QLineEdit {{\n    background-color: {bg_card_hex};\n    color: {fg_hex};\n    border: 2px solid #000000;\n    padding: 3px 6px;\n}}\n\n"
        f"QMenu {{\n    background-color: {bg_hex};\n    color: {fg_hex};\n    border: 2px solid #000000;\n    padding: 4px;\n}}\n\n"
        f"QMenu::item {{\n    color: {fg_hex};\n    padding: 5px 16px;\n}}\n\n"
        f"QMenu::item:selected {{\n    background-color: {accent};\n    color: {fg_hex};\n}}\n\n"
        f"QToolTip {{\n    background-color: {bg_card_hex};\n    color: {fg_hex};\n    border: 2px solid #000000;\n}}\n\n"
        f"QStatusBar {{\n    background-color: {bg_hex};\n    border-top: 2px solid #000000;\n    color: {fg_hex};\n}}\n",
        encoding="utf-8",
    )

    # 4. GTK3 & GTK4
    gtk3_dir = HOME / ".config/gtk-3.0"
    gtk3_dir.mkdir(parents=True, exist_ok=True)
    (gtk3_dir / "settings.ini").write_text(
        "[Settings]\n"
        "gtk-application-prefer-dark-theme=0\n"
        "gtk-theme-name=Adwaita\n"
        "gtk-icon-theme-name=Papirus-Light\n"
        "gtk-font-name=Miracode 10\n",
        encoding="utf-8",
    )
    (gtk3_dir / "gtk.css").write_text(
        "/* Neobrutalism (Light) styling for native GTK3 */\n"
        "* {\n    font-family: \"Miracode\";\n}\n\n"
        "menu,\n.context-menu,\npopover.background {\n"
        f"    background-color: {bg_hex};\n    color: {fg_hex};\n"
        "    border: 2px solid #000000;\n    border-radius: 0px;\n}\n\n"
        f"menuitem {{\n    color: {fg_hex};\n    border-radius: 0px;\n}}\n\n"
        "menuitem:hover,\nmodelbutton:hover {\n"
        f"    background-color: {accent};\n    color: {fg_hex};\n}}\n",
        encoding="utf-8",
    )

    gtk4_dir = HOME / ".config/gtk-4.0"
    gtk4_dir.mkdir(parents=True, exist_ok=True)
    (gtk4_dir / "settings.ini").write_text(
        "[Settings]\n"
        "gtk-application-prefer-dark-theme=0\n"
        "gtk-theme-name=Adwaita\n"
        "gtk-icon-theme-name=Papirus-Light\n"
        "gtk-font-name=Miracode 10\n",
        encoding="utf-8",
    )
    (gtk4_dir / "gtk.css").write_text(
        "/* GTK4 Neobrutalism (Light) Colors */\n"
        f"@define-color accent_color {accent};\n"
        f"@define-color accent_fg_color {fg_hex};\n"
        f"@define-color accent_bg_color {accent};\n"
        f"@define-color window_bg_color {bg_hex};\n"
        f"@define-color window_fg_color {fg_hex};\n"
        f"@define-color headerbar_bg_color {bg_hex};\n"
        f"@define-color headerbar_fg_color {fg_hex};\n"
        f"@define-color popover_bg_color {bg_card_hex};\n"
        f"@define-color popover_fg_color {fg_hex};\n"
        f"@define-color view_bg_color {bg_card_hex};\n"
        f"@define-color view_fg_color {fg_hex};\n"
        f"@define-color card_bg_color {bg_card_hex};\n"
        f"@define-color card_fg_color {fg_hex};\n"
        f"@define-color sidebar_bg_color {bg_warm_hex};\n"
        f"@define-color sidebar_fg_color {fg_hex};\n"
        "@define-color sidebar_border_color #000000;\n"
        f"@define-color sidebar_backdrop_color {bg_warm_hex};\n",
        encoding="utf-8",
    )

    # 5. Hyprlock (Soft Paper + Wallpaper Tint, Minimal)
    hyprlock_conf = HOME / ".config/hypr/hyprlock.conf"
    if hyprlock_conf.parent.exists():
        wp_line = wall or "/home/bankai/Pictures/Wallpapers/art-valle-5ymj95.jpg"
        hyprlock_conf.write_text(
            "# Soft Paper + Wallpaper-Tinted Hyprlock Config\n"
            "general {\n"
            "    hide_cursor = true\n"
            "    ignore_empty_input = true\n"
            "    immediate_render = true\n"
            "}\n\n"
            "animations {\n"
            "    enabled = true\n"
            "    bezier = smooth, 0.25, 0.1, 0.25, 1.0\n"
            "    animation = fadeIn, 1, 4, smooth\n"
            "    animation = fadeOut, 1, 4, smooth\n"
            "}\n\n"
            "background {\n"
            "    monitor =\n"
            f"    path = {wp_line}\n"
            "    blur_passes = 3\n"
            "    blur_size = 6\n"
            "    noise = 0.0\n"
            "    contrast = 1.0\n"
            "    brightness = 0.96\n"
            "    vibrancy = 0.22\n"
            "}\n\n"
            "label {\n"
            "    monitor =\n"
            '    text = cmd[update:1000] echo "$(date +"%H:%M")"\n'
            f"    color = rgba({cr}, {cg}, {cb}, 0.98)\n"
            "    font_size = 82\n"
            "    font_family = Miracode\n"
            "    shadow_passes = 2\n"
            "    shadow_size = 4\n"
            "    position = 0, 125\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n\n"
            "label {\n"
            "    monitor =\n"
            '    text = cmd[update:60000] echo "$(date +"%A, %d %B")"\n'
            f"    color = rgba({br}, {bg}, {bb}, 0.92)\n"
            "    font_size = 15\n"
            "    font_family = Miracode\n"
            "    shadow_passes = 2\n"
            "    shadow_size = 3\n"
            "    position = 0, 52\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n\n"
            "input-field {\n"
            "    monitor =\n"
            "    size = 260, 44\n"
            "    outline_thickness = 0\n"
            "    dots_size = 0.24\n"
            "    dots_spacing = 0.28\n"
            "    dots_center = true\n"
            "    outer_color = rgba(0, 0, 0, 0)\n"
            f"    inner_color = rgba({br}, {bg}, {bb}, 0.92)\n"
            f"    font_color = rgb({fr}, {fg}, {fb})\n"
            "    fade_on_empty = false\n"
            f'    placeholder_text = <span foreground="{fg_muted_hex}">Password...</span>\n'
            "    hide_input = false\n"
            "    rounding = 16\n"
            f"    check_color = rgb({ar}, {ag}, {ab})\n"
            "    fail_color = rgb(239, 68, 68)\n"
            "    fail_text = <i>Wrong password ($ATTEMPTS)</i>\n"
            "    capslock_color = rgb(246, 116, 0)\n"
            "    position = 0, -40\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n\n"
            "label {\n"
            "    monitor =\n"
            '    text = cmd[update:5000] playerctl metadata --format "♪ {{title}} · {{artist}}" 2>/dev/null || true\n'
            f"    color = rgba({br}, {bg}, {bb}, 0.85)\n"
            "    font_size = 11\n"
            "    font_family = Miracode\n"
            "    shadow_passes = 1\n"
            "    position = 0, -108\n"
            "    halign = center\n"
            "    valign = center\n"
            "}\n\n"
            "label {\n"
            "    monitor =\n"
            '    text = cmd[update:10000] echo "$(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null)% · $(cat /sys/class/power_supply/BAT0/status 2>/dev/null)"\n'
            f"    color = rgba({br}, {bg}, {bb}, 0.85)\n"
            "    font_size = 11\n"
            "    font_family = Miracode\n"
            "    shadow_passes = 1\n"
            "    position = -22, 18\n"
            "    halign = right\n"
            "    valign = bottom\n"
            "}\n",
            encoding="utf-8",
        )

    # 6. Zen Browser
    apply_zen_theme(True, accent, bg_hex, bg_card_hex, bg_warm_hex, fg_hex=fg_hex)

    # 6. GNOME/GTK gsettings color-scheme
    set_gsettings_theme("prefer-light", "Adwaita", "Papirus-Light")
    apply_nvim_theme(is_light=True, fg_hex=fg_hex)


def set_gsettings_theme(color_scheme: str, gtk_theme: str, icon_theme: str) -> None:
    for key, val in (
        ("color-scheme", color_scheme),
        ("gtk-theme", gtk_theme),
        ("icon-theme", icon_theme),
    ):
        try:
            subprocess.run(
                ["gsettings", "set", "org.gnome.desktop.interface", key, val],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass


def reload_hyprland() -> None:
    try:
        subprocess.run(["hyprctl", "reload"], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def main() -> int:
    args = sys.argv[1:]
    apply_flag = "--apply" in args
    reload_flag = "--reload-hypr" in args

    requested_theme = None
    paths: list[pathlib.Path] = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--theme" and i + 1 < len(args):
            requested_theme = args[i + 1].strip()
            i += 2
            continue
        if not a.startswith("--"):
            paths.append(pathlib.Path(a))
        i += 1

    if requested_theme in VALID_THEMES:
        write_active_theme(requested_theme)
        theme = requested_theme
        reload_flag = True
    else:
        theme = read_active_theme()

    wp = paths[0] if paths else read_active_wallpaper()
    if theme == "neobrutalism-light":
        pal = neobrutalism_light_palette(wp)
        if apply_flag or requested_theme:
            apply_neobrutalism_light(pal)
    else:
        pal = extract_dark_frost_palette(wp)
        if apply_flag or requested_theme:
            apply_dark_frost(pal)

    palette_cache = HOME / ".cache/quickshell_palette.json"
    palette_cache.parent.mkdir(parents=True, exist_ok=True)
    palette_cache.write_text(json.dumps(pal) + "\n", encoding="utf-8")

    if apply_flag or requested_theme:
        try:
            subprocess.run(["pkill", "-USR1", "kitty"], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
        reload_flag = True

    if reload_flag:
        reload_hyprland()

    print(json.dumps(pal))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
