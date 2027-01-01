# @desc: web-gemini house: Dillo
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.web-gemini = {
      accent = "#d95216";
      hm.config.imports = house.base ++ [house.sharedDrop aspects.dillo];
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        namespacing.proc = true;
        landlock = {
          connectTcpPorts = [53 80 443];
          rwDirs = [house.drop "$NIX_HOUSING_REAL_HOME/.dillo"];
        };
      };
    };
  };
}
