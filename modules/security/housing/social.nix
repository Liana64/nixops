# @desc: social house: Cinny, Fluxer, Halloy, iamb, Signal and Vesktop
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.housing.houses.social) runner;
  in {
    housing.houses.social = {
      accent = "#eb7cff";
      hm.config = {
        imports =
          house.base
          ++ [
            house.portalUrls
            house.portalPdf
            house.sharedDrop
            aspects.cinny
            aspects.fluxer
            aspects.halloy
            aspects.iamb
            aspects.signal
            aspects.vesktop
          ];
        xdg.mimeApps.defaultApplications."x-scheme-handler/discord" = lib.mkForce "vesktop.desktop";
        home.sessionVariables = {
          NIXOS_OZONE_WL = "1";
          XDG_SESSION_TYPE = "wayland";
        };
      };
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        namespacing.proc = true;
        documentPortal.enable = true;
        sessionDbus.talk = ["org.freedesktop.portal.*" "org.freedesktop.Notifications" "org.freedesktop.secrets" "org.kde.StatusNotifierWatcher"];
        sessionDbus.own = ["org.freedesktop.StatusNotifierItem-2-1"];
        landlock = {
          # discord voice gateways (cloudflare https), halloy irc (6697), cinny webview (44548)
          connectTcpPorts = [443 2053 2083 2087 2096 6697 8443 44548];
          bindTcpPorts = [44548];
          deviceFiles = house.video;
          readDirs = ["/dev"];
          rwDirs = [house.drop "/dev/shm"];
        };
        execWrappers = {inherit (house) privateShm;};
      };
    };

    wayland.windowManager.sway.config = {
      keybindings = house.binds {
        s = "workspace 5:s; exec house-social cinny";
        i = "workspace 5:s; exec kitty --class house-social --title iamb house-social iamb";
        v = "workspace 5:s; exec house-social vesktop";
      };
      assigns."5:s" = [
        {app_id = "org.squidowl.halloy";}
        {app_id = "signal";}
        {app_id = "vesktop";}
        {
          app_id = "house-social";
          title = "^iamb";
        }
      ];
    };

    xdg.dataFile."applications/iamb.house-social.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=iamb [social]
      GenericName=Matrix Client [social]
      Icon=iamb
      Categories=Network;InstantMessaging;Chat;
      Exec=${lib.getExe pkgs.kitty} --class house-social --title iamb ${runner}/bin/house-social iamb
    '';
  };
}
