# Input Method Indicator (`com.codazzel.input-osd`)

A centered, click-through on-screen display (OSD) plugin for the [Omarchy](https://omarchy.org) shell that appears whenever you switch Hyprland keyboard layouts or Fcitx5 input methods.

Built by **[Codazzel](https://codazzel.com)**.

<p align="center">
  <img src="preview.png" alt="Input Method Indicator preview showing keyboard layouts and Fcitx5 input methods" width="680">
</p>

## Features

- **Tactile keycap graphic & native script legends:** Displays a sculpted, theme-adaptive keycap badge with the active language/IME code (`EN`, `TR`, `FA`, `あ`, `한`, `拼`, …) and native script mark (`Aa`, `Ğ`, `ف`, `日`, …).
- **Layout & input-method cycle strip:** Highlights your active position across all configured XKB layouts and Fcitx5 composition engines in Omarchy's `Super + I` cycle order.
- **Instant, non-intrusive overlay:** Renders centered on the focused monitor with an empty Wayland input region (`mask: Region {}`) and `WlrKeyboardFocus.None` so it never steals focus or blocks clicks.
- **Native Omarchy integration:** Follows your active Omarchy theme live, respects `omarchy toggle animations` via `Style.duration(...)`, mirrors automatically for right-to-left languages, includes `en`, `tr`, and `fa` translations, and runs zero polling timers while idle.
- **Clean safety posture:** All displayed strings render through `PlainText` (`Text.PlainText`) with length bounds and control-character stripping. No network access and no elevated privileges are required.

## Installation

```bash
omarchy plugin add https://github.com/rezar-84/omarchy-input-osd.git --enable
```

Or install manually by cloning into your Omarchy plugins directory:

```bash
git clone https://github.com/rezar-84/omarchy-input-osd.git ~/.config/omarchy/plugins/com.codazzel.input-osd
omarchy-shell shell rescanPlugins
omarchy plugin enable com.codazzel.input-osd
```

## Removal

```bash
omarchy plugin disable com.codazzel.input-osd
omarchy plugin remove com.codazzel.input-osd
```

## IPC Commands

```bash
# Show the current layout/input method indicator on demand
omarchy-shell com.codazzel.input-osd show

# Preview a custom layout card
omarchy-shell com.codazzel.input-osd preview "FA" "Persian" "EN,TR,FA"

# Dismiss immediately
omarchy-shell com.codazzel.input-osd hide

# Inspect current state as JSON
omarchy-shell com.codazzel.input-osd state
```

## Dependencies

This plugin relies only on standard Omarchy desktop components already present on Omarchy systems:

- `omarchy-shell` (Quickshell + `qs.Commons` / `qs.Ui`)
- `hyprctl` (Hyprland) — reads keyboard layout list and active keymap
- `xkbcli` (`libxkbcommon`) — maps layout descriptions to short language codes once at startup
- `fcitx5` (optional) — tracked automatically through Omarchy's built-in `InputMethodState`

No external packages, network requests, or elevated permissions are required.

## Testing

```bash
omarchy plugin validate ~/.config/omarchy/plugins/com.codazzel.input-osd
node ~/.config/omarchy/plugins/com.codazzel.input-osd/test/model-test.cjs
```

## License

[MIT](LICENSE) — © 2026 [Codazzel](https://codazzel.com)
