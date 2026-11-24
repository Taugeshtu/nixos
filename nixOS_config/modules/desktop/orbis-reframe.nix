# orbis-reframe 360 video editor
{ pkgs, ... }:

let
  orbis-reframe = pkgs.appimageTools.wrapType2 rec {
    pname = "orbis-reframe";
    version = "0.10.1";
    src = pkgs.fetchurl {
      url = "https://github.com/Schabo/orbis-reframe/releases/download/v${version}/orbis-reframe-${version}-x86_64.AppImage";
      hash = "sha256-zX3fKuVPqIrHabPFUxu/v0E9xeF/c43suimB8XlAbdw=";
    };
    extraInstallCommands =
      let
        appimageContents = pkgs.appimageTools.extract { inherit pname version src; };
      in
      ''
        install -m 444 -D ${appimageContents}/orbis-reframe.desktop $out/share/applications/orbis-reframe.desktop
        install -m 444 -D ${appimageContents}/orbis-reframe.svg $out/share/icons/hicolor/scalable/apps/orbis-reframe.svg
        install -m 444 -D ${appimageContents}/usr/share/mime/packages/orbis-reframe.xml $out/share/mime/packages/orbis-reframe.xml
      '';
  };
in
{
  home-manager.users.tau = { ... }: {
    home.packages = [ orbis-reframe ];
  };
}
