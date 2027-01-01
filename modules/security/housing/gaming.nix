# @desc: gaming house: Moonlight
{...}: {
  flake.modules.homeManager.housing = {
    house,
    pkgs,
    ...
  }: {
    housing.houses.gaming = {
      accent = "#36cfc9";
      hm.config = {
        imports = house.base;
        home.packages = [pkgs.moonlight-qt];
        home.sessionVariables.SDL_JOYSTICK_DISABLE_UDEV = "1";
      };
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        namespacing.proc = true;
        # GameStream control plane; video, audio, input and mDNS are UDP, which landlock does not govern
        landlock = {
          connectTcpPorts = [47984 47989 48010];
          deviceDirs = ["/dev/input"];
        };
      };
    };
  };
}
