# Network schematic during installation (recommended)

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

See [Install Requirements](../docs/install-requirements.md) and
[Boot Loader Requirements](../docs/boot-loader-requirements.md) for the
requirements and the steps. The ports are listed in
[Port Layout](Port%20Layout.md).

```
  management PC ----+
                    |
              [ LAN switch ]         management network, not the internet
                    |
        +-----------+-------------------------------+
        |  MGMT port (enp2s0), beside the           |
        |  front USB ports                          |
        |                                           |
        |  XGS appliance (OCTEON TX)                |
        |                                           |
        |  serial console ---- PC with a terminal   |
        |  faceplate ports:                         |
        |    Port 2 (WAN, octep1) -- internet router|
        |    other ports ----------- LAN hosts      |
        +-------------------------------------------+
```

- Install Linux on the disk in a donor PC first, with the SSH server (and
  XRDP if you use a remote desktop) set up. Check on the donor PC that both
  work before moving the disk to its USB holder or into the appliance.
- Recommended: set the address, gateway and DNS of the management
  connection manually (fixed) rather than by DHCP. It then works on a network without a DHCP server and
  stays reachable as a failsafe.
- The MGMT port is a normal Ethernet port and works before the driver is
  installed. Give it an address (DHCP from your management network, or a
  fixed one) so the appliance has internet access for the install and can be
  reached by SSH. The installer never changes it.
- Connect the MGMT port to a switch on the network you use for management.
  Do not put it on a live internet (WAN) connection.
- The faceplate ports work only after the driver is installed and the
  appliance has been rebooted.
- Serial console: 38400 baud for the BIOS and boot menu, 115200 baud for
  Linux.
