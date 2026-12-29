#!/usr/bin/env bash
# ==============================================================================
#  Orbital Drift (Night Voyage) Previewer for lf (v3)
#  - 2x2 Quadrant truecolor pixel renderer for Alacritty (NO sixel leak!)
#    Uses all 15 block elements (▀▄█▌▐▖▗▘▙▚▛▜▝▟) for razor-sharp diagonals & text
#  - Native Sixel previews in foot / kitty / ghostty
#  - Smart video frame picker (samples 15%/35%/55% and avoids dark fade frames)
#  - Full Night Voyage telemetry cards for images, videos, audio, PDFs, archives, code
# ==============================================================================

file="$1"
w="${2:-60}"
h="${3:-30}"

[ -e "$file" ] || exit 0

CACHE_DIR="${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/lf"
mkdir -p "$CACHE_DIR"

# Detect terminal sixel support safely (Alacritty sets TERM=xterm-256color!)
use_sixel=0
if [ -n "${ALACRITTY_WINDOW_ID:-}${ALACRITTY_SOCKET:-}${ALACRITTY_LOG:-}" ] || [ "${TERM_PROGRAM:-}" = "Alacritty" ]; then
    use_sixel=0
else
    case "${TERM:-}" in
        foot*|xterm-kitty*|xterm-ghostty*|wezterm*|mlterm*|yaft*) use_sixel=1 ;;
        alacritty*|linux|dumb) use_sixel=0 ;;
    esac
fi

stat_sig=$(stat -c '%d:%i:%s:%Y' -- "$file" 2>/dev/null || printf '%s' "$file")
cache_key=$(printf 'od_v3|%s|%s|%sx%s|%s' "$file" "$stat_sig" "$w" "$h" "$use_sixel" | sha256sum | cut -d' ' -f1)
cache_file="$CACHE_DIR/$cache_key"

# Night Voyage ANSI palette
ESC=$'\033'
GOLD="${ESC}[38;2;240;190;103;1m"
AMBER="${ESC}[38;2;255;213;128m"
CYAN="${ESC}[38;2;92;225;230;1m"
MINT="${ESC}[38;2;111;214;167;1m"
VIOLET="${ESC}[38;2;179;140;217;1m"
BLUE="${ESC}[38;2;108;180;245m"
FG="${ESC}[38;2;223;230;250m"
SUB="${ESC}[38;2;145;160;201m"
DIM="${ESC}[38;2;111;123;168m"
SLATE="${ESC}[38;2;40;48;92m"
R="${ESC}[0m"

draw_rule() {
    local n="$w"
    [ "$n" -lt 10 ] && n=10
    printf '%s' "$SLATE"
    printf '─%.0s' $(seq 1 "$n")
    printf '%s\n' "$R"
}

draw_header() {
    local color="$1"
    local badge="$2"
    local tag="$3"
    local bg="$4"
    printf '%s%s %s %s %s%s%s\n' "$bg" "${ESC}[38;2;15;18;38;1m" "$badge" "$R" "$color" "$tag" "$R"
    draw_rule
}

human_size() {
    local b="${1:-0}"
    awk -v b="$b" 'BEGIN {
        split("B KiB MiB GiB TiB", u, " ");
        i=1;
        while (b >= 1024 && i < 5) { b/=1024; i++ }
        if (i==1) printf "%d %s", b, u[i]; else printf "%.1f %s", b, u[i]
    }'
}

fmt_duration() {
    awk -v s="${1:-0}" 'BEGIN {
        if (s < 0) s = 0;
        sec = int(s + 0.5);
        hh = int(sec / 3600);
        mm = int((sec % 3600) / 60);
        ss = sec % 60;
        if (hh > 0) printf "%d:%02d:%02d", hh, mm, ss;
        else printf "%02d:%02d", mm, ss;
    }'
}

px_w=$(( (w > 2 ? w - 2 : w) * 8 ))
px_h=$(( (h > 8 ? h - 6 : h) * 16 ))

