#!/usr/bin/env python3
"""Waybar module: fleet sync health from .fleet-<host>.json in 00_INGRESS."""
import glob
import json
import os
import time

EXPECTED = ("tower", "codex", "slate")
WARN_SEC = 5 * 60
STALE_SEC = 60 * 60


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
    states = {}
    lines = []

    for host in EXPECTED:
        path = os.path.join(ingress, f".fleet-{host}.json")
        try:
            with open(path) as f:
                data = json.load(f)
            age = max(0, now - float(data.get("ts", 0)))
            sessions = data.get("sessions", "")
            bad = any(
                ("Watching" not in part) or (int(part.rsplit("/", 1)[-1]) > 0)
                for part in sessions.split()
                if part
            )
            if age > STALE_SEC:
                state = "bad"
            elif age > WARN_SEC or bad:
                state = "warn"
            else:
                state = "ok"
            states[host] = (state, age)
            mark = {"ok": "ok", "warn": "WARN", "bad": "STALE"}[state]
            lines.append(f"{host}: {mark} ({age_str(age)} ago) {sessions.strip()}")
        except (OSError, ValueError):
            states[host] = ("bad", None)
            lines.append(f"{host}: NO HEARTBEAT")

    worst = "ok"
    for state, _ in states.values():
        if state == "bad":
            worst = "bad"
            break
        if state == "warn":
            worst = "warn"

    if worst == "ok":
        text = "sync ok"
    else:
        offenders = [f"{h} {age_str(a) if a is not None else '?'}"
                     for h, (s, a) in states.items() if s == worst]
        text = f"sync {'!' if worst == 'warn' else 'x'} {', '.join(offenders)}"

    print(json.dumps({
        "text": text,
        "tooltip": "\n".join(lines),
        "class": worst,
    }))


if __name__ == "__main__":
    main()
