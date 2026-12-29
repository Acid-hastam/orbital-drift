#!/usr/bin/env python3
"""
Archive extractor & creator with live percentage progress:
- When invoked with --lf-id <id>, runs in background and updates lf's bottom-right
  corner live (e.g. 'EXT 40%' or 'EXT 1/3 40%').
- When an encrypted archive (.rar / .zip) is encountered in lf mode, saves pending
  job state and opens lf's native bottom bar prompt ':password ' cleanly.
Supports: .rar (unrar), .zip, .tar, .tar.gz/.tgz, .tar.bz2/.tbz2, .tar.xz/.txz,
          .tar.zst/.tzst, .7z, .iso, .deb, .rpm, .cab
"""

import json
import os
import re
import subprocess
import sys
import tarfile
import time
import zipfile

ACCENT = "\033[38;2;240;190;103;1m"
CYAN = "\033[38;2;92;225;230;1m"
TEAL = "\033[38;2;111;214;167m"
DIM = "\033[38;2;111;123;168m"
FG = "\033[38;2;223;230;250m"
ERR = "\033[38;2;224;108;117;1m"
RESET = "\033[0m"


class NeedsPasswordError(Exception):
    pass


class WrongPasswordError(Exception):
    pass


def pending_file(lf_id: str) -> str:
    uid = os.getuid()
    return f"/tmp/lf_arc_pending_{uid}_{lf_id}.json"


def save_pending(lf_id: str, mode: str, targets: list[str]) -> None:
    path = pending_file(lf_id)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump({"mode": mode, "targets": targets, "cwd": os.getcwd()}, f)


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
    lf_send(lf_id, f'set user_arcjob "{escaped}"', "draw")


def draw_bar(pct: float, label: str = "") -> None:
    pct = max(0.0, min(100.0, pct))
    width = 30
    filled = int(width * pct / 100.0)
    bar = "█" * filled + "░" * (width - filled)
    short = (label[:34] + "…") if len(label) > 35 else label
    sys.stdout.write(f"\r{ACCENT}[{bar}] {CYAN}{pct:5.1f}%{RESET} {FG}{short:<36}{RESET}")
    sys.stdout.flush()


class ProgressReporter:
    def __init__(self, lf_id: str | None, tag: str, idx: int = 1, total: int = 1):
        self.lf_id = lf_id
        self.tag = tag
        self.prefix = f"{idx}/{total} " if total > 1 else ""
        self.last_pct = -1
        self.last_t = 0.0

    def update(self, pct: float, label: str = "") -> None:
        pct = max(0.0, min(100.0, pct))
        if self.lf_id:
            pct_int = int(pct)
            now = time.monotonic()
            if pct_int != self.last_pct and (now - self.last_t >= 0.2 or pct_int == 100):
                set_corner_status(self.lf_id, f"{self.tag} {self.prefix}{pct_int}%")
                self.last_pct = pct_int
                self.last_t = now
        else:
            draw_bar(pct, label)


def strip_archive_ext(name: str) -> str:
    lower = name.lower()
    for ext in (".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz", ".tbz2", ".txz", ".tzst",
                ".zip", ".rar", ".7z", ".tar", ".iso", ".deb", ".rpm", ".cab"):
        if lower.endswith(ext):
            return name[: -len(ext)]
    return f"{name}_extracted"


def default_archive_base(paths: list[str]) -> str:
    if len(paths) != 1:
        return "archive"
    p = os.path.abspath(paths[0])
    name = os.path.basename(p)
    if os.path.isdir(p):
        return name
    stem, _ = os.path.splitext(name)
    return stem or name


def unique_dir(base: str) -> str:
    if not os.path.exists(base):
        return base
    i = 2
    while os.path.exists(f"{base}_{i}"):
        i += 1
    return f"{base}_{i}"


def unique_file(base: str, ext: str) -> str:
    candidate = f"{base}{ext}"
    if not os.path.exists(candidate):
        return candidate
    i = 2
    while os.path.exists(f"{base}_{i}{ext}"):
        i += 1
    return f"{base}_{i}{ext}"


def smart_dest(archive_path: str, top_entries: list[str], smart: bool) -> str:
    if not smart:
        return "."
    roots = {e.split("/")[0] for e in top_entries if e and e != "."}
    if len(roots) == 1:
        return "."
    dest = unique_dir(strip_archive_ext(os.path.basename(archive_path)))
    os.makedirs(dest, exist_ok=True)
    return dest


