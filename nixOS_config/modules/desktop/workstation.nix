# Native heavy workstation & creative applications
{ pkgs, ... }:

{
  imports = [
    ./gitfiend.nix
    ./orbis-reframe.nix
  ];

  # Workaround for GCC 16 IPA-CP miscompilation of OCCT 7.9.x (GCC PR 127917, NixOS/nixpkgs#574647)
  nixpkgs.overlays = [
    (final: prev: {
      opencascade-occt = prev.opencascade-occt.overrideAttrs (old: {
        env = (old.env or {}) // {
          NIX_CFLAGS_COMPILE = "${old.env.NIX_CFLAGS_COMPILE or ""} -fno-ipa-cp-clone";
        };
      });
    })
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
