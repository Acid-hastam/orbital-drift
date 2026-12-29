#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="all"
BACKUP_ROOT="$HOME/.orbital-drift-backup-$(date +%Y%m%d-%H%M%S)"

usage() {
  cat <<'EOF'
Usage: ./install.sh [--all | --theme-only | --help]

Installs the Orbital Drift desktop suite for Omarchy & Hyprland.
Existing files are backed up to ~/.orbital-drift-backup-<timestamp>/ before being overwritten.
Never runs sudo automatically.
EOF
}

for arg in "$@"; do
  case "$arg" in
    --theme-only) MODE="theme" ;;
    --all) MODE="all" ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage; exit 1 ;;
  esac
done

backup_if_exists() {
  local target="$1"
  if [ -e "$target" ] || [ -L "$target" ]; then
    local rel="${target#"$HOME"/}"
    mkdir -p "$BACKUP_ROOT/$(dirname "$rel")"
    cp -a "$target" "$BACKUP_ROOT/$rel"
  fi
}

copy_file() {
  local src="$1" dst="$2"
  backup_if_exists "$dst"
  mkdir -p "$(dirname "$dst")"
  cp -a "$src" "$dst"
}

echo "◆ Installing Orbital Drift (mode: $MODE)"
echo "  Backups -> $BACKUP_ROOT"

# Always install theme & wallpapers
mkdir -p "$HOME/.config/omarchy/themes"
backup_if_exists "$HOME/.config/omarchy/themes/orbital-drift"
rm -rf "$HOME/.config/omarchy/themes/orbital-drift"
cp -a "$REPO_DIR/theme/orbital-drift" "$HOME/.config/omarchy/themes/orbital-drift"

if [ -d "$HOME/.local/state/omarchy/current/theme" ]; then
  mkdir -p "$HOME/.local/state/omarchy/current/theme/backgrounds"
  cp -a "$REPO_DIR/theme/orbital-drift/backgrounds/." "$HOME/.local/state/omarchy/current/theme/backgrounds/"
fi

# App icons & cursor
mkdir -p "$HOME/.local/state/omarchy/current/icons"
backup_if_exists "$HOME/.local/state/omarchy/current/icons"
cp -a "$REPO_DIR/icons/app-icons/." "$HOME/.local/state/omarchy/current/icons/"

mkdir -p "$HOME/.local/share/icons"
backup_if_exists "$HOME/.local/share/icons/Orbital-Pixel-Cursor"
rm -rf "$HOME/.local/share/icons/Orbital-Pixel-Cursor"
cp -a "$REPO_DIR/cursor/Orbital-Pixel-Cursor" "$HOME/.local/share/icons/Orbital-Pixel-Cursor"

