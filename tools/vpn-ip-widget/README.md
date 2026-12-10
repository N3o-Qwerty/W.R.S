# VPN tunnel address panel widget (XFCE / Kali)

Shows the W.R.S rabbit and the VPN tunnel address next to the clock on the XFCE
panel. The address is the one on the tunnel interface (for example `10.8.0.6`
on `tun0`), not your public IP. The widget does not contact the network.
The icon is white on a dark panel and black on a light one.

## Install

From a fresh clone of this repository:

```bash
cd W.R.S/tools/vpn-ip-widget && ./install.sh
```

`./install.sh` is enough when you are already in `tools/vpn-ip-widget`. The
script copies `vpn-ip.sh` and `icons/` from that directory to
`~/.local/share/vpn-ip-widget`, installs
`xfce4-genmon-plugin` if missing (sudo), and adds a Generic Monitor item just
left of the rightmost clock. Placement follows that panel's plugin order, so a
second clock further left does not take the slot. If several panels have a
clock, the lowest-numbered panel is used. With no clock on any panel, the item
is added at the end of the lowest-numbered panel.

Running it again refreshes the files and moves an existing widget to that
spot. It does not add a second copy. A widget plugin left in the panel config
after it was removed from the panel is deleted, including a leftover
`genmon-N.rc` whose xfconf entry is already gone.

Clicking copies the tunnel address when a clipboard tool for this session is
installed: `xclip` or `xsel` on X11 (`xclip` first), `wl-copy` on Wayland.
A tool for the other display server is ignored, so the tooltip does not offer
a click that would do nothing. Without a usable tool, the address is still shown.

If the installer cannot place it, add a "Generic Monitor" to the panel by hand,
set its command to `~/.local/share/vpn-ip-widget/vpn-ip.sh`, untick the label
and set the period to 5 seconds.

## Behaviour

- Chooses the first interface, in priority order, that has an address. With no
  `IFACES` setting, only interfaces that are up are considered, ordered as
  `tun*` (`tun0` before `tun1` and before `wg0`), then `utun*`, `tap*`, `ppp*`,
  `wg*`, `nordlynx*`, `proton*`, `tailscale*`, `vpn*`. `IFACES`, when set, is
  used as written and is not reordered.
- Shows that interface's IPv4 address. If it has no IPv4, shows its global IPv6
  address instead. Link-local `fe80::` is ignored. A stable address is preferred
  over a temporary or deprecated one.
- Otherwise shows "no vpn".
- Icon colour follows the panel: dark-mode setting, then a custom solid panel
  colour, then whether the GTK theme name contains "dark".

## Options

Optional `~/.config/vpn-ip-widget.conf`:

```
COLOR=auto          # auto | white | black
PANEL=panel-1       # panel the widget sits on (icon colour and size)
IFACES="tun0 wg0"   # priority list; first interface with an address wins
NO_VPN_TEXT="no vpn"
```

## Icons

`icons/` holds the rabbit-head silhouette at panel sizes. Rebuild them from the
full 2308x3374 logo PNG with `python3 make-icons.py /path/to/logo.png`
(needs Pillow). Running it with no logo path prints usage and exits.
