# Postmortem: backup encryption key lost, Vaultwarden backups unrestorable for 57 days

**Date:** 2026-11-30
**Author:** Bartosz Suszko
**Status:** Resolved
**Severity:** SEV2. No data was lost and no service was affected, but for
57 days there was no usable backup of Vaultwarden. Nobody knew, and every
alert was green.

## Summary

The age private key that decrypts all homelab backups was created in the
devcontainer on 2026-10-04 and disappeared from it 26 minutes later. No copy
existed anywhere else, although the runbook said there was an "offline copy".
From then on every nightly Vaultwarden backup was encrypted to a public key
whose private half no longer existed. Today's first k3s datastore backups had
the same problem. It was found on 2026-11-30, when the restore drill for the
new k3s backup needed the key.

Fixed by generating a new key on the Windows host, making copies outside the
homelab, switching both CronJobs to the new public key and running a full
restore drill of both backups.

## Impact

- **Vaultwarden.** Every backup from 2026-10-04 to 2026-11-30 could not be
  decrypted. If the `vaultwarden-data` volume on g3-worker3 had been lost
  during that time, the password vault would have been gone for good.
- **k3s datastore.** The backups made on 2026-11-30 before the fix (the first
  ones ever) could not be decrypted either. There was no restorable copy of
  the cluster state until 12:59 UTC today.
- **No data loss.** The live data was never affected. The unreadable backups
  will be removed by retention (7 days for k3s, 14 for Vaultwarden).

## Timeline

All times UTC. Times marked ~ are approximate.

| Time | Event |
|------|-------|
| 2026-10-04 10:10 | `~/.config/homelab-backup/` created in the devcontainer. The key `age1qpz74…456l5` is generated there. |
| 2026-10-04 10:28 | CronJob `vaultwarden-backup` created with that public key. |
| **2026-10-04 10:36** | Last change to `~/.config/homelab-backup/`: the key file is deleted or moved out. It was never found again. The cause is unknown; the session logs from that day were removed by the Claude Code 30-day transcript cleanup. |
| 2026-10-04 11:07 | Commit `fcce22d`. The runbook says the key is in `~/.config/homelab-backup/age.key` "with an offline copy kept outside the devcontainer". Nobody checked that the copy existed. |
| 2026-10-04 11:27 | Commit `59f0cf8` records a restore test from the TrueNAS copy. It is unclear whether this ran before 10:36 or whether the key was somewhere else at the time. |
| 2026-10-04 – 2026-11-30 | 57 nightly backups succeed and get uploaded. All encrypted to the lost key. Alerts stay green. |
| 2026-11-30 10:24 | CronJob `k3s-db-backup` created (`ca869cb`) with the same public key. The restore drill is marked "pending: it needs the age private key". |
| 2026-11-30 ~11:00 | Looking for the key for the drill. The key directory is empty. |
| 2026-11-30 ~11:00–12:00 | Search, all with no result: the whole container file system (as root), the Windows profile except `AppData` (content search for `AGE-SECRET-KEY-1`, OneDrive and Syncthing folders included), Docker containers and volumes, MinIO buckets, `.env`, Vaultwarden. Key declared lost. |
| 2026-11-30 ~12:05 | New key `age1r7h92…mra0` generated on the Windows host. Encrypt/decrypt round trip passes. |
| 2026-11-30 12:16 | Manual backup Jobs created **before** `kubectl apply`. They copy the old CronJob template and encrypt to the lost key (`vaultwarden-20261130T121629Z`, `k3s-db-20261130T121642Z`). Caught by checking the live `AGE_RECIPIENT`. |
| 2026-11-30 ~12:58 | `kubectl apply` of both CronJobs. Live `AGE_RECIPIENT` confirmed as the new key. Jobs recreated: `vaultwarden-20261130T125856Z`, `k3s-db-20261130T125911Z`. |
| **2026-11-30 ~13:05** | Restore drill passed for both. Vaultwarden: `db.sqlite3` + `rsa_key.pem`, `integrity_check` ok. k3s: `integrity_check` ok, 2514 kine rows, matching the job log, token present. Decrypted files deleted. |

## Root Cause

The only copy of the key lived in a working environment, and nothing
checked that the backups could still be decrypted.

- **One copy, in the wrong place.** The key was created in the devcontainer.
  It is a convenient working environment, but nothing in it is meant to be
  kept: files there can be deleted, moved or lost in a rebuild without
  anyone noticing.
