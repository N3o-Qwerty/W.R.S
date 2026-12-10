#!/usr/bin/env bash
# VPN IP widget for xfce4-genmon-plugin: logo + VPN IP, icon colour follows the panel.
# Optional overrides in ~/.config/vpn-ip-widget.conf:
#   COLOR=auto|white|black   PANEL=panel-1   IFACES="tun0 wg0"   NO_VPN_TEXT="no vpn"
DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
COLOR=auto; PANEL=panel-1; IFACES=""; NO_VPN_TEXT="no vpn"
[ -f "$HOME/.config/vpn-ip-widget.conf" ] && . "$HOME/.config/vpn-ip-widget.conf"

xq() { xfconf-query -c "$1" -p "$2" 2>/dev/null; }

# --- VPN address: first tunnel-type interface that has an IPv4 address ---------
ip_of() { ip -4 -o addr show dev "$1" 2>/dev/null | awk '{sub(/\/.*/,"",$4); print $4; exit}'; }
vpn_if=""; vpn_ip=""
if [ -z "$IFACES" ]; then
    IFACES=$(ip -o link show up 2>/dev/null | awk -F': ' '{sub(/@.*/,"",$2); print $2}' \
             | grep -E '^(tun|tap|wg|ppp|proton|nordlynx|tailscale|utun|vpn)' )
fi
for i in $IFACES; do
    a=$(ip_of "$i"); [ -n "$a" ] && { vpn_if=$i; vpn_ip=$a; break; }
done

# --- icon colour: white on a dark panel, black on a light one ------------------
if [ "$COLOR" = auto ]; then
    COLOR=black
    if [ "$(xq xfce4-panel /panels/dark-mode)" = true ]; then
        COLOR=white
    elif [ "$(xq xfce4-panel "/panels/$PANEL/background-style")" = 1 ]; then
        # solid custom colour: values are R G B A as 0..1 floats, one per line
        lum=$(xq xfce4-panel "/panels/$PANEL/background-rgba" | grep -E '^[0-9.]+$' \
              | awk 'NR==1{r=$1} NR==2{g=$1} NR==3{b=$1} END{print (0.299*r+0.587*g+0.114*b < 0.5) ? "dark" : "light"}')
        [ "$lum" = dark ] && COLOR=white
    elif xq xsettings /Net/ThemeName | grep -qi dark; then
        COLOR=white
    fi
fi

# --- icon size: largest pre-rendered icon that fits the panel row --------------
psize=$(xq xfce4-panel "/panels/$PANEL/size"); rows=$(xq xfce4-panel "/panels/$PANEL/nrows")
case "$psize" in ''|*[!0-9]*) psize=28;; esac
case "$rows" in ''|*[!0-9]*|0) rows=1;; esac
fit=$(( psize / rows - 2 )); size=16
for s in 16 20 24 28 32 40 48 64; do [ "$s" -le "$fit" ] && size=$s; done

echo "<img>$DIR/icons/wrs-$COLOR-$size.png</img>"
if [ -n "$vpn_ip" ]; then
    echo "<txt> $vpn_ip </txt>"
    echo "<tool>VPN $vpn_if: $vpn_ip — click to copy</tool>"
    if command -v xclip >/dev/null; then
        echo "<txtclick>sh -c 'printf %s $vpn_ip | xclip -selection clipboard'</txtclick>"
        echo "<click>sh -c 'printf %s $vpn_ip | xclip -selection clipboard'</click>"
    fi
else
    echo "<txt> $NO_VPN_TEXT </txt>"
    echo "<tool>No VPN interface is up</tool>"
fi
