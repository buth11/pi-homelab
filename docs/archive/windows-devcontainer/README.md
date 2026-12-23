# Archive: Windows host + devcontainer era (until 2026-12-06)

Until 2026-12-06 this homelab was administered from a **Windows host**
(PowerShell, `%USERPROFILE%`, `winget`) with a VS Code **devcontainer**
(`.devcontainer/`, tools inside the container, files copied in with
`docker cp`). On 2026-12-06 administration moved to a native Linux
workstation. The current setup is in [docs/WORKSTATION.md](../../WORKSTATION.md).

These files are **frozen copies** of the documents as they were on
2026-12-06, taken from `main` at commit `f397d5e`, right before they were
rewritten for Linux.
They are kept for reference only:

- they are **not maintained**, so facts in them (IPs, versions, procedures)
  may be outdated;
- relative links inside them point to paths that do not exist from this
  folder;
- `CLAUDE.md.archived` is the old project instruction file. It has that name
  on purpose: a file named `CLAUDE.md` in a subfolder would be loaded by
  Claude Code as live instructions.

| Archived copy | Current version |
|---|---|
| `docs/usefull_commands.md` | [docs/usefull_commands.md](../../usefull_commands.md) |
| `setup/02-local-access.md` | [setup/02-local-access.md](../../../setup/02-local-access.md) |
| `setup/04-network-migration.md` | [setup/04-network-migration.md](../../../setup/04-network-migration.md) |
| `CLAUDE.md.archived` | [CLAUDE.md](../../../CLAUDE.md) |

The `.devcontainer/` config itself is still in the repo root and still
works, but it is no longer the primary environment.
