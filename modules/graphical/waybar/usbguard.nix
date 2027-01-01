# @desc: waybar blocked USB devices, allow or reject
{...}: {
  flake.modules.homeManager.waybar = {
    lib,
    pkgs,
    colors,
    ...
  }: let
    script = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-usbguard" {runtimeInputs = with pkgs; [usbguard dbus coreutils gnugrep];});
  in {
    programs.waybar = {
      # Credit: KyleOndy
      settings.mainBar."custom/usbguard" = {
        format = "󰕓{text}";
        exec = script;
        return-type = "json";
        on-click = "${script} allow";
        on-click-right = "${script} reject";
      };

      style = lib.mkAfter ''
        #custom-usbguard.blocked {
          background: ${colors.orange};
          color: ${colors.darker};
        }
      '';
    };
  };
}
