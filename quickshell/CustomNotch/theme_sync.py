#!/usr/bin/env python3
"""Extract dominant accent and dark frosted tint from the active Quickshell wallpaper."""

import colorsys
import json
import pathlib
import re
import sys
from PIL import Image

HOME = pathlib.Path.home()
WALLPAPER_QML = HOME / ".config/quickshell/wallpaper/shell.qml"


def read_active_wallpaper() -> pathlib.Path | None:
    if not WALLPAPER_QML.exists():
        return None
    text = WALLPAPER_QML.read_text(encoding="utf-8", errors="replace")
    m = re.search(r'source\s*:\s*["\'](?:file://)?([^"\']+)["\']', text)
    if not m:
        return None
    p = pathlib.Path(m.group(1).strip())
    return p if p.exists() else None


def extract_palette(img_path: pathlib.Path) -> dict:
    with Image.open(img_path) as im:
        rgb_im = im.convert("RGB").resize((72, 72), Image.Resampling.BILINEAR)
        pixels = list(rgb_im.get_flattened_data() if hasattr(rgb_im, "get_flattened_data") else rgb_im.getdata())

    bins: dict[int, list[float]] = {}
    for r, g, b in pixels:
        h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
        # Skip near-black, blown-out white, and very desaturated grays when finding hue
        if v < 0.08 or v > 0.96 or s < 0.14:
            continue
        bucket = int(h * 36) % 36
        score = (s ** 1.35) * (0.4 + 0.6 * v)
        if bucket not in bins:
            bins[bucket] = [0.0, 0.0, 0.0, 0.0]
        bins[bucket][0] += score
        bins[bucket][1] += h * score
        bins[bucket][2] += s * score
        bins[bucket][3] += v * score

    if bins:
        best = max(bins.values(), key=lambda x: x[0])
        total = best[0]
        hue = best[1] / total
        sat = best[2] / total
        # Normalize to a crisp, readable frosted-UI accent (never neon-harsh, never muddy)
        acc_s = max(0.36, min(0.62, sat * 0.85))
        acc_v = 0.78
        bg_s = max(0.18, min(0.45, sat * 0.65))
    else:
        # Monochrome wallpaper fallback: cool slate-silver
        hue = 0.44
        acc_s = 0.14
        acc_v = 0.82
        bg_s = 0.08

    ar, ag, ab = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, acc_s, acc_v)]
    dr, dg, db = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, min(0.68, acc_s + 0.12), 0.36)]
    br, bg, bb = [int(round(c * 255)) for c in colorsys.hsv_to_rgb(hue, bg_s, 0.045)]

    return {
        "wallpaper": str(img_path),
        "accent": f"#{ar:02x}{ag:02x}{ab:02x}",
        "accentDark": f"#{dr:02x}{dg:02x}{db:02x}",
        "bgHex": f"#{br:02x}{bg:02x}{bb:02x}",
        "accentRgb": [ar, ag, ab],
        "accentDarkRgb": [dr, dg, db],
        "bgRgb": [br, bg, bb],
    }


def apply_system_files(pal: dict) -> None:
    ar, ag, ab = pal["accentRgb"]
    dr, dg, db = pal["accentDarkRgb"]
    br, bg, bb = pal["bgRgb"]
    accent = pal["accent"]
    accent_dark = pal["accentDark"]
    bg_hex = pal["bgHex"]
    wall = pal["wallpaper"]

    # 1. Kitty
    kitty_conf = HOME / ".config/kitty/kitty.conf"
    if kitty_conf.exists():
        txt = kitty_conf.read_text(encoding="utf-8")
        txt = re.sub(r"^background\s+#[0-9a-fA-F]{6}", f"background {bg_hex}", txt, flags=re.M)
        txt = re.sub(r"^cursor\s+#[0-9a-fA-F]{6}", f"cursor {accent}", txt, flags=re.M)
        txt = re.sub(r"^selection_background\s+#[0-9a-fA-F]{6}", f"selection_background {accent_dark}", txt, flags=re.M)
        kitty_conf.write_text(txt, encoding="utf-8")

    # 2. KDE / Dolphin / Gwenview / Okular palette
    for kde_file in [HOME / ".local/share/color-schemes/ColdDarkGreen.colors", HOME / ".config/kdeglobals"]:
        if kde_file.exists():
            txt = kde_file.read_text(encoding="utf-8")
            for key in ("DecorationFocus", "DecorationHover", "ForegroundActive", "ForegroundLink", "ForegroundPositive"):
                txt = re.sub(rf"^{key}=\d+,\d+,\d+", f"{key}={ar},{ag},{ab}", txt, flags=re.M)
            txt = re.sub(r"(\[Colors:Selection\][\s\S]*?^BackgroundNormal=)\d+,\d+,\d+", rf"\g<1>{dr},{dg},{db}", txt, flags=re.M)
            kde_file.write_text(txt, encoding="utf-8")

    # 3. Dolphin QSS selection highlight
    qss_file = HOME / ".config/dolphin-frost.qss"
    if qss_file.exists():
        txt = qss_file.read_text(encoding="utf-8")
        txt = re.sub(
            r"selection-background-color:\s*rgba\([^)]+\);",
            f"selection-background-color: rgba({ar}, {ag}, {ab}, 56);",
            txt,
        )
        qss_file.write_text(txt, encoding="utf-8")

    # 4. GTK3 menu hover
    gtk_css = HOME / ".config/gtk-3.0/gtk.css"
    if gtk_css.exists():
        txt = gtk_css.read_text(encoding="utf-8")
        txt = re.sub(
            r"(menuitem:hover,\s*modelbutton:hover\s*\{\s*background-color:\s*)#[0-9a-fA-F]{6}",
            rf"\g<1>{accent_dark}",
            txt,
        )
        gtk_css.write_text(txt, encoding="utf-8")

    # 5. Hyprlock wallpaper & accent
    hyprlock_conf = HOME / ".config/hypr/hyprlock.conf"
    if hyprlock_conf.exists():
        txt = hyprlock_conf.read_text(encoding="utf-8")
        txt = re.sub(r"^(\s*path\s*=\s*).*$", rf"\g<1>{wall}", txt, flags=re.M)
        txt = re.sub(r"(color\s*=\s*rgba\()\d+,\s*\d+,\s*\d+(,\s*0\.90\))", rf"\g<1>{ar}, {ag}, {ab}\g<2>", txt)
        txt = re.sub(r"check_color\s*=\s*rgb\([^)]+\)", f"check_color = rgb({ar}, {ag}, {ab})", txt)
        hyprlock_conf.write_text(txt, encoding="utf-8")


def main() -> int:
    args = sys.argv[1:]
    apply_flag = "--apply" in args
    paths = [pathlib.Path(a) for a in args if not a.startswith("--")]
    wp = paths[0] if paths else read_active_wallpaper()
    if not wp or not wp.exists():
        print(json.dumps({"accent": "#74c69d", "accentRgb": [116, 198, 157], "bgRgb": [6, 10, 9]}))
        return 0
    pal = extract_palette(wp)
    if apply_flag:
        apply_system_files(pal)
    print(json.dumps(pal))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