- **The runbook described what was meant to happen, not what did.** "Offline
  copy kept outside the devcontainer" was written 31 minutes after the key
  had left the container. Nobody checked that a copy existed.
- **Monitoring measured the wrong thing.** `VaultwardenBackupFailed` and
  `VaultwardenBackupStale` check that a backup was *made*. A backup encrypted
  to a key nobody holds counts as a perfect success. The runbook already
  named this gap ("Not done yet: scheduled verification … a backup that
  silently stopped being decryptable would be found late"). That is exactly
  what happened.
- **No repeated restore drill.** The 2026-10-04 test was the only one. One
  more drill at any point in the next 57 days would have found the problem.

## Trigger

The deletion or move of `age.key` at 2026-10-04 10:36 UTC. The exact
command is unknown.

## Detection

Found by accident, while preparing the restore drill for the new k3s
backup. No alert, check or scheduled task would have found it. Without the
k3s work it would have stayed hidden until a real restore.

## Resolution

1. Searched every plausible location for the old key (see timeline). Not
   found, declared lost.
2. Generated a new key on the Windows host:
   `%USERPROFILE%\.config\homelab-backup\age.key`. Access limited to the
   user with `icacls`.
3. Encrypt/decrypt round trip with the new key.
4. Copied the key outside the homelab (USB stick, paper). Checked each file
   copy with `age-keygen -y`.
5. Changed `AGE_RECIPIENT` in `k8s/vaultwarden/backup/vaultwarden-backup.yaml`
   and `k8s/k3s-backup/cronjob.yaml`. Checked with `git diff` and
   `kubectl diff` that only those two lines changed, then `kubectl apply`.
   Read the live value back from both CronJobs.
6. Ran fresh backups of both. The first attempt ran before `apply` and used
   the old key (see Lessons). Deleted those Jobs and ran them again.
7. Restore drill of both new backups in a private temp directory outside the
   repo: download from MinIO, `age -d`, `PRAGMA integrity_check`, kine row
   count, token present. Temp directory deleted afterwards.

## Action Items

- [x] New key generated on the host and checked with an encrypt/decrypt round trip.
- [x] Both CronJobs switched to `age1r7h92…mra0`. Live value checked.
- [x] Restore drill passed for Vaultwarden and k3s (2026-11-30).
- [x] Runbook: key locations, key check and rotation procedure
      ([RUNBOOKS.md#backup-encryption-key-age](../RUNBOOKS.md#backup-encryption-key-age)).
- [ ] USB stick copy checked with `age-keygen -y`. Owner: Bartosz.
- [ ] Paper copy made, with the public key and date, kept apart from the USB stick. Owner: Bartosz.
- [ ] Monthly restore drill for both backups, with a calendar reminder and
      the date recorded in the runbook. Automating this inside the cluster
      is not possible without putting the private key there, and age does
      not reveal recipients, so the drill stays manual. Owner: Bartosz.
- [ ] Twice a year: check that every key copy is still readable
      (`age-keygen -y`) and still matches the live `AGE_RECIPIENT`.
- [ ] Consider a second, break-glass recipient. age encrypts to several
      recipients at once, so a second key kept only on paper would mean that
      losing one key no longer makes the backups unreadable.
- [ ] On the next devcontainer rebuild, mount the host key directory into the
      container read-only instead of copying the key in with `docker cp`.

## Lessons Learned

- **A backup you have not restored is a hope, not a backup.** The job
  succeeding, the file existing and the alerts being green say nothing about
  whether you can read it. Only a restore says that.
- **"There is a copy" needs proof, like any other claim.** For a key the
  proof is cheap: `age-keygen -y <copy>` on every copy, compared with the
  live recipient.
- **Secrets that must outlive the homelab cannot live only in the homelab.**
  The key cannot sit next to the encrypted data (MinIO, TrueNAS), in a
  service it is needed to restore (Vaultwarden), or in a disposable working
  environment (the devcontainer).
- **A Job copies the CronJob template when it is created.** After changing a
  CronJob, read the live value back (`kubectl get … -o jsonpath`) *before*
  `kubectl create job --from=cronjob/…`. Otherwise the "new" Job runs the old
  config. The read-back check caught it here. It only works if you stop when
  the value is wrong.
