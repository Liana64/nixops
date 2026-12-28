# @desc: Cinny Desktop (Matrix, housed in social)
{...}: {
  flake.modules.homeManager.cinny = {
    lib,
    pkgs,
    nixpkgs-unstable,
    ...
  }: {
    home.packages = [
      (pkgs.symlinkJoin {
        name = "cinny-desktop";
        paths = [nixpkgs-unstable.cinny-desktop];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = "wrapProgram $out/bin/cinny --prefix PATH : ${lib.makeBinPath [pkgs.xdg-utils]} --set NIXOS_XDG_OPEN_USE_PORTAL 1";
      })
    ];
  };
}
