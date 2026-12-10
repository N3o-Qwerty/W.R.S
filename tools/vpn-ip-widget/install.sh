#!/usr/bin/env bash
# Installs the VPN IP widget and puts it on the XFCE panel just left of the
# rightmost clock. Clock choice follows the panel's plugin-ids order, not
# xfconf-query -l (that list is lexical, so plugin-10 sorts before plugin-8).
set -e

xq() { xfconf-query -c xfce4-panel "$@"; }

# True when a clipboard tool for this session is installed.
# xclip and xsel need X11. wl-copy needs Wayland. With neither display
# variable set, any of the three counts.
clipboard_ready() {
    local x11=0 wayland=0
    [ -n "${DISPLAY:-}" ] && x11=1
    [ -n "${WAYLAND_DISPLAY:-}" ] && wayland=1
    if [ "$x11" -eq 0 ] && [ "$wayland" -eq 0 ]; then
        x11=1
        wayland=1
    fi
    if [ "$x11" -eq 1 ] && { command -v xclip >/dev/null 2>&1 || command -v xsel >/dev/null 2>&1; }; then
        return 0
    fi
    if [ "$wayland" -eq 1 ] && command -v wl-copy >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

# Integer values of an xfconf array, in stored order. xfconf-query prints
# "Value is an array with N items:" before the entries; only the entries
# themselves are bare integers.
plugin_ids_of() {
    xq -p "$1" | grep -E '^[0-9]+$' || true
}

# Clock plugin ids, one per line. Presence here does not mean the clock is on a panel.
clock_plugin_ids() {
    local p
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        if [ "$(xq -p "$p")" = clock ]; then
            printf '%s\n' "${p##*-}"
        fi
    done < <(xq -l | grep -E '^/plugins/plugin-[0-9]+$' || true)
}

# /panels/panel-N/plugin-ids properties, lowest panel number first.
panel_plugin_id_props() {
    xq -l | grep -E '^/panels/panel-[0-9]+/plugin-ids$' | awk -F/ '{
        n = $3
        sub(/^panel-/, "", n)
        printf "%d\t%s\n", n, $0
    }' | sort -n | cut -f2-
}

