# Admin workstation (Linux)

Since 2026-12-06 the homelab is administered from a native Linux
workstation (Fedora, hostname `fedora-m2`), not from the Windows host and
devcontainer used before. The old procedures are archived in
[docs/archive/windows-devcontainer/](archive/windows-devcontainer/).

This page records how the workstation is set up, so it can be rebuilt (or
a second one added) without guesswork.

## Tools

Installed **per user** in `~/.local/bin` (no root needed, already on
`PATH` on Fedora). Binaries were checked against the upstream SHA-256
checksums when downloaded.

| Tool | Version (2026-12-06) | Source / notes |
|---|---|---|
| kubectl | v1.36.4 | `dl.k8s.io`. **Keep it within one minor version of the cluster** (all nodes on v1.36.4) |
| helm | v4.3.2 | `get.helm.sh` |
| terraform | 1.17.3 | `releases.hashicorp.com` |
| age / age-keygen | v1.4.0 | GitHub releases `FiloSottile/age` |
| gh | 2.106.1 | GitHub releases `cli/cli` |
| ansible-core | 2.22 | venv `~/.local/share/ansible-venv`, symlinked into `~/.local/bin`; collections `community.general`, `ansible.posix` |

Fedora's system Python has no `pip`, so Ansible lives in its own venv:

```bash
python3 -m venv ~/.local/share/ansible-venv
~/.local/share/ansible-venv/bin/pip install ansible-core
for b in ansible ansible-playbook ansible-inventory ansible-galaxy; do
  ln -sf ~/.local/share/ansible-venv/bin/$b ~/.local/bin/$b
done
ansible-galaxy collection install community.general ansible.posix
```

To upgrade kubectl after a cluster upgrade:

```bash
V=v1.36.4   # the cluster version
curl -fsSLO https://dl.k8s.io/release/$V/bin/linux/amd64/kubectl
echo "$(curl -fsSL https://dl.k8s.io/release/$V/bin/linux/amd64/kubectl.sha256)  kubectl" | sha256sum -c
install -m755 kubectl ~/.local/bin/ && rm kubectl
```

## SSH

One key per workstation: `~/.ssh/id_ed25519` was created on this machine.
The old host's private key was **not** copied over. To retire a
workstation, remove its public key (comment
`buth11@fedora-m2 (homelab admin, 2026-12-06)`) from the hosts below.

| Host | Alias | User | Where the key is authorized |
|---|---|---|---|
| pi4-master 192.168.50.10 | `pi4-master` | buth11 | `~/.ssh/authorized_keys` (added with `ssh-copy-id`) |
| pi4-worker2 192.168.50.12 | `pi4-worker2` | buth11 | same |
| g3-worker3 192.168.50.13 | `g3` / `g3-worker3` | buth11 | same |
| k3s-burst-worker 192.168.50.30 | `k3s-burst-worker` | buth11 | same (key-only, no password login) |
| TrueNAS 192.168.50.21 | `truenas` | **truenas_admin** | GUI: Credentials → Users → truenas_admin → Authorized Keys. There is no `buth11` on TrueNAS. Do not edit the file by hand: the middleware rewrites it |
| Proxmox 192.168.50.20 | `proxmox` | root | `/etc/pve/priv/authorized_keys` (`/root/.ssh/authorized_keys` links to it) |

`~/.ssh/config` (the important part):

```
Host pi4-master
    HostName 192.168.50.10
Host pi4-worker2
    HostName 192.168.50.12
Host g3-worker3 g3
    HostName 192.168.50.13
Host k3s-burst-worker
    HostName 192.168.50.30
Host truenas
    HostName 192.168.50.21
    User truenas_admin
# pve-firewall allows SSH/8006 only from pi4-master (docs/SECURITY.md)
Host proxmox
    HostName 192.168.50.20
    User root
    ProxyJump pi4-master

Host pi4-master pi4-worker2 g3-worker3 g3 k3s-burst-worker truenas proxmox 192.168.50.*
    User buth11
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
```

(ssh uses the first value it finds, so the specific `User` lines win over
the generic `User buth11`.)

**Proxmox web UI.** Port 8006 is open only to pi4-master, so use a tunnel:

