#!/usr/bin/env python3
"""
Fast directory & file size calculator for lf (via addcustominfo).
- Runs asynchronously on-load without modifying selection.
- Uses fast timeout per directory so huge/virtual filesystems never stall lf.
- Run with --exact to compute full exact sizes for selected directories.
"""

import os
import subprocess
import sys

SKIP_ROOTS = {"/", "/proc", "/sys", "/dev", "/run", "/mnt", "/media"}

# Hackerman ANSI colors (avoiding raw ESC confusion in lf remote parsing by using real ESC)
C_FILE = "\033[38;2;181;197;219m"   # #b5c5db
C_DIR = "\033[38;2;124;248;247m"    # #7cf8f7
C_BIG = "\033[38;2;130;251;156;1m"  # #82FB9C bold
C_DIM = "\033[38;2;106;110;149m"    # #6a6e95
RESET = "\033[0m"


def human_size(num: int) -> str:
    for unit in ("B", "K", "M", "G", "T"):
        if num < 1024 or unit == "T":
            if unit == "B":
                return f"{num}B"
            return f"{num:.1f}{unit}" if num < 10 else f"{num:.0f}{unit}"
        num /= 1024.0
    return f"{num:.0f}T"


def lf_escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def dir_size_bytes(path: str, timeout_sec: float | None) -> int | None:
    try:
        res = subprocess.run(
            ["du", "-sbx", "--", path],
            capture_output=True,
            text=True,
            timeout=timeout_sec,
        )
        if res.returncode == 0 and res.stdout:
            return int(res.stdout.split()[0])
    except (subprocess.TimeoutExpired, ValueError, OSError):
        return None
    return None


def main() -> None:
    args = sys.argv[1:]
    exact = False
    if args and args[0] == "--exact":
        exact = True
        args = args[1:]

    if len(args) < 2:
        return

    lf_id = args[0]
    paths = args[1:]
    parent = os.path.dirname(os.path.abspath(paths[0])) if paths else ""
    skip_auto = (not exact) and (parent in SKIP_ROOTS)

    cmds: list[str] = []
    # Pass 1: immediate file sizes & quick dir sizes
    pending_dirs: list[str] = []
    for p in paths:
        try:
            st = os.lstat(p)
        except OSError:
            continue
        if os.path.isdir(p) and not os.path.islink(p):
            if skip_auto:
                label = f"{C_DIM}dir{RESET}"
                cmds.append(f'addcustominfo "{lf_escape(p)}" "{label}"')
            else:
                pending_dirs.append(p)
        else:
            sz = human_size(st.st_size)
            color = C_BIG if st.st_size >= 100 * 1024 * 1024 else C_FILE
            cmds.append(f'addcustominfo "{lf_escape(p)}" "{color}{sz:>6}{RESET}"')

    if cmds:
        subprocess.run(["lf", "-remote", f"send {lf_id} :" + "; ".join(cmds)], check=False)

    # Pass 2: directory sizes (batched updates so UI updates progressively)
    timeout_sec = None if exact else 0.35
    dir_cmds: list[str] = []
    for d in pending_dirs:
        sz_b = dir_size_bytes(d, timeout_sec)
        if sz_b is None:
            label = f"{C_DIM}  ... {RESET}"
        else:
            sz = human_size(sz_b)
            color = C_BIG if sz_b >= 500 * 1024 * 1024 else C_DIR
            label = f"{color}{sz:>6}{RESET}"
        dir_cmds.append(f'addcustominfo "{lf_escape(d)}" "{label}"')
        if len(dir_cmds) >= 8:
            subprocess.run(["lf", "-remote", f"send {lf_id} :" + "; ".join(dir_cmds)], check=False)
            dir_cmds.clear()

    if dir_cmds:
        subprocess.run(["lf", "-remote", f"send {lf_id} :" + "; ".join(dir_cmds)], check=False)


if __name__ == "__main__":
    main()