if [ "$MODE" = "all" ]; then
  # Plugins
  mkdir -p "$HOME/.config/omarchy/plugins"
  for d in "$REPO_DIR/plugins/"*; do
    name="$(basename "$d")"
    backup_if_exists "$HOME/.config/omarchy/plugins/$name"
    rm -rf "$HOME/.config/omarchy/plugins/$name"
    cp -a "$d" "$HOME/.config/omarchy/plugins/$name"
  done

  # Hyprland & Shell configs
  for f in "$REPO_DIR/hypr/"*; do
    copy_file "$f" "$HOME/.config/hypr/$(basename "$f")"
  done
  copy_file "$REPO_DIR/shell/shell.json" "$HOME/.config/omarchy/shell.json"
  copy_file "$REPO_DIR/shell/starship.toml" "$HOME/.config/starship.toml"
  copy_file "$REPO_DIR/shell/xdg-terminals.list" "$HOME/.config/xdg-terminals.list"
  copy_file "$REPO_DIR/shell/gamemode.ini" "$HOME/.config/gamemode.ini"
  copy_file "$REPO_DIR/shell/fontconfig/50-persian-vazirmatn.conf" "$HOME/.config/fontconfig/conf.d/50-persian-vazirmatn.conf"

  # Tools & helpers
  copy_file "$REPO_DIR/tools/orbital-icon-maker.html" "$HOME/Applications/orbital-icon-maker.html"
  copy_file "$REPO_DIR/tools/orbital-icon-maker.desktop" "$HOME/.local/share/applications/orbital-icon-maker.desktop"
  copy_file "$REPO_DIR/tools/gamemode-notify" "$HOME/.local/bin/gamemode-notify"
  copy_file "$REPO_DIR/tools/btop-zoom" "$HOME/.local/bin/btop-zoom"
  copy_file "$REPO_DIR/tools/omarchy-quit-active" "$HOME/.local/bin/omarchy-quit-active"
  chmod +x "$HOME/.local/bin/btop-zoom" "$HOME/.local/bin/omarchy-quit-active" "$HOME/.local/bin/gamemode-notify"

  # App themes
  copy_file "$REPO_DIR/apps/spicetify/orbital-drift" "$HOME/.config/spicetify/Themes/orbital-drift"
  copy_file "$REPO_DIR/apps/vencord/orbital-drift.theme.css" "$HOME/.config/Vencord/themes/orbital-drift.theme.css"
  copy_file "$REPO_DIR/apps/millennium/config.json" "$HOME/.config/millennium/config.json"
  copy_file "$REPO_DIR/apps/millennium/quick.css" "$HOME/.config/millennium/quick.css"
  copy_file "$REPO_DIR/apps/teamspeak3/styles/orbital_drift.qss" "$HOME/.ts3client/styles/orbital_drift.qss"
  copy_file "$REPO_DIR/apps/teamspeak3/styles/orbital_drift_chat.qss" "$HOME/.ts3client/styles/orbital_drift_chat.qss"
  copy_file "$REPO_DIR/apps/obs-studio/themes/OrbitalDrift.ovt" "$HOME/.config/obs-studio/themes/OrbitalDrift.ovt"
  cp -a "$REPO_DIR/apps/mpv/." "$HOME/.config/mpv/"
  copy_file "$REPO_DIR/apps/cliamp/themes/orbital-drift.toml" "$HOME/.config/cliamp/themes/orbital-drift.toml"
  cp -a "$REPO_DIR/apps/lf/." "$HOME/.config/lf/"
  copy_file "$REPO_DIR/apps/gtk/gtk-3.0/gtk.css" "$HOME/.config/gtk-3.0/gtk.css"
  copy_file "$REPO_DIR/apps/gtk/gtk-3.0/settings.ini" "$HOME/.config/gtk-3.0/settings.ini"
  copy_file "$REPO_DIR/apps/gtk/gtk-4.0/gtk.css" "$HOME/.config/gtk-4.0/gtk.css"
  copy_file "$REPO_DIR/apps/gtk/gtk-4.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"
  copy_file "$REPO_DIR/shell/environment.d/orbital-drift-cursor.conf" "$HOME/.config/environment.d/orbital-drift-cursor.conf"
  copy_file "$REPO_DIR/apps/branding/about.txt" "$HOME/.config/omarchy/branding/about.txt"
  copy_file "$REPO_DIR/apps/branding/screensaver.txt" "$HOME/.config/omarchy/branding/screensaver.txt"
fi

echo ""
echo "✓ Done! Run the following to refresh caches & reload:"
echo "  gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor || true"
echo "  fc-cache -f"
echo "  hyprctl reload && hyprctl configerrors"
echo "  hyprctl setcursor Orbital-Pixel-Cursor 24"
echo "  omarchy restart shell"
echo ""
echo "Manual optional steps:"
echo "  - Chromium policy: sudo install -Dm644 apps/chromium/color.json /etc/chromium/policies/managed/color.json
  - Chromium Space Home: copy apps/chromium/newtab/ to ~/.config/chromium-orbital-drift/newtab, append it to --load-extension= and add --disable-features=NtpFooter,NewTabFooter in ~/.config/chromium-flags.conf (apps/chromium/theme/ is optional; only works if managed color.json is moved/removed)"
echo "  - Firefox: copy apps/firefox/chrome/ into your Firefox profile directory"
echo "  - Telegram: apply theme/orbital-drift/orbital-drift.tdesktop-theme inside Telegram Desktop"
