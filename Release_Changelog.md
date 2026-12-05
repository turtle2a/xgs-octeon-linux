# Release Changelog

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Newest entries first. Release-level changes only; development detail lives elsewhere.

## 1.0.1-alpha

**To run this release** (on the appliance, in the cloned folder):

    git pull
    sudo sh ./install.sh --replace-managed
    sudo reboot

A new install: `git clone https://github.com/turtle2a/xgs-octeon-linux.git`, `cd xgs-octeon-linux`, `sudo sh ./install.sh`, then reboot. Offload is on after the reboot with nothing to set. To check it, run `sudo sh scripts/tests/octep-offload-quick.sh 30 3` and start a 30 s iperf3 from a LAN client when it prints READY; it should end with `VERDICT: PASS`.

- NPU flow offload ("firewall acceleration") now forwards traffic on the XGS 2300, enabled at boot. Tested with a 30 s iperf3 flow over NAT: 5,194,812 of 5,194,889 packets went through the NPU with host CPU at 0% (7% with offload off).
- Switch it with `echo on|off > /sys/bus/pci/devices/0000:01:00.0/offload`; check it with the new `scripts/tests/octep-offload-quick.sh`.
- New `scripts/sophos-stock/`: read-only capture scripts for a stock SFOS boot.
- `install.sh` makes sure `/etc/resolv.conf` names an outside DNS server.
- Known limits: 8 offloaded connections at a time; flows that pause early fall back to the host; only single TCP flows on 1 GbE ports tested.

## v1.04-alpha

- `uninstall.sh` now removes the NetworkManager profiles of the `octep` ports, so no stored LAN addresses are left behind; `install.sh` sets them up again.

## v1.03-alpha

- Added `xgs-repo-update.sh` at the repo root: a git fetch/merge (fast-forward only) pull-and-install script. Run `./xgs-repo-update.sh` (plain, no sudo) to check/pull, or `--check` to report only; it reruns `install.sh` under sudo only when install-relevant files changed.
- Any fresh `git clone` of this repo already has it, with nothing extra to set up.
