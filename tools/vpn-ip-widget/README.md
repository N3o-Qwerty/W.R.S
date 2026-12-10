# VPN IP panel widget (XFCE / Kali)

Shows the W.R.S rabbit and your VPN IP next to the clock on the XFCE panel.
The icon is white on a dark panel and black on a light one.

## Install

```bash
./install.sh
```

This copies the widget to `~/.local/share/vpn-ip-widget`, installs
`xfce4-genmon-plugin` if missing (sudo), and adds a Generic Monitor item just
left of the clock. Install `xclip` to copy the IP by clicking the widget.

If the installer cannot place it, add a "Generic Monitor" to the panel by hand,
set its command to `~/.local/share/vpn-ip-widget/vpn-ip.sh`, untick the label
and set the period to 5 seconds.

## Behaviour

- Shows the IPv4 address of the first tunnel interface that is up (`tun*`,
  `tap*`, `wg*`, `ppp*`, `proton*`, `nordlynx`, `tailscale*`), or "no vpn".
- Icon colour follows the panel: dark-mode setting, then a custom solid panel
  colour, then whether the GTK theme name contains "dark".

## Options

Optional `~/.config/vpn-ip-widget.conf`:

```
COLOR=auto          # auto | white | black
PANEL=panel-1       # panel the widget sits on
IFACES="tun0"       # only look at these interfaces
NO_VPN_TEXT="no vpn"
```

## Icons

`icons/` holds the rabbit-head silhouette at panel sizes. Rebuild them from the
full 2308x3374 logo PNG with `python3 make-icons.py /path/to/logo.png`
(needs Pillow).
