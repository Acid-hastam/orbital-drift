#!/usr/bin/env bash
# Hackerman Keybindings Cheat-Sheet for lf

ESC=$(printf '\033')
ACCENT="${ESC}[38;2;130;251;156;1m"
CYAN="${ESC}[38;2;124;248;247;1m"
TEAL="${ESC}[38;2;80;247;212m"
BLUE="${ESC}[38;2;130;157;212m"
FG="${ESC}[38;2;221;247;255m"
DIM="${ESC}[38;2;106;110;149m"
WARN="${ESC}[38;2;80;248;114;1m"
R="${ESC}[0m"

cat << EOF | less -R

${ACCENT}  ██╗     ███████╗${R}   ${CYAN}HACKERMAN FILE MANAGER — HOTKEYS${R}
${ACCENT}  ██║     ██╔════╝${R}   ${DIM}Press q to return to lf${R}
${ACCENT}  ██║     █████╗  ${R}
${ACCENT}  ██║     ██╔══╝  ${R}
${ACCENT}  ███████╗██║     ${R}
${ACCENT}  ╚══════╝╚═╝     ${R}

${CYAN}━━ Navigation ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${R}
  ${ACCENT}j / k / ↑ / ↓${R}     ${FG}Move down / up${R}
  ${ACCENT}h / l / ← / →${R}     ${FG}Parent directory / Open directory or file${R}
  ${ACCENT}gg / G${R}            ${FG}Jump to top / bottom${R}
  ${ACCENT}gh / gd / gv${R}      ${FG}Home (~) / Downloads / Videos${R}
  ${ACCENT}gp / gm / go${R}      ${FG}Pictures / Music / Documents${R}
  ${ACCENT}gc / gt / g/${R}      ${FG}~/.config / Trash / Root (/)${R}
  ${ACCENT}F / J${R}             ${FG}Fuzzy jump (fzf) / Zoxide directory jump${R}

${CYAN}━━ Selection & Clipboard ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${R}
  ${ACCENT}Space${R}             ${FG}Select / unselect file & move down${R}
  ${ACCENT}v / V / u${R}         ${FG}Invert selection / Visual mode / Unselect all${R}
  ${ACCENT}y / d / p${R}         ${FG}Copy / Cut / Paste${R}
  ${ACCENT}C${R}                 ${FG}Clear Copy & Cut clipboard${R}
  ${ACCENT}Y / N${R}             ${FG}Copy full path / filename to Wayland clipboard${R}

${CYAN}━━ Files & Folders ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${R}
  ${ACCENT}Enter / o${R}         ${FG}Open file (editor for text, xdg-open for media)${R}
  ${ACCENT}e / i / w${R}         ${FG}Edit in \$EDITOR / Pager preview / Open shell here${R}
  ${ACCENT}a / n${R}             ${FG}New directory (mkdir) / New file (touch)${R}
  ${ACCENT}r / R${R}             ${FG}Rename / Bulk rename selected files in \$EDITOR${R}
  ${WARN}D / Delete${R}        ${FG}Move to Trash (safe, recoverable in gt)${R}
  ${WARN}Shift+Delete${R}      ${FG}Permanent delete (with confirmation)${R}

${CYAN}━━ Video Compression & Archives ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${R}
  ${ACCENT}c${R}                 ${FG}Compress video with GPU (background % in bottom-right)${R}
                    ${DIM}Saves <name>_compressed.mp4 right next to original${R}
  ${ACCENT}x / X${R}             ${FG}Smart extract archive / Extract directly here (%)${R}
                    ${DIM}Supports .rar, .zip, .7z, .tar.*, .iso (prompts :password at bottom if locked)${R}
  ${ACCENT}z / T${R}             ${FG}Compress selected to .zip / .tar.zst (background %)${R}

${CYAN}━━ View, Sizes & Search ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${R}
  ${ACCENT}S${R}                 ${FG}Calculate exact full size for selected folders${R}
  ${ACCENT}.${R}                 ${FG}Toggle hidden files${R}
  ${ACCENT}sn / ss / st / sc${R} ${FG}Sort: Natural / Size / Time / Custom folder sizes${R}
  ${ACCENT}/ / f${R}             ${FG}Search / Live filter current folder${R}
  ${ACCENT}? / F1${R}            ${FG}Show this hotkey cheat-sheet${R}
  ${ACCENT}q${R}                 ${FG}Quit lf${R}

EOF
