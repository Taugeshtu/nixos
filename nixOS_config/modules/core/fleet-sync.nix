# Fleet sync heartbeat — one dotfile per host in 00_INGRESS.
# One owner per file => no Mutagen conflicts. If a host's daemon dies or it
# goes offline, its file stops advancing and every other host sees the age.
{ config, pkgs, ... }:

let
  heartbeat = pkgs.writeText "fleet-heartbeat.sh" ''
    #!/usr/bin/env bash
    set -euo pipefail

    # Do not auto-start a dead daemon — a dead daemon must show up as staleness.
    [ -S "$HOME/.mutagen/daemon/daemon.sock" ] || exit 0
    [ -d "$HOME/00_INGRESS" ] || exit 0

    HOST="${config.networking.hostName}"
    NOW="$(date +%s)"
    SESSIONS="$(mutagen sync list --template '{{range .}}{{.Name}}={{.Status}}/{{len .Conflicts}} {{end}}')"

    printf '{"host":"%s","ts":%s,"sessions":"%s"}\n' \
      "$HOST" "$NOW" "$SESSIONS" > "$HOME/00_INGRESS/.fleet-$HOST.json"
  '';
in
{
  systemd.user.services.fleet-heartbeat = {
    description = "Write fleet sync heartbeat into 00_INGRESS";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.bash}/bin/bash ${heartbeat}";
    };
  };

  systemd.user.timers.fleet-heartbeat = {
    description = "Fleet sync heartbeat every 30s";
    timerConfig = {
      OnBootSec = "30s";
      OnUnitActiveSec = "30s";
      AccuracySec = "5s";
    };
    wantedBy = [ "timers.target" ];
  };
}
