# @desc: waybar reboot-needed indicator
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: {
    programs.waybar = {
      settings.mainBar."custom/reboot" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-reboot" {runtimeInputs = with pkgs; [coreutils gnused gnugrep jq systemd];});
        return-type = "json";
        interval = 30;
        signal = 14;
      };

      style = lib.mkAfter ''
        #custom-reboot.needed {
          color: ${colors.yellow};
        }
      '';
    };
  };
}
