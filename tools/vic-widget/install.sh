#!/usr/bin/env bash
# Installs the vic CLI and red target widget, placing it just left of the VPN IP widget.
set -e

xq() { xfconf-query -c xfce4-panel "$@"; }

plugin_ids_of() {
    xq -p "$1" 2>/dev/null | grep -E '^[0-9]+$' || true
}

panel_names() {
    xq -l | grep -oE '^/panels/panel-[0-9]+' | sed 's|^/panels/||' | sort -u -t- -k2,2n
}

panel_plugin_id_props() {
    xq -l | grep -E '^/panels/panel-[0-9]+/plugin-ids$' | awk -F/ '{
        n = $3
        sub(/^panel-/, "", n)
        printf "%d\t%s\n", n, $0
    }' | sort -n | cut -f2-
}

glib_shell_quote() {
    local s=$1 q="'"
    local escaped=${s//$q/$q\\$q$q}
    printf '%s%s%s\n' "$q" "$escaped" "$q"
}

command_is_widget() {
    local stored=$1 path=$2
    [ "$stored" = "$path" ] && return 0
    [ "$stored" = "$(glib_shell_quote "$path")" ] && return 0
    return 1
}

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

clock_plugin_ids() {
    local p
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        if [ "$(xq -p "$p")" = clock ]; then
            printf '%s\n' "${p##*-}"
        fi
    done < <(xq -l | grep -E '^/plugins/plugin-[0-9]+$' || true)
}

# Find panel and anchor plugin: prefer vpn-ip.sh, fallback to rightmost clock.
choose_panel_slot() {
    local vpn_cmd="$HOME/.local/share/vpn-ip-widget/vpn-ip.sh"
    local -A is_vpn=() is_clock=()
    local id panel anchor found=0
    local fallback_panel="" chosen_panel="" chosen_anchor=""
    local -a ids=() fallback_ids=() chosen_ids=()

    while IFS= read -r id; do [ -n "$id" ] && is_vpn[$id]=1; done < <(widget_plugin_ids "$vpn_cmd")
    while IFS= read -r id; do [ -n "$id" ] && is_clock[$id]=1; done < <(clock_plugin_ids)

    # First pass: look for the VPN widget
    while IFS= read -r panel; do
        [ -n "$panel" ] || continue
        ids=()
        while IFS= read -r id; do [ -n "$id" ] && ids+=("$id"); done < <(plugin_ids_of "/panels/$panel/plugin-ids")
        if [ -z "$fallback_panel" ]; then
            fallback_panel=$panel; fallback_ids=("${ids[@]}")
        fi
        for id in "${ids[@]}"; do
            if [ -n "${is_vpn[$id]:-}" ]; then
                chosen_panel=$panel; chosen_anchor=$id; chosen_ids=("${ids[@]}"); found=1
                break 2
            fi
        done
    done < <(panel_names)

    # Second pass: fallback to rightmost clock
    if [ "$found" -eq 0 ]; then
        while IFS= read -r panel; do
            [ -n "$panel" ] || continue
            ids=()
            while IFS= read -r id; do [ -n "$id" ] && ids+=("$id"); done < <(plugin_ids_of "/panels/$panel/plugin-ids")
            anchor=""
            for id in "${ids[@]}"; do
                [ -n "${is_clock[$id]:-}" ] && anchor=$id
            done
            if [ -n "$anchor" ]; then
                chosen_panel=$panel; chosen_anchor=$anchor; chosen_ids=("${ids[@]}"); found=1
                break
            fi
        done < <(panel_names)
    fi

    if [ "$found" -eq 1 ]; then
        printf '%s\n' "$chosen_panel" "$chosen_anchor"
        [ "${#chosen_ids[@]}" -gt 0 ] && printf '%s\n' "${chosen_ids[@]}"
        return 0
    fi
    if [ -n "$fallback_panel" ]; then
        printf '%s\n' "$fallback_panel" "-"
        [ "${#fallback_ids[@]}" -gt 0 ] && printf '%s\n' "${fallback_ids[@]}"
        return 0
    fi
    return 1
}

plugin_ids_with_widget() {
    local new=$1 anchor=$2 id placed=0
    shift 2
    for id in "$@"; do
        if [ "$placed" -eq 0 ] && [ "$anchor" != "-" ] && [ "$id" = "$anchor" ]; then
            printf '%s\n' "$new"
            placed=1
        fi
        printf '%s\n' "$id"
    done
    [ "$placed" -eq 0 ] && printf '%s\n' "$new"
}

genmon_rc_dir() {
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/panel"
}

write_genmon_rc() {
    local id=$1 cmd=$2 dir
    dir=$(genmon_rc_dir)
    mkdir -p "$dir"
    printf 'Command=%s\nUseLabel=0\nText=\nUpdatePeriod=1000\n' "$cmd" > "$dir/genmon-$id.rc"
}

create_genmon_plugin() {
    local id=$1 path=$2 stored
    stored=$(glib_shell_quote "$path")
    xq -n -p "/plugins/plugin-$id" -t string -s genmon
    xq -n -p "/plugins/plugin-$id/command" -t string -s "$stored"
    xq -n -p "/plugins/plugin-$id/use-label" -t bool -s false
    xq -n -p "/plugins/plugin-$id/text" -t string -s ""
    xq -n -p "/plugins/plugin-$id/update-period" -t int -s 1000
    xq -n -p "/plugins/plugin-$id/enable-single-row" -t bool -s true
    write_genmon_rc "$id" "$stored"
}

remove_plugin_config() {
    local id=$1
    xq -r -R -p "/plugins/plugin-$id" || true
    rm -f "$(genmon_rc_dir)/genmon-$id.rc"
}

write_panel_ids() {
    local panel=$1 id
    shift
    local -a args=()
    if [ "$#" -eq 0 ]; then
        xq -r -p "/panels/$panel/plugin-ids" || true
        return 0
    fi
    for id in "$@"; do args+=(-t int -s "$id"); done
    xq -n -p "/panels/$panel/plugin-ids" --force-array "${args[@]}"
}

strip_plugin_from_panels() {
    local drop=$1 prop panel id changed
    local -a filtered=()
    while IFS= read -r prop; do
        [ -n "$prop" ] || continue
        panel=${prop#/panels/}; panel=${panel%/plugin-ids}
        filtered=(); changed=0
        while IFS= read -r id; do
            [ -n "$id" ] || continue
            if [ "$id" = "$drop" ]; then changed=1; continue; fi
            filtered+=("$id")
        done < <(plugin_ids_of "$prop")
        [ "$changed" -eq 1 ] && write_panel_ids "$panel" "${filtered[@]}"
    done < <(panel_plugin_id_props)
}

main() {
    local SRC DEST last panel anchor id slot_out prop
    SRC="$(cd "$(dirname "$0")" && pwd)"
    DEST="$HOME/.local/share/vic-widget"

    if ! ls /usr/lib/*/xfce4/panel/plugins/libgenmon.so >/dev/null 2>&1; then
        echo "Installing xfce4-genmon-plugin (needs sudo)..."
        sudo apt-get install -y xfce4-genmon-plugin
    fi

    # Generate red icons if not already present
    if [ ! -d "$SRC/icons" ] || [ -z "$(ls -A "$SRC/icons" 2>/dev/null)" ]; then
        if [ -d "$HOME/.local/share/vpn-ip-widget/icons" ]; then
            python3 "$SRC/make-red-icons.py" "$HOME/.local/share/vpn-ip-widget/icons"
        else
            python3 "$SRC/make-red-icons.py" "$SRC/../vpn-ip-widget/icons"
        fi
    fi

    # Install CLI tool
    echo "Installing vic CLI to /usr/local/bin/vic (needs sudo)..."
    sudo install -m 755 "$SRC/vic" /usr/local/bin/vic

    # Install widget files
    mkdir -p "$DEST"
    cp -r "$SRC/vic-widget.sh" "$SRC/icons" "$DEST/"
    chmod +x "$DEST/vic-widget.sh"

    local -a widget_ids=() placed_ids=() ids=() ordered=() slot=() filtered=()
    local -A on_panel=() is_ours=()
    local keep=""

    mapfile -t widget_ids < <(widget_plugin_ids "$DEST/vic-widget.sh")
    while IFS= read -r prop; do
        [ -n "$prop" ] || continue
        while IFS= read -r id; do [ -n "$id" ] && on_panel[$id]=1; done < <(plugin_ids_of "$prop")
    done < <(panel_plugin_id_props)

    for id in "${widget_ids[@]}"; do
        if [ -n "${on_panel[$id]:-}" ]; then
            placed_ids+=("$id")
        else
            remove_plugin_config "$id"
        fi
    done

    if [ "${#placed_ids[@]}" -gt 0 ]; then
        keep=$(printf '%s\n' "${placed_ids[@]}" | sort -n | head -1)
    fi

    slot_out=$(choose_panel_slot) || {
        echo "No XFCE panel found. Add a 'Generic Monitor' manually with command: $DEST/vic-widget.sh"
        exit 1
    }
    mapfile -t slot <<< "$slot_out"
    panel=${slot[0]:-}
    anchor=${slot[1]:--}
    [ "${#slot[@]}" -gt 2 ] && ids=("${slot[@]:2}")

    if [ -z "$keep" ]; then
        last=$(xq -l | grep -oE '^/plugins/plugin-[0-9]+' | grep -oE '[0-9]+$' | sort -n | tail -1 || true)
        keep=$(( ${last:-0} + 1 ))
        create_genmon_plugin "$keep" "$DEST/vic-widget.sh"
    else
        for id in "${placed_ids[@]}"; do
            if [ "$id" != "$keep" ]; then
                strip_plugin_from_panels "$id"
                remove_plugin_config "$id"
            fi
        done
        strip_plugin_from_panels "$keep"
        write_genmon_rc "$keep" "$(glib_shell_quote "$DEST/vic-widget.sh")"
    fi

    for id in "${placed_ids[@]}"; do is_ours[$id]=1; done
    for id in "${ids[@]}"; do [ -n "${is_ours[$id]:-}" ] || filtered+=("$id"); done
    mapfile -t ordered < <(plugin_ids_with_widget "$keep" "$anchor" "${filtered[@]}")
    write_panel_ids "$panel" "${ordered[@]}"

    if [ ! -f "$HOME/.config/vic-widget.conf" ]; then
        mkdir -p "$HOME/.config"
        echo "PANEL=$panel" > "$HOME/.config/vic-widget.conf"
    fi

    xfce4-panel -r >/dev/null 2>&1 &
    echo "Done: vic widget installed on $panel just left of the VPN widget."
}

main "$@"