render_image_body() {
    local img="$1"
    local reserve_rows="${2:-6}"
    local img_rows=$(( h - reserve_rows ))
    [ "$img_rows" -lt 6 ] && img_rows=6

    local body_cache="${cache_file}_q_${img_rows}"
    if [ -f "$body_cache" ]; then
        cat "$body_cache"
        return 0
    fi

    if [ "$use_sixel" -eq 1 ]; then
        if magick "$img[0]" -auto-orient -background '#0f1226' -flatten -thumbnail "${px_w}x${px_h}>" -colors 256 sixel:- > "$body_cache.tmp" 2>/dev/null && [ -s "$body_cache.tmp" ]; then
            mv -f "$body_cache.tmp" "$body_cache"
            cat "$body_cache"
            return 0
        fi
        rm -f "$body_cache.tmp"
    fi

    # 2x2 Quadrant truecolor renderer (doubles horizontal detail vs half-block!)
    python3 - "$img" "$w" "$img_rows" << 'PY' > "$body_cache.tmp" 2>/dev/null
import io, subprocess, sys
from PIL import Image, ImageOps

img_path = sys.argv[1]
pane_w = max(12, int(sys.argv[2]))
max_rows = max(6, int(sys.argv[3]))

# Target dimensions in subpixels: 2 subpixels per char width, 2 per char height.
# Terminess 12pt cell is 8x16px (ratio 1:2), so physical image size for (cw, ch) cells
# is (cw * 8, ch * 16). We preserve exact aspect ratio in physical pixels!
max_cw = max(12, pane_w - 2)
max_ch = max_rows
max_px_w = max_cw * 8
max_px_h = max_ch * 16

def load_rgb(path):
    try:
        im = Image.open(path)
        im = ImageOps.exif_transpose(im)
        if im.mode in ("RGBA", "LA", "P"):
            im = im.convert("RGBA")
            bg = Image.new("RGBA", im.size, (15, 18, 38, 255))
            im = Image.alpha_composite(bg, im).convert("RGB")
        else:
            im = im.convert("RGB")
        return im
    except Exception:
        proc = subprocess.run(
            ["magick", f"{path}[0]", "-auto-orient", "-background", "#0f1226",
             "-flatten", "-thumbnail", f"{max_cw*2}x{max_ch*2}>", "-depth", "8", "ppm:-"],
            capture_output=True
        )
        if proc.returncode != 0 or not proc.stdout:
            return None
        return Image.open(io.BytesIO(proc.stdout)).convert("RGB")

im = load_rgb(img_path)
if im is None:
    sys.exit(1)

orig_w, orig_h = im.size
if orig_w < 1 or orig_h < 1:
    sys.exit(1)

# Fit inside max_px_w x max_px_h preserving aspect ratio, then resize to 2x2 subpixel grid
scale = min(max_px_w / orig_w, max_px_h / orig_h)
cw = max(1, min(max_cw, round((orig_w * scale) / 8)))
ch = max(1, min(max_ch, round((orig_h * scale) / 16)))

im = im.resize((cw * 2, ch * 2), Image.Resampling.LANCZOS)
px = im.load()

# 4-bit quadrant masks (bits: TL=1, TR=2, BL=4, BR=8)
QUAD_CHARS = {
    0:  " ",
    1:  "▘",
    2:  "▝",
    3:  "▀",
    4:  "▖",
    5:  "▌",
    6:  "▞",
    7:  "▛",
    8:  "▗",
    9:  "▚",
    10: "▐",
    11: "▜",
    12: "▄",
    13: "▙",
    14: "▟",
    15: "█",
}

# Only need to evaluate the 7 unique partitions (mask and ~mask are symmetric)
PARTITIONS = (
    (3,  (0, 1), (2, 3)),  # top vs bottom  (▀)
    (5,  (0, 2), (1, 3)),  # left vs right  (▌)
    (6,  (1, 2), (0, 3)),  # diagonal       (▞)
    (1,  (0,),   (1, 2, 3)),  # TL vs rest  (▘)
    (2,  (1,),   (0, 2, 3)),  # TR vs rest  (▝)
    (4,  (2,),   (0, 1, 3)),  # BL vs rest  (▖)
    (8,  (3,),   (0, 1, 2)),  # BR vs rest  (▗)
)

def pick_cell(c0, c1, c2, c3):
    cols = (c0, c1, c2, c3)
    if c0 == c1 == c2 == c3:
        return "█", c0, None

    # Fast SSE check: try all 7 2-color partitions, pick lowest squared error
    best_err = 10**18
    best_mask = 3
    best_fg = c0
    best_bg = c2
    for mask, a_idx, b_idx in PARTITIONS:
        na = len(a_idx)
        nb = len(b_idx)
        ar = sum(cols[i][0] for i in a_idx) // na
        ag = sum(cols[i][1] for i in a_idx) // na
        ab = sum(cols[i][2] for i in a_idx) // na
        br = sum(cols[i][0] for i in b_idx) // nb
        bg = sum(cols[i][1] for i in b_idx) // nb
        bb = sum(cols[i][2] for i in b_idx) // nb
        err = 0
        for i in a_idx:
            dr = cols[i][0] - ar; dg = cols[i][1] - ag; db = cols[i][2] - ab
            err += dr*dr + dg*dg + db*db
        for i in b_idx:
            dr = cols[i][0] - br; dg = cols[i][1] - bg; db = cols[i][2] - bb
            err += dr*dr + dg*dg + db*db
        if err < best_err:
            best_err = err
            best_mask = mask
            best_fg = (ar, ag, ab)
            best_bg = (br, bg, bb)
            if err == 0:
                break
    return QUAD_CHARS[best_mask], best_fg, best_bg

pad_left = max(0, (pane_w - cw) // 2)
pad_str = " " * pad_left

lines = []
for y in range(ch):
    y0, y1 = y * 2, y * 2 + 1
    row = [pad_str]
    prev_fg = None
    prev_bg = None
    for x in range(cw):
        x0, x1 = x * 2, x * 2 + 1
        ch_glyph, fg, bg = pick_cell(px[x0, y0], px[x1, y0], px[x0, y1], px[x1, y1])
        if bg is None:
            if prev_fg != fg or prev_bg is not None:
                row.append(f"\033[38;2;{fg[0]};{fg[1]};{fg[2]}m\033[49m")
                prev_fg, prev_bg = fg, None
        else:
            if fg != prev_fg or bg != prev_bg:
                row.append(f"\033[38;2;{fg[0]};{fg[1]};{fg[2]};48;2;{bg[0]};{bg[1]};{bg[2]}m")
                prev_fg, prev_bg = fg, bg
        row.append(ch_glyph)
    row.append("\033[0m")
    lines.append("".join(row))

sys.stdout.write("\n".join(lines) + "\n")
PY
    if [ -s "$body_cache.tmp" ]; then
        mv -f "$body_cache.tmp" "$body_cache"
        cat "$body_cache"
        return 0
    fi
    rm -f "$body_cache.tmp"
    return 1
}

render_image_card() {
    local img="$1"
    local size_b ext info iw ih fmt aspect
    size_b=$(stat -c '%s' -- "$img" 2>/dev/null || echo 0)
    ext=$(printf '%s' "${img##*.}" | tr '[:lower:]' '[:upper:]')
    draw_header "$CYAN" "◆ IMAGE" "$ext" "${ESC}[48;2;92;225;230m"
    if ! render_image_body "$img" 6; then
        printf '  %sNo preview available%s\n' "$DIM" "$R"
    fi
    draw_rule
    info=$(magick identify -format '%w %h %m %[colorspace] %z' -- "${img}[0]" 2>/dev/null || true)
    if [ -n "$info" ]; then
        read -r iw ih fmt cspace depth <<< "$info"
        aspect=$(awk -v a="$iw" -v b="$ih" 'BEGIN { if (b>0) printf "%.2f:1", a/b; else print "-" }')
        printf '  %sRES%s  %s%sx%s%s   %sRATIO%s %s%s%s   %sSIZE%s %s%s%s\n' \
            "$DIM" "$R" "$FG" "$iw" "$ih" "$R" \
            "$DIM" "$R" "$SUB" "$aspect" "$R" \
            "$DIM" "$R" "$AMBER" "$(human_size "$size_b")" "$R"
        printf '  %sFMT%s  %s%s (%s, %s-bit)%s\n' \
            "$DIM" "$R" "$CYAN" "$fmt" "$cspace" "$depth" "$R"
    else
        printf '  %sSIZE%s %s%s%s   %sTYPE%s %s%s%s\n' \
            "$DIM" "$R" "$AMBER" "$(human_size "$size_b")" "$R" \
            "$DIM" "$R" "$SUB" "$(file -b -- "$img")" "$R"
    fi
}

pick_best_video_frame() {
    local vid="$1" dur="$2" out_png="$3"
    [ -s "$out_png" ] && return 0
    python3 - "$vid" "$dur" "$out_png" << 'PY' 2>/dev/null || true
import os, subprocess, sys, tempfile
from PIL import Image, ImageStat

vid, dur_s, out_png = sys.argv[1], float(sys.argv[2] or 0), sys.argv[3]
candidates = [0.20, 0.42, 0.65] if dur_s >= 4.0 else [0.5]
best_score = -1.0
best_path = None
tmp_files = []

for frac in candidates:
    t = max(0.0, min(dur_s * frac, max(0.0, dur_s - 0.5))) if dur_s > 0 else 0.0
    tf = tempfile.NamedTemporaryFile(suffix=".png", delete=False)
    tf.close()
    tmp_files.append(tf.name)
    r = subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-ss", f"{t:.2f}",
         "-i", vid, "-frames:v", "1", "-vf", "scale='min(720,iw)':-2", "-y", tf.name],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=8
    )
    if r.returncode != 0 or not os.path.exists(tf.name) or os.path.getsize(tf.name) == 0:
        continue
    try:
        im = Image.open(tf.name).convert("RGB").resize((64, 36))
        gray = im.convert("L")
        mean = ImageStat.Stat(gray).mean[0]
        std = ImageStat.Stat(gray).stddev[0]
        # Reward well-lit, high-detail frames; penalize near-black fades and washed-out white frames
        lum_penalty = 0.25 if (mean < 22 or mean > 240) else 1.0
        score = (std * 1.6 + min(mean, 128) * 0.35) * lum_penalty
        if score > best_score:
            best_score = score
            best_path = tf.name
    except Exception:
        pass

