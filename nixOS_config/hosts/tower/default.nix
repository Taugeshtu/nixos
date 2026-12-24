{ config, pkgs, lib, inputs, ... }:

{
  imports = [
    ./hardware.nix
    ./unlock.nix
    ./kiosk.nix
    ./model-serving.nix
    ../../modules/core/base.nix
    ../../modules/core/mesh.nix
    ../../modules/core/users.nix
    ../../modules/keyd.nix
    ../../modules/desktop/base.nix
    ../../modules/desktop/theme.nix
    ../../modules/desktop/future.nix
    ../../modules/desktop/lock.nix
    ../../modules/desktop/workstation.nix
    ../../modules/desktop/gaming.nix
    ../../modules/flatpaks/base.nix
    ../../modules/flatpaks/everyday.nix
    ../../modules/flatpaks/communications.nix
    ../../modules/flatpaks/workstation.nix
    ../../modules/flatpaks/waterfox.nix
    ../../modules/flatpaks/chrome.nix
  ];

  networking.hostName = "tower";

  # --- Kernel & Console Rotation ---
  boot.kernelPackages = pkgs.linuxPackages_zen;
  boot.blacklistedKernelModules = [ "pcspkr" ];
  # Rotate framebuffer console 270 deg / 90 counter-clockwise
  boot.kernelParams = [
    "fbcon=rotate:3"
    "transparent_hugepage=always"
  ];

  # --- Memory & Swap ---
  zramSwap.enable = false;

  # --- Bootloader ---
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 5;
  boot.loader.efi.canTouchEfiVariables = true;

  # --- Bluetooth ---
  hardware.bluetooth.enable = true;
  services.blueman.enable = true;

  # --- Audio ---
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # --- Security & Auth ---
  security.polkit.enable = true;
  security.sudo.wheelNeedsPassword = true;
  users.users.tau.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP0YP/FMOt54WpTqdtX3tPGH5mqLUIZ1lELICQEpf57M tau@codex"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKEQ7fhPpYcsefn3G/ohpEzQH9Vg+nepD8nB6g4i3uBZ tau@slate"
  ];
  networking.firewall.allowedTCPPorts = [ 22 ];

  # Auto-prompt for vault unlock on interactive SSH login if locked
  environment.interactiveShellInit = ''
    if [ "$USER" = "tau" ] && [ -n "$SSH_CONNECTION" ] && ! ${pkgs.util-linux}/bin/mountpoint -q /home/tau; then
      echo "=== Tower Vault is locked ==="
      unlock-vault
    fi
  '';

  # --- System Services ---
  services.power-profiles-daemon.enable = true;
  systemd.services.nix-daemon.environment.TMPDIR = "/cache/tmp";

  # --- Local SearXNG for Brog / Bondage ---
  services.searx = {
    enable = true;
    settings = {
      server = {
        bind_address = "127.0.0.1";
        port = 8888;
        secret_key = "tower-local-searxng-secret-key";
        limiter = false;
      };
      search = {
        formats = [ "html" "json" ];
      };
    };
  };

  # --- Streaming & Remote Display (Sunshine Host) ---
  users.users.tau.linger = true;
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    openFirewall = true;
  };
  systemd.user.services.sunshine.environment.RADV_DEBUG = "novideo";

  # --- Hardware: Supermicro Fan Baseline ---
  boot.kernelModules = [ "ipmi_devintf" "ipmi_si" ];
  environment.systemPackages = [
    pkgs.ipmitool
    pkgs.llama-cpp-vulkan
    pkgs.python3Packages.huggingface-hub
  ];

  # --- AI Inference: Pin llama.cpp to master b13698 (Hy4.1-flash + MoE mmap prefetch skip + Muse parser fix + DFlash-2) ---
  nixpkgs.overlays = [
    (final: prev: {
      llama-cpp-vulkan = prev.llama-cpp-vulkan.overrideAttrs (old:
        let
          src = fetchTarball {
            url = "https://github.com/ggml-org/llama.cpp/archive/38eff1303a14f3a2e8fd0f8a3258622b5d633299.tar.gz";
            sha256 = "sha256-o+WRVcfGjn098jG3sGlMovdhJdHw5HSEGfpdh7voA9E=";
          };
          shadercArchives = prev.lib.mapAttrs (_: s: prev.fetchurl s) (
            prev.lib.importJSON "${src}/ggml/src/ggml-vulkan/cmake/shaderc/sources.json"
          );
          shadercSources = prev.runCommand "ggml-vulkan-shaderc-sources" { } ''
            unpack() { mkdir -p "$2"; tar -xzf "$1" --strip-components=1 -C "$2"; }
            unpack ${shadercArchives.shaderc} "$out"
            unpack ${shadercArchives.glslang} "$out/third_party/glslang"
            unpack ${shadercArchives.spirv-tools} "$out/third_party/spirv-tools"
            unpack ${shadercArchives.spirv-headers} "$out/third_party/spirv-headers"
          '';
        in {
          version = "b13698";
          inherit src;
          nativeBuildInputs = (prev.lib.filter (
            p: !(prev.lib.hasInfix "node" (p.name or "")) && !(prev.lib.hasInfix "npm" (p.name or ""))
          ) (old.nativeBuildInputs or [])) ++ [ prev.python3 ];
          cmakeFlags = (old.cmakeFlags or []) ++ [
            "-DLLAMA_SERVER_BUILD_FRONTEND=OFF"
            "-DLLAMA_BUILD_NUMBER=13698"
            "-DGGML_VULKAN_SHADERC_SOURCE_DIR=${shadercSources}"
          ];
          preConfigure = "";
          npmDeps = null;
          doCheck = false;
        });
    })
  ];
  systemd.services.supermicro-fan-control = {
    description = "Dynamic Dual-Zone Fan Control (CPU Zone 1, GPU Zone 0)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" "nvidia-persistenced.service" ];
    path = [ pkgs.ipmitool config.hardware.nvidia.package.bin pkgs.coreutils ];
    serviceConfig = {
      Type = "simple";
      Restart = "always";
      RestartSec = "5s";
      ExecStart = pkgs.writeShellScript "supermicro-fan-control" ''
        for fan in FAN1 FAN2 FAN3 FAN4 FAN5 FANA FANB; do
          ${pkgs.ipmitool}/bin/ipmitool sensor thresh "$fan" lower 0 0 0 || true
        done
        ${pkgs.ipmitool}/bin/ipmitool raw 0x30 0x45 0x01 0x01 || true
        sleep 2

        cleanup() {
          ${pkgs.ipmitool}/bin/ipmitool raw 0x30 0x45 0x01 0x00 || true
          exit 0
        }
        trap cleanup SIGTERM SIGINT EXIT

        last_c=-1; last_g=-1
        while true; do
          c_temp=40
          for d in /sys/class/hwmon/hwmon*; do
            if [ -f "$d/name" ] && [ "$(< "$d/name")" = "k10temp" ] && [ -f "$d/temp1_input" ]; then
              c_temp=$(( $(< "$d/temp1_input") / 1000 )); break
            fi
          done

          r_temp=40
          for f in /sys/bus/pci/devices/0000:c3:00.0/hwmon/hwmon*/temp1_input; do
            if [ -f "$f" ]; then r_temp=$(( $(< "$f") / 1000 )); break; fi
          done
          v_temp=$(${config.hardware.nvidia.package.bin}/bin/nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>/dev/null || echo 40)
          g_temp=$(( v_temp > r_temp ? v_temp : r_temp ))

          # Zone 1 (CPU): 50C->25%, 75C->100% (knee at 50C ignores transient boost spikes)
          if [ "$c_temp" -le 50 ]; then c_pwm=25; elif [ "$c_temp" -ge 75 ]; then c_pwm=100
          else c_pwm=$(( 25 + (c_temp - 50) * 75 / 25 )); fi

          # Zone 0 (GPUs): 50C->25%, 80C->100% (knee at 50C ignores warm idle)
          if [ "$g_temp" -le 50 ]; then g_pwm=25; elif [ "$g_temp" -ge 80 ]; then g_pwm=100
          else g_pwm=$(( 25 + (g_temp - 50) * 75 / 30 )); fi

          # Re-apply and log only when PWM duty cycle actually changes
          if [ "$c_pwm" != "$last_c" ]; then
            echo "[$(date +'%T')] CPU: $c_temp C -> Zone 1: $c_pwm%"
            ${pkgs.ipmitool}/bin/ipmitool raw 0x30 0x70 0x66 0x01 0x01 $(printf "0x%02x" "$c_pwm") >/dev/null 2>&1 || true
            last_c=$c_pwm
          fi
          if [ "$g_pwm" != "$last_g" ]; then
            echo "[$(date +'%T')] GPU: $g_temp C (V100: $v_temp C, VII: $r_temp C) -> Zone 0: $g_pwm%"
            ${pkgs.ipmitool}/bin/ipmitool raw 0x30 0x70 0x66 0x01 0x00 $(printf "0x%02x" "$g_pwm") >/dev/null 2>&1 || true
            last_g=$g_pwm
          fi

          sleep 4
        done
      '';
    };
  };

  # --- Reverse SSH Tunnel for Brog to Orbital ---
  systemd.services.brog-tunnel = {
    description = "Reverse SSH Tunnel for Brog to Orbital";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    unitConfig = {
      ConditionPathExists = "/home/tau/.ssh/id_ed25519_tunnel";
    };
    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "always";
      RestartSec = "10s";
      ExecStart = "${pkgs.openssh}/bin/ssh -N -T " + lib.escapeShellArgs [
        "-o" "ServerAliveInterval=30"
        "-o" "ServerAliveCountMax=3"
        "-o" "ExitOnForwardFailure=yes"
        "-o" "StrictHostKeyChecking=accept-new"
        "-i" "/home/tau/.ssh/id_ed25519_tunnel"
        "-R" "127.0.0.1:3000:127.0.0.1:3000"
        "tau@13.140.157.81"
      ];
    };
  };

  # --- Exo Memories Grabber ---
  systemd.services.exo-memories-grabber = {
    description = "Gather aged agy chats from Tower and Codex into Brog _archive/source-*";
    enable = true;
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.openssh ];
    environment = {
      SSH_AUTH_SOCK = "/run/user/1000/gcr/ssh";
    };
    serviceConfig = {
      Type = "oneshot";
      User = "tau";
      Group = "users";
      ExecStart = "${pkgs.python3}/bin/python3 /home/tau/10_PROJECTS/Brog/scripts/exo_memories_grabber.py --run";
    };
  };

  systemd.timers.exo-memories-grabber = {
    description = "Run exo_memories_grabber every 7 hours";
    enable = true;
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "15m";
      OnUnitActiveSec = "7h";
      Persistent = true;
    };
  };

  # Kiosk greeter config is in ./kiosk.nix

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
    xdg.configFile."niri/outputs.kdl".text = ''
      output "HEADLESS-1" {
          mode "1920x1080@60"
          scale 1.0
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
