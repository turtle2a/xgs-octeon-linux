# NAT and port scripts

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Installed in `/usr/local/xgs/linux/scripts/nat/`. Run them with `sudo`.
Faceplate port N is interface `octep(N-1)`; `<port>` is `PortN` or `octepN`.

After install: Port 2 (`octep1`) is the WAN on DHCP, every other port is a
LAN port on its own project subnet with DHCP served, and the LAN ports are
NATed out the WAN.

| Change | Script | Result |
| --- | --- | --- |
| Show the layout | `xgs-port.sh status` | Each port: role, link, address, setting |
| Back to the install default | `xgs-port.sh reset` | Port 2 is the WAN on DHCP, all LAN ports on their project addresses |
| Fixed address on the WAN | `xgs-port.sh wan <port> <address/prefix> <gateway> [<dns>,<dns>]` | WAN with that address, gateway and DNS servers; kept across restarts |
| Another port becomes the WAN | `xgs-port.sh wan <port> ...` (as above) or `xgs-port.sh wan <port> dhcp` | NAT follows that port; the old WAN port is a LAN port again |
| WAN on DHCP | `xgs-port.sh wan <port> dhcp` | Address from the upstream DHCP server |
| LAN port on its own subnet | `xgs-port.sh lan <port> <address/prefix>` | That address on the port, NATed like the others; a port that had the subnet is released |
| LAN port back to normal | `xgs-port.sh lan <port> default` (`release` or `dhcp` also work) | Project address again, DHCP served |
| NAT off | `nat-off.sh`, and `sudo touch /etc/xgs-nat-off` to keep it off | No LAN port is NATed |
| NAT on again | `sudo rm /etc/xgs-nat-off`, then `sudo systemctl restart xgs-nat` | Default NAT out the WAN |
| LAN DHCP server off | `sudo systemctl disable --now kea-dhcp4-server` (`kea-dhcp4` on Fedora) | LAN hosts need their own addresses |
| Limit SSH and remote desktop to one subnet | `ADMIN_NET=<subnet> xgs-ufw-admin.sh --apply` | Extra `ufw` rules; it prints what it would do without `--apply` |

> [!CAUTION]
> 🔴 **RESET THE PORTS, NAT AND ADDRESSING TO THE INSTALL DEFAULT** 🔴
>
> **Either run the installer again from the project folder:**
>
> ```
> sudo sh ./install.sh --replace-managed
> sudo reboot
> ```
>
> **or run the port script:**
>
> ```
> sudo /usr/local/xgs/linux/scripts/nat/xgs-port.sh reset
> ```
>
> **Result: Port 2 is the WAN on DHCP. Port 1 and Ports 3 to 10 are LAN ports
> on their project addresses, with DHCP served and NAT out the WAN. NAT and
> the LAN DHCP server are switched on again if they were off. The port script
> needs no restart of the appliance; the installer always asks for one.**
>
> **The installer always does this. To update and keep your own port
> settings, add `--keep-ports`: `sudo sh ./install.sh --replace-managed
> --keep-ports`. The automatic update keeps them.**

The current layout is shown by:

    sudo /usr/local/xgs/linux/scripts/nat/xgs-port.sh status

## Good to know

- A change takes effect at once; no restart of the appliance is needed. A
  client that had an address from before may have to renew it: unplug its
  cable and plug it in again.
- **A new install always starts with the default layout.** The settings are
  stored in `/etc/xgs-nat.conf`; `uninstall.sh` sets that file aside as
  `/etc/xgs-nat.conf.removed`, and a first install sets a leftover one aside
  as `/etc/xgs-nat.conf.before-install`. Running the installer again also gives the default layout, unless
  `--keep-ports` is added. The automatic update keeps your settings.
- A WAN with no DHCP server upstream needs a fixed address: without one NAT
  has no gateway and no LAN port reaches the internet.
- The Kea DHCP server only serves the project's subnets: clients on a LAN
  port with its own subnet need fixed addresses.
- `ufw` is not changed by these scripts. For clients on a new LAN subnet to
  reach the appliance itself: `sudo ufw allow in from <subnet>`.
- Set addresses with `xgs-port.sh`, not the desktop network tool: the LAN
  ports are set again at every start-up.

## The other files

| File | What it does |
| --- | --- |
| `xgs-lan.sh` | Run at start-up by `xgs-nat.service`: gives the ports their addresses |
| `xgs-nat.sh start`, `stop` | Run by `xgs-nat.service`: the NAT rules and routes |
| `nat-port4.sh` | NAT out Port 4 until the next restart (older way; `xgs-port.sh wan` keeps it) |
| `xgs-hardening.sh start`, `stop`, `status` | Optional connection tracking and packet checks |
