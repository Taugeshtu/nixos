# Periodic encrypted Warehouse HDD backup service & rotating timer
{ pkgs, ... }:

let
  tauBackupScript = pkgs.writeShellScript "warehouse-backup-tau" ''
    set -euo pipefail

    MNT="/home/tau/Warehouse"
    REPO="$MNT/borg-home"

    # 1. Hard-mirror /cache (plain rsync, no history)
    ${pkgs.coreutils}/bin/mkdir -p "$MNT/cache-mirror"
    ${pkgs.rsync}/bin/rsync -a --delete --exclude=/swapfile --exclude=/tmp /cache/ "$MNT/cache-mirror/"

    # 2. Borg backup of /home/tau (no 2nd encryption; Warehouse is LUKS2)
    if [ ! -f "$REPO/config" ]; then
      ${pkgs.borgbackup}/bin/borg init --encryption=none "$REPO"
    fi

    rc=0
    ${pkgs.borgbackup}/bin/borg create \
      --stats \
      --compression auto,zstd \
      --one-file-system \
      --exclude-caches \
      --exclude '/home/tau/.cache' \
      --exclude '/home/tau/.local/share/flatpak' \
      --exclude '/home/tau/.cargo' \
      --exclude '/home/tau/.npm' \
      --exclude '/home/tau/.rembg' \
      --exclude '/home/tau/.mutagen' \
      --exclude '/home/tau/.nv' \
      --exclude '/home/tau/.triton' \
      --exclude '/home/tau/.tilelang' \
      --exclude '/home/tau/.gemini/antigravity-cli/scratch' \
      --exclude 'sh:/home/tau/10_PROJECTS/**/target' \
      --exclude 'sh:/home/tau/10_PROJECTS/**/.venv' \
      --exclude 'sh:/home/tau/10_PROJECTS/**/venv' \
      --exclude 'sh:/home/tau/10_PROJECTS/**/node_modules' \
      --exclude 'sh:/home/tau/10_PROJECTS/**/__pycache__' \
      --exclude '/home/tau/10_PROJECTS/_archive/kdenlive/build' \
      --exclude '/home/tau/10_PROJECTS/Tower/ninfer-v100/build-v100' \
      --exclude 'sh:/home/tau/10_PROJECTS/Tower/mbolt/*/build' \
      --exclude '/home/tau/10_PROJECTS/_archive/Hardware-PiPico_Examples/pico-examples/build' \
      "$REPO::home-{now:%Y-%m-%d_%H%M}" \
      /home/tau || rc=$?
    if [ "$rc" -gt 1 ]; then
      exit "$rc"
    fi

    ${pkgs.borgbackup}/bin/borg prune --stats --glob-archives 'home-*' \
      --keep-last 5 --keep-monthly 4 "$REPO"
    ${pkgs.borgbackup}/bin/borg compact "$REPO"
  '';

  backupScript = pkgs.writeShellScript "warehouse-backup" ''
    set -euo pipefail

    LUKS_DEV="/dev/disk/by-label/WAREHOUSE_LUKS"
    KEYFILE="/home/tau/.secrets/warehouse.key"
    MAPPER="/dev/mapper/warehouse"
    MNT="/home/tau/Warehouse"

    # Safety guard: skip cleanly if Tower vault or /cache isn't unlocked yet
    if ! ${pkgs.util-linux}/bin/mountpoint -q /home/tau \
       || ! ${pkgs.util-linux}/bin/mountpoint -q /cache \
       || [ ! -f "$KEYFILE" ] \
       || [ ! -e "$LUKS_DEV" ]; then
      echo "Vault/cache/Warehouse not ready; skipping."
      exit 0
    fi

    WE_OPENED=0
    WE_MOUNTED=0
    cleanup() {
      if [ "$WE_MOUNTED" -eq 1 ] && ${pkgs.util-linux}/bin/mountpoint -q "$MNT"; then
        ${pkgs.util-linux}/bin/umount "$MNT" || true
      fi
      if [ "$WE_OPENED" -eq 1 ] && [ -e "$MAPPER" ]; then
        ${pkgs.cryptsetup}/bin/cryptsetup close warehouse || true
      fi
      if ! ${pkgs.util-linux}/bin/mountpoint -q "$MNT"; then
        ${pkgs.hdparm}/bin/hdparm -y "$LUKS_DEV" || true
      fi
    }
    trap cleanup EXIT

    if [ ! -e "$MAPPER" ]; then
      ${pkgs.cryptsetup}/bin/cryptsetup open --key-file "$KEYFILE" "$LUKS_DEV" warehouse
      WE_OPENED=1
    fi

    if ! ${pkgs.util-linux}/bin/mountpoint -q "$MNT"; then
      ${pkgs.coreutils}/bin/mkdir -p "$MNT"
      ${pkgs.util-linux}/bin/mount -o noatime "$MAPPER" "$MNT"
      WE_MOUNTED=1
    fi

    ${pkgs.util-linux}/bin/runuser -u tau -- ${pkgs.coreutils}/bin/env HOME=/home/tau ${tauBackupScript}
  '';
in
{
  systemd.services.warehouse-backup = {
    description = "Backup /cache (rsync) and /home/tau (Borg) to encrypted Warehouse HDD";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = backupScript;
    };
  };

  systemd.timers.warehouse-backup = {
    description = "Rotating backup timer for Warehouse HDD (every 3d 7h)";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1h";
      OnUnitActiveSec = "3d 7h";
    };
  };
}
