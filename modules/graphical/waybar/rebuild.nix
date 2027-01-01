# @desc: waybar nix rebuild progress
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: {
    programs.waybar = {
      settings.mainBar."custom/rebuild" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-rebuild" {runtimeInputs = with pkgs; [coreutils gnused gnugrep jq];});
        return-type = "json";
        interval = 60;
        signal = 9;
        on-click = "swaymsg '[title=\"^nix-rebuild [0-9]+$\"] scratchpad show'";
      };

      style = lib.mkAfter ''
        #custom-rebuild.failed {
          color: ${colors.red};
        }
      '';
    };
  };
}
