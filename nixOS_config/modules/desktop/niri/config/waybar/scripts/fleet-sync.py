#!/usr/bin/env python3
"""Waybar module: fleet sync staleness from 00_INGRESS/.fleet-<host>.json.

Renders one horizontal row of Pango-colored cells (T C S). Tooltip gives
last-synced age per host.
"""
import json
import os
import time

WARN_SEC = 5 * 60
STALE_SEC = 60 * 60
HOSTS = (("tower", "T"), ("codex", "C"), ("slate", "S"))
COLORS = {"ok": "#05996b", "warn": "#bd852b", "bad": "#f53c3c"}


def age_str(seconds):
    if seconds < 60:
        return f"{int(seconds)}s"
    if seconds < 3600:
        return f"{int(seconds // 60)}m"
    if seconds < 86400:
        return f"{int(seconds // 3600)}h"
    return f"{int(seconds // 86400)}d"


def main():
    now = time.time()
    ingress = os.path.expanduser("~/00_INGRESS")
    cells = []
    lines = []

    for host, letter in HOSTS:
        path = os.path.join(ingress, f".fleet-{host}.json")
        age = None
        try:
            with open(path) as f:
                data = json.load(f)
            age = max(0, now - float(data.get("ts", 0)))
        except (OSError, ValueError):
            pass

        if age is None:
            state = "bad"
            lines.append(f"{host}: no heartbeat")
        else:
            if age > STALE_SEC:
                state = "bad"
            elif age > WARN_SEC:
                state = "warn"
            else:
                state = "ok"
            lines.append(f"{host}: last synced {age_str(age)} ago")

        cells.append(f'<span background="{COLORS[state]}"> {letter} </span>')

    print(json.dumps({
        "text": "".join(cells),
        "tooltip": "\n".join(lines),
    }))


if __name__ == "__main__":
    main()
