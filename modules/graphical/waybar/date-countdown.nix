# @desc: waybar date countdown
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: {
    programs.waybar = {
      settings.mainBar."custom/countdown" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-countdown" {runtimeInputs = with pkgs; [jq coreutils];});
        return-type = "json";
        interval = 900;
        signal = 10;
        format = "{}";
      };

      style = lib.mkAfter ''
        #custom-countdown.today {
          color: ${colors.green};
        }

        #custom-countdown.past {
          color: ${colors.comment};
        }
      '';
    };
  };
}
