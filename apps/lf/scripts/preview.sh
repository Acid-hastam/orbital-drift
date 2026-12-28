#!/usr/bin/env bash
# Fast cached previewer for lf:
# - Sixel image/video/PDF/font previews in foot/kitty/ghostty (ANSI half-block fallback in alacritty)
# - Archive listings (rar, zip, 7z, tar, iso)
# - Syntax-highlighted code/text via bat (ANSI palette -> Hackerman)
# - Audio/video metadata via ffprobe

file="$1"
w="${2:-60}"
h="${3:-30}"

[ -e "$file" ] || exit 0

CACHE_DIR="${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/lf"
mkdir -p "$CACHE_DIR"

# Compute cache key from file metadata + pane size + terminal sixel capability
use_sixel=1
case "${TERM:-}" in
    alacritty*|linux|dumb) use_sixel=0 ;;
esac

stat_sig=$(stat -c '%d:%i:%s:%Y' -- "$file" 2>/dev/null || printf '%s' "$file")
cache_key=$(printf '%s|%s|%sx%s|%s' "$file" "$stat_sig" "$w" "$h" "$use_sixel" | sha256sum | cut -d' ' -f1)
cache_file="$CACHE_DIR/$cache_key"

# Cell pixel sizing tuned for foot (JetBrainsMono Nerd Font size 9 ~ 7x15px)
px_w=$(( (w > 2 ? w - 1 : w) * 7 ))
px_h=$(( (h > 2 ? h - 1 : h) * 15 ))

render_image() {
    local img="$1"
    if [ -f "$cache_file" ]; then
        cat "$cache_file"
        return 0
    fi
    if [ "$use_sixel" -eq 1 ]; then
        if magick "$img[0]" -auto-orient -background '#0B0C16' -flatten -thumbnail "${px_w}x${px_h}>" -colors 256 sixel:- > "$cache_file.tmp" 2>/dev/null && [ -s "$cache_file.tmp" ]; then
            mv -f "$cache_file.tmp" "$cache_file"
            cat "$cache_file"
            return 0
        fi
        rm -f "$cache_file.tmp"
    fi
    # Fallback: 24-bit ANSI half-block preview (for Alacritty / non-sixel terminals)
    python3 - "$img" "$w" "$h" << 'PY' > "$cache_file.tmp" 2>/dev/null
import subprocess, sys
img, w, h = sys.argv[1], max(10, int(sys.argv[2]) - 1), max(6, int(sys.argv[3]) - 1)
proc = subprocess.run(
    ["magick", f"{img}[0]", "-auto-orient", "-background", "#0B0C16", "-flatten",
     "-thumbnail", f"{w}x{h*2}>", "-depth", "8", "rgb:-"],
    capture_output=True
)
if proc.returncode != 0 or not proc.stdout:
    sys.exit(1)
# Determine rendered size via identify
ident = subprocess.run(
    ["magick", f"{img}[0]", "-auto-orient", "-thumbnail", f"{w}x{h*2}>", "-format", "%w %h", "info:"],
    capture_output=True, text=True
)
if ident.returncode != 0:
    sys.exit(1)
iw, ih = map(int, ident.stdout.strip().split()[:2])
data = proc.stdout
if len(data) < iw * ih * 3:
    sys.exit(1)
out = []
for y in range(0, ih, 2):
    row = []
    for x in range(iw):
        i1 = (y * iw + x) * 3
        r1, g1, b1 = data[i1], data[i1+1], data[i1+2]
        if y + 1 < ih:
            i2 = ((y + 1) * iw + x) * 3
            r2, g2, b2 = data[i2], data[i2+1], data[i2+2]
            row.append(f"\033[38;2;{r1};{g1};{b1};48;2;{r2};{g2};{b2}m▀")
        else:
            row.append(f"\033[38;2;{r1};{g1};{b1}m▀")
    out.append("".join(row) + "\033[0m")
sys.stdout.write("\n".join(out) + "\n")
PY
    if [ -s "$cache_file.tmp" ]; then
        mv -f "$cache_file.tmp" "$cache_file"
        cat "$cache_file"
        return 0
    fi
    rm -f "$cache_file.tmp"
    file -b -- "$img"
}

lower_name=$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')

