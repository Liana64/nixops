# @desc: waybar syncthing status
{...}: {
  flake.modules.homeManager.waybar = {
    config,
    lib,
    pkgs,
    colors,
    osConfig,
    hardening,
    ...
  }: {
    programs.waybar = lib.mkIf (osConfig.machineSecrets or true) {
      settings.mainBar."custom/syncthing" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-syncthing" {
          runtimeInputs = with pkgs; [coreutils curl jq gnused procps];
          runtimeEnv.SYNCTHING_ADDR = config.services.syncthing.guiAddress;
        });
        restart-interval = 5;
        return-type = "json";
        on-click = hardening.spawn "xdg-open http://${config.services.syncthing.guiAddress}/";
      };

      style = lib.mkAfter ''
        #custom-syncthing.disconnected {
          background: @alert;
        }

        #custom-syncthing.error {
          background: ${colors.orange};
          color: ${colors.darker};
        }

        #custom-syncthing.syncing {
          background: ${colors.tan};
          color: ${colors.darker};
        }
      '';
    };
  };
}
