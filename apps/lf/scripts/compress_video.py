#!/usr/bin/env python3
"""
GPU Video Compressor for lf (AMD VA-API HEVC on /dev/dri/renderD128).
- Uses adaptive VBR bitrate targeting based on source bitrate, codec, and resolution.
- When invoked with --lf-id <id>, runs smoothly in the background and updates lf's
  bottom-right corner live (e.g. 'VID 40%' or 'VID 1/3 40%').
- Saves output right next to the original file with a '_compressed' tag.
"""

import json
import os
import subprocess
import sys
import time

ACCENT = "\033[38;2;240;190;103;1m"
CYAN = "\033[38;2;92;225;230;1m"
TEAL = "\033[38;2;111;214;167m"
BLUE = "\033[38;2;108;180;245m"
DIM = "\033[38;2;111;123;168m"
FG = "\033[38;2;223;230;250m"
WARN = "\033[38;2;224;108;117;1m"
RESET = "\033[0m"

VIDEO_EXTS = {
    ".mp4", ".mkv", ".webm", ".mov", ".avi", ".flv", ".wmv", ".m4v", ".ts", ".mts", ".mpg", ".mpeg", ".3gp"
}
MP4_AUDIO_CODECS = {"aac", "mp3", "ac3", "eac3", "opus"}
EFFICIENT_CODECS = {"hevc", "h265", "av1", "vp9"}
VAAPI_DEVICE = "/dev/dri/renderD128"


def human_size(n: float) -> str:
    for u in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or u == "TB":
            return f"{n:.1f} {u}"
        n /= 1024.0
    return f"{n:.1f} TB"


def fmt_time(sec: float) -> str:
    sec = max(0, int(sec))
    h, rem = divmod(sec, 3600)
    m, s = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{s:02d}" if h else f"{m:02d}:{s:02d}"


def parse_fps(rate_str: str) -> float:
    try:
        if "/" in rate_str:
            num, den = rate_str.split("/", 1)
            d = float(den)
            return float(num) / d if d > 0 else 30.0
        return float(rate_str)
    except (ValueError, ZeroDivisionError):
        return 30.0


