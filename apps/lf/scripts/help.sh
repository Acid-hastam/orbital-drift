#!/usr/bin/env bash
# Orbital Drift (Night Voyage) Keybindings Cheat-Sheet for lf

ESC=$(printf '\033')
GOLD="${ESC}[38;2;240;190;103;1m"
CYAN="${ESC}[38;2;92;225;230;1m"
MINT="${ESC}[38;2;111;214;167;1m"
VIOLET="${ESC}[38;2;179;140;217;1m"
BLUE="${ESC}[38;2;108;180;245m"
FG="${ESC}[38;2;223;230;250m"
SUB="${ESC}[38;2;145;160;201m"
DIM="${ESC}[38;2;111;123;168m"
CORAL="${ESC}[38;2;224;108;117;1m"
R="${ESC}[0m"

cat << EOF | less -R

${GOLD}  ◆ ORBITAL DRIFT // lf KEYMAP${R}
${DIM}  ────────────────────────────────────────────────────────────────────────${R}

${CYAN}  NAVIGATION${R}
    ${GOLD}h j k l${R} / Arrows   Move / Enter dir / Back
    ${GOLD}Enter${R}              Open (editor for text, xdg-open for media)
    ${GOLD}o${R}                  Force open with default app (xdg-open)
    ${GOLD}e${R}                  Edit in \$EDITOR
    ${GOLD}i${R}                  Fullscreen preview pager
    ${GOLD}F${R}                  Fuzzy jump (fd + fzf)
    ${GOLD}J${R}                  Zoxide jump
    ${GOLD}.${R}                  Toggle hidden files
    ${GOLD}w${R}                  Drop into shell in current dir

${CYAN}  QUICK JUMP${R}
    ${GOLD}gh${R} ~   ${GOLD}gd${R} Downloads   ${GOLD}gv${R} Videos   ${GOLD}gp${R} Pictures   ${GOLD}gm${R} Music
    ${GOLD}go${R} Docs   ${GOLD}gc${R} ~/.config   ${GOLD}gt${R} Trash   ${GOLD}g/${R} /

${CYAN}  FILES & SELECTION${R}
    ${GOLD}Space${R}              Toggle select & move down    ${GOLD}C${R}  Clear selection
    ${GOLD}y / d / p${R}          Copy / Cut / Paste
    ${GOLD}Y / N${R}              Copy full path / filename
    ${GOLD}a / n${R}              Create folder / file
    ${GOLD}r / R${R}              Rename / Bulk rename
    ${CORAL}D / Del${R}            Move to Trash                ${CORAL}Shift+Del${R}  Delete forever
    ${GOLD}S${R}                  Exact folder size

${VIOLET}  MEDIA & ARCHIVES (background % in bottom-right HUD)${R}
    ${VIOLET}c${R}                  GPU compress video (live %)
    ${MINT}x / X${R}              Smart extract / Extract here (prompts :password if encrypted)
    ${MINT}z / T${R}              Create .zip / .tar.zst

${BLUE}  SORTING & DISPLAY${R}
    ${GOLD}sn${R} Natural   ${GOLD}ss${R} Size   ${GOLD}st${R} Time   ${GOLD}sc${R} Custom sizes
    ${GOLD}Ctrl+r${R} Reload   ${GOLD}? / F1${R} This help   ${GOLD}q${R} Quit

${DIM}  ────────────────────────────────────────────────────────────────────────${R}
${SUB}  Press ${GOLD}q${SUB} to return to Orbital Drift lf.${R}

EOF
