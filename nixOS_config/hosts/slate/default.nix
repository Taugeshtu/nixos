{ pkgs, inputs, ... }:

{
  imports = [
    ./disko.nix
    ./hardware.nix
    ../../modules/core/base.nix
    ../../modules/core/mesh.nix
    ../../modules/core/users.nix
    ../../modules/keyd.nix
    ../../modules/desktop/base.nix
    ../../modules/desktop/theme.nix
    ../../modules/desktop/future.nix
    ../../modules/flatpaks/base.nix
    ../../modules/flatpaks/everyday.nix
    ../../modules/flatpaks/communications.nix
    ../../modules/flatpaks/waterfox.nix
  ];

  networking.hostName = "slate";

  # --- Boot & Kernel ---
  boot.blacklistedKernelModules = [ "pcspkr" ];

  # --- Bootloader ---
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 3;
  boot.loader.efi.canTouchEfiVariables = true;

  # --- Bluetooth ---
  hardware.bluetooth.enable = true;
  services.blueman.enable = true;

  # --- Audio & Camera (PipeWire + IPU3 libcamera) ---
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber = {
      enable = true;
      extraConfig."99-libcamera-idle" = {
        "monitor.libcamera.rules" = [
          {
            matches = [ { "node.name" = "~libcamera_input.*"; } ];
            actions = {
              update-props = {
                "node.pause-on-idle" = true;
                "session.suspend-timeout-seconds" = 0.01;
              };
            };
          }
        ];
      };
    };
  };

  # --- Slate Specific Packages (Virtual Keeb, Camera tools, Screen Rotation) ---
  environment.systemPackages = with pkgs; [
    wvkbd
    libcamera
    rot8
    moonlight-qt
  ];

  # --- IPU3 Libcamera Tuning & Calibration ---
  environment.sessionVariables = {
    LIBCAMERA_IPA_CONFIG_PATH = "/etc/libcamera/ipa";
  };
  environment.etc = {
    "libcamera/ipa/ipu3/ov8865.yaml".source = ./libcamera/ov8865.yaml;
    "libcamera/ipa/ipu3/ov5693.yaml".source = ./libcamera/ov5693.yaml;
  };

  # --- Security & Auth ---
  security.polkit.enable = true;
  security.sudo.wheelNeedsPassword = true;
  users.users.tau.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP0YP/FMOt54WpTqdtX3tPGH5mqLUIZ1lELICQEpf57M tau@codex"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL3gJE12NzJzJ/asmixzkL0MqVbeJ5+To1SpOUgownO7 tau@tower"
  ];

  # --- System Services ---
  services.power-profiles-daemon.enable = true;

  # --- Streaming & Remote Display (Sunshine Host & Moonlight Client) ---
  users.users.tau.linger = true;
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    openFirewall = true;
  };

  systemd.tmpfiles.rules = [
    "d /cache/rclone 0755 tau users - -"
  ];

  # --- VFS Mounts from Tower ---
  # Slate is read-mostly: all of 10_PROJECTS (active + _archive) comes off Tower.
  # VFS cache lives in disko's @cache subvol (/cache), not @home.
  systemd.user.services = let
    mkRcloneMount = remote: mount: {
      description = "Rclone VFS mount for ${remote} to ${mount}";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "default.target" ];
      path = [ "/run/wrappers" pkgs.fuse3 pkgs.fuse pkgs.coreutils ];
      serviceConfig = {
        Type = "simple";
        ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p %h/${mount}";
        ExecStart = "${pkgs.rclone}/bin/rclone mount ${remote} %h/${mount} --allow-other --allow-non-empty --cache-dir /cache/rclone --vfs-cache-mode full --vfs-cache-max-size 15G --vfs-cache-max-age 48h --dir-cache-time 30m";
        ExecStop = "/run/wrappers/bin/fusermount3 -u %h/${mount}";
        Restart = "on-failure";
        RestartSec = "10s";
      };
    };
  in {
    rclone-mount-k = mkRcloneMount "tower:K" "K";
    rclone-mount-p = mkRcloneMount "tower:P" "P";
    rclone-mount-projects = mkRcloneMount "tower:10_PROJECTS" "10_PROJECTS";
  };

  # --- Home Manager Integration ---
  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.backupFileExtension = "backup";
  home-manager.sharedModules = [
    inputs.sops-nix.homeManagerModules.sops
    inputs.my-system.homeManagerModules.default
    ../../modules/security/secrets.nix
  ];
  home-manager.users.tau = { ... }: {
    imports = [ (import ../../home/tau/default.nix) ];
    xdg.configFile."mutagen/projects/tower.yml".source = ./mutagen/tower.yml;
    xdg.configFile."niri/outputs.kdl".text = ''
      output "DSI-1" {
          scale 2.0
          transform "normal"
      }
    '';
  };

  # --- Fonts ---
  fonts.packages = with pkgs; [
    comfortaa
    mononoki
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
  ];

  system.stateVersion = "25.05";
}
