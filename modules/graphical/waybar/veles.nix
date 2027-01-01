# @desc: waybar staged veles patches, accept or deny
{...}: {
  flake.modules.homeManager.waybar = {
    config,
    lib,
    pkgs,
    colors,
    hardening,
    ...
  }: let
    inherit (import ../../_lib/house-intake.nix {inherit pkgs lib hardening config;}) houses;
    veles = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-veles" {runtimeInputs = with pkgs; [(import ../../_lib/veles.nix pkgs) git jq inotify-tools coreutils gnused systemd];});
  in {
    programs.waybar = lib.mkIf (houses != []) {
      settings.mainBar."custom/veles" = {
        exec = "${veles} watch";
        restart-interval = 5;
        return-type = "json";
        format = "{}";
        on-click = "${veles} accept";
        on-click-right = "${veles} deny";
      };

      style = lib.mkAfter ''
        #custom-veles.failed {
          color: ${colors.red};
        }
      '';
    };
  };
}
