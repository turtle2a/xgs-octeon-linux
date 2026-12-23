# Release Changelog

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Newest entries first. Release-level changes only; development detail lives elsewhere.

## 1.0.1-alpha

**To run this release**, on the appliance. Pick one:

Update an existing clone:

    cd xgs-octeon-linux
    git pull
    sudo sh ./install.sh --replace-managed
    sudo reboot

Or clone again:

    git clone https://github.com/turtle2a/xgs-octeon-linux.git
    cd xgs-octeon-linux
    sudo sh ./install.sh --replace-managed
    sudo reboot

Or the update script, then the installer by hand (the script's own install step stops on files this release changes):

    sudo ./xgs-repo-update.sh
    sudo sh ./install.sh --replace-managed
    sudo reboot

**Ports after the installer:** `install.sh` always leaves the ports, NAT and addressing at the install default (Port 2 is the WAN on DHCP, the other ports are LAN ports). To keep your own port settings through an update, add `--keep-ports`:

    sudo sh ./install.sh --replace-managed --keep-ports
    sudo reboot

Check after the reboot (start a 30 s iperf3 from a LAN client at READY; expect `VERDICT: PASS`):

    sudo sh scripts/tests/octep-offload-quick.sh 30 3

- NPU flow offload ("firewall acceleration") now forwards traffic on the XGS 2300, enabled at boot. Tested with a 30 s iperf3 flow over NAT: 5,194,812 of 5,194,889 packets went through the NPU with host CPU at 0% (7% with offload off).
- Switch it with `echo on|off > /sys/bus/pci/devices/0000:01:00.0/offload`; check it with the new `scripts/tests/octep-offload-quick.sh`.
- New `scripts/sophos-stock/`: read-only capture scripts for a stock SFOS boot.
- `install.sh` makes sure `/etc/resolv.conf` names an outside DNS server.
- Firewall (added to `main` after the release was tagged): `install.sh` installs and enables `ufw` with two inbound rules, the management subnet and the first LAN subnet; everything else inbound, including the WAN, is blocked. See the README.
- Known limits: 8 offloaded connections at a time; flows that pause early fall back to the host; only single TCP flows on 1 GbE ports tested.

## v1.04-alpha

- `uninstall.sh` now removes the NetworkManager profiles of the `octep` ports, so no stored LAN addresses are left behind; `install.sh` sets them up again.
- Fixed (manual) addresses with the new `scripts/nat/xgs-port.sh`: a LAN port on its own subnet (`lan <port> <address/prefix>`), NATed like the others, and released again with `lan <port> default`; a fixed address, gateway and DNS servers on the WAN (`wan <port> <address/prefix> <gateway> [<dns>]`), on Port 2 or any other port. Kept across restarts. Nothing changes for a system that does not use it.
- **Fixes added to `main` after the release was tagged** (the port reset and the lines below it): get them with `git pull` or a new `git clone`, then `sudo sh ./install.sh --replace-managed` and `sudo reboot`. The `v1.04-alpha` release download does not have them.
- Back to the install default in one step: run the installer again (`sudo sh ./install.sh --replace-managed`), or `sudo /usr/local/xgs/linux/scripts/nat/xgs-port.sh reset`. Port 2 is the WAN on DHCP again, the other ports are LAN ports on their project addresses, and NAT and the LAN DHCP server are switched on again if they were off. The installer now always does this; `--keep-ports` keeps your own port settings through an update, and the automatic update keeps them.
- A port change with `xgs-port.sh` takes effect at once, with no restart of the appliance: the LAN DHCP server is restarted and old connections are cleared after every change. `install.sh` installs the `conntrack` tool for this.
- `uninstall.sh` sets the port settings aside as `/etc/xgs-nat.conf.removed`, so an uninstall followed by an install starts with the default layout.
- The automatic update (`xgs-repo-update.sh`) keeps your port settings.
- New `scripts/nat/README.md` (also installed on the appliance), and a reset notice in the README and in `Network and Ports/Port Layout.md`.
- `xgs-port.sh` commands (run with `sudo`, from `/usr/local/xgs/linux/scripts/nat/`; `<port>` is `Port1` to `Port10` or `octep0` to `octep9`):

  | Command | Result |
  | --- | --- |
  | `xgs-port.sh status` | Each port: role, link, address, setting |
  | `xgs-port.sh reset` | Back to the install default |
  | `xgs-port.sh wan <port> dhcp` | That port is the WAN, on DHCP |
  | `xgs-port.sh wan <port> <address/prefix> <gateway> [<dns>,<dns>]` | That port is the WAN, with a fixed address, gateway and DNS servers |
  | `xgs-port.sh lan <port> <address/prefix>` | LAN port on its own subnet |
  | `xgs-port.sh lan <port> default` | LAN port back on its project address |

- Installer: says when packages are downloaded and need an internet connection, ends with a clear "INSTALL NOT COMPLETED" line and the step it stopped in if it cannot finish, and lists its warnings again at the end.
- README: how to give the management port a stored address.

## v1.03-alpha

- Added `xgs-repo-update.sh` at the repo root: a git fetch/merge (fast-forward only) pull-and-install script. Run `./xgs-repo-update.sh` (plain, no sudo) to check/pull, or `--check` to report only; it reruns `install.sh` under sudo only when install-relevant files changed.
- Any fresh `git clone` of this repo already has it, with nothing extra to set up.
