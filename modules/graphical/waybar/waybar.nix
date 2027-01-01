# @desc: Waybar status bar
{...}: {
  flake.modules.homeManager.waybar = {
    config,
    lib,
    pkgs,
    colors,
    hardening,
    ...
  }: let
    bar = config.programs.waybar.settings.mainBar;
    custom = lib.filter (lib.hasPrefix "custom/") (lib.attrNames bar);
    selectors = prefix: suffix: lib.concatMapStringsSep ",\n" (m: "${prefix}#${lib.replaceStrings ["/"] ["-"] m}${suffix}");
    sysinfo = import ../../_lib/shell-app.nix pkgs "waybar-sysinfo" {runtimeInputs = with pkgs; [coreutils gnused gawk procps jq];};
    btToggle = pkgs.writeShellScript "bt-toggle" ''
      if ${pkgs.bluez}/bin/bluetoothctl show | grep -q 'Powered: yes'; then
        ${pkgs.bluez}/bin/bluetoothctl power off
      else
        ${pkgs.util-linux}/bin/rfkill unblock bluetooth
        ${pkgs.bluez}/bin/bluetoothctl power on
      fi
    '';
  in {
    # ProtectHome=true would also mask /run/user: read-only keeps ~/.config and the
    # wayland socket reachable, %t stays writable for the caffeinate flag
    systemd.user.services.waybar.Service =
      hardening.confined
      // {
        ProtectHome = "read-only";
        # launcher sysinfo tooltip reads /proc stat+meminfo, the pid subset masks them
        ProcSubset = "all";
        ReadWritePaths = ["%t" "-%S/veles"];
        # privacy's pipewire client loads module-rt (sched_setscheduler), EPERM makes it fall back instead of SIGSYS
        SystemCallFilter = map (f:
          if f == "~@resources"
          then "~@resources:EPERM"
          else f)
        hardening.confined.SystemCallFilter;
      };

    programs.waybar = with colors; {
      enable = true;
      # pow_format fuses number and unit (2.5kb/s), patch in the SI space
      package = pkgs.waybar.overrideAttrs (old: {
        patches =
          (old.patches or [])
          ++ [
            ../../../patches/0002-waybar-space-between-value-and-SI-unit.patch
            (pkgs.fetchpatch {
              name = "waybar-failed-units-tooltip.patch";
              url = "https://github.com/Alexays/Waybar/compare/0.15.0...e7c077ab9a5cd959bd412d18df84462cbd97e3b1.diff";
              includes = ["*/systemd_failed_units.*"];
              hash = "sha256-iL9q+C3tlUGqMg2OWr87nCLmLjy3PLpiMsbswOgNaEM=";
            })
          ];
      });
      systemd = {
        enable = true;
        targets = ["graphical-session.target"];
      };

      style = ''
        @define-color raised mix(${background}, ${white}, 0.08);
        @define-color alert  mix(${color0}, ${red}, 0.5);

        * {
          /* propo variant, patched icons get ink-hugging advances, specimen-measured |L-R| <= 1 */
          font-family: "JetBrainsMono Nerd Font Propo";
          font-size: 12px;
          min-height: 0;
        }

        window#waybar {
          background: ${background};
          color: ${foreground};
        }

        window#waybar.power {
          background: transparent;
        }

        window#waybar.power #mode {
          background: ${background};
          color: ${white};
          padding: 0 8px;
        }

        tooltip {
          background: ${background};
          border: 1px solid ${color0};
          border-radius: 8px;
        }

        tooltip label {
          color: ${foreground};
        }

        menu,
        menuitem {
          font-family: "Cantarell";
          font-size: 12px;
        }

        ${selectors "" "" (custom ++ bar."group/hw".modules ++ ["tray"])} {
          color: ${white};
          margin: 2px 2px;
          padding: 1px 8px;
          transition: background-color 0.15s ease, color 0.15s ease;
        }

        #custom-launcher {
          font-size: 14px;
          margin: 0 2px 0 5px;
          padding: 1px 8px;
        }

        #custom-clock {
          font-size: 13px;
          background: ${gray};
          padding: 1px 12px;
        }

        #systemd-failed-units.degraded {
          color: ${red};
        }

        #tray {
          background: @raised;
          margin-right: 5px;
        }

        #nixos,
        #privacy,
        #status,
        #hw {
          background: @raised;
          margin: 2px 6px;
          /* end slots, filled segments need the same air as inter-icon gaps */
          padding: 1px 8px;
        }

        /* hidden children collapse the pill to zero width, so padding lives on them */
        #nixos {
          padding: 0;
        }

        ${selectors "#nixos " "" bar."group/nixos".modules} {
          margin: 0;
          padding: 1px 8px;
        }

        ${selectors "#status " "" bar."group/status".modules},
        ${selectors "#hw " "" bar."group/hw".modules} {
          margin: 0 2px;
          padding: 1px 6px;
        }

        /* the % right bearing is base-font metric, propo does not change it, right stays under left */
        #hw #battery {
          padding: 1px 5.5px 1px 8px;
        }

        ${selectors "#status " ":hover" bar."group/status".modules},
        ${selectors "#hw " ":hover" bar."group/hw".modules} {
          background: ${gray};
        }

        #workspaces {
          margin: 2px 4px;
          padding: 0 2px;
        }

        #workspaces button {
          color: ${comment};
          min-width: 16px;
          padding: 1px 8px;
          margin: 0 1px;
          border: none;
          border-radius: 0;
          box-shadow: none;
        }

        #workspaces button:not(.empty) {
          color: ${foreground};
        }

        #workspaces button:hover,
        #network:hover,
        #battery:hover,
        #bluetooth:hover,
        #pulseaudio:hover,
        #custom-launcher:hover {
          background: ${gray};
          color: ${white};
        }

        #workspaces button.focused {
          background: ${gray};
          color: ${white};
          font-weight: bold;
        }

        #workspaces button.urgent {
          background: @alert;
          color: ${white};
        }

        #network.ethernet,
        #bluetooth.on {
          background: ${tan};
          color: ${darker};
        }

        #pulseaudio.muted,
        #bluetooth.off,
        #bluetooth.disabled {
          color: ${comment};
        }

        #network.disconnected,
        #battery.critical {
          background: @alert;
        }

        #battery.warning {
          background: ${orange};
          color: ${darker};
        }

        #battery.charging,
        #bluetooth.connected {
          background: ${green};
          color: ${darker};
        }
      '';

      settings = {
        power = {
          name = "power";
          height = 25;
          id = "power";
          ipc = true;
          position = "top";
          output = ["*"];
          modules-right = ["sway/mode"];
          "sway/mode".tooltip = false;
        };

        mainBar = {
          layer = "top";
          position = "top";
          output = ["*"];

          modules-left = ["custom/launcher" "sway/workspaces"];
          modules-center = ["custom/clock"];
          modules-right = ["group/nixos" "privacy" "custom/airplane" "group/status" "group/hw" "tray"];

          # groups stack vertically on a horizontal bar unless told otherwise
          "group/nixos" = {
            orientation = "horizontal";
            modules = ["custom/rebuild" "custom/reboot" "custom/podman" "systemd-failed-units"];
          };

          "systemd-failed-units".format = "󰀩 {nr_failed}";

          privacy.icon-size = 12;

          "group/status" = {
            orientation = "horizontal";
            modules = lib.filter (m: bar ? ${m}) ["custom/nix-housing" "custom/veles" "custom/harness-status" "custom/usbguard" "custom/syncthing" "custom/caffeine" "custom/vpn"];
          };

          "group/hw" = {
            orientation = "horizontal";
            modules = ["network" "battery" "bluetooth" "pulseaudio"];
          };

          "custom/launcher" = {
            # nixos logo U+F313 is BMP-PUA, edit tools strip it, patch via sed only
            format = " ";
            exec = lib.getExe sysinfo;
            interval = 30;
            return-type = "json";
            on-click = "${pkgs.fuzzel}/bin/fuzzel";
          };

          "sway/workspaces" = {
            disable-scroll = true;
            all-outputs = true;
            sort-by-number = true;
            format = "{name}";
            persistent_workspaces = {
              "1:q" = [];
              "2:w" = [];
              "3:e" = [];
              "4:a" = [];
              "5:s" = [];
              "6:d" = [];
              "7:z" = [];
              "8:x" = [];
              "9:c" = [];
            };
            disable-click = false;
          };

          # native clock formatter cannot drop the %I zero-pad, shell date can
          "custom/clock" = {
            exec = "date +'{\"text\": \"%a %b %-d %-I:%M %p\", \"tooltip\": \"%Y-%m-%d | %H:%M\"}'";
            interval = 5;
            return-type = "json";
            on-click = hardening.spawn "house-personal thunderbird -calendar";
          };

          battery = {
            format = "{icon} {capacity}%";
            format-charging = "󰂄 {capacity}%";
            format-icons = ["󰁺" "󰁼" "󰁾" "󰂀" "󰁹"];
            format-plugged = "󰚥";
            states = {
              critical = 15;
              warning = 35;
            };
            tooltip = true;
            tooltip-format = "{capacity}% — {time} · {power}W";
            tooltip-format-charging = "{capacity}% — {time} until full · {power}W";
          };

          network = {
            interval = 2;
            format-wifi = "󰖩  {essid}";
            format-ethernet = "󰈀 {ifname}";
            format-linked = "󰌗 {ifname}";
            format-disconnected = "󰖪 ";
            tooltip-format = "ap  {essid} · {signalStrength}%\nif  {ifname} · {ipaddr}/{cidr}\ngw  {gwaddr}\n\n↓ {bandwidthDownBits}\n↑ {bandwidthUpBits}";
            tooltip-format-ethernet = "if  {ifname} · {ipaddr}/{cidr}\ngw  {gwaddr}\n\n↓ {bandwidthDownBits}\n↑ {bandwidthUpBits}";
            on-click = hardening.spawn "${pkgs.networkmanagerapplet}/bin/nm-connection-editor";
          };

          bluetooth = {
            format = "󰂯";
            format-disabled = "󰂲";
            format-connected = "󰂱 {num_connections}";
            tooltip-format = "{controller_alias}\t{controller_address}";
            tooltip-format-connected = "{controller_alias}\t{controller_address}\n\n{device_enumerate}";
            tooltip-format-enumerate-connected = "{device_alias}\t{device_address}";
            on-click = hardening.spawn "${pkgs.blueman}/bin/blueman-manager";
            on-click-right = hardening.spawn "${btToggle}";
          };

          pulseaudio = {
            format = "{icon} {volume}%";
            format-muted = "󰖁";
            format-source = "󰍬";
            format-source-muted = "󰍭";
            format-icons = {
              headphone = "󰋋";
              phone = "󰏲";
              portable = "󰄜";
              car = "󰄋";
              default = ["󰕿" "󰖀" "󰕾"];
            };
            on-click = hardening.spawn "pavucontrol";
          };

          tray = {
            icon-size = 13;
            spacing = 10;
          };
        };
      };
    };
  };
}
