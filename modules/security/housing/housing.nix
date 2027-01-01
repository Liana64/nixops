# @desc: nix-housing sandbox domains: host integration (one file per house alongside)
{...}: {
  flake.modules.homeManager.housing = {
    inputs,
    config,
    lib,
    pkgs,
    colors,
    hardening,
    flakePath,
    house,
    ...
  }: let
    inherit (house) intake;
    mix = import ../../_lib/mix.nix lib;

    houses = lib.filterAttrs (_: h: h.enable) config.housing.houses;
    focused = config.wayland.windowManager.sway.config.colors.focused;
    swaymsg = lib.getExe' config.wayland.windowManager.sway.package "swaymsg";
    client = c: "${c.border} ${c.background} ${c.text} ${c.indicator} ${c.childBorder}";
    tint = accent: let t = mix colors.gray accent 20; in "${t} ${t} ${focused.text} ${t} ${t}";
    tints =
      lib.mapAttrs' (name: h: lib.nameValuePair "house-${name}" (tint h.accent)) houses
      // {"" = client focused;};
    houseTint = pkgs.writeShellScript "house-tint" ''
      ${swaymsg} -t subscribe -m '["window"]' \
        | ${lib.getExe pkgs.jq} --unbuffered -r --argjson tints ${lib.escapeShellArg (builtins.toJSON tints)} \
            'select(.change == "focus") | $tints[.container.sandbox_app_id // .container.app_id // ""] // $tints[""]' \
        | while read -r colors; do ${swaymsg} -q "client.focused $colors"; done
    '';
  in {
    imports = [inputs.nix-housing.homeManagerModules.default];

    options.housing.houses = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options.accent = lib.mkOption {
          type = lib.types.str;
          description = "Titlebar tint while focused.";
        };
      });
    };

    config = {
      housing.enable = true;
      housing.shellPromptPrefix = false;

      systemd.user.services."house-promote@" = {
        Unit.Description = "Copy pending %i house files into the host";
        Service = intake.service {mode = "promote";};
      };

      systemd.user.services."house-dismiss@" = {
        Unit.Description = "Mark pending %i house files as seen";
        Service = intake.service {mode = "dismiss";};
      };

      systemd.user.services.veles-accept = {
        Unit.Description = "Apply staged veles patches into their init repos";
        Service =
          hardening.airgapped
          // {
            Type = "oneshot";
            ExecStart = "${lib.getExe (import ../../_lib/veles.nix pkgs)} accept";
            Environment = "XDG_STATE_HOME=%S";
            ProtectHome = "tmpfs";
            BindPaths = ["%S/veles" "-%h/Projects"];
            ReadWritePaths = ["-${flakePath}"];
          };
      };

      systemd.user.services.house-tint = lib.mkIf config.wayland.windowManager.sway.enable {
        Unit = {
          Description = "Per-house titlebar tint";
          After = ["graphical-session.target"];
          Requisite = ["graphical-session.target"];
          PartOf = ["graphical-session.target"];
        };
        Install.WantedBy = ["graphical-session.target"];
        Service =
          hardening.confined
          // {
            ExecStart = "${houseTint}";
            Restart = "on-failure";
            ProtectHome = "read-only";
          };
      };

      systemd.user.tmpfiles.rules =
        [
          "d %h/houses/shared 0700 - - -"
          "d %h/houses/shared/drop 0700 - - -"
          "d %h/houses/shared/veles 0700 - - -"
        ]
        ++ map (h: "d %S/house-intake/${h} 0700 - - -") intake.houses;

      xdg.desktopEntries = lib.mapAttrs' (name: h:
        lib.nameValuePair "house-${name}" {
          name = "kitty [${name}]";
          genericName = "Terminal";
          comment = "Login shell inside the ${name} house";
          icon = "kitty";
          exec = "${lib.getExe pkgs.kitty} --class house-${name} -o shell=${h.runner}/bin/house-${name}";
          categories = ["System" "TerminalEmulator"];
        })
      houses;

      wayland.windowManager.sway.config.window.commands = lib.concatLists (lib.mapAttrsToList (name: _: [
          {
            criteria.sandbox_app_id = "house-${name}";
            command = ''title_format "[${name}] %title"'';
          }
          {
            criteria.app_id = "^house-${name}$";
            command = ''title_format "[${name}] %title"'';
          }
        ])
        houses);
    };
  };
}
