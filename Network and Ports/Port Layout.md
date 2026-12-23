# Port layout

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Port numbers are the numbers printed on the faceplate of the appliance.
Faceplate Port N is the Linux interface `octep(N-1)`.

## After the installation script

| Faceplate port | Linux name | Role | Router address |
| --- | --- | --- | --- |
| Port 1 | `octep0` | LAN | `10.4.4.10/28` |
| Port 2 | `octep1` | WAN, NAT goes out here; set up by you (DHCP is typical) | from your WAN |
| Port 3 | `octep2` | LAN | `10.4.12.10/28` |
| Port 4 | `octep3` | LAN (can be the NAT port instead, see below) | `10.4.13.10/28` |
| Port 5 | `octep4` | LAN | `10.4.14.10/28` |
| Port 6 | `octep5` | LAN | `10.4.15.10/28` |
| Port 7 | `octep6` | LAN | `10.4.16.10/28` |
| Port 8 | `octep7` | LAN | `10.4.17.10/28` |
| Port 9 | `octep8` | LAN | `10.4.18.10/28` |
| Port 10 | `octep9` | LAN | `10.4.19.10/28` |
| MGMT (beside the front USB ports) | `enp2s0` | Management; never changed by the installer | set by you |

- Each LAN port is its own `/28` network. The Kea DHCP server hands out
  `.2` to `.9` on each one.
- Every LAN port is NATed out of faceplate Port 2 (`octep1`).
- The interface name of the MGMT port can differ; check with `ip -br link`.
- SFP cage operation is not verified.

## WAN port and the firewall

This project is for lab testing at present. Do not connect it to the
internet as your only protection.

- New connections from the WAN to the LAN or the management network are
  dropped by the forwarding rules of `xgs-nat.service` (chain `XGS-FWD`).
- Services on the appliance itself are not closed to the WAN by the
  installer: ssh (22) and RDP (3389) answer on every address, including the
  WAN. To limit them to a trusted network use
  `scripts/nat/xgs-ufw-admin.sh` (dry run by default), or your own firewall
  rules.
- If `ufw` is active the installer adds the rules the LAN ports need;
  without `ufw` it adds none.
- With NAT switched off (`nat-off.sh`) check your own firewall rules before
  connecting a WAN.

## Where the network settings are

| What | Where |
| --- | --- |
| NAT port, gateway, LAN and management networks | `/etc/xgs-nat.conf` (`WAN=`, `GW=`, `LAN_NETS=`, `MGMT_NET=`, `MGMT_IF=`, `MGMT_NAT=`) |
| LAN port addresses | `scripts/nat/xgs-lan.sh`, run by `xgs-nat.service` |
| DHCP ranges | `/etc/kea/kea-dhcp4.conf`; fixed leases in `/etc/kea/xgs-reservations.json` |
| NAT off across reboots | the file `/etc/xgs-nat-off` |
| WAN port (Port 2) and MGMT port | set by you, in your system's own network tool |

## Changing the layout

After the installation script, with nothing changed: Port 2 is the WAN on
DHCP; Port 1 and Ports 3 to 10 are LAN ports, each on its own subnet with
DHCP served; every LAN port is NATed out the WAN. A new install always
starts like this.

| Change | Script | Result |
| --- | --- | --- |
| Show the layout | `xgs-port.sh status` | Each port: role, link, address, setting |
| Back to the install default | `xgs-port.sh reset` | Port 2 is the WAN on DHCP, all other ports are LAN ports |
| Fixed address on the WAN | `xgs-port.sh wan <port> <address/prefix> <gateway> [<dns>,<dns>]` | WAN with that address, gateway and DNS servers |
| Another port becomes the WAN | `xgs-port.sh wan <port> dhcp`, or with an address as above | NAT follows that port; the old WAN port is a LAN port again |
| LAN port on its own subnet | `xgs-port.sh lan <port> <address/prefix>` | That address on the port, NATed like the others |
| LAN port back to normal | `xgs-port.sh lan <port> default` | Project address again, DHCP served |
| NAT off | `nat-off.sh`, and `sudo touch /etc/xgs-nat-off` to keep it off | No LAN port is NATed |
| LAN DHCP server off | `sudo systemctl disable --now kea-dhcp4-server` | LAN hosts need their own addresses |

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

`<port>` is the faceplate name (`Port1` to `Port10`) or the Linux name
(`octep0` to `octep9`). The scripts are in `/usr/local/xgs/linux/scripts/nat/`;
run them with `sudo`. A change is made at once, with no restart, and is kept
across restarts. The current layout is shown by:

    sudo /usr/local/xgs/linux/scripts/nat/xgs-port.sh status

More in the [README](../README.md#nat-dhcp-and-firewall).