# Print where the widget should be inserted:
#   line 1: panel name (panel-1)
#   line 2: rightmost clock plugin id on that panel, or "-" when it has none
#   remaining lines: that panel's plugin ids, in order
# The panel is the lowest-numbered one that actually contains a clock. Clocks
# that exist only as plugin objects (not listed in any plugin-ids array) are
# ignored. With no clock on any panel, the lowest-numbered panel is used and
# the clock line is "-"; the caller appends the widget.
choose_panel_slot() {
    local -A is_clock=()
    local id prop panel clock found=0
    local fallback_panel="" chosen_panel="" chosen_clock=""
    local -a ids=() fallback_ids=() chosen_ids=()

    while IFS= read -r id; do
        [ -n "$id" ] || continue
        is_clock[$id]=1
    done < <(clock_plugin_ids)

    while IFS= read -r prop; do
        [ -n "$prop" ] || continue
        panel=${prop#/panels/}
        panel=${panel%/plugin-ids}
        ids=()
        while IFS= read -r id; do
            [ -n "$id" ] || continue
            ids+=("$id")
        done < <(plugin_ids_of "$prop")

        if [ -z "$fallback_panel" ]; then
            fallback_panel=$panel
            fallback_ids=("${ids[@]}")
        fi

        [ "$found" -eq 1 ] && continue

        clock=""
        for id in "${ids[@]}"; do
            if [ -n "${is_clock[$id]:-}" ]; then
                clock=$id
            fi
        done
        if [ -n "$clock" ]; then
            chosen_panel=$panel
            chosen_clock=$clock
            chosen_ids=("${ids[@]}")
            found=1
        fi
    done < <(panel_plugin_id_props)

    if [ "$found" -eq 1 ]; then
        printf '%s\n' "$chosen_panel" "$chosen_clock"
        if [ "${#chosen_ids[@]}" -gt 0 ]; then
            printf '%s\n' "${chosen_ids[@]}"
        fi
        return 0
    fi
    if [ -n "$fallback_panel" ]; then
        printf '%s\n' "$fallback_panel" "-"
        if [ "${#fallback_ids[@]}" -gt 0 ]; then
            printf '%s\n' "${fallback_ids[@]}"
        fi
        return 0
    fi
    return 1
}

# Print plugin ids with new_id inserted immediately before clock_id.
# A clock_id of "-" (or any id not in the list) appends new_id.
plugin_ids_with_widget() {
    local new=$1 clock=$2 id placed=0
    shift 2
    for id in "$@"; do
        if [ "$placed" -eq 0 ] && [ "$clock" != "-" ] && [ "$id" = "$clock" ]; then
            printf '%s\n' "$new"
            placed=1
        fi
        printf '%s\n' "$id"
    done
    if [ "$placed" -eq 0 ]; then
        printf '%s\n' "$new"
    fi
}

main() {
    local SRC DEST p last new panel clock id slot_out
    local -a slot=() ids=() ordered=() args=()
    SRC="$(cd "$(dirname "$0")" && pwd)"
    DEST="$HOME/.local/share/vpn-ip-widget"

    if ! ls /usr/lib/*/xfce4/panel/plugins/libgenmon.so >/dev/null 2>&1; then
        echo "Installing xfce4-genmon-plugin (needs sudo)..."
        sudo apt-get install -y xfce4-genmon-plugin
    fi
    if ! clipboard_ready; then
        echo "Tip: install xclip to copy the tunnel address by clicking (xsel also works on X11; wl-copy works on Wayland). The address is still shown without them."
    fi

    mkdir -p "$DEST"
    cp -r "$SRC/vpn-ip.sh" "$SRC/icons" "$DEST/"
    chmod +x "$DEST/vpn-ip.sh"

    # Already on a panel? Then the files were just refreshed.
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        if [ "$(xq -p "$p")" = "$DEST/vpn-ip.sh" ]; then
            echo "Widget already on the panel; files updated."
            exit 0
        fi
    done < <(xq -l | grep -E '^/plugins/plugin-[0-9]+/command$' || true)

    slot_out=$(choose_panel_slot) || {
        echo "No XFCE panel found. Add a 'Generic Monitor' manually with command: $DEST/vpn-ip.sh"
        exit 1
    }
    mapfile -t slot <<< "$slot_out"
    panel=${slot[0]:-}
    clock=${slot[1]:--}
    ids=()
    if [ "${#slot[@]}" -gt 2 ]; then
        ids=("${slot[@]:2}")
    fi
    [ -n "$panel" ] || {
        echo "No XFCE panel found. Add a 'Generic Monitor' manually with command: $DEST/vpn-ip.sh"
        exit 1
    }

    # New plugin id = highest existing + 1
    last=$(xq -l | grep -oE '^/plugins/plugin-[0-9]+' | grep -oE '[0-9]+$' | sort -n | tail -1 || true)
    last=${last:-0}
    new=$((last + 1))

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

    mapfile -t ordered < <(plugin_ids_with_widget "$new" "$clock" "${ids[@]}")
    args=()
    for id in "${ordered[@]}"; do
        args+=(-t int -s "$id")
    done
    xq -p "/panels/$panel/plugin-ids" --force-array "${args[@]}"

    [ -f "$HOME/.config/vpn-ip-widget.conf" ] || echo "PANEL=$panel" > "$HOME/.config/vpn-ip-widget.conf"

    xfce4-panel -r >/dev/null 2>&1 &
    if [ "$clock" = "-" ]; then
        echo "Done: VPN IP widget added to $panel (no clock found; placed at the end)."
    else
        echo "Done: VPN IP widget added to $panel just before the rightmost clock."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