if best_path:
    import shutil
    shutil.move(best_path, out_png)
for p in tmp_files:
    if p != best_path and os.path.exists(p):
        try: os.unlink(p)
        except OSError: pass
PY
    if [ ! -s "$out_png" ] && command -v ffmpegthumbnailer >/dev/null 2>&1; then
        ffmpegthumbnailer -i "$vid" -o "$out_png" -s 640 -t 25 -q 8 2>/dev/null || true
    fi
}

render_video_card() {
    local vid="$1"
    local size_b ext tmp_vid probe_json
    size_b=$(stat -c '%s' -- "$vid" 2>/dev/null || echo 0)
    ext=$(printf '%s' "${vid##*.}" | tr '[:lower:]' '[:upper:]')
    draw_header "$VIOLET" "◆ VIDEO" "$ext" "${ESC}[48;2;179;140;217m"

    probe_json=$(ffprobe -hide_banner -v error -print_format json \
        -show_format -show_streams -- "$vid" 2>/dev/null || echo "{}")

    local meta
    meta=$(PROBE_JSON="$probe_json" python3 - << 'PY'
import json, os
d = json.loads(os.environ.get("PROBE_JSON") or "{}")
fmt = d.get("format") or {}
dur = float(fmt.get("duration") or 0)
br = int(float(fmt.get("bit_rate") or 0) / 1000)
vcodec, w, h, fps = "-", 0, 0, "-"
acodec, ach = "none", ""
for s in d.get("streams") or []:
    t = s.get("codec_type")
    if t == "video" and vcodec == "-":
        vcodec = s.get("codec_name", "-")
        w = int(s.get("width") or 0)
        h = int(s.get("height") or 0)
        r = s.get("r_frame_rate") or s.get("avg_frame_rate") or "0/1"
        try:
            num, den = map(float, r.split("/"))
            if den > 0 and num > 0:
                val = num / den
                fps = f"{val:.0f}" if abs(val - round(val)) < 0.05 else f"{val:.2f}"
        except Exception:
            pass
    elif t == "audio" and acodec == "none":
        acodec = s.get("codec_name", "?")
        ch = s.get("channels")
        ach = f"{ch}ch" if ch else ""
print(f"{dur}|{br}|{vcodec}|{w}|{h}|{fps}|{acodec}|{ach}")
PY
    )
    IFS='|' read -r dur br vcodec vw vh fps acodec ach <<< "$meta"

    tmp_vid="$CACHE_DIR/vid_${cache_key}.png"
    pick_best_video_frame "$vid" "${dur:-0}" "$tmp_vid"

    if [ -s "$tmp_vid" ]; then
        render_image_body "$tmp_vid" 7 || true
    else
        printf '  %s(Video thumbnail unavailable)%s\n' "$DIM" "$R"
    fi

    # Subtle video timeline bar matching Night Voyage style
    local bar_w=$(( w - 14 ))
    [ "$bar_w" -gt 96 ] && bar_w=96
    [ "$bar_w" -lt 10 ] && bar_w=10
    local filled=$(( bar_w * 35 / 100 ))
    local rest=$(( bar_w - filled - 1 ))
    [ "$rest" -lt 0 ] && rest=0
    local bar_left="" bar_right=""
    [ "$filled" -gt 0 ] && bar_left=$(printf '━%.0s' $(seq 1 "$filled"))
    [ "$rest" -gt 0 ] && bar_right=$(printf '─%.0s' $(seq 1 "$rest"))
    printf '  %s▶%s %s%s%s%s◆%s%s%s%s %s%s%s\n' \
        "$VIOLET" "$R" \
        "$VIOLET" "$bar_left" "$R" \
        "$GOLD" "$R" \
        "$SLATE" "$bar_right" "$R" \
        "$GOLD" "$(fmt_duration "$dur")" "$R"

    draw_rule
    printf '  %sRES%s  %s%sx%s%s @ %s%s fps%s   %sSIZE%s %s%s%s\n' \
        "$DIM" "$R" "$FG" "$vw" "$vh" "$R" "$CYAN" "$fps" "$R" \
        "$DIM" "$R" "$AMBER" "$(human_size "$size_b")" "$R"
    printf '  %sVID%s  %s%s%s   %sAUD%s %s%s%s %s%s%s   %sRATE%s %s%s kb/s%s\n' \
        "$DIM" "$R" "$VIOLET" "$vcodec" "$R" \
        "$DIM" "$R" "$MINT" "$acodec" "$R" "$SUB" "$ach" "$R" \
        "$DIM" "$R" "$BLUE" "$br" "$R"
}

