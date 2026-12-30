# Orbital Drift — Night Voyage Style Guide

Design-system reference for building plugins, widgets, and app ports that stay visually consistent across the **Orbital Drift** suite. Machine-readable token values live in [`theme/orbital-drift/palette.json`](../theme/orbital-drift/palette.json) and base shell colors in [`theme/orbital-drift/colors.toml`](../theme/orbital-drift/colors.toml).

---

## 1. Surface Elevation Hierarchy

Step surfaces upward from deepest backdrop to interactive frame border. Avoid skipping more than two steps inside nested containers.

| Level | Token | Hex | Usage |
| :---: | :--- | :--- | :--- |
| 0 | `void` | `#060812` | Deepest backdrop, fullscreen wallpaper vignette & hard `0px` drop shadows |
| 1 | `abyss` | `#0a0c1a` | Popovers, modal headers, base bar trays & recessed viewports |
| 2 | `deck` | `#0f1226` | Primary window, dialog & app background fill |
| 3 | `keycap` | `#141933` | Cards, keycap tiles, bar chips & input slots |
| 4 | `elevated` | `#1a1f3d` | Hover states, active row highlights & recessed control strips |
| 5 | `slate` | `#28305c` | Crisp `0px` frame borders, dividers & text selection background |

---

## 2. Typography Rules

| Role | Primary Font | Notes |
| :--- | :--- | :--- |
| **Headers, tabs, badges, OSD, timestamps & code** | `Terminess Nerd Font` | Sharp retro pixel cadence; use bold for titles, chips, and terminal output (`12pt Bold` in Alacritty) |
| **Body copy & long prose** | System sans-serif | Keep paragraphs comfortable to scan without wide letter-spacing |
| **Persian (RTL) fallback** | `Vazirmatn NL` | Primary RTL font across fontconfig, Firefox, mpv & desktop apps so mixed FA/EN strings align cleanly |

Keep pixel badges uppercase with modest letter spacing; reserve italics for subtle metadata or redacted notices.

---

## 3. Shape, Borders & Shadows

- **Strict `0px` border radius everywhere.** Never apply rounded pills, soft cards, or circular buttons on UI containers.
- **Crisp hairline borders:** Use `1px`–`2px` solid `slate` (`#28305c`) for resting frames; promote active/focused borders to `gold` (`#f0be67`), `cyan` (`#5ce1e6`), `mint` (`#6fd6a7`), or `violet` (`#b38cd9`).
- **Keycap bevels:** Optional `2px`–`4px` solid bottom stripe in an accent token (`gold`, `cyan`, `mint`, `violet`, `coral`) distinguishes tactile tiles and chips without gradients.
- **Hard drop shadows:** Offset solid `void` (`#060812`) with zero blur (e.g., `+4px +4px` on small chips, `+6px +6px` to `+8px +8px` on popups and cards).
- **Avoid glassmorphism and heavy blur** on dense text cards; keep contrast crisp against dark surfaces.

---

## 4. Semantic Color Mapping

| Semantic Role | Token | Hex | Typical Use |
| :--- | :--- | :--- | :--- |
| **Primary accent / focus** | `gold` | `#f0be67` | Active workspace, primary buttons, focused window outline, cursor accents |
| **Active highlight / bevel** | `amber` | `#ffd580` | Bright active text, hovered highlights, keycap bevels |
| **Telemetry / network / VPN** | `cyan` | `#5ce1e6` | Network metrics, mic/brightness bars, VPN stripes, informational outlines |
| **Success / online / done** | `mint` | `#6fd6a7` | Connected states, completed tasks, seen ticks, recording confirmation |
| **Nebula / DND / media** | `violet` | `#b38cd9` | DND bedtime UI, secondary media tags, atmospheric accents |
| **Alerts / danger / stop** | `coral` | `#e06c75` | Destructive actions, errors, stop buttons, mute states |
| **Primary text** | `fg` | `#dfe6fa` | Headings, active labels, main content |
| **Secondary text** | `sub` | `#91a0c9` | Subtitles, inactive tabs, helper copy |
| **Disabled / muted text** | `dim` | `#6f7ba8` | Timestamps, placeholders, disabled controls |

Extended ANSI shades (`orange`, `blue`, `brown`, `bright_*`, `muted`, `light_foreground`, `bright_foreground`) are listed under `extended` in `palette.json` for terminal emulators, editors, and icon accents.

---

## 5. Porting a New App Using `palette.json`

1. **Read tokens from `theme/orbital-drift/palette.json`** — never invent off-palette hex codes for core chrome.
2. **Map backgrounds first:**
   - Main app canvas → `deck` (`#0f1226`)
   - Sidebars / titlebars / popovers → `abyss` (`#0a0c1a`)
   - Cards / buttons / inputs → `keycap` (`#141933`), hover → `elevated` (`#1a1f3d`)
   - Borders & selection → `slate` (`#28305c`)
3. **Map foregrounds & accents:**
   - Body text → `fg`, secondary → `sub`, disabled → `dim`
   - Primary action / focus → `gold` (hover `amber`)
   - Status colors → `cyan` (info/net), `mint` (ok), `violet` (media/DND), `coral` (danger)
4. **Enforce `0px` corners** on windows, buttons, inputs, tooltips, scrollbars, and menus.
5. **Pair fonts:** `Terminess Nerd Font` for UI labels/headers/code and `Vazirmatn NL` for RTL fallback.
6. **Keep secrets & paths portable:** never hardcode `/home/<user>` paths, tokens, or personal IPs; use templates or `$HOME` where supported.
7. **Capture a clean screenshot** on a privacy-safe workspace (no DMs, IPs, or city names) if adding a README preview.
