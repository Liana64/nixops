# @desc: remote house: Remmina
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.remote = {
      accent = "#2db7f5";
      hm.config.imports = house.base ++ [aspects.remmina];
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        namespacing.proc = true;
        sessionDbus.own = ["org.remmina.Remmina"];
        landlock.connectTcpPorts = [3389 5900];
      };
    };
  };
}