def extract_zip(archive: str, smart: bool, rep: ProgressReporter, lf_id: str | None, password: str | None) -> bool:
    with zipfile.ZipFile(archive, "r") as zf:
        infos = zf.infolist()
        encrypted = any(i.flag_bits & 0x1 for i in infos)
        if encrypted and password is None:
            if lf_id:
                raise NeedsPasswordError()

        dest = smart_dest(archive, [i.filename for i in infos], smart)
        total = sum(max(1, i.file_size) for i in infos)
        done = 0
        pwd_bytes = password.encode() if password is not None else None
        rep.update(0.0, os.path.basename(archive))

        for info in infos:
            target = os.path.join(dest, info.filename)
            if info.is_dir():
                os.makedirs(target, exist_ok=True)
                done += max(1, info.file_size)
                rep.update(done * 100.0 / total, info.filename)
                continue
            os.makedirs(os.path.dirname(target) or ".", exist_ok=True)
            try:
                src = zf.open(info, "r", pwd=pwd_bytes)
            except NotImplementedError:
                # AES-encrypted zip fallback via unzip
                if password is None and not lf_id:
                    import getpass
                    sys.stdout.write("\n")
                    password = getpass.getpass(f"{CYAN}Password for {os.path.basename(archive)}: {RESET}")
                if password is None:
                    raise NeedsPasswordError()
                proc = subprocess.run(
                    ["unzip", "-P", password, "-o", archive, "-d", dest],
                    capture_output=True,
                    text=True,
                )
                if proc.returncode != 0:
                    if "incorrect password" in (proc.stdout + proc.stderr).lower():
                        raise WrongPasswordError()
                    return False
                rep.update(100.0, "Done!")
                return True
            except RuntimeError as exc:
                msg = str(exc).lower()
                if "password" in msg:
                    if dest != "." and os.path.isdir(dest) and not os.listdir(dest):
                        os.rmdir(dest)
                    if password is not None:
                        raise WrongPasswordError()
                    import getpass
                    sys.stdout.write("\n")
                    pwd_bytes = getpass.getpass(f"{CYAN}Password for {os.path.basename(archive)}: {RESET}").encode()
                    try:
                        src = zf.open(info, "r", pwd=pwd_bytes)
                    except RuntimeError:
                        raise WrongPasswordError()
                else:
                    raise

            with src, open(target, "wb") as out:
                while True:
                    buf = src.read(262144)
                    if not buf:
                        break
                    out.write(buf)
                    done += len(buf)
                    rep.update(done * 100.0 / total, info.filename)
            perm = (info.external_attr >> 16) & 0o777
            if perm:
                try:
                    os.chmod(target, perm)
                except OSError:
                    pass
        rep.update(100.0, "Done!")
        if not lf_id:
            sys.stdout.write("\n")
        return True


