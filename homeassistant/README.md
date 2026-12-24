# Home Assistant: automations and backups

Home Assistant OS runs as Proxmox VM 100 (see [docs/INFRASTRUCTURE.md](../docs/INFRASTRUCTURE.md#home-assistant--zigbee)).
This folder is the source of truth for the automations created on 2026-12-24.

## Automations

One file per automation in [automations/](automations/); the file name is the HA automation id.
All notifications go to the HA companion app (`notify.mobile_app_galaxy_s26_ultra`).

| File | What it does |
|---|---|
| `homelab_okno_glowica` | Window open > 2 min: snapshot the radiator valve, turn it off, notify. Closed > 1 min: restore the snapshot. Salon and Mały pokój. |
| `homelab_wilgotnosc` | Humidity > 70% for 2 h in rooms, > 80% for 1 h in the bathroom. |
| `homelab_wilgotnosc_niska` | Any indoor humidity sensor (whole flat, bathroom included) < 40% for 2 h: run the humidifier (dry air and sinuses). Quiet 22:00–07:00; an 08:00 check reports what is still below 40%. |
| `homelab_jakosc_powietrza` | CO₂ > 1500 ppm for 15 min, formaldehyde > 100 µg/m³ or VOC > 1000 ppb for 30 min. |
| `homelab_pralka_koniec` | Washer done: > 20 W for 2 min, then < 4 W for 5 min. |
| `homelab_zmywarka_koniec` | Dishwasher done: same, but < 4 W for 15 min (it idles ~10 min at 1–2 W mid-cycle). |
| `homelab_lodowka` | Fridge at 0 W for 2 h (compressor pauses are ≤ 1 h) or unavailable for 30 min. |
| `homelab_hosty_zasilanie` | Proxmox / TrueNAS smart plug < 5 W for 3 min (normal ≥ 15 W), and back on. G3 is excluded: it is switched off on purpose. |
| `homelab_baterie` | 18:00 digest of batteries < 25% or `battery_low`. |
| `homelab_zigbee_niedostepne` | A Zigbee device unavailable for 30 min (needs Zigbee2MQTT availability, enabled 2026-12-24), or the Z2M bridge down for 5 min. Excludes the spare plug `Zapas 3`. |
| `homelab_kopie_ha` | 07:00: no successful automatic backup in 26 h. |
| `homelab_maly_pokoj_swiatlo` | Mały pokój ceiling light (`Sypialnia_swiatlo` L1+L2) off after 3 min without motion, i.e. ~4 min after the last movement (the PIR's own 60 s timeout comes first). Someone sitting very still can get it switched off. |
| `homelab_maly_pokoj_jasno` | Same light off 30 s after it is turned on, if the room is already bright from daylight. Uses the helper below. Adults: switch this automation off in the app. |

**Helper `input_boolean.maly_pokoj_jasno_od_dnia`** ("Mały pokój: jasno od dnia", icon
`mdi:white-balance-sunny`). Created in the HA UI (Settings → Devices & services → Helpers → Toggle).
It is not in this folder, so recreate it by hand after a rebuild. It exists because the SNZB-03P only
reports `dim`/`bright`, reads `bright` whenever the lamp is on, and HA records only changes of that
value. `homelab_maly_pokoj_jasno` sets it on `bright` while both lamp channels have been off for
30 s (sun up), and clears it on `dim` or at sunset.

Thresholds come from 7 days of sensor history. Not deployed: steering the valves by room
sensors (`external_temperature_input`). The household prefers the current temperatures.

**Change an automation:** edit the YAML, then `./homeassistant/apply_automations.py --apply`.
If you change one in the HA UI instead, export it back here (Settings → Automations → ⋮ → Edit in YAML),
or the next apply overwrites it.

## Backups

- Daily automatic backup at 04:00, 7 copies kept, encrypted. It covers HA settings, the history database,
  all add-ons (Zigbee2MQTT, Mosquitto) and the `share`/`ssl` folders.
- Two locations: local (on the VM disk) and network storage `truenas_backups`. That storage is the TrueNAS
  SMB share `ha-backups` on dataset `tank-bulk/backups/home-assistant` (covered by the recursive 4-week
  snapshot task on `tank-bulk/backups`).
- TrueNAS user `habackup` (SMB only, no shell, no sudo) owns the dataset (`770`). The share's Hosts Allow is
  the HA address `192.168.50.173`, which is a DHCP reservation on the router (MAC `BC:24:11:58:8E:4D`,
  since 2026-12-24). **If HA ever gets a different address, backups to TrueNAS fail.** That can happen
  with a new VM NIC/MAC or a router reset. The `homelab_kopie_ha` alert then fires. Fix the
  reservation, or change the share's Hosts Allow.
- Secrets, never committed:
  - SMB password: `~/.config/homelab/ha-backup-smb.pass` on the admin workstation.
  - Backup encryption key: `~/.config/homelab/ha-backup-encryption.key`.
  - **Both belong in Vaultwarden.** Without the encryption key, no backup can be restored.
- Verified 2026-12-24: the first backup (52 MB) was written to both locations. HA's
  `backup/can_decrypt_on_download` accepted the key for the TrueNAS copy and rejected a wrong one.

## Access for automation

The admin workstation talks to HA with a long-lived access token (profile → Security, name `claude-fedora-m2`),
stored in `~/.config/homelab/ha-token` (600). Revoke it there to cut access.
