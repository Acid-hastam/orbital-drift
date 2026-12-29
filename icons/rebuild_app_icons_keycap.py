#!/usr/bin/env python3
"""Rebuild all Omarchy app icons in Style C: Keycap Badge (20x20 harmonized pixel sprite inside 30x30 mechanical keycap)."""

import argparse
import importlib.machinery
import importlib.util
import io
import shutil
import subprocess
import sys
import time
from collections import deque
from pathlib import Path
from PIL import Image, ImageDraw

HOME = Path.home()
DEFAULT_PIXELIZE = HOME / ".local/bin/pixelize-icon"
STATE_ICONS = HOME / ".local/state/omarchy/current/icons"
ICONS_REVISION = HOME / ".local/state/omarchy/current/icons.revision"


def load_pixelize_module(path: Path):
    """Load the external `pixelize-icon` helper script (not bundled in this repo)."""
    if not path.is_file():
        raise SystemExit(
            f"Missing required external helper: {path}\n"
            "Pass --pixelize-icon /path/to/pixelize-icon or install it at ~/.local/bin/pixelize-icon."
        )
    spec = importlib.util.spec_from_loader(
        "pixelize_icon",
        importlib.machinery.SourceFileLoader("pixelize_icon", str(path)),
    )
    pi = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pi)
    return pi

ORB_PAL = [
    (6,8,18),(15,18,38),(26,31,61),(40,48,92),(72,81,130),(111,123,168),(158,170,210),(223,230,250),(250,247,235),
    (224,108,117),(250,148,156),(168,59,70),
    (224,132,86),(245,168,95),(179,85,45),
    (240,190,103),(255,213,128),(189,140,62),
    (111,214,167),(50,194,122),(29,122,77),
    (92,225,230),(133,242,247),(44,127,153),(23,60,87),
    (102,192,244),(59,134,184),(31,79,115),
    (125,142,247),(78,92,184),
    (179,140,217),(157,112,212),(90,54,138),
]

# Explicit curated accent colors matching Firefox pin keycaps + iconic brand hues
ACCENT_OVERRIDES = {
    "firefox": "#e08456",
    "steam": "#66c0f4",
    "discord": "#7d8ef7",
    "org.telegram.desktop": "#5ce1e6",
    "antigravity": "#f0be67",
    "omarchy-agent-agy": "#b38cd9",
    "omarchy-agent": "#6fd6a7",
    "com.obsproject.Studio": "#91a0c9",
    "spotify-client": "#32c27a",
    "spotify-terminal": "#5ce1e6",
    "steam_icon_1422450": "#f0be67",
    "deadlock-modmanager": "#f0be67",
    "teamspeak3": "#5ce1e6",
    "pengvin": "#e06c75",
    "Alacritty": "#e08456",
    "kitty": "#f0be67",
    "utilities-terminal": "#5ce1e6",
    "chromium": "#6cb4f5",
    "cliamp": "#6cb4f5",
    "btop": "#e06c75",
    "nvim": "#6fd6a7",
    "localsend": "#5ce1e6",
    "motrix": "#7d8ef7",
    "mpv": "#9d70d4",
    "whatsapp": "#32c27a",
    "zoom": "#66c0f4",
    "folio": "#6cb4f5",
    "plain": "#7d8ef7",
    "signed": "#b38cd9",
    "hype": "#b38cd9",
    "omacut": "#b38cd9",
    "omasnap": "#66c0f4",
    "omaview": "#66c0f4",
    "monologue": "#6cb4f5",
    "org.gnome.DiskUtility": "#91a0c9",
    "org.gnome.Papers": "#e06c75",
    "org.openrgb.OpenRGB": "#5ce1e6",
    "packetraft": "#5ce1e6",
    "fcitx": "#f0be67",
    "disktree": "#6fd6a7",
    "gpu-screen-recorder": "#6fd6a7",
    "CMakeSetup": "#e06c75",
    "orbital-icon-maker": "#f0be67",
    "applications-system": "#f0be67",
    "qv4l2": "#5ce1e6",
    "qvidcap": "#e06c75",
}


def dist(a, b):
    dr, dg, db = a[0] - b[0], a[1] - b[1], a[2] - b[2]
    return 2 * dr * dr + 4 * dg * dg + 3 * db * db


def blend_orb(rgb, s=0.58):
    p = min(ORB_PAL, key=lambda c: dist(rgb, c))
    return tuple(int(round(rgb[i] * (1 - s) + p[i] * s)) for i in range(3))