render_audio_card() {
    local aud="$1"
    local size_b ext tmp_cov probe_json
    size_b=$(stat -c '%s' -- "$aud" 2>/dev/null || echo 0)
    ext=$(printf '%s' "${aud##*.}" | tr '[:lower:]' '[:upper:]')
    draw_header "$GOLD" "◆ AUDIO" "$ext" "${ESC}[48;2;240;190;103m"

    tmp_cov="$CACHE_DIR/cov_${cache_key}.png"
    if [ ! -s "$tmp_cov" ] && command -v ffmpeg >/dev/null 2>&1; then
        ffmpeg -hide_banner -loglevel error -i "$aud" -an -vcodec png -frames:v 1 -y "$tmp_cov" 2>/dev/null || rm -f "$tmp_cov"
    fi
    if [ -s "$tmp_cov" ]; then
        render_image_body "$tmp_cov" 8 && draw_rule
    fi

    probe_json=$(ffprobe -hide_banner -v error -print_format json \
        -show_format -show_streams -- "$aud" 2>/dev/null || echo "{}")
    PROBE_JSON="$probe_json" SIZE_H="$(human_size "$size_b")" python3 - << 'PY'
import json, os
d = json.loads(os.environ.get("PROBE_JSON") or "{}")
fmt = d.get("format") or {}
tags = {k.lower(): v for k, v in (fmt.get("tags") or {}).items()}
dur = float(fmt.get("duration") or 0)
sec = int(dur + 0.5)
dur_s = f"{sec//60:02d}:{sec%60:02d}"
br = int(float(fmt.get("bit_rate") or 0) / 1000)
s = next((x for x in d.get("streams") or [] if x.get("codec_type") == "audio"), {})
codec = s.get("codec_name", "-")
sr = s.get("sample_rate", "-")
ch = s.get("channels", "-")
DIM, FG, GOLD, CYAN, MINT, AMBER, R = (
    "\033[38;2;111;123;168m", "\033[38;2;223;230;250m",
    "\033[38;2;240;190;103;1m", "\033[38;2;92;225;230m",
    "\033[38;2;111;214;167m", "\033[38;2;255;213;128m", "\033[0m"
)
if tags.get("title"):  print(f"  {DIM}TITLE {R} {FG}{tags['title']}{R}")
if tags.get("artist"): print(f"  {DIM}ARTIST{R} {CYAN}{tags['artist']}{R}")
if tags.get("album"):  print(f"  {DIM}ALBUM {R} {MINT}{tags['album']}{R}")
print(f"  {DIM}DUR   {R} {GOLD}{dur_s}{R}   {DIM}RATE{R} {AMBER}{br} kb/s{R}")
print(f"  {DIM}CODEC {R} {CYAN}{codec}{R}   {DIM}SR{R} {FG}{sr} Hz{R} ({ch}ch)")
print(f"  {DIM}SIZE  {R} {AMBER}{os.environ['SIZE_H']}{R}")
PY
}

