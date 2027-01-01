# @desc: waybar agent harness status
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: let
    status = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-harness-status" {runtimeInputs = with pkgs; [jq inotify-tools coreutils gnused procps sway];});
  in {
    programs.waybar = {
      settings.mainBar."custom/harness-status" = {
        exec = status;
        restart-interval = 5;
        return-type = "json";
        format = "{}";
        on-click = "${status} focus";
        on-click-right = "${status} clear";
      };

      style = lib.mkAfter ''
        #custom-harness-status.running {
          color: ${colors.comment};
        }
      '';
    };
  };
}
