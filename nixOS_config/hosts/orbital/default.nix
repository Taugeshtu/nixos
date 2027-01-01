{ config, pkgs, lib, inputs, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disko.nix
    ../../modules/core/base.nix
  ];

  networking.hostName = "orbital";

  # --- Static Networking (Contabo Cloud VPS) ---
  networking.networkmanager.enable = lib.mkForce false;
  networking.usePredictableInterfaceNames = false;
  networking.useDHCP = false;
  networking.interfaces.eth0 = {
    ipv4.addresses = [
      {
        address = "13.140.157.81";
        prefixLength = 18;
      }
    ];
    ipv6.addresses = [
      {
        address = "2a02:c207:2367:738::1";
        prefixLength = 64;
      }
    ];
  };
  networking.defaultGateway = {
    address = "13.140.128.1";
    interface = "eth0";
  };
  networking.defaultGateway6 = {
    address = "fe80::1";
    interface = "eth0";
  };
  networking.nameservers = [ "1.1.1.1" "1.0.0.1" "2606:4700:4700::1111" ];

  # --- Bootloader for BIOS boot on GPT ---
  boot.loader.grub = {
    enable = true;
    efiSupport = false;
  };

  system.stateVersion = "25.05";

  # --- Firewall ---
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [ 22 80 443 18080 37888 ];
    allowedUDPPorts = [ 3478 41641 ];
  };

  # --- OpenSSH Daemon ---
  services.openssh = {
    enable = true;
    openFirewall = true; # Open port 22 on WAN
    settings = {
      PermitRootLogin = "no"; # Root login completely disabled
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # --- Users & Access ---
  security.sudo.wheelNeedsPassword = true;

  users.users.tau = {
    isNormalUser = true;
    uid = 1000;
    extraGroups = [ "wheel" "podman" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP0YP/FMOt54WpTqdtX3tPGH5mqLUIZ1lELICQEpf57M tau@codex"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL3gJE12NzJzJ/asmixzkL0MqVbeJ5+To1SpOUgownO7 tau@tower"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKEQ7fhPpYcsefn3G/ohpEzQH9Vg+nepD8nB6g4i3uBZ tau@slate"
      ''restrict,port-forwarding,permitopen="127.0.0.1:3333",command="/bin/false" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKo9va0kmcOGDZWN9wQdRvFVr4f2cOGONvi7gsC7wwyz brog-tunnel@tower''
    ];
  };

  # --- Container Runtime (Podman) ---
  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };
  # Allow non-root podman containers to bind directly to ports 80 and 443
  boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 80;

  systemd.tmpfiles.rules = [
    "d /srv/tau.games 0755 tau users -"
    "d /cache/monero 0750 monero monero -"
    "h /cache/monero - - - - +C"
    "d /cache/p2pool 0750 p2pool p2pool -"
  ];

  virtualisation.oci-containers = {
    backend = "podman";
    containers.tau-website = {
      image = "docker.io/library/caddy:alpine";
      ports = [ "127.0.0.1:8080:80" ];
      volumes = [ "/srv/tau.games:/usr/share/caddy:ro" ];
    };
  };

  # --- Native Caddy Reverse Proxy ---
  services.caddy = {
    enable = true;
    virtualHosts = {
      "tau.games" = {
        extraConfig = ''
          reverse_proxy 127.0.0.1:8080
        '';
      };
      "www.tau.games" = {
        extraConfig = ''
          redir https://tau.games{uri} permanent
        '';
      };
      "orbital.tau.games" = {
        extraConfig = ''
          reverse_proxy 127.0.0.1:8085 {
            flush_interval -1
          }
        '';
      };
      "brog.tau.games" = {
        extraConfig = ''
          reverse_proxy 127.0.0.1:3000 {
            flush_interval -1
          }
        '';
      };
    };
  };

  # --- Native Headscale Control Plane ---
  services.headscale = {
    enable = true;
    address = "127.0.0.1";
    port = 8085;
    settings = {
      server_url = "https://orbital.tau.games";
      dns = {
        magic_dns = true;
        base_domain = "mesh.internal";
        nameservers.global = [ "1.1.1.1" "1.0.0.1" ];
      };
      derp.server = {
        enabled = true;
        region_id = 999;
        region_code = "orbital";
        region_name = "Orbital Embedded DERP";
        stun_listen_addr = "0.0.0.0:3478";
      };
    };
  };

  # --- Tailscale Node Daemon ---
  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  # --- Monero Pruned Node (P2P on WAN, RPC/ZMQ on localhost only) ---
  services.monero = {
    enable = true;
    dataDir = "/cache/monero";
    prune = true;
    limits = {
      upload = 512;
      download = 2048;
      threads = 2;
    };
    rpc = {
      address = "127.0.0.1";
      port = 18081;
    };
    extraConfig = ''
      zmq-pub=tcp://127.0.0.1:18083
      in-peers=16
      out-peers=12
      no-igd=1
      disable-dns-checkpoints=1
      enable-dns-blocklist=1
    '';
  };
  systemd.services.monero = {
    unitConfig.RequiresMountsFor = "/cache";
    serviceConfig = {
      CPUQuota = "150%";
      IOWeight = 50;
    };
  };

  # --- P2Pool Mini (P2P on WAN 37888, Stratum on localhost 3333 only) ---
  users.users.p2pool = { isSystemUser = true; group = "p2pool"; };
  users.groups.p2pool = { };
  systemd.services.p2pool = {
    description = "P2Pool Mini (Monero decentralized pool)";
    after = [ "network.target" "monero.service" ];
    wants = [ "monero.service" ];
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = "/cache";
    serviceConfig = {
      User = "p2pool";
      Group = "p2pool";
      WorkingDirectory = "/cache/p2pool";
      ReadWritePaths = [ "/cache/p2pool" ];
      ExecStart = lib.concatStringsSep " " [
        "${lib.getExe pkgs.p2pool}"
        "--mini --light-mode --no-igd --no-stratum-http --no-log-file --no-color"
        "--host 127.0.0.1 --rpc-port 18081 --zmq-port 18083"
        "--p2p 0.0.0.0:37888 --stratum 127.0.0.1:3333"
        "--in-peers 16 --out-peers 10 --data-dir /cache/p2pool"
        "--wallet 46i92zokf8uTZfB8aCAGiRJM4Qm8cqNZp9nG4xCbYgvaPixKLYARPTKQmenVysn4m1MSYk14MFA2HZUmVks7p4eWTRTyKsm"
      ];
      Restart = "always";
      RestartSec = "10s";
      CPUQuota = "100%";
      IOWeight = 50;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      PrivateUsers = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      CapabilityBoundingSet = "";
      RestrictNamespaces = true;
      RestrictAddressFamilies = [ "AF_INET" "AF_INET6" ];
      SystemCallFilter = "@system-service";
    };
  };

  # --- Server Memory & Hygiene ---
  services.qemuGuest.enable = true;
  zramSwap.enable = true;
  boot.tmp.cleanOnBoot = true;
}
