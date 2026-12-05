# Release Changelog

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Newest entries first. Release-level changes only; development detail lives elsewhere.

## v1.010-alpha

- **NPU flow offload ("firewall acceleration") now forwards traffic on the XGS 2300.** Established TCP flows are carried by the OCTEON NPU instead of the host, and it is enabled at boot with no manual steps. Switch it with `echo on|off > /sys/bus/pci/devices/0000:01:00.0/offload`.
- Fixed: next hops now use the port's own interface number (the earlier offset stopped the NPU forwarding), and the boot defaults use the cut-through verdict and routed rewrite settings.
- New `scripts/tests/octep-offload-quick.sh [seconds] [samples] [on|off]`: a verdict in the length of the test window, with host CPU, NPU CPU and packets per second by path at each sample.
- New `scripts/sophos-stock/`: three read-only scripts for recording a stock SFOS boot.
- `install.sh` makes sure `/etc/resolv.conf` names an outside DNS server.
- Tested on an XGS 2300 with Debian 13 (kernel 6.12.118), one 30 s iperf3 flow per run over NAT, by NPU packet counters:

  | Offload | Packets via NPU | Packets via host | Host CPU (all cores) |
  |---|---|---|---|
  | On, cold boot | 5,194,812 | 98 | 0% |
  | Off | 0 | 4,350,322 | 7% |
  | On again | 4,288,875 | 483 | 0% |

- Known limits: at most 8 connections are offloaded at one time; a flow that pauses briefly soon after it starts is moved back to the host and stays there; offload debug output is on by default and verbose in the kernel log; only single TCP flows over NAT on 1 GbE ports were tested (UDP, IPv6, the 10G cages and other models are untested); on 1 GbE the gain is host CPU, not throughput.

## v1.04-alpha

- `uninstall.sh` now removes the NetworkManager profiles of the `octep` ports, so no stored LAN addresses are left behind; `install.sh` sets them up again.

## v1.03-alpha

- Added `xgs-repo-update.sh` at the repo root: a git fetch/merge (fast-forward only) pull-and-install script. Run `./xgs-repo-update.sh` (plain, no sudo) to check/pull, or `--check` to report only; it reruns `install.sh` under sudo only when install-relevant files changed.
- Any fresh `git clone` of this repo already has it, with nothing extra to set up.
