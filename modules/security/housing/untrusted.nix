# @desc: untrusted house: no network, shared drop only
{...}: {
  flake.modules.homeManager.housing = {house, ...}: {
    housing.houses.untrusted = {
      accent = "#dc4446";
      hm.config.imports = house.minimal ++ [house.sharedDrop];
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        landlock.rwDirs = [house.drop];
      };
    };
  };
}
