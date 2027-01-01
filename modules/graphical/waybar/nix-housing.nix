# @desc: waybar pending house files, promote or dismiss
{...}: {
  flake.modules.homeManager.waybar = {
    config,
    lib,
    pkgs,
    colors,
    hardening,
    ...
  }: let
    inherit (import ../../_lib/house-intake.nix {inherit pkgs lib hardening config;}) houses intake;
    housing = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-nix-housing" {runtimeInputs = with pkgs; [intake jq inotify-tools coreutils gnused systemd];});
    args = lib.escapeShellArgs houses;
  in {
    programs.waybar = lib.mkIf (houses != []) {
      settings.mainBar."custom/nix-housing" = {
        exec = "${housing} watch ${args}";
        restart-interval = 5;
        return-type = "json";
        format = "{}";
        on-click = "${housing} promote ${args}";
        on-click-right = "${housing} dismiss ${args}";
      };

      style = lib.mkAfter ''
        #custom-nix-housing.failed {
          color: ${colors.red};
        }
      '';
    };
  };
}
