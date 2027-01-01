# @desc: passwords house: Bitwarden
{...}: {
  flake.modules.homeManager.housing = {
    house,
    lib,
    pkgs,
    ...
  }: {
    housing.houses.passwords = {
      accent = "#a0522d";
      hm.config = {
        imports = house.base;
        home.packages = [
          (pkgs.symlinkJoin {
            name = "bitwarden-desktop";
            paths = [pkgs.bitwarden-desktop];
            nativeBuildInputs = [pkgs.makeWrapper];
            postBuild = "wrapProgram $out/bin/bitwarden --prefix LD_LIBRARY_PATH : ${lib.getLib (import ../../_lib/udev-chase.nix pkgs)}/lib";
          })
        ];
        home.sessionVariables.NIXOS_OZONE_WL = "1";
      };
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        namespacing.proc = true;
        landlock = {
          connectTcpPorts = [443];
          deviceFiles = house.hidraw "yubikey";
        };
      };
    };
  };
}