```bash
ssh -N -L 8006:192.168.50.20:8006 pi4-master   # leave running
# then open https://localhost:8006
```

## kubeconfig

```bash
mkdir -p ~/.kube && chmod 700 ~/.kube
ssh pi4-master "sudo cat /etc/rancher/k3s/k3s.yaml" > ~/.kube/config.new
sed -i 's#https://127.0.0.1:6443#https://192.168.50.10:6443#' ~/.kube/config.new
chmod 600 ~/.kube/config.new && mv ~/.kube/config.new ~/.kube/config
kubectl get nodes
```

Writing to a `.new` file first means a failed `ssh` cannot leave an empty
`~/.kube/config` behind. This is the full cluster-admin credential: it
stays in `~/.kube/`, never in the repo.

## Repository sync and file permissions

The repo is synced by **Syncthing** as well as cloned with git. With
Syncthing's default `ignorePerms=false`, other devices pushed mode `777`
onto every file. That had two effects:

- **Ansible ignored `ansible/ansible.cfg`.** Ansible skips a config in a
  world-writable directory, so it found no inventory and pinged nothing
  (`No inventory was parsed`).
- **`.env` files were readable by every local user.**

Fix, done on 2026-12-06:

1. Syncthing GUI (`http://127.0.0.1:8384`) → folder **Pi-HomeLab** →
   Edit → Advanced → **Ignore Permissions** on.
2. `chmod -R go-w ~/Documents/Pi-HomeLab`
3. `chmod 600 .env terraform/.env && chmod 700 .env-backups`

The repo has `core.fileMode=false`, so mode changes never show up in
`git status`. If Ansible says `No inventory was parsed` again, check the
permissions first: `find . -perm -o+w | head`.

## Terraform

The S3 backend (in-cluster MinIO, `http://192.168.50.64:9000`) reads its
credentials from the environment. They are in the gitignored root `.env`:

```bash
cd terraform
set -a; . <(grep -E '^(AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY)=' ../.env); set +a
terraform init
terraform plan   # needs TF_VAR_vaultwarden_admin_token / TF_VAR_minio_root_password too
```

## Backup encryption key (age)

The private key is at `~/.config/homelab-backup/age.key` (file `600`,
folder `700`). It is the primary copy; keep offline copies too (see
[RUNBOOKS.md](RUNBOOKS.md#vaultwarden-backup)). Check that it still matches
the public key the live backups encrypt to:

```bash
age-keygen -y ~/.config/homelab-backup/age.key
kubectl get cronjob -n vaultwarden vaultwarden-backup -o json | grep -oE 'age1[a-z0-9]+' | head -1   # must be the same
```

## Tailscale

`tailscaled` is enabled and logged in to the tailnet. The cluster's
subnet router (`pi-homelab-subnet`, k8s/tailscale/connector.yaml)
advertises `192.168.50.0/24`.

On Linux, accepted subnet routes take priority over the local LAN. With
them on at home, LAN traffic would go through pi4-master, and the nodes
would be unreachable exactly when the cluster is down. So
**`accept-routes` stays off at home** and is switched on only when away:

```bash
sudo tailscale set --accept-routes          # away from home
sudo tailscale set --accept-routes=false    # back on the LAN
```

## GitHub

`gh auth login` (HTTPS, keyring), then `gh auth setup-git` so git pushes
through `gh`. Commit identity: `buth11` with the GitHub `noreply` address,
the same as most of the history, so no real email lands in commits.

## Home Assistant access

`~/.config/homelab/` (folder `700`, files `600`, outside the Syncthing folder) holds:

| File | What |
|---|---|
| `ha-token` | HA long-lived access token `claude-fedora-m2` (revoke in HA: profile → Security) |
| `ha-backup-smb.pass` | password of TrueNAS user `habackup` (SMB share `ha-backups`) |
| `ha-backup-encryption.key` | HA backup encryption key. **Also keep it in Vaultwarden**: backups cannot be restored without it |

Write a token from the clipboard without pasting it into a terminal:
`( umask 077; wl-paste -n > ~/.config/homelab/ha-token ); wl-copy --clear`.
Details: [homeassistant/README.md](../homeassistant/README.md).
