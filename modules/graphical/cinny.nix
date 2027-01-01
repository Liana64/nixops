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
        paths = [
          (nixpkgs-unstable.cinny-desktop.overrideAttrs (old: {
            postPatch =
              old.postPatch
              + ''
                substituteInPlace src/lib.rs --replace-fail '.title("Cinny")' '.title("Cinny").decorations(false)'
              '';
          }))
        ];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = "wrapProgram $out/bin/cinny --prefix PATH : ${lib.makeBinPath [pkgs.xdg-utils]} --set NIXOS_XDG_OPEN_USE_PORTAL 1";
      })
    ];
  };
}
