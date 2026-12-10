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
# themselves are bare integers. A missing list is an empty panel.
plugin_ids_of() {
    xq -p "$1" 2>/dev/null | grep -E '^[0-9]+$' || true
}

# Panel names (panel-1), lowest number first. Any /panels/panel-N property
# counts, so a panel with no plugin-ids list is still found.
panel_names() {
    xq -l | grep -oE '^/panels/panel-[0-9]+' | sed 's|^/panels/||' | sort -u -t- -k2,2n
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

    while IFS= read -r panel; do
        [ -n "$panel" ] || continue
        ids=()
        while IFS= read -r id; do
            [ -n "$id" ] || continue
            ids+=("$id")
        done < <(plugin_ids_of "/panels/$panel/plugin-ids")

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
    done < <(panel_names)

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

# One argv word for g_shell_parse_argv, which is how genmon runs Command.
glib_shell_quote() {
    local s=$1 q="'"
    local escaped=${s//$q/$q\\$q$q}
    printf '%s%s%s\n' "$q" "$escaped" "$q"
}

# True when a stored command string runs exactly this script. Older installs
# stored the raw path; new ones store the GLib-quoted form so a home directory
# with spaces stays one argument.
command_is_widget() {
    local stored=$1 path=$2
    [ "$stored" = "$path" ] && return 0
    [ "$stored" = "$(glib_shell_quote "$path")" ] && return 0
    return 1
}

# Plugin ids whose command property launches $1.
widget_plugin_ids() {
    local p cmd=$1 id stored
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        stored=$(xq -p "$p" 2>/dev/null || true)
        if command_is_widget "$stored" "$cmd"; then
            id=${p#/plugins/plugin-}
            id=${id%/command}
            printf '%s\n' "$id"
        fi
    done < <(xq -l | grep -E '^/plugins/plugin-[0-9]+/command$' || true)
}

# genmon 4.1.1 looks up its rc file under $XDG_CONFIG_HOME/xfce4/panel.
genmon_rc_dir() {
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/panel"
}

# genmon 4.1.1 reads ~/.config/xfce4/panel/genmon-N.rc (not the xfconf
# font key). Font=(default) is handed to Pango, which yields a family of
# "(default)" and a size of 0. SetMonitorFont then installs
#   label { font-family: (default); font-size: 0pt; ... }
# GTK reports "Expected a string" at the parenthesis and still applies
# font-size 0pt, so the <txt> label disappears while the icon stays.
# Omitting Font leaves the desktop font genmon captured at startup.
write_genmon_rc() {
    local id=$1 cmd=$2 dir
    dir=$(genmon_rc_dir)
    mkdir -p "$dir"
    printf 'Command=%s\nUseLabel=0\nText=\nUpdatePeriod=5000\n' "$cmd" \
        > "$dir/genmon-$id.rc"
}

create_genmon_plugin() {
    local id=$1 path=$2 stored
    stored=$(glib_shell_quote "$path")
    xq -n -p "/plugins/plugin-$id" -t string -s genmon
    xq -n -p "/plugins/plugin-$id/command" -t string -s "$stored"
    xq -n -p "/plugins/plugin-$id/use-label" -t bool -s false
    xq -n -p "/plugins/plugin-$id/text" -t string -s ""
    xq -n -p "/plugins/plugin-$id/update-period" -t int -s 5000
    xq -n -p "/plugins/plugin-$id/enable-single-row" -t bool -s true
    write_genmon_rc "$id" "$stored"
}

remove_plugin_config() {
    local id=$1
    xq -r -R -p "/plugins/plugin-$id" || true
    rm -f "$(genmon_rc_dir)/genmon-$id.rc"
}

# genmon-N.rc can outlive the xfconf plugin entry. Drop a file whose
# Command= is this widget when that id is not on any panel. on_panel must
# still describe the panel as it was found, before the keeper is lifted out.
remove_orphan_genmon_rcs() {
    local cmd=$1 rc base id rc_cmd
    local dir
    dir=$(genmon_rc_dir)
    [ -d "$dir" ] || return 0
    for rc in "$dir"/genmon-*.rc; do
        [ -f "$rc" ] || continue
        base=$(basename "$rc")
        id=${base#genmon-}
        id=${id%.rc}
        case "$id" in
            ''|*[!0-9]*) continue ;;
        esac
        [ -n "${on_panel[$id]:-}" ] && continue
        rc_cmd=$(grep -m1 '^Command=' "$rc" 2>/dev/null | sed 's/^Command=//' | tr -d '\r' || true)
        if command_is_widget "$rc_cmd" "$cmd"; then
            rm -f "$rc"
        fi
    done
}

write_panel_ids() {
    local panel=$1 id
    shift
    local -a args=()
    if [ "$#" -eq 0 ]; then
        xq -r -p "/panels/$panel/plugin-ids" || true
        return 0
    fi
    for id in "$@"; do
        args+=(-t int -s "$id")
    done
    # -n creates the list when a panel had none, and updates it when it exists.
    xq -n -p "/panels/$panel/plugin-ids" --force-array "${args[@]}"
}

# Remove one plugin id from every panel's plugin-ids list.
strip_plugin_from_panels() {
    local drop=$1 prop panel id changed
    local -a ids=() filtered=()
    while IFS= read -r prop; do
        [ -n "$prop" ] || continue
        panel=${prop#/panels/}
        panel=${panel%/plugin-ids}
        ids=()
        filtered=()
        changed=0
        while IFS= read -r id; do
            [ -n "$id" ] || continue
            if [ "$id" = "$drop" ]; then
                changed=1
                continue
            fi
            filtered+=("$id")
        done < <(plugin_ids_of "$prop")
        if [ "$changed" -eq 1 ]; then
            write_panel_ids "$panel" "${filtered[@]}"
        fi
    done < <(panel_plugin_id_props)
}

main() {
    local SRC DEST last panel clock id slot_out prop verb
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

    local -a widget_ids=() placed_ids=() ids=() ordered=() slot=() filtered=()
    local -A on_panel=() is_ours=()
    local keep="" created=0

    mapfile -t widget_ids < <(widget_plugin_ids "$DEST/vpn-ip.sh")
    while IFS= read -r prop; do
        [ -n "$prop" ] || continue
        while IFS= read -r id; do
            [ -n "$id" ] || continue
            on_panel[$id]=1
        done < <(plugin_ids_of "$prop")
    done < <(panel_plugin_id_props)

    for id in "${widget_ids[@]}"; do
        if [ -n "${on_panel[$id]:-}" ]; then
            placed_ids+=("$id")
        else
            # Config left behind after the plugin was removed from the panel.
            remove_plugin_config "$id"
        fi
    done
    # Rc files whose xfconf entry is already gone.
    remove_orphan_genmon_rcs "$DEST/vpn-ip.sh"

    if [ "${#placed_ids[@]}" -gt 0 ]; then
        keep=$(printf '%s\n' "${placed_ids[@]}" | sort -n | head -1)
    fi

    # Choose while every panel list still exists. Stripping the keeper first
    # deletes plugin-ids when the widget is the panel's only item, and the
    # next lookup then reports that no panel exists.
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

    if [ -z "$keep" ]; then
        last=$(xq -l | grep -oE '^/plugins/plugin-[0-9]+' | grep -oE '[0-9]+$' | sort -n | tail -1 || true)
        last=${last:-0}
        keep=$((last + 1))
        create_genmon_plugin "$keep" "$DEST/vpn-ip.sh"
        created=1
    else
        for id in "${placed_ids[@]}"; do
            if [ "$id" != "$keep" ]; then
                strip_plugin_from_panels "$id"
                remove_plugin_config "$id"
            fi
        done
        strip_plugin_from_panels "$keep"
        write_genmon_rc "$keep" "$(glib_shell_quote "$DEST/vpn-ip.sh")"
    fi

    for id in "${placed_ids[@]}"; do
        is_ours[$id]=1
    done
    for id in "${ids[@]}"; do
        [ -n "${is_ours[$id]:-}" ] && continue
        filtered+=("$id")
    done
    mapfile -t ordered < <(plugin_ids_with_widget "$keep" "$clock" "${filtered[@]}")
    write_panel_ids "$panel" "${ordered[@]}"

    if [ ! -f "$HOME/.config/vpn-ip-widget.conf" ]; then
        mkdir -p "$HOME/.config"
        echo "PANEL=$panel" > "$HOME/.config/vpn-ip-widget.conf"
    fi

    xfce4-panel -r >/dev/null 2>&1 &
    if [ "$created" -eq 1 ]; then
        verb=added
    else
        verb=updated
    fi
    if [ "$clock" = "-" ]; then
        echo "Done: VPN IP widget $verb on $panel (no clock found; placed at the end)."
    else
        echo "Done: VPN IP widget $verb on $panel just before the rightmost clock."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