def lf_send(lf_id: str | None, *cmds: str) -> None:
    if not lf_id:
        return
    joined = "; ".join(cmds)
    payload = f"send {lf_id} :{joined}" if len(cmds) > 1 else f"send {lf_id} {cmds[0]}"
    subprocess.run(["lf", "-remote", payload], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def set_corner_status(lf_id: str | None, text: str) -> None:
    if not lf_id:
        return
    escaped = text.replace('"', '\\"')
    lf_send(lf_id, f'set user_vidjob "{escaped}"', "draw")


def probe_video(path: str) -> dict | None:
    res = subprocess.run(
        ["ffprobe", "-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", path],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        return None
    try:
        data = json.loads(res.stdout)
    except json.JSONDecodeError:
        return None
    streams = data.get("streams", [])
    vstreams = [s for s in streams if s.get("codec_type") == "video" and s.get("codec_name") != "mjpeg"]
    if not vstreams:
        return None
    vs = vstreams[0]
    astreams = [s for s in streams if s.get("codec_type") == "audio"]
    fmt = data.get("format", {})
    dur = float(fmt.get("duration") or vs.get("duration") or 0.0)
    size = int(fmt.get("size") or os.path.getsize(path))

    try:
        acodec = astreams[0].get("codec_name", "") if astreams else ""
        abps = int(astreams[0].get("bit_rate") or 0) if astreams else 0
    except (ValueError, TypeError):
        acodec, abps = "", 0

    try:
        vbps = int(vs.get("bit_rate") or 0)
    except (ValueError, TypeError):
        vbps = 0
    if vbps <= 0 and dur > 0:
        total_bps = int(fmt.get("bit_rate") or (size * 8 / dur))
        vbps = max(100_000, total_bps - (abps or (128_000 if astreams else 0)))

    fps = parse_fps(vs.get("avg_frame_rate") or vs.get("r_frame_rate") or "30/1")
    fps = max(15.0, min(120.0, fps))

    return {
        "duration": dur,
        "vcodec": vs.get("codec_name", "?"),
        "vbps": vbps,
        "fps": fps,
        "width": int(vs.get("width") or 1920),
        "height": int(vs.get("height") or 1080),
        "acodec": acodec,
        "abps": abps,
        "has_audio": bool(astreams),
        "size": size,
    }


def compute_target_bitrate(info: dict) -> int:
    px = info["width"] * info["height"]
    fps_scale = max(1.0, info["fps"] / 30.0)
    if px <= 1280 * 720:
        cap = int(2_200_000 * min(1.5, fps_scale))
    elif px <= 1920 * 1080:
        cap = int(4_000_000 * min(1.5, fps_scale))
    elif px <= 2560 * 1440:
        cap = int(7_000_000 * min(1.5, fps_scale))
    else:
        cap = int(12_000_000 * min(1.5, fps_scale))

    src_vbps = info["vbps"]
    if src_vbps <= 0:
        return int(cap * 0.7)

    ratio = 0.65 if info["vcodec"].lower() in EFFICIENT_CODECS else 0.50
    target = int(src_vbps * ratio)
    target = min(target, cap)
    return max(250_000, target)


def unique_output_path(src: str) -> str:
    directory = os.path.dirname(os.path.abspath(src))
    stem, _ = os.path.splitext(os.path.basename(src))
    candidate = os.path.join(directory, f"{stem}_compressed.mp4")
    if not os.path.exists(candidate):
        return candidate
    i = 2
    while True:
        candidate = os.path.join(directory, f"{stem}_compressed_{i}.mp4")
        if not os.path.exists(candidate):
            return candidate
        i += 1


def draw_terminal_progress(pct: float, cur_s: float, total_s: float, speed: str, out_bytes: int) -> None:
    pct = max(0.0, min(100.0, pct))
    width = 28
    filled = int(width * pct / 100.0)
    bar = "█" * filled + "░" * (width - filled)
    t_str = f"{fmt_time(cur_s)}/{fmt_time(total_s)}" if total_s > 0 else fmt_time(cur_s)
    sys.stdout.write(
        f"\r{ACCENT}[{bar}] {CYAN}{pct:5.1f}%{RESET} "
        f"{DIM}|{RESET} {FG}{t_str}{RESET} "
        f"{DIM}|{RESET} {TEAL}{speed or '?'} GPU{RESET} "
        f"{DIM}|{RESET} {BLUE}{human_size(out_bytes)}{RESET}   "
    )
    sys.stdout.flush()


def compress_one(path: str, info: dict, idx: int, total: int, lf_id: str | None) -> tuple[int, int] | None:
    out_path = unique_output_path(path)
    use_vaapi = os.path.exists(VAAPI_DEVICE)
    target_bps = compute_target_bitrate(info)
    maxrate_bps = int(target_bps * 1.35)
    bufsize_bps = int(target_bps * 2)

    prefix = f"{idx}/{total} " if total > 1 else ""
    if lf_id:
        set_corner_status(lf_id, f"VID {prefix}0%")
    else:
        print(f"\n{ACCENT}━━ GPU Video Compression ({idx}/{total}) ━━━━━━━━━━━━━━━━━━━━━━━━{RESET}")
        print(
            f"{CYAN}Input :{RESET} {FG}{os.path.basename(path)}{RESET} "
            f"{DIM}({info['width']}x{info['height']} {info['vcodec']} ~{info['vbps']//1000}kbps, {human_size(info['size'])}){RESET}"
        )
        print(
            f"{CYAN}Output:{RESET} {FG}{os.path.basename(out_path)}{RESET} "
            f"{DIM}(target ~{target_bps//1000}kbps HEVC GPU){RESET}"
        )

    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
    if use_vaapi:
        cmd += ["-init_hw_device", f"vaapi=va:{VAAPI_DEVICE}"]
    cmd += ["-i", path, "-map", "0:v:0"]
    if info["has_audio"]:
        cmd += ["-map", "0:a:0"]

    if use_vaapi:
        cmd += [
            "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2,format=nv12,hwupload",
            "-c:v", "hevc_vaapi",
            "-rc_mode", "VBR",
            "-b:v", str(target_bps),
            "-maxrate", str(maxrate_bps),
            "-bufsize", str(bufsize_bps),
            "-qmin", "22",
            "-qmax", "42",
        ]
    else:
        cmd += [
            "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p",
            "-c:v", "libx265",
            "-crf", "24",
            "-preset", "medium",
        ]

    if info["has_audio"]:
        if info["acodec"] in MP4_AUDIO_CODECS and (info["abps"] == 0 or info["abps"] <= 192_000):
            cmd += ["-c:a", "copy"]
        else:
            cmd += ["-c:a", "aac", "-b:a", "160k"]

    cmd += ["-movflags", "+faststart", "-progress", "pipe:1", "-nostats", out_path]

    start = time.monotonic()
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    assert proc.stdout is not None

    out_time_s = 0.0
    speed = ""
    out_bytes = 0
    dur = info["duration"]
    last_pct_sent = -1
    last_send_t = 0.0

    for line in proc.stdout:
        line = line.strip()
        if "=" not in line:
            continue
        k, v = line.split("=", 1)
        if k == "out_time_us" and v.isdigit():
            out_time_s = int(v) / 1_000_000.0
        elif k == "total_size" and v.isdigit():
            out_bytes = int(v)
        elif k == "speed":
            speed = v
        elif k == "progress":
            pct = (out_time_s * 100.0 / dur) if dur > 0 else 0.0
            if v == "end":
                pct = 100.0
            pct = max(0.0, min(100.0, pct))
            if lf_id:
                pct_int = int(pct)
                now = time.monotonic()
                if pct_int != last_pct_sent and (now - last_send_t >= 0.25 or pct_int == 100):
                    set_corner_status(lf_id, f"VID {prefix}{pct_int}%")
                    last_pct_sent = pct_int
                    last_send_t = now
            else:
                draw_terminal_progress(pct, out_time_s, dur, speed, out_bytes)

    rc = proc.wait()
    stderr_txt = proc.stderr.read() if proc.stderr else ""
    elapsed = time.monotonic() - start
    if not lf_id:
        sys.stdout.write("\n")

    if rc != 0 or not os.path.exists(out_path):
        if lf_id:
            lf_send(lf_id, f'echoerr "Compress failed: {os.path.basename(path)}"')
        else:
            print(f"{WARN}Compression failed:{RESET} {stderr_txt.strip()}")
        if os.path.exists(out_path):
            os.remove(out_path)
        return None

    new_size = os.path.getsize(out_path)
    orig_size = info["size"]
    diff_pct = ((orig_size - new_size) / orig_size * 100.0) if orig_size > 0 else 0.0

    if new_size >= orig_size:
        os.remove(out_path)
        if lf_id:
            lf_send(lf_id, f'echo "Skipped {os.path.basename(path)} (already optimal)"')
        else:
            print(f"{WARN}Skipped:{RESET} Output ({human_size(new_size)}) was not smaller; kept original.")
        return None

    if lf_id:
        lf_send(lf_id, "reload")
    else:
        print(
            f"{ACCENT}Done in {elapsed:.1f}s:{RESET} "
            f"{FG}{human_size(orig_size)}{RESET} → {CYAN}{human_size(new_size)}{RESET} "
            f"({ACCENT}{diff_pct:+.1f}% saved{RESET})"
        )
    return orig_size, new_size


def main() -> None:
    args = sys.argv[1:]
    lf_id = None
    if len(args) >= 2 and args[0] == "--lf-id":
        lf_id = args[1]
        args = args[2:]

    if not args:
        sys.exit(0)

    jobs: list[tuple[str, dict]] = []
    for p in args:
        if not os.path.isfile(p):
            continue
        _, ext = os.path.splitext(p.lower())
        info = probe_video(p)
        if info is not None and (ext in VIDEO_EXTS or info["duration"] > 0):
            jobs.append((p, info))

    if not jobs:
        if lf_id:
            lf_send(lf_id, 'echo "Not a video file (Shift+C clears clipboard)"')
        else:
            print(f"{WARN}No video files selected.{RESET}")
            sys.stdout.write(f"{DIM}Press Enter to return to lf...{RESET}")
            sys.stdout.flush()
            sys.stdin.readline()
        sys.exit(0)

    total_orig = 0
    total_new = 0
    ok_count = 0
    try:
        for i, (path, info) in enumerate(jobs, start=1):
            res = compress_one(path, info, i, len(jobs), lf_id)
            if res is not None:
                total_orig += res[0]
                total_new += res[1]
                ok_count += 1
    except KeyboardInterrupt:
        pass
    finally:
        if lf_id:
            set_corner_status(lf_id, "")
            lf_send(lf_id, "reload", "draw")

    if ok_count > 0:
        saved_pct = ((total_orig - total_new) / total_orig * 100.0) if total_orig > 0 else 0.0
        summary = f"Compressed {ok_count}/{len(jobs)}: {human_size(total_orig)} -> {human_size(total_new)} (-{saved_pct:.1f}%)"
        if lf_id:
            lf_send(lf_id, f'echo "{summary}"')
        if os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
            subprocess.run(
                ["notify-send", "-a", "lf", "Video Compressed (GPU)", summary],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

    if not lf_id:
        sys.stdout.write(f"\n{DIM}Press Enter to return to lf...{RESET}")
        sys.stdout.flush()
        sys.stdin.readline()


if __name__ == "__main__":
    main()
