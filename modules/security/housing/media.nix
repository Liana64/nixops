# @desc: media house: fooyin and Mixxx over the music library
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    lib,
    pkgs,
    ...
  }: {
    housing.houses.media = {
      accent = "#597ef7";
      hm.config = {config, ...}: {
        imports = house.base ++ [aspects.fooyin aspects.mixxx aspects.stylix];
        dconf.enable = false;
        home.file.Music.source = config.lib.file.mkOutOfStoreSymlink "/mnt/m1/media/Music";
      };
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        pulseAudio.enable = true;
        namespacing.proc = true;
        sessionDbus.own = ["org.mpris.MediaPlayer2.fooyin"];
        landlock.rwDirs = ["/mnt/m1/media"];
        execWrappers.qtLockSweep = lib.hm.dag.entryBetween ["namespacing"] ["dirSetup"] ''
          for l in "$NIX_HOUSING_HOUSE_TMPDIR"/kdsingleapp-*.lock; do
            [ -e "$l" ] && ${pkgs.util-linux}/bin/flock -n "$l" true && rm -f "$l" "''${l%.lock}"
          done
          exec "$@"
        '';
      };
    };

    wayland.windowManager.sway.config = {
      keybindings = house.binds {x = "workspace 8:x; exec house-media fooyin";};
      assigns."8:x" = [{app_id = "org.fooyin.fooyin";}];
    };
  };
}
