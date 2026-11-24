# Native heavy workstation & creative applications
{ pkgs, ... }:

{
  imports = [
    ./gitfiend.nix
    ./orbis-reframe.nix
  ];

  home-manager.users.tau = { ... }: {
    home.packages = with pkgs; [
      freecad
      blender
      audacity
      unityhub
      kdePackages.kdenlive
    ];
  };
}
