#!/usr/bin/env bash
# VPN tunnel-address widget for xfce4-genmon-plugin.
# Shows the address configured on the tunnel interface (for example tun0's
# 10.8.0.6), not the public IP. It does not look up anything on the network.
# Optional overrides in ~/.config/vpn-ip-widget.conf:
#   COLOR=auto|white|black   PANEL=panel-1   IFACES="tun0 wg0"   NO_VPN_TEXT="no vpn"
# IFACES is a priority list: the first interface with an address is shown.
# When IFACES is empty, tun* (tun0 before tun1) wins over wg* and the other names.
DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
COLOR=auto; PANEL=panel-1; IFACES=""; NO_VPN_TEXT="no vpn"
# shellcheck disable=SC1091
[ -f "$HOME/.config/vpn-ip-widget.conf" ] && . "$HOME/.config/vpn-ip-widget.conf"

xq() { xfconf-query -c "$1" -p "$2" 2>/dev/null; }

# Lower rank is preferred. tailscale is matched before tap because tap* would
# otherwise swallow the longer name. Within one rank the numeric suffix orders
# tun0 ahead of tun1 and tun10.
iface_rank() {
    case "$1" in
        tun*) printf '%s\n' 10 ;;
        utun*) printf '%s\n' 20 ;;
        tailscale*) printf '%s\n' 80 ;;
        tap*) printf '%s\n' 30 ;;
        ppp*) printf '%s\n' 40 ;;
        wg*) printf '%s\n' 50 ;;
        nordlynx*) printf '%s\n' 60 ;;
        proton*) printf '%s\n' 70 ;;
        vpn*) printf '%s\n' 90 ;;
        *) printf '%s\n' 99 ;;
    esac
}

iface_num() {
    local n
    n=$(printf '%s' "$1" | grep -oE '[0-9]+$' || true)
    if [ -n "$n" ]; then
        printf '%s\n' "$n"
    else
        printf '%s\n' 0
    fi
}

# Up interfaces whose names look like tunnels, in priority order (one per line).
default_ifaces() {
    local name rank num i
    i=0
    {
        while IFS= read -r name; do
            [ -n "$name" ] || continue
            rank=$(iface_rank "$name")
            num=$(iface_num "$name")
            printf '%s %s %s %s\n' "$rank" "$num" "$i" "$name"
            i=$((i + 1))
        done < <(ip -o link show up 2>/dev/null | awk -F': ' '{sub(/@.*/,"",$2); print $2}' \
                 | grep -E '^(tun|tap|wg|ppp|proton|nordlynx|tailscale|utun|vpn)' || true)
    } | sort -k1,1n -k2,2n -k3,3n | awk '{print $4}'
}

# First address token from `ip -o addr` (handles both "addr/prefix" and "addr peer ...").
first_addr_field() {
    awk '{sub(/\/.*/,"",$4); print $4; exit}'
}

ipv4_of() {
    ip -4 -o addr show dev "$1" 2>/dev/null | first_addr_field
}

# Global IPv6 only. Link-local fe80:: is excluded by `scope global`.
# A stable address is preferred; temporary/deprecated are used only if nothing else is global.
ipv6_global_of() {
    local lines addr
    lines=$(ip -6 -o addr show dev "$1" scope global 2>/dev/null || true)
    [ -n "$lines" ] || return 0
    addr=$(printf '%s\n' "$lines" | awk '
        /temporary/ || /deprecated/ { next }
        { sub(/\/.*/, "", $4); print $4; exit }
    ')
    if [ -z "$addr" ]; then
        addr=$(printf '%s\n' "$lines" | awk '{ sub(/\/.*/, "", $4); print $4; exit }')
    fi
    [ -n "$addr" ] && printf '%s\n' "$addr"
}

# IPv4 when the interface has one, otherwise its global IPv6 address.
addr_of() {
    local a
    a=$(ipv4_of "$1")
    if [ -n "$a" ]; then
        printf '%s\n' "$a"
        return 0
    fi
    ipv6_global_of "$1"
}

# Shell command that copies $1, or nothing when no usable clipboard tool is installed.
# xclip, then xsel, on X11 (DISPLAY). wl-copy only when Wayland is available.
# With neither display variable set, any installed tool is used.
clipboard_shell() {
    local ip=$1 bin x11=0 wayland=0
    case "$ip" in
        ''|*[!0-9A-Fa-f:.]*) return 0 ;;
    esac
    [ -n "${DISPLAY:-}" ] && x11=1
    [ -n "${WAYLAND_DISPLAY:-}" ] && wayland=1
    if [ "$x11" -eq 0 ] && [ "$wayland" -eq 0 ]; then
        x11=1
        wayland=1
    fi
    if [ "$x11" -eq 1 ] && bin=$(command -v xclip 2>/dev/null); then
        printf "printf %%s %s | %s -selection clipboard" "$ip" "$bin"
    elif [ "$x11" -eq 1 ] && bin=$(command -v xsel 2>/dev/null); then
        printf "printf %%s %s | %s --clipboard --input" "$ip" "$bin"
    elif [ "$wayland" -eq 1 ] && bin=$(command -v wl-copy 2>/dev/null); then
        printf "printf %%s %s | %s" "$ip" "$bin"
    fi
}

# --- tunnel address -----------------------------------------------------------
vpn_if=""; vpn_ip=""
iface_list=()
if [ -z "$IFACES" ]; then
    mapfile -t iface_list < <(default_ifaces)
else
    # IFACES is a priority list. Newlines count as separators, as they did
    # when the list was split on IFS.
    iface_words=${IFACES//$'\r'/}
    iface_words=${iface_words//$'\n'/ }
    read -r -a iface_list <<< "$iface_words"
fi
for i in "${iface_list[@]}"; do
    [ -n "$i" ] || continue
    a=$(addr_of "$i")
    if [ -n "$a" ]; then
        vpn_if=$i
        vpn_ip=$a
        break
    fi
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
    copy_cmd=$(clipboard_shell "$vpn_ip")
    if [ -n "$copy_cmd" ]; then
        echo "<tool>VPN tunnel address on $vpn_if: $vpn_ip — click to copy</tool>"
        echo "<txtclick>sh -c '$copy_cmd'</txtclick>"
        echo "<click>sh -c '$copy_cmd'</click>"
    else
        echo "<tool>VPN tunnel address on $vpn_if: $vpn_ip</tool>"
    fi
else
    # genmon feeds <txt> to Pango markup. An unescaped & makes the line invalid,
    # genmon keeps the previous label, and a disconnected tunnel address sticks.
    no_vpn_markup=${NO_VPN_TEXT//&/&amp;}
    no_vpn_markup=${no_vpn_markup//</&lt;}
    no_vpn_markup=${no_vpn_markup//>/&gt;}
    echo "<txt> $no_vpn_markup </txt>"
    echo "<tool>No VPN interface is up</tool>"
fi