def extract_rar(archive: str, smart: bool, rep: ProgressReporter, lf_id: str | None, password: str | None) -> bool:
    pw_flag = f"-p{password}" if password is not None else "-p-"
    # Probe listing first (catches both header-encrypted and file-encrypted rar)
    res = subprocess.run(["unrar", "lt", pw_flag, archive], capture_output=True, text=True)
    combined_probe = (res.stdout + "\n" + res.stderr).lower()

    if password is None:
        if res.returncode != 0 or "encrypted" in combined_probe or "password" in combined_probe:
            if lf_id:
                raise NeedsPasswordError()
            return subprocess.run(["unrar", "x", "-o+", archive, "./"]).returncode == 0
    else:
        if res.returncode == 11 or "wrong password" in combined_probe or "incorrect password" in combined_probe:
            raise WrongPasswordError()

    lb = subprocess.run(["unrar", "lb", pw_flag, archive], capture_output=True, text=True)
    entries = [line.strip() for line in lb.stdout.splitlines() if line.strip()] if lb.returncode == 0 else []
    dest = smart_dest(archive, entries, smart)
    dest_arg = f"{dest.rstrip('/')}/" if dest != "." else "./"

    if not lf_id:
        return subprocess.run(["unrar", "x", "-o+", pw_flag, archive, dest_arg]).returncode == 0

    rep.update(0.0, os.path.basename(archive))
    proc = subprocess.Popen(
        ["unrar", "x", "-o+", pw_flag, archive, dest_arg],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    assert proc.stdout is not None
    buf = b""
    tail = b""
    while True:
        ch = proc.stdout.read(64)
        if not ch:
            break
        buf += ch
        tail += ch
        if len(buf) > 256:
            buf = buf[-256:]
        if len(tail) > 2048:
            tail = tail[-2048:]
        matches = re.findall(rb"(\d{1,3})%", buf)
        if matches:
            rep.update(float(int(matches[-1])), os.path.basename(archive))
    rc = proc.wait()
    if rc == 0:
        rep.update(100.0, "Done!")
        return True

    tail_low = tail.decode(errors="ignore").lower()
    if rc == 11 or "password" in tail_low or "encrypted" in tail_low:
        if password is None:
            raise NeedsPasswordError()
        raise WrongPasswordError()
    return False


def extract_bsdtar_stream(archive: str, smart: bool, rep: ProgressReporter, lf_id: str | None) -> bool:
    list_proc = subprocess.run(["bsdtar", "-tf", archive], capture_output=True, text=True)
    entries = [line.strip() for line in list_proc.stdout.splitlines() if line.strip()] if list_proc.returncode == 0 else []
    dest = smart_dest(archive, entries, smart)
    total = max(1, os.path.getsize(archive))

    rep.update(0.0, os.path.basename(archive))
    proc = subprocess.Popen(
        ["bsdtar", "-xf", "-", "-C", dest],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL if lf_id else None,
        stderr=subprocess.DEVNULL if lf_id else None,
    )
    sent = 0
    name = os.path.basename(archive)
    assert proc.stdin is not None
    try:
        with open(archive, "rb") as f:
            while True:
                chunk = f.read(524288)
                if not chunk:
                    break
                proc.stdin.write(chunk)
                sent += len(chunk)
                rep.update(sent * 100.0 / total, name)
        proc.stdin.close()
    except BrokenPipeError:
        pass
    rc = proc.wait()
    if rc == 0:
        rep.update(100.0, "Done!")
        if not lf_id:
            sys.stdout.write("\n")
        return True
    if not lf_id:
        sys.stdout.write("\n")
        print(f"{TEAL}Retrying direct extraction...{RESET}")
    return subprocess.run(["bsdtar", "-xf", archive, "-C", dest]).returncode == 0


def extract_one(archive: str, smart: bool, idx: int, total: int, lf_id: str | None, password: str | None) -> bool:
    if not os.path.isfile(archive):
        if not lf_id:
            print(f"{ERR}Not a file: {archive}{RESET}")
        return False
    lower = archive.lower()
    if not lf_id:
        print(f"\n{CYAN}Extracting:{RESET} {FG}{os.path.basename(archive)}{RESET}")
    rep = ProgressReporter(lf_id, "EXT", idx, total)
    if lower.endswith(".rar"):
        return extract_rar(archive, smart, rep, lf_id, password)
    if lower.endswith(".zip"):
        return extract_zip(archive, smart, rep, lf_id, password)
    return extract_bsdtar_stream(archive, smart, rep, lf_id)


def collect_paths(paths: list[str]) -> list[tuple[str, str, int]]:
    items: list[tuple[str, str, int]] = []
    for p in paths:
        rel_root = os.path.basename(os.path.abspath(p))
        if os.path.isdir(p) and not os.path.islink(p):
            for root, dirs, files in os.walk(p):
                rel_dir = os.path.relpath(root, os.path.dirname(os.path.abspath(p)))
                if not dirs and not files:
                    items.append((root, rel_dir, 0))
                for fn in files:
                    full = os.path.join(root, fn)
                    rel = os.path.join(rel_dir, fn)
                    try:
                        sz = os.path.getsize(full)
                    except OSError:
                        sz = 0
                    items.append((full, rel, sz))
        else:
            try:
                sz = os.path.getsize(p)
            except OSError:
                sz = 0
            items.append((p, rel_root, sz))
    return items


def create_archive(fmt: str, paths: list[str], lf_id: str | None) -> str | None:
    if not paths:
        return None
    default_base = default_archive_base(paths)
    if lf_id:
        base = default_base
    else:
        sys.stdout.write(f"{CYAN}Archive name (default: {default_base}): {RESET}")
        sys.stdout.flush()
        user_name = sys.stdin.readline().strip()
        base = user_name or default_base

    if fmt == "zip":
        out_path = unique_file(base, ".zip")
        items = collect_paths(paths)
        total = sum(max(1, sz) for _, _, sz in items)
        done = 0
        rep = ProgressReporter(lf_id, "ZIP", 1, 1)
        rep.update(0.0, out_path)
        if not lf_id:
            print(f"{CYAN}Creating:{RESET} {FG}{out_path}{RESET}")
        with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
            for full, rel, sz in items:
                zf.write(full, rel)
                done += max(1, sz)
                rep.update(done * 100.0 / total, rel)
        rep.update(100.0, out_path)
        if not lf_id:
            sys.stdout.write("\n")
        return out_path

    out_path = unique_file(base, ".tar.zst")
    items = collect_paths(paths)
    total = sum(max(1, sz) for _, _, sz in items)
    done = 0
    rep = ProgressReporter(lf_id, "TAR", 1, 1)
    rep.update(0.0, out_path)
    if not lf_id:
        print(f"{CYAN}Creating:{RESET} {FG}{out_path}{RESET}")
    proc = subprocess.Popen(
        ["zstd", "-T0", "-3", "-q", "-o", out_path],
        stdin=subprocess.PIPE,
    )
    assert proc.stdin is not None
    with tarfile.open(fileobj=proc.stdin, mode="w|") as tf:
        for full, rel, sz in items:
            tf.add(full, arcname=rel, recursive=False)
            done += max(1, sz)
            rep.update(done * 100.0 / total, rel)
    proc.stdin.close()
    rc = proc.wait()
    if rc == 0:
        rep.update(100.0, out_path)
        if not lf_id:
            sys.stdout.write("\n")
        return out_path
    return None


def main() -> None:
    args = sys.argv[1:]
    lf_id = None
    if len(args) >= 2 and args[0] == "--lf-id":
        lf_id = args[1]
        args = args[2:]

    if not args:
        sys.exit(1)

    mode = args[0]
    targets = args[1:]
    password = os.environ.pop("LF_ARC_PASS", None)

    if mode == "resume-pending":
        if not lf_id:
            sys.exit(1)
        pfile = pending_file(lf_id)
        if not os.path.exists(pfile):
            lf_send(lf_id, 'echoerr "No pending archive awaiting password"')
            sys.exit(0)
        with open(pfile) as f:
            data = json.load(f)
        os.chdir(data["cwd"])
        mode = data["mode"]
        targets = data["targets"]
        if not password:
            os.remove(pfile)
            lf_send(lf_id, 'echo "Password cancelled"')
            sys.exit(0)

    ok = True
    summary = ""
    asked_pw = False
    try:
        if mode in ("extract-smart", "extract-here"):
            smart = (mode == "extract-smart")
            valid = [t for t in targets if os.path.isfile(t)]
            for idx, t in enumerate(valid, start=1):
                try:
                    ok = extract_one(t, smart, idx, len(valid), lf_id, password) and ok
                except NeedsPasswordError:
                    if lf_id:
                        save_pending(lf_id, mode, valid[idx - 1:])
                        set_corner_status(lf_id, "")
                        lf_send(lf_id, "push :password<space>")
                        asked_pw = True
                        ok = True
                        break
                    ok = False
                except WrongPasswordError:
                    if lf_id:
                        save_pending(lf_id, mode, valid[idx - 1:])
                        set_corner_status(lf_id, "")
                        lf_send(lf_id, 'echoerr "Wrong password! Press x or type :password <pw>"')
                        asked_pw = True
                    else:
                        print(f"\n{ERR}Wrong password!{RESET}")
                    ok = False
                    break
                if lf_id:
                    lf_send(lf_id, "reload")
            if not asked_pw and ok:
                if lf_id and os.path.exists(pending_file(lf_id)):
                    os.remove(pending_file(lf_id))
                summary = f"Extracted {len(valid)} archive(s)"
        elif mode == "create":
            fmt = targets[0]
            out_path = create_archive(fmt, targets[1:], lf_id)
            ok = out_path is not None
            if out_path:
                summary = f"Created {os.path.basename(out_path)}"
        else:
            if not lf_id:
                print(f"{ERR}Unknown mode: {mode}{RESET}")
            ok = False
    except KeyboardInterrupt:
        if not lf_id:
            print(f"\n{ERR}Cancelled.{RESET}")
        ok = False
    except Exception as exc:
        if lf_id:
            lf_send(lf_id, f'echoerr "Archive error: {exc}"')
        else:
            print(f"\n{ERR}Error: {exc}{RESET}")
        ok = False
    finally:
        if lf_id and not asked_pw:
            set_corner_status(lf_id, "")
            lf_send(lf_id, "reload", "draw")
            if ok and summary:
                lf_send(lf_id, f'echo "{summary}"')

    if not lf_id:
        if not ok:
            print(f"\n{DIM}Finished with errors.{RESET}")
        else:
            print(f"\n{ACCENT}Done.{RESET}")
        sys.stdout.write(f"{DIM}Press Enter to return to lf...{RESET}")
        sys.stdout.flush()
        sys.stdin.readline()


if __name__ == "__main__":
    main()
