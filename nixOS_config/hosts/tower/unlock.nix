# PAM hook & LUKS Vault unlock script for Tower
{ pkgs, lib, config, ... }:

let
  unlockScript = pkgs.writeShellScriptBin "unlock-vault" ''
    # Auto-elevate via sudo if run interactively as non-root
    if [ "$(id -u)" -ne 0 ]; then
      exec /run/wrappers/bin/sudo "$0" "$@"
    fi

    exec >> /var/log/unlock_debug.log 2>&1
    set -x
    echo "=== unlock-vault started at $(${pkgs.coreutils}/bin/date) for user $PAM_USER ==="

    # If called via PAM for another user, skip
    if [ -n "$PAM_USER" ] && [ "$PAM_USER" != "tau" ]; then
      echo "Not user tau (PAM_USER=$PAM_USER), exiting."
      exit 0
    fi

    VAULT_DEV="/dev/disk/by-partlabel/VAULT"
    if [ ! -e "$VAULT_DEV" ]; then
      VAULT_DEV="/dev/nvme0n1p2"
    fi
    MAPPER="/dev/mapper/nvme_vault"

    # 1. Unlock LUKS volume if not already opened
    if [ ! -e "$MAPPER" ]; then
      if [ -e "$VAULT_DEV" ]; then
        echo "=== Opening LUKS Vault ==="
        # If PAM authtok is available on stdin, strip trailing null byte and open
        if [ ! -t 0 ]; then
          ${pkgs.coreutils}/bin/tr -d '\0' | ${pkgs.cryptsetup}/bin/cryptsetup open "$VAULT_DEV" nvme_vault --key-file -
        else
          ${pkgs.cryptsetup}/bin/cryptsetup open "$VAULT_DEV" nvme_vault
        fi
      else
        echo "Vault volume $VAULT_DEV not found, skipping..."
        exit 0
      fi
    fi

    # 2. Mount /home/tau subvolume
    if ! ${pkgs.util-linux}/bin/mountpoint -q /home/tau; then
      ${pkgs.coreutils}/bin/mkdir -p /home/tau
      ${pkgs.util-linux}/bin/mount -t btrfs -o subvol=@home,compress=zstd "$MAPPER" /home/tau
      ${pkgs.coreutils}/bin/chown tau:users /home/tau
    fi

    # 3. Mount /cache: prefer Quad-NVMe Silly Cache, fallback to Vault @cache subvolume
    SILLY_DEV="/dev/md/silly_cache"
    if [ ! -e "$SILLY_DEV" ]; then
      for cand in /dev/md/*silly_cache* /dev/md0 /dev/md127; do
        if [ -e "$cand" ]; then SILLY_DEV="$cand"; break; fi
      done
    fi
    SILLY_MAPPER="/dev/mapper/silly_cache"
    SILLY_KEY="/home/tau/.secrets/silly_cache.key"

    if [ -e "$SILLY_DEV" ] && [ -f "$SILLY_KEY" ]; then
      if [ ! -e "$SILLY_MAPPER" ]; then
        echo "=== Opening Silly Cache LUKS ==="
        ${pkgs.cryptsetup}/bin/cryptsetup open --allow-discards "$SILLY_DEV" silly_cache --key-file "$SILLY_KEY"
      fi
      if ! ${pkgs.util-linux}/bin/mountpoint -q /cache; then
        ${pkgs.coreutils}/bin/mkdir -p /cache
        ${pkgs.util-linux}/bin/mount -t xfs "$SILLY_MAPPER" /cache
        ${pkgs.coreutils}/bin/chown tau:users /cache
      fi
    elif ! ${pkgs.util-linux}/bin/mountpoint -q /cache; then
      ${pkgs.coreutils}/bin/mkdir -p /cache
      ${pkgs.util-linux}/bin/mount -t btrfs -o subvol=@cache,compress=zstd "$MAPPER" /cache
      ${pkgs.coreutils}/bin/chown tau:users /cache
    fi

    # 3b. Open Warehouse HDD LUKS mapping (leave unmounted; backup timer mounts on demand)
    WAREHOUSE_DEV="/dev/disk/by-label/WAREHOUSE_LUKS"
    WAREHOUSE_KEY="/home/tau/.secrets/warehouse.key"
    if [ -e "$WAREHOUSE_DEV" ] && [ -f "$WAREHOUSE_KEY" ] && [ ! -e /dev/mapper/warehouse ]; then
      echo "=== Opening Warehouse LUKS ==="
      ${pkgs.cryptsetup}/bin/cryptsetup open "$WAREHOUSE_DEV" warehouse --key-file "$WAREHOUSE_KEY" || true
    fi

    # 4. Ensure /cache/tmp exists and is accessible to nixbld
    ${pkgs.coreutils}/bin/mkdir -p /cache/tmp
    ${pkgs.coreutils}/bin/chmod 1777 /cache/tmp
    if ! ${pkgs.util-linux}/bin/findmnt -M /tmp | ${pkgs.gnugrep}/bin/grep -qE '(@cache/tmp|/cache/tmp|silly_cache)'; then
      ${pkgs.util-linux}/bin/mount --bind /cache/tmp /tmp
    fi

    # 5. Mount MergerFS for ~/K
    if ! ${pkgs.util-linux}/bin/mountpoint -q /home/tau/K; then
      ${pkgs.coreutils}/bin/mkdir -p /home/tau/K /home/tau/.source-dirs/K /home/tau/.bigK
      ${pkgs.mergerfs}/bin/mergerfs -o defaults,allow_other,cache.files=off,dropcacheonclose=false,func.getattr=newest,category.create=epff,uid=1000,gid=100 /home/tau/.source-dirs/K:/home/tau/.bigK /home/tau/K
    fi

    # 6. Ensure and activate encrypted disk swap (32G)
    if [ ! -f /cache/swapfile ]; then
      echo "=== Creating 32G swapfile on /cache ==="
      ${pkgs.util-linux}/bin/fallocate -l 32G /cache/swapfile 2>/dev/null || \
        ${pkgs.coreutils}/bin/dd if=/dev/zero of=/cache/swapfile bs=1M count=32768 status=none
      ${pkgs.coreutils}/bin/chmod 600 /cache/swapfile
      ${pkgs.util-linux}/bin/mkswap /cache/swapfile
    fi
    ${pkgs.util-linux}/bin/swapon --priority 10 /cache/swapfile 2>/dev/null || true

    echo "=== Vault unlocked and mounted successfully ==="

    # 7. Start tau's headless niri & sunshine
    echo "Starting headless niri session for tau..."
    ${pkgs.systemd}/bin/systemctl --user -M tau@ start niri.service || true

    # 8. Start reverse ssh tunnel to orbital
    echo "Starting brog-tunnel service..."
    ${pkgs.systemd}/bin/systemctl restart brog-tunnel.service || true

    mutagen sync resume --all
  '';
in
{
  environment.systemPackages = [
    pkgs.cryptsetup
    pkgs.util-linux
    pkgs.coreutils
    pkgs.mergerfs
    pkgs.mdadm
    pkgs.xfsprogs
    unlockScript
  ];

  # PAM hook: automatically unlock vault when tau authenticates via strikeface (login service)
  security.pam.services.login.text = lib.mkForce ''
    # Account & auth
    auth     requisite pam_nologin.so
    auth     required  pam_unix.so     try_first_pass nullok
    auth     requisite pam_exec.so     seteuid expose_authtok stdout ${unlockScript}/bin/unlock-vault
    account  required  pam_unix.so
    session  required  pam_unix.so
    session  required  pam_env.so      conffile=/etc/pam/environment readenv=0
    session  optional  ${pkgs.systemd}/lib/security/pam_systemd.so
  '';
}
