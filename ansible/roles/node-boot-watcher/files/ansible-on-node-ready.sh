#!/bin/bash
# Watches for kubelet "Starting" events (kubelet (re)started on some node --
# possibly, but not necessarily, because the node itself rebooted onto a
# different kernel) and re-runs site.yml scoped to that one node.
#
# Note: the k8s "NodeReady" event reason only fires on a genuine
# NotReady->Ready condition transition, which a fast kubelet restart does not
# always trigger (confirmed empirically: a plain `systemctl restart k3s-agent`
# never flips the Ready condition, so no NodeReady event is ever emitted).
# "Starting" / "Starting kubelet." fires on every kubelet start, cold boot or
# not, which is what we actually want here -- cheap and idempotent to re-run
# Ansible a bit too often, expensive to miss the one time it mattered.
#
# The playbook comes from a local git checkout of main (REPO_DIR), pulled
# before every run. It used to come from a TrueNAS Syncthing mount, which was
# not mounted after a cold start and silently broke every run (postmortems
# 2026-10-29 and troubleshooting 2026-12-21). If GitHub is unreachable the
# existing checkout is used as it is.
#
# A failed run is pushed to ntfy when NTFY_URL is set (EnvironmentFile
# /etc/ansible-node-watcher.env, never committed: ntfy topics act as
# passwords). Without it, failures are only in the journal.
#
# Long-running, restarted by systemd on exit/crash.
set -uo pipefail

REPO_DIR="${REPO_DIR:-/opt/pi-homelab}"
REPO_BRANCH="${REPO_BRANCH:-main}"
KUBECONFIG="/etc/rancher/k3s/k3s.yaml"
KUBECTL="/usr/local/bin/kubectl"
# systemd creates this (RuntimeDirectory=) owned by the service user.
STATE_DIR="${RUNTIME_DIRECTORY:-/run/ansible-node-watcher}"
DEBOUNCE_SECONDS=120

log() { echo "ansible-on-node-ready: $*"; }

notify_failure() {
    local node="$1" msg="$2"
    if [ -z "${NTFY_URL:-}" ]; then
        log "NTFY_URL not set, failure for '$node' is only in this journal"
        return 0
    fi
    curl -fsS -m 15 \
        -H "Title: Ansible after kubelet start failed on $node" \
        -H "Priority: high" \
        -H "Tags: warning" \
        --data-binary "$msg" \
        "$NTFY_URL" >/dev/null ||
        log "ntfy push for '$node' failed too"
}

log "watcher starting (repo $REPO_DIR, branch $REPO_BRANCH)"

sudo "$KUBECTL" --kubeconfig="$KUBECONFIG" get events -A \
    --field-selector reason=Starting \
    --watch-only \
    -o custom-columns=NODE:.involvedObject.name --no-headers |
while read -r node; do
    [ -z "$node" ] && continue

    last_run_file="$STATE_DIR/$node.last_run"
    now=$(date +%s)
    last_run=$(cat "$last_run_file" 2>/dev/null || echo 0)
    if [ $((now - last_run)) -lt "$DEBOUNCE_SECONDS" ]; then
        log "Starting event for '$node', but ran ${DEBOUNCE_SECONDS}s ago or less -- skipping (debounce)"
        continue
    fi
    echo "$now" > "$last_run_file"

    # Everything below reads from /dev/null: ssh (inside ansible) would
    # otherwise eat the event stream this loop is reading.
    if [ ! -d "$REPO_DIR/ansible" ]; then
        log "no checkout at $REPO_DIR, cannot run Ansible for '$node'"
        notify_failure "$node" "No repo checkout at $REPO_DIR on $(hostname). Re-run the node-boot-watcher role."
        continue
    fi
    if ! git -C "$REPO_DIR" pull --ff-only -q origin "$REPO_BRANCH" </dev/null; then
        log "git pull failed, using the checkout as it is"
    fi
    rev=$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null)

    log "Starting event for '$node', running ansible-playbook --limit $node at $rev"
    out=$(cd "$REPO_DIR/ansible" && ansible-playbook site.yml --limit "$node" </dev/null 2>&1)
    rc=$?
    echo "$out"
    log "run for '$node' finished with exit $rc"

    if [ "$rc" -ne 0 ]; then
        summary=$(echo "$out" | grep -E '^(fatal|failed):|^\S+ +: ok=' | tail -n 6)
        notify_failure "$node" "ansible-playbook site.yml --limit $node exited $rc (repo at $rev).
${summary}
Details: journalctl -u ansible-node-watcher on $(hostname)"
    fi
done

log "kubectl watch stream ended, exiting (systemd will restart)"
