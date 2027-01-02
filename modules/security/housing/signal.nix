# @desc: signal house: Signal Desktop
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.signal = {
      accent = "#3a76f0";
      hm.config = {
        imports =
          house.base
          ++ [
            house.portalUrls
            house.portalPdf
            house.sharedDrop
            aspects.signal
          ];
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
        sessionDbus.talk = ["org.freedesktop.portal.*" "org.freedesktop.Notifications" "org.kde.StatusNotifierWatcher"];
        sessionDbus.own = ["org.freedesktop.StatusNotifierItem-2-1"];
        landlock = {
          connectTcpPorts = [443];
          deviceFiles = house.video;
          readDirs = ["/dev"];
          rwDirs = [house.drop "/dev/shm"];
        };
        execWrappers = {inherit (house) privateShm;};
      };
    };

    wayland.windowManager.sway.config.assigns."5:s" = [{app_id = "signal";}];
  };
}
