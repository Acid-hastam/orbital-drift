# Contributing to Orbital Drift

Thanks for helping improve **Orbital Drift**! Keep changes focused, clean, and faithful to the **Night Voyage** design language.

## Bug Reports

Use the **Bug Report** issue template (`.github/ISSUE_TEMPLATE/bug_report.yml`) and include:
- Omarchy / Hyprland version
- Affected plugin, tool, or app config
- Exact steps to reproduce
- Relevant logs or a privacy-safe screenshot (redact IPs, city names, usernames, and private chats)

## Plugin Fixes & Improvements

- Scope each PR to a single plugin or clear fix.
- Preserve strict `0px` corners and semantic tokens from [`theme/orbital-drift/palette.json`](theme/orbital-drift/palette.json).
- Never hardcode `/home/<user>` paths, tokens, secrets, or personal data. Use `$HOME`, `os.getenv("HOME")`, `Path.home()`, or the `__HOME__` template helper in `install.sh`.
- Do not modify upstream license notices in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

## New App Ports

1. Follow [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) and pull every core hex value from [`theme/orbital-drift/palette.json`](theme/orbital-drift/palette.json).
2. Enforce `0px` sharp corners and pair `Terminess Nerd Font` with `Vazirmatn NL` for Persian (RTL) fallback.
3. Add the app config under `apps/<app-name>/` and wire a backup-safe install entry in `install.sh` (never add `sudo`).
4. Capture any preview screenshot on a clean, privacy-safe workspace.

## Local Validation Checks

Before opening a pull request, run the same lightweight checks executed by `.github/workflows/validate.yml`:

```bash
# 1. Shell syntax
bash -n install.sh
bash -n plugins/acid.lock/poster.sh
for f in tools/*; do
  [ -f "$f" ] && head -n 1 "$f" | grep -Eq '^#!.*(bash|/sh)\b' && bash -n "$f"
done

# 2. Python syntax
python3 -m py_compile tools/gsr-notify icons/rebuild_app_icons_keycap.py apps/lf/scripts/*.py

# 3. JSON validation (incl. palette.json)
python3 - <<'PY'
import glob, json, pathlib
files = sorted(set(
    ["shell/shell.json", "theme/orbital-drift/palette.json"]
    + glob.glob("plugins/*/manifest.json")
    + glob.glob("apps/chromium/**/*.json", recursive=True)
))
for f in files:
    json.loads(pathlib.Path(f).read_text(encoding="utf-8"))
print(f"Validated {len(files)} JSON files")
PY

# 4. SVG XML & README asset checks
python3 -c 'import xml.etree.ElementTree as ET; ET.parse("assets/banner.svg"); ET.parse("assets/footer.svg")'

# 5. Lua syntax (if luac is installed)
luac -p hypr/*.lua
```

Keep PRs crisp and avoid committing generated caches (`__pycache__/`, `.bak*`, `.tmp*`) or large binaries (`> 10 MB`).