render_pdf_card() {
    local pdf="$1"
    local size_b pages tmp_png
    size_b=$(stat -c '%s' -- "$pdf" 2>/dev/null || echo 0)
    pages=$(pdfinfo "$pdf" 2>/dev/null | awk '/^Pages:/ {print $2}' || echo "?")
    draw_header "$BLUE" "◆ PDF" "${pages}p" "${ESC}[48;2;108;180;245m"
    tmp_png="$CACHE_DIR/pdf_${cache_key}"
    if [ ! -s "${tmp_png}.png" ]; then
        pdftoppm -png -singlefile -f 1 -scale-to-x 640 -scale-to-y -1 "$pdf" "$tmp_png" 2>/dev/null || true
    fi
    if [ -s "${tmp_png}.png" ]; then
        render_image_body "${tmp_png}.png" 6 || true
    fi
    draw_rule
    printf '  %sPAGES%s %s%s%s   %sSIZE%s %s%s%s\n' \
        "$DIM" "$R" "$CYAN" "$pages" "$R" \
        "$DIM" "$R" "$AMBER" "$(human_size "$size_b")" "$R"
}

render_archive_card() {
    local arc="$1"
    local ext size_b max_lines list
    ext=$(printf '%s' "${arc##*.}" | tr '[:lower:]' '[:upper:]')
    size_b=$(stat -c '%s' -- "$arc" 2>/dev/null || echo 0)
    draw_header "$MINT" "◆ ARCHIVE" "$ext  $(human_size "$size_b")" "${ESC}[48;2;111;214;167m"
    max_lines=$(( h - 5 ))
    [ "$max_lines" -lt 8 ] && max_lines=8
    case "$lower_name" in
        *.zip) list=$(unzip -l "$arc" 2>/dev/null || bsdtar -tf "$arc" 2>/dev/null || true) ;;
        *.rar) list=$(unrar lb "$arc" 2>/dev/null || true) ;;
        *)     list=$(bsdtar -tf "$arc" 2>/dev/null || true) ;;
    esac
    printf '%s' "$list" | head -n "$max_lines" | sed "s/^/  ${FG}/; s/$/${R}/"
}

