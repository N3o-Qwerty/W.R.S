#!/usr/bin/env bash
# Target/victim panel widget for xfce4-genmon-plugin.
# Optional overrides in ~/.config/vic-widget.conf:
#   PANEL=panel-1   NO_TARGET_TEXT="no target"   TEXT_COLOR="#ff4c4c"
DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
TARGET_FILE="$HOME/.config/vic/targets"
PANEL=panel-1; NO_TARGET_TEXT="no target"; TEXT_COLOR="#ff4c4c"
# shellcheck disable=SC1091
[ -f "$HOME/.config/vic-widget.conf" ] && . "$HOME/.config/vic-widget.conf"

xq() { xfconf-query -c "$1" -p "$2" 2>/dev/null; }

clipboard_available() {
    local x11=0 wayland=0
    [ -n "${DISPLAY:-}" ] && x11=1
    [ -n "${WAYLAND_DISPLAY:-}" ] && wayland=1
    if [ "$x11" -eq 0 ] && [ "$wayland" -eq 0 ]; then
        x11=1; wayland=1
    fi
    if [ "$x11" -eq 1 ] && { command -v xclip >/dev/null 2>&1 || command -v xsel >/dev/null 2>&1; }; then
        return 0
    fi
    if [ "$wayland" -eq 1 ] && command -v wl-copy >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

copy_first_target() {
    [ -s "$TARGET_FILE" ] || exit 0
    local first_line val x11=0 wayland=0 bin
    IFS= read -r first_line < "$TARGET_FILE" || exit 0
    val="${first_line#*:}"
    [ -n "$val" ] || exit 0

    [ -n "${DISPLAY:-}" ] && x11=1
    [ -n "${WAYLAND_DISPLAY:-}" ] && wayland=1
    if [ "$x11" -eq 0 ] && [ "$wayland" -eq 0 ]; then
        x11=1; wayland=1
    fi
    if [ "$x11" -eq 1 ] && bin=$(command -v xclip 2>/dev/null); then
        printf '%s' "$val" | "$bin" -selection clipboard
    elif [ "$x11" -eq 1 ] && bin=$(command -v xsel 2>/dev/null); then
        printf '%s' "$val" | "$bin" --clipboard --input
    elif [ "$wayland" -eq 1 ] && bin=$(command -v wl-copy 2>/dev/null); then
        printf '%s' "$val" | "$bin"
    fi
    exit 0
}

if [ "${1:-}" = "--copy" ]; then
    copy_first_target
fi

escape_pango() {
    local s=$1
    s=${s//&/&amp;}
    s=${s//</&lt;}
    s=${s//>/&gt;}
    printf '%s' "$s"
}

# --- icon size: largest pre-rendered icon that fits the panel row --------------
psize=$(xq xfce4-panel "/panels/$PANEL/size"); rows=$(xq xfce4-panel "/panels/$PANEL/nrows")
case "$psize" in ''|*[!0-9]*) psize=28;; esac
case "$rows" in ''|*[!0-9]*|0) rows=1;; esac
fit=$(( psize / rows - 2 )); size=16
for s in 16 20 24 28 32 40 48 64; do [ "$s" -le "$fit" ] && size=$s; done

echo "<img>$DIR/icons/wrs-red-$size.png</img>"

if [ -s "$TARGET_FILE" ]; then
    display_vals=()
    tooltip_lines=()
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        type="${line%%:*}"
        val="${line#*:}"
        display_vals+=("$val")
        tooltip_lines+=("$type: $val")
    done < "$TARGET_FILE"

    joined=$(IFS=" | "; printf '%s' "${display_vals[*]}")
    joined_markup=$(escape_pango "$joined")
    tooltip=$(printf '%s\n' "${tooltip_lines[@]}")
    tooltip_markup=$(escape_pango "$tooltip")

    if [ -n "$TEXT_COLOR" ]; then
        echo "<txt><span foreground='$TEXT_COLOR'> $joined_markup </span></txt>"
    else
        echo "<txt> $joined_markup </txt>"
    fi

    if clipboard_available; then
        echo "<tool>${tooltip_markup}
Click to copy first target</tool>"
        echo "<txtclick>$DIR/vic-widget.sh --copy</txtclick>"
        echo "<click>$DIR/vic-widget.sh --copy</click>"
    else
        echo "<tool>${tooltip_markup}</tool>"
    fi
else
    no_target_markup=$(escape_pango "$NO_TARGET_TEXT")
    echo "<txt> $no_target_markup </txt>"
    echo "<tool>No target set — run: vic -ip &lt;ip&gt;</tool>"
fi