case "$lower_name" in
    *.tar.bz|*.tar.bz2|*.tbz|*.tbz2|*.tar.gz|*.tgz|*.tar.xz|*.txz|*.tar.zst|*.tzst|*.tar|*.7z|*.iso|*.deb|*.rpm|*.cab)
        bsdtar -tf "$file" 2>/dev/null | head -n "$h" || true
        exit 0
        ;;
    *.zip)
        unzip -l "$file" 2>/dev/null | head -n "$h" || bsdtar -tf "$file" 2>/dev/null | head -n "$h" || true
        exit 0
        ;;
    *.rar)
        unrar lb "$file" 2>/dev/null | head -n "$h" || true
        exit 0
        ;;
    *.png|*.jpg|*.jpeg|*.webp|*.gif|*.bmp|*.tiff|*.tif|*.ico|*.avif|*.heic|*.jxl|*.svg)
        render_image "$file"
        exit 0
        ;;
    *.pdf)
        if [ -f "$cache_file" ]; then
            cat "$cache_file"
            exit 0
        fi
        tmp_png="$CACHE_DIR/pdf_${cache_key}"
        if pdftoppm -png -singlefile -f 1 -scale-to-x 800 -scale-to-y -1 "$file" "$tmp_png" 2>/dev/null && [ -f "${tmp_png}.png" ]; then
            render_image "${tmp_png}.png"
            rm -f "${tmp_png}.png"
            exit 0
        fi
        rm -f "${tmp_png}.png"
        file -b -- "$file"
        exit 0
        ;;
    *.mp4|*.mkv|*.webm|*.mov|*.avi|*.flv|*.wmv|*.m4v|*.ts|*.mpg|*.mpeg)
        if [ -f "$cache_file" ]; then
            cat "$cache_file"
            exit 0
        fi
        tmp_vid="$CACHE_DIR/vid_${cache_key}.png"
        if ffmpegthumbnailer -i "$file" -o "$tmp_vid" -s 640 -q 8 2>/dev/null && [ -s "$tmp_vid" ]; then
            render_image "$tmp_vid"
            rm -f "$tmp_vid"
            exit 0
        fi
        if ffmpeg -hide_banner -loglevel error -ss 00:00:01 -i "$file" -vframes 1 -y "$tmp_vid" 2>/dev/null && [ -s "$tmp_vid" ]; then
            render_image "$tmp_vid"
            rm -f "$tmp_vid"
            exit 0
        fi
        rm -f "$tmp_vid"
        ffprobe -hide_banner -v error -show_entries format=duration,size,bit_rate:stream=codec_type,codec_name,width,height -of default=nw=1 "$file" 2>/dev/null || file -b -- "$file"
        exit 0
        ;;
    *.mp3|*.flac|*.wav|*.ogg|*.opus|*.m4a|*.aac)
        ffprobe -hide_banner -v error -show_entries format=duration,size,bit_rate:format_tags=title,artist,album:stream=codec_name,sample_rate,channels -of default=nw=1 "$file" 2>/dev/null || file -b -- "$file"
        exit 0
        ;;
esac

mime=$(file --mime-type -Lb -- "$file" 2>/dev/null || echo "application/octet-stream")
case "$mime" in
    image/*)
        render_image "$file"
        ;;
    video/*)
        tmp_vid="$CACHE_DIR/vid_${cache_key}.png"
        if ffmpegthumbnailer -i "$file" -o "$tmp_vid" -s 640 -q 8 2>/dev/null && [ -s "$tmp_vid" ]; then
            render_image "$tmp_vid"
            rm -f "$tmp_vid"
        else
            file -b -- "$file"
        fi
        ;;
    text/*|application/json|application/javascript|application/xml|application/x-shellscript|application/toml|application/x-yaml)
        bat --color=always --theme=ansi --style=plain --pager=never --terminal-width="$w" -- "$file" 2>/dev/null || cat -- "$file"
        ;;
    *)
        printf '\033[38;2;124;248;247;1mFile Info\033[0m\n'
        printf '\033[38;2;106;110;149m────────────────────────\033[0m\n'
        file -b -- "$file" | fold -s -w "$w"
        printf '\n\033[38;2;130;157;212mMIME:\033[0m %s\n' "$mime"
        ;;
esac
exit 0