lower_name=$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')

case "$lower_name" in
    *.tar.bz|*.tar.bz2|*.tbz|*.tbz2|*.tar.gz|*.tgz|*.tar.xz|*.txz|*.tar.zst|*.tzst|*.tar|*.7z|*.iso|*.deb|*.rpm|*.cab|*.zip|*.rar)
        render_archive_card "$file"
        exit 0
        ;;
    *.png|*.jpg|*.jpeg|*.webp|*.gif|*.bmp|*.tiff|*.tif|*.ico|*.avif|*.heic|*.jxl|*.svg)
        render_image_card "$file"
        exit 0
        ;;
    *.pdf)
        render_pdf_card "$file"
        exit 0
        ;;
    *.mp4|*.mkv|*.webm|*.mov|*.avi|*.flv|*.wmv|*.m4v|*.ts|*.mpg|*.mpeg)
        render_video_card "$file"
        exit 0
        ;;
    *.mp3|*.flac|*.wav|*.ogg|*.opus|*.m4a|*.aac)
        render_audio_card "$file"
        exit 0
        ;;
esac

mime=$(file --mime-type -Lb -- "$file" 2>/dev/null || echo "application/octet-stream")
case "$mime" in
    image/*)
        render_image_card "$file"
        ;;
    video/*)
        render_video_card "$file"
        ;;
    audio/*)
        render_audio_card "$file"
        ;;
    text/*|application/json|application/javascript|application/xml|application/x-shellscript|application/toml|application/x-yaml)
        ext=$(printf '%s' "${file##*.}" | tr '[:lower:]' '[:upper:]')
        size_b=$(stat -c '%s' -- "$file" 2>/dev/null || echo 0)
        lines_c=$(wc -l < "$file" 2>/dev/null || echo "?")
        draw_header "$CYAN" "◆ FILE" "${ext}  ${lines_c}L  $(human_size "$size_b")" "${ESC}[48;2;92;225;230m"
        bat --color=always --theme=ansi --style=plain --pager=never --terminal-width="$w" --line-range="1:$((h - 3))" -- "$file" 2>/dev/null || head -n "$((h - 3))" -- "$file"
        ;;
    *)
        size_b=$(stat -c '%s' -- "$file" 2>/dev/null || echo 0)
        draw_header "$BLUE" "◆ TELEMETRY" "$(human_size "$size_b")" "${ESC}[48;2;108;180;245m"
        printf '  %sTYPE%s %s\n' "$DIM" "$R" "$FG$(file -b -- "$file" | fold -s -w "$((w - 8))")$R"
        printf '\n  %sMIME%s %s%s%s\n' "$DIM" "$R" "$CYAN" "$mime" "$R"
        ;;
esac
exit 0
