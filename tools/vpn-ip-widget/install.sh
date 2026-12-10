#!/usr/bin/env bash
# Installs the VPN IP widget and puts it on the XFCE panel just left of the clock.
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.local/share/vpn-ip-widget"

if ! ls /usr/lib/*/xfce4/panel/plugins/libgenmon.so >/dev/null 2>&1; then
    echo "Installing xfce4-genmon-plugin (needs sudo)..."
    sudo apt-get install -y xfce4-genmon-plugin
fi
command -v xclip >/dev/null || echo "Tip: 'sudo apt install xclip' enables click-to-copy."

mkdir -p "$DEST"
cp -r "$SRC/vpn-ip.sh" "$SRC/icons" "$DEST/"
chmod +x "$DEST/vpn-ip.sh"

xq() { xfconf-query -c xfce4-panel "$@"; }

# Already on a panel? Then the files were just refreshed.
for p in $(xq -l | grep -E '^/plugins/plugin-[0-9]+/command$'); do
    if [ "$(xq -p "$p")" = "$DEST/vpn-ip.sh" ]; then
        echo "Widget already on the panel; files updated."; exit 0
    fi
done

# Find the clock, and the panel that holds it.
clock_id=""; panel=""
for p in $(xq -l | grep -E '^/plugins/plugin-[0-9]+$'); do
    if [ "$(xq -p "$p")" = clock ]; then clock_id=${p##*-}; break; fi
done
for p in $(xq -l | grep -E '^/panels/panel-[0-9]+/plugin-ids$'); do
    ids=$(xq -p "$p" | grep -E '^[0-9]+$')
    if [ -z "$clock_id" ] || echo "$ids" | grep -qx "$clock_id"; then
        panel=$(echo "$p" | cut -d/ -f3); break
    fi
done
[ -n "$panel" ] || { echo "No XFCE panel found. Add a 'Generic Monitor' manually with command: $DEST/vpn-ip.sh"; exit 1; }

# New plugin id = highest existing + 1
new=$(( $(xq -l | grep -oE '^/plugins/plugin-[0-9]+' | grep -oE '[0-9]+$' | sort -n | tail -1) + 1 ))

xq -n -p "/plugins/plugin-$new" -t string -s genmon
xq -n -p "/plugins/plugin-$new/command" -t string -s "$DEST/vpn-ip.sh"
xq -n -p "/plugins/plugin-$new/use-label" -t bool -s false
xq -n -p "/plugins/plugin-$new/text" -t string -s ""
xq -n -p "/plugins/plugin-$new/update-period" -t int -s 5000
xq -n -p "/plugins/plugin-$new/enable-single-row" -t bool -s true
# Older genmon versions read an rc file instead of xfconf
mkdir -p "$HOME/.config/xfce4/panel"
printf 'Command=%s\nUseLabel=0\nText=\nUpdatePeriod=5000\nFont=(default)\n' "$DEST/vpn-ip.sh" \
    > "$HOME/.config/xfce4/panel/genmon-$new.rc"

# Rebuild the panel's plugin list with the widget just before the clock
args=(); placed=0
for id in $ids; do
    if [ "$id" = "$clock_id" ]; then args+=(-t int -s "$new"); placed=1; fi
    args+=(-t int -s "$id")
done
[ "$placed" = 1 ] || args+=(-t int -s "$new")
xq -p "/panels/$panel/plugin-ids" --force-array "${args[@]}"

[ -f "$HOME/.config/vpn-ip-widget.conf" ] || echo "PANEL=$panel" > "$HOME/.config/vpn-ip-widget.conf"

xfce4-panel -r >/dev/null 2>&1 &
echo "Done: VPN IP widget added to $panel next to the clock."
