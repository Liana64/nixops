# @desc: web-ephemeral house: throwaway Firefox behind the VLAN 140 SOCKS proxy, also the PDF viewer
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    hardening,
    house,
    inputs,
    lib,
    pkgs,
    user,
    ...
  }: let
    inherit (config.housing.houses.web-ephemeral) hm runner;
    inherit (house) intake;
    inherit (inputs.self.network) vpn;

    socket = "ephemeral-socks.sock";
    refreshWaybar = "${pkgs.systemd}/bin/systemctl --user kill --kill-whom=main --signal=SIGRTMIN+13 waybar.service";

    openPdf = intake.openPdf {
      name = "open-pdf";
      launch = "${runner}/bin/house-web-ephemeral ${hm.homeManagerConfiguration.config.home.path}/bin/firefox --new-tab";
    };
  in {
    housing.houses.web-ephemeral = {
      accent = "#8bbb11";
      hm.config = {
        imports = house.base ++ [house.sharedDrop aspects.firefox];
        firefox.role = "ephemeral";
        firefox.portalFilePicker = true;
        programs.firefox.profiles.ephemeral.settings = {
          "network.proxy.type" = 1;
          "network.proxy.socks" = "file:///run/user/${toString user.uid}/${socket}";
          "network.proxy.socks_version" = 5;
          "network.proxy.socks5_remote_dns" = true;
          "network.proxy.failover_direct" = false;
          "network.proxy.no_proxies_on" = "";
        };
      };
      exportDesktopEntries = true;
      capabilities = lib.recursiveUpdate house.webCapabilities {
        # loopback-only netns: the proxy socket is the only way out, for every protocol
        namespacing.net = true;
        documentPortal.enable = true;
        landlock.connectTcpPorts = [];
        landlock.roDirs = ["$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${intake.pdfStage}"];
        landlock.socketFiles = ["$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${socket}"];
        execWrappers.ephemeralSession = lib.hm.dag.entryBetween ["namespacing"] ["dirSetup"] ''
          if ! ${pkgs.systemd}/bin/systemctl --user --quiet is-active ephemeral-socks.socket; then
            clean_dir() {
              local d=$1 p t
              [ -d "$d" ] && [ ! -L "$d" ] || return 0
              (
                cd -P -- "$d" || exit 0
                for p in ./* ./.[!.]* ./..?*; do
                  [ -e "$p" ] || [ -L "$p" ] || continue
                  case $p in ./chrome | ./search.json.mozlz4) continue ;; esac
                  if [ -L "$p" ]; then
                    t=$(${pkgs.coreutils}/bin/readlink -- "$p" || true)
                    case $t in /nix/store/*) continue ;; esac
                  fi
                  ${pkgs.coreutils}/bin/rm -rf -- "$p"
                done
              )
            }
            base=$(cd -P -- "$NIX_HOUSING_HOUSE_HOME" && pwd -P)
            for d in "$base/.mozilla" "$base/.mozilla/firefox"; do
              if [ -L "$d" ]; then ${pkgs.coreutils}/bin/rm -f -- "$d"; break; fi
            done
            ff="$base/.mozilla/firefox"
            if [ -d "$ff" ] && [ ! -L "$ff" ]; then
              if [ -L "$ff/ephemeral" ]; then
                ${pkgs.coreutils}/bin/rm -f -- "$ff/ephemeral"
              elif [ -d "$ff/ephemeral" ]; then
                clean_dir "$ff/ephemeral"
                if [ -L "$ff/ephemeral/chrome" ]; then
                  ${pkgs.coreutils}/bin/rm -f -- "$ff/ephemeral/chrome"
                elif [ -d "$ff/ephemeral/chrome" ]; then
                  clean_dir "$ff/ephemeral/chrome"
                fi
              fi
              (cd -P -- "$ff" && ${pkgs.coreutils}/bin/rm -rf -- "./Crash Reports" "./Pending Pings" "./Profile Groups")
            fi
            if [ -L "$base/.cache" ]; then
              ${pkgs.coreutils}/bin/rm -f -- "$base/.cache"
            elif [ -d "$base/.cache" ]; then
              (cd -P -- "$base/.cache" && ${pkgs.coreutils}/bin/rm -rf -- ./mozilla)
            fi
          fi
          [ -S "$XDG_RUNTIME_DIR/systemd/private" ] || exec "$@"
          exec ${pkgs.systemd}/bin/systemd-run --user --scope --quiet --collect \
            --slice=house-web-ephemeral.slice -p Wants=ephemeral-socks.socket -p After=ephemeral-socks.socket -- "$@"
        '';
      };
    };

    systemd.user.sockets.ephemeral-socks = {
      Unit = {
        Description = "web-ephemeral session socket to the VLAN 140 SOCKS proxy";
        StopWhenUnneeded = true;
      };
      Socket = {
        ListenStream = "%t/${socket}";
        SocketMode = "0600";
        RemoveOnStop = true;
        ExecStartPost = "-${refreshWaybar}";
        ExecStopPost = "-${refreshWaybar}";
      };
    };

    systemd.user.services.ephemeral-socks = {
      Unit.Description = "Relay web-ephemeral to the VLAN 140 SOCKS proxy";
      Service =
        hardening.confined
        // {
          ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=10s ${vpn.hosts.socks}:${toString vpn.socksPort}";
        };
    };

    systemd.user.tmpfiles.rules = ["d %t/${intake.pdfStage} 0700 - - -"];

    xdg.desktopEntries.open-pdf = {
      name = "PDF [web-ephemeral]";
      noDisplay = true;
      exec = "${lib.getExe openPdf} %f";
      mimeType = ["application/pdf"];
    };
  };
}
