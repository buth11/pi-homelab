#!/usr/bin/env python3
"""Push the automations in homeassistant/automations/*.yaml to Home Assistant.

    ./homeassistant/apply_automations.py            # dry run: list what would be pushed
    ./homeassistant/apply_automations.py --apply    # create/overwrite each automation by its id

Each file name (without .yaml) is the automation id. HA validates the config and
reloads automations on every write. The long-lived access token is read from
~/.config/homelab/ha-token (mode 600, never committed); HA_URL overrides the address.
"""
import json
import os
import pathlib
import sys
import urllib.request

import yaml

HA = os.environ.get("HA_URL", "http://192.168.50.173:8123")
TOKEN_FILE = pathlib.Path("~/.config/homelab/ha-token").expanduser()
DIR = pathlib.Path(__file__).resolve().parent / "automations"


def push(aid, cfg):
    req = urllib.request.Request(
        f"{HA}/api/config/automation/config/{aid}", method="POST",
        data=json.dumps(cfg).encode(),
        headers={"Authorization": "Bearer " + TOKEN_FILE.read_text().strip(),
                 "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.status, r.read().decode()


def main():
    apply = "--apply" in sys.argv
    for f in sorted(DIR.glob("*.yaml")):
        cfg = yaml.safe_load(f.read_text())
        if not apply:
            print(f"would push {f.stem}: {cfg.get('alias')}")
            continue
        status, body = push(f.stem, cfg)
        print(f"{f.stem}: HTTP {status} {body}")


if __name__ == "__main__":
    main()
