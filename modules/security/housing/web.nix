# @desc: web house: everyday browsing
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    lib,
    ...
  }: {
    housing.houses.web = {
      accent = "#d87a16";
      hm.config = {
        imports = house.base ++ [house.sharedDrop aspects.chromium aspects.firefox];
        firefox.portalFilePicker = true;
      };
      exportDesktopEntries = true;
      capabilities = lib.recursiveUpdate house.webCapabilities {
        documentPortal.enable = true;
        landlock.connectTcpPorts =
          house.webCapabilities.landlock.connectTcpPorts
          ++ [
            (lib.toInt (lib.last (lib.splitString ":" config.services.syncthing.guiAddress)))
            config.d2.watchPort
          ];
        landlock.deviceFiles = house.hidraw "yubikey" ++ house.video;
      };
    };

    wayland.windowManager.sway.config.keybindings = house.binds {w = "exec house-web firefox";};
  };
}
