# @desc: social house: Cinny and Fluxer
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.social = {
      accent = "#eb7cff";
      hm.config = {
        imports = house.base ++ [house.portalUrls aspects.cinny aspects.fluxer];
        home.sessionVariables.XDG_SESSION_TYPE = "wayland";
      };
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        namespacing.proc = true;
        documentPortal.enable = true;
        sessionDbus.talk = ["org.freedesktop.portal.*" "org.freedesktop.Notifications" "org.kde.StatusNotifierWatcher"];
        landlock = {
          # cinny uses 44548 for webview
          connectTcpPorts = [443 44548];
          bindTcpPorts = [44548];
          deviceFiles = house.video;
          readDirs = ["/dev"];
          rwDirs = ["/dev/shm"];
        };
        execWrappers = {inherit (house) privateShm;};
      };
    };

    wayland.windowManager.sway.config.keybindings = house.binds {s = "workspace 5:s; exec house-social cinny";};
  };
}
