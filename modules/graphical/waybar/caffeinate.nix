# @desc: waybar caffeinate indicator and toggle
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: {
    programs.waybar = {
      settings.mainBar."custom/caffeine" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-caffeine" {});
        return-type = "json";
        interval = "once";
        signal = 8;
        on-click = lib.getExe (import ../../_lib/shell-app.nix pkgs "caffeinate-toggle" {});
      };

      style = lib.mkAfter ''
        #status #custom-caffeine.active {
          background: ${colors.yellow};
          color: ${colors.darker};
        }
      '';
    };
  };
}
