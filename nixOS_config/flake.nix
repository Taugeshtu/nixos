{
  description = "tau's NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    imv-dir-respect = {
      url = "github:Taugeshtu/imv-dir-respect";
      flake = false;
    };
    to-day = {
      url = "github:Taugeshtu/TO-DAY";
      flake = false;
    };
    bt-ghost-note = {
      url = "github:Taugeshtu/bt_ghost_note";
      flake = false;
    };
    wlsunset = {
      url = "github:Taugeshtu/wlsunset";
      flake = false;
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    strikeface = {
      url = "github:Taugeshtu/strikeface";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    current = {
      url = "github:Taugeshtu/Current";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lsp-broker = {
      url = "github:Taugeshtu/lsp-broker";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    crunchie-apps = {
      url = "github:Taugeshtu/crunchie-apps";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ninfer = {
      url = "github:Taugeshtu/ninfer-v100";
      inputs.nixpkgs.url = "github:NixOS/nixpkgs/6774f7bc253789b113a4f39285dc0fa100abeacc";
    };
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    my-system = {
      url = "github:Taugeshtu/my_system";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, disko, ... }@inputs: {
    nixosConfigurations = {

      # Lenovo IdeaPad 5 Pro 16ACH6 — daily driver laptop
      codex = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          home-manager.nixosModules.home-manager
          ./hosts/codex/default.nix
        ];
      };

      # Microsoft Surface Go 3 — companion tablet
      slate = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          disko.nixosModules.disko
          home-manager.nixosModules.home-manager
          ./hosts/slate/default.nix
        ];
      };

      # Heavy Workstation / AI Rig (AMD EPYC / Ryzen + Radeon VII)
      tower = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          home-manager.nixosModules.home-manager
          ./hosts/tower/default.nix
        ];
      };

      # Contabo Cloud VPS — Headscale, Caddy, and web services
      orbital = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          disko.nixosModules.disko
          ./hosts/orbital/default.nix
        ];
      };

    };
  };
}
