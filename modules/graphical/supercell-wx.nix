# @desc: Supercell Wx weather radar (housed in tools)
{...}: {
  flake.modules.homeManager.supercellWx = {
    pkgs,
    nixpkgs-unstable,
    ...
  }: let
    inherit (nixpkgs-unstable) supercell-wx qt6;
  in {
    home.packages = [
      # nixpkgs pins QT_QPA_PLATFORM=xcb; houses are Wayland-only
      (pkgs.symlinkJoin {
        name = "supercell-wx";
        paths = [supercell-wx];
        nativeBuildInputs = [qt6.wrapQtAppsHook];
        inherit (supercell-wx) buildInputs;
        postBuild = ''
          rm $out/bin/supercell-wx
          makeQtWrapper ${supercell-wx}/bin/.supercell-wx-wrapped $out/bin/supercell-wx \
            --set QT_QPA_PLATFORM wayland --set QT_QPA_PLATFORMTHEME xdgdesktopportal
        '';
      })
    ];
  };
}
