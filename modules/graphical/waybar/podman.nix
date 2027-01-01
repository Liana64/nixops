# @desc: waybar running podman containers, click stops them
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: let
    podman = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-podman" {runtimeInputs = with pkgs; [curl jq inotify-tools coreutils];});
  in {
    programs.waybar = {
      settings.mainBar."custom/podman" = {
        exec = podman;
        restart-interval = 5;
        return-type = "json";
        format = "{}";
        on-click = "${podman} stop";
      };

      style = lib.mkAfter ''
        #custom-podman.stopping {
          color: ${colors.comment};
        }
      '';
    };
  };
}
