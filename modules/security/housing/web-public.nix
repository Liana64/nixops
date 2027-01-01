# @desc: web-public house: Firefox and Zoom
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    lib,
    ...
  }: {
    housing.houses.web-public = {
      accent = "#cb2b83";
      hm.config = {
        imports = house.base ++ [house.sharedDrop aspects.firefox aspects.zoom];
        firefox.role = "public";
      };
      exportDesktopEntries = true;
      capabilities = lib.recursiveUpdate house.webCapabilities {
        sessionDbus.talk = ["org.freedesktop.Notifications"];
        landlock.deviceFiles = house.video;
      };
    };

    wayland.windowManager.sway.config.keybindings = house.binds {z = "exec house-web-public zoom-web";};
  };
}
