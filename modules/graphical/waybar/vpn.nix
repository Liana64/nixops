# @desc: waybar VPN status and toggle
{...}: {
  flake.modules.homeManager.waybar = {
    inputs,
    lib,
    pkgs,
    colors,
    osConfig,
    ...
  }: {
    programs.waybar = lib.mkIf (osConfig.machineSecrets or true) {
      settings.mainBar."custom/vpn" = {
        exec = lib.getExe (import ../../_lib/shell-app.nix pkgs "waybar-vpn" {
          runtimeInputs = with pkgs; [curl jq systemd];
          runtimeEnv.SOCKS = with inputs.self.network.vpn; "${hosts.socks}:${toString socksPort}";
        });
        return-type = "json";
        interval = 3;
        signal = 13;
        on-click = "systemctl start vpn-toggle.service";
      };

      style = lib.mkAfter ''
        #custom-vpn.untrusted {
          background: @alert;
        }

        #custom-vpn.ephemeral-down {
          background: ${colors.orange};
          color: ${colors.darker};
        }

        #custom-vpn.ephemeral {
          background: ${colors.emerald};
          color: ${colors.darker};
        }

        #custom-vpn.connected {
          background: ${colors.green};
          color: ${colors.darker};
        }
      '';
    };
  };
}