def load_rgba(src: Path, raster: int = 256) -> Image.Image:
    if src.suffix.lower() == ".svg":
        proc = subprocess.run(
            ["rsvg-convert", "-w", str(raster), "-h", str(raster), "--keep-aspect-ratio", str(src)],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=15,
        )
        return Image.open(io.BytesIO(proc.stdout)).convert("RGBA")
    with Image.open(src) as im:
        return im.convert("RGBA")


def strip_white_rounded_bg(img: Image.Image) -> Image.Image:
    """Remove solid white card background (used specifically for antigravity.png)."""
    w, h = img.size
    im = img.copy()
    px = im.load()
    vis = set()
    q = deque()
    for x, y in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1), (w // 2, 0), (w // 2, h - 1), (0, h // 2), (w - 1, h // 2)]:
        q.append((x, y))
    while q:
        x, y = q.popleft()
        if (x, y) in vis or not (0 <= x < w and 0 <= y < h):
            continue
        vis.add((x, y))
        r, g, b, a = px[x, y]
        if a < 30 or (r > 232 and g > 232 and b > 232):
            px[x, y] = (0, 0, 0, 0)
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                q.append((x + dx, y + dy))
    return im


def trim_square(img: Image.Image) -> Image.Image:
    bbox = img.getchannel("A").point(lambda a: 255 if a > 20 else 0).getbbox()
    if bbox:
        img = img.crop(bbox)
    w, h = img.size
    side = max(w, h)
    c = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    c.paste(img, ((side - w) // 2, (side - h) // 2), img)
    return c


def pixelize_20(img: Image.Image, orb_s=0.58, poster=10) -> Image.Image:
    grid, pad = 20, 1
    inner = grid - pad * 2
    sq = trim_square(img)
    side = sq.width
    px = sq.load()
    out = Image.new("RGBA", (grid, grid), (0, 0, 0, 0))
    op = out.load()
    for gy in range(inner):
        iy0 = int((gy / inner) * side)
        iy1 = min(side, int(-(-(((gy + 1) / inner) * side) // 1)))
        for gx in range(inner):
            ix0 = int((gx / inner) * side)
            ix1 = min(side, int(-(-(((gx + 1) / inner) * side) // 1)))
            ra = ga = ba = asum = 0.0
            cnt = 0
            for y in range(iy0, iy1):
                for x in range(ix0, ix1):
                    r, g, b, a = px[x, y]
                    af = a / 255.0
                    ra += r * af
                    ga += g * af
                    ba += b * af
                    asum += af
                    cnt += 1
            if cnt == 0 or (asum / cnt) < 0.36 or asum == 0:
                continue
            r, g, b = [(v - 128) * 1.10 + 128 for v in (ra / asum, ga / asum, ba / asum)]
            gr = 0.299 * r + 0.587 * g + 0.114 * b
            rgb = tuple(max(0, min(255, int(round(gr + (v - gr) * 1.18)))) for v in (r, g, b))
            if orb_s > 0:
                rgb = blend_orb(rgb, orb_s)
            if poster:
                step = 255 / (poster - 1)
                rgb = tuple(min(255, int(round(round(v / step) * step))) for v in rgb)
            op[gx + pad, gy + pad] = (*rgb, 255)
    return out


def wrap_keycap(sprite: Image.Image, acc_hex: str) -> Image.Image:
    ar, ag, ab = int(acc_hex[1:3], 16), int(acc_hex[3:5], 16), int(acc_hex[5:7], 16)
    edge = (int(ar * 0.48), int(ag * 0.48), int(ab * 0.48), 255)
    card = Image.new("RGBA", (30, 30), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    # Outer keycap silhouette matching Firefox Style C Mechanical Keycaps
    d.rectangle([1, 1, 28, 28], fill=(20, 25, 51, 255), outline=(40, 48, 92, 255))
    # Subtle inner top bevel highlight
    d.line([(2, 2), (27, 2)], fill=(70, 82, 130, 255))
    # Colored 3D bottom keycap edge
    d.rectangle([1, 26, 28, 28], fill=edge)
    # Hard pixel drop shadow
    d.rectangle([2, 29, 27, 29], fill=(6, 8, 18, 255))
    # Centered 20x20 sprite
    s = sprite.resize((20, 20), Image.NEAREST)
    card.alpha_composite(s, (5, 4))
    return card


def img_to_svg(img: Image.Image) -> str:
    w, h = img.size
    px = img.load()
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="128" height="128" shape-rendering="crispEdges">'
    ]
    for y in range(h):
        x = 0
        while x < w:
            r, g, b, a = px[x, y]
            if a < 128:
                x += 1
                continue
            col = f"#{r:02x}{g:02x}{b:02x}"
            x2 = x + 1
            while x2 < w:
                nr, ng, nb, na = px[x2, y]
                if na < 128 or (nr, ng, nb) != (r, g, b):
                    break
                x2 += 1
            parts.append(f'<rect x="{x}" y="{y}" width="{x2 - x}" height="1" fill="{col}"/>')
            x = x2
    parts.append("</svg>\n")
    return "\n".join(parts)


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pixelize-icon", type=Path, default=DEFAULT_PIXELIZE, help="Path to external pixelize-icon script")
    parser.add_argument("--state-icons", type=Path, default=STATE_ICONS, help="Omarchy current icons directory")
    parser.add_argument("--backup-hand16", type=Path, default=Path("icons-hand16-bak"), help="Optional backup dir for hand-crafted SVGs")
    parser.add_argument("--out-dir", type=Path, default=Path("orbital-keycap-out"), help="Output directory for generated SVGs")
    parser.add_argument("--sheet", type=Path, default=Path("orbital_app_icons_keycap_sheet.png"), help="Output contact sheet PNG path")
    parser.add_argument("--install", action="store_true", help="Copy built icons into --state-icons and bump icons.revision")
    return parser.parse_args()


def main():
    args = parse_args()
    pi = load_pixelize_module(args.pixelize_icon)
    state_icons = args.state_icons
    backup_hand16 = args.backup_hand16
    out_dir = args.out_dir
    sheet_path = args.sheet

    out_dir.mkdir(parents=True, exist_ok=True)
    names = sorted(p.stem for p in state_icons.glob("*.svg"))
    built = {}

    for name in names:
        if name == "icon":
            continue
        acc = ACCENT_OVERRIDES.get(name, "#5ce1e6")
        if name in {"applications-system", "utilities-terminal", "orbital-icon-maker", "qv4l2", "qvidcap"}:
            # Wrap our crisp hand-crafted custom sprite inside the exact same Style C keycap!
            src = (backup_hand16 / f"{name}.svg") if (backup_hand16 / f"{name}.svg").exists() else (state_icons / f"{name}.svg")
            im = load_rgba(src, raster=160)
            spr = pixelize_20(im, orb_s=0.45, poster=12)
        else:
            src = pi.find_icon_file(name)
            if not src:
                continue
            im = load_rgba(src, raster=256)
            if name == "antigravity":
                im = strip_white_rounded_bg(im)
            spr = pixelize_20(im, orb_s=0.58, poster=10)
            if name == "spotify-terminal":
                d = ImageDraw.Draw(spr)
                d.rectangle([10, 10, 18, 18], fill=(10, 12, 26, 255), outline=(92, 225, 230, 255))
                d.line([(12, 12), (14, 14), (12, 16)], fill=(240, 190, 103, 255))
                d.rectangle([15, 15, 16, 16], fill=(92, 225, 230, 255))

        keycap = wrap_keycap(spr, acc)
        (out_dir / f"{name}.svg").write_text(img_to_svg(keycap), encoding="utf-8")
        built[name] = keycap

    # Contact sheet
    all_names = list(built.keys())
    cols = 8
    cell_w, cell_h = 104, 102
    rows_n = (len(all_names) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cell_w + 24, rows_n * cell_h + 24), (6, 8, 18, 255))
    draw = ImageDraw.Draw(sheet)
    for idx, name in enumerate(all_names):
        r, c = divmod(idx, cols)
        ox = 12 + c * cell_w + 16
        oy = 12 + r * cell_h + 10
        sheet.alpha_composite(built[name].resize((68, 68), Image.NEAREST), (ox, oy))
        short = name.replace("org.gnome.", "").replace("org.telegram.", "tg.").replace("org.openrgb.", "").replace("com.obsproject.", "")
        if len(short) > 12:
            short = short[:11] + "…"
        draw.text((ox + 2, oy + 72), short, fill=(223, 230, 250, 255))

    sheet.save(sheet_path)
    print(f"BUILT {len(built)} Style C Keycap icons -> {sheet_path}")

    if args.install:
        for name in built:
            shutil.copy2(out_dir / f"{name}.svg", state_icons / f"{name}.svg")
        rev = str(int(time.time() * 1_000_000))
        ICONS_REVISION.write_text(f"{rev}\t{rev}\n", encoding="utf-8")
        print(f"INSTALLED {len(built)} icons, bumped icons.revision={rev}")


if __name__ == "__main__":
    main()
