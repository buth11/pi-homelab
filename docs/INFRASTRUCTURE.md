# Infrastructure — Proxmox, TrueNAS, Home Assistant/Zigbee

> Operational reference: what's running, where, and how to touch it
> safely. For full design rationale (why these ZFS pools, why this
> network segmentation) see [architecture.md](architecture.md) — this
> doc is the shorter "what do I actually do" companion to it.

## Compute layer

| Host | Role | Mgmt IP | Storage-net IP | Spec |
|---|---|---|---|---|
| Proxmox VE | Hypervisor | 192.168.50.20 | 10.10.10.1 | GMKtec Topton FU02, AMD 7730U, 64GB RAM, 1TB SATA SSD + 2TB NVMe local |
| TrueNAS SCALE | ZFS storage backend | 192.168.50.21 | 10.10.10.2 | GMKtec Topton, AMD 5600U, 29GB RAM, 3 ZFS pools (~12.5 TiB usable) |

Proxmox and TrueNAS talk over a **dedicated point-to-point 2.5GbE link**
(`10.10.10.0/30`), not the LAN — NFS (VM disks) and the SMB CSI driver's
node-stage traffic both ride this link. Never point a new storage
integration at the `.50.x` management IPs when a `10.10.10.x` path is
available; that defeats the point of the dedicated link (see
[architecture.md §5](architecture.md#5-dedicated-storage-network)).

## Proxmox VMs

| VM | Purpose | Storage |
|---|---|---|
| Home Assistant OS (HAOS 18.1) | Zigbee2MQTT + smart-home hub | `tank-fast-nfs`, OVMF/UEFI |
| `k3s-burst-worker` | K3s worker node | `tank-fast-nfs` |

Both VM disks live on `tank-fast-nfs` (`10.10.10.2:/mnt/tank-fast/vm-storage`),
covered by the same periodic ZFS snapshot policy as K3s PVs (see
[Storage & snapshots](#storage--snapshots) below).

## Storage & snapshots

Three pools on TrueNAS, role-separated by workload:

| Pool | Size | Layout | Used for |
|---|---|---|---|
| `tank-fast` | ~903 GiB | all-SSD mirrors | Proxmox VM disks (NFS), K3s PVs (SMB) |
| `tank-bulk` | ~10.8 TiB | SSD + HDD mirrors, SLOG on spare SSDs (L2ARC removed 2026-11-30, see architecture.md §3.1) | Jellyfin media, downloads, Syncthing, backups |
| `scratch-nvme` | ~899 GiB | single NVMe, no redundancy | scratch/working data — **treat as disposable** |

Snapshot schedule:

| Dataset | Frequency | Retention |
|---|---|---|
| `vm-storage`/`k3s-pv` | 10:00 / 15:00 / 20:00 daily | 2 weeks |
| `media` | 10:00 daily | 1 week |
| `backups` | 10:00 daily | 4 weeks |

**`local-path` K3s PVs are outside this entirely** — they're node-local
`hostPath` volumes with no snapshot coverage at all. If something needs
snapshot protection, it needs to be on `smb-tank-fast` or
`smb-tank-bulk-media`, not `local-path`. Pi-hole's config currently sits
on `local-path` for exactly this reason worth calling out.

## Home Assistant / Zigbee

- HAOS 18.1, 2 vCPU / 4GB, Proxmox VM 100, OVMF/UEFI
- Zigbee coordinator passthrough is by **USB vendor:product ID**
  (`1a86:7523`), not physical port — a port-based passthrough breaks the
  first time the dongle is unplugged/replugged into a different port.
- Zigbee2MQTT adapter setting **must be `zstack`**, not `ember` — despite
  the dongle's multiprotocol marketing, `ember` fails the ASH handshake
  (`HOST_FATAL_ERROR`) on first connect. Set this explicitly via the
  onboarding wizard's dedicated Serial tab; the auto-populated main tab
  has been observed silently resetting the selection on page reload.
- Mosquitto (`core-mosquitto`) + Zigbee2MQTT add-ons; the MQTT
  integration auto-discovers devices, no manual entity config needed.
- 19 Zigbee devices / ~200 HA entities: 8× Nous A7Z + 4× Girier
  JR-ZPM01 metering plugs (also serve as mesh routers), 4× HOBEIAN
  temp/humidity, 1× Aqara weather, 1× Tuya air quality.
- Address `192.168.50.173`. Since 2026-12-24 it is a DHCP reservation on the ASUS router for the VM's
  MAC `BC:24:11:58:8E:4D` (VM 100 `net0`); HAOS itself stays on DHCP. The router has no SSH, so the
  reservation is set in its web panel: LAN → DHCP Server → Manually Assigned IP. Keep it: the TrueNAS
  `ha-backups` share only allows that address. If the VM's NIC is ever recreated (new MAC), update the
  reservation, or backups to TrueNAS stop.
- **Automations and backups** (since 2026-12-24): see [homeassistant/README.md](../homeassistant/README.md).
  13 automations are kept as YAML in `homeassistant/automations/` and pushed with
  `homeassistant/apply_automations.py`. Daily encrypted backup at 04:00 goes to local storage and the
  TrueNAS share `ha-backups` (`tank-bulk/backups/home-assistant`, user `habackup`).
- Zigbee2MQTT **availability is enabled** (2026-12-24): battery devices go `unavailable` after 25 h without
  a report, mains devices after 10 min. Before that, a dead sensor kept its last value in HA. A contact
  sensor showed "open" for two days after a missed message; the Z2M restart re-synced it.

## Legacy NAS

`//ASUS/Crucial_2TB` (SMB on the router's USB disk) is retired. The
media library moved to TrueNAS `tank-bulk` and qBittorrent to
`smb-tank-bulk-downloads`. Since the July 2026 disk swap the share no longer
resolves or answers. The `nas-smb` StorageClass, its `nas-credentials`
Secret and its last three orphaned qBittorrent PVCs were removed on
2026-12-24. Don't bring it back as cluster storage.

## See also

- [architecture.md](architecture.md) — full design rationale, disk
  inventory, dataset layout, protocol integration detail
- [hardware.md](hardware.md) — physical hardware notes
- [KUBERNETES.md](KUBERNETES.md) — how the K3s layer that sits on top of
  this infrastructure is operated
