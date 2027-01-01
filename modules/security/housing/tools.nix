# @desc: tools house: Vial, Supercell Wx and y2dl
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.tools = {
      accent = "#7d8597";
      hm.config.imports = house.base ++ [aspects.keyboard aspects.supercellWx aspects.y2dl];
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        namespacing.proc = true;
        landlock = {
          connectTcpPorts = [80 443];
          deviceFiles = house.hidraw "vial";
          rwDirs = ["/dev/shm" "/mnt/m1/media/Videos"];
        };
        execWrappers = {inherit (house) privateShm;};
      };
    };
  };
}
