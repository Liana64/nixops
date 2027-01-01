# @desc: waybar airplane mode indicator
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: {
    programs.waybar = {
      settings.mainBar."custom/airplane" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-airplane" {});
        return-type = "json";
        interval = "once";
        signal = 12;
        format = "{}";
      };

      style = lib.mkAfter ''
        #custom-airplane.active {
          background: ${colors.orange};
          color: ${colors.darker};
        }
      '';
    };
  };
}
