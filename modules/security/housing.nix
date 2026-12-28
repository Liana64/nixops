# @desc: nix-housing sandbox domains
{
  config,
  user,
  ...
}: let
  aspects = config.flake.modules.homeManager;
  terminfo = {pkgs, ...}: {home.packages = [pkgs.kitty.terminfo];};
in {
  flake.modules.homeManager.housing = {
    inputs,
    config,
    lib,
    pkgs,
    colors,
    hardening,
    flakePath,
    ...
  }: let
    mix = import ../_lib/mix.nix lib;
    base = with aspects; [aliases atuin shell starship terminfo {_module.args = {inherit colors;};}];

    accents = {
      vault = "#9254de";
      dev = "#4b9bff";
      infra = "#49aa19";
      personal = "#d4b106";
      social = "#eb7cff";
      web = "#d87a16";
      web-public = "#cb2b83";
      web-ephemeral = "#8bbb11";
      web-gemini = "#d95216";
      untrusted = "#dc4446";
      agentic = "#13a8a8";
      agentic-ssh = "#08979c";
      media = "#597ef7";
      remote = "#2db7f5";
      stream = "#36cfc9";
      tasks = "#ff85c0";
      tools = "#7d8597";
      passwords = "#a0522d";
      research = "#d3adf7";
    };

    # landlock resolves the udev symlink at launch: plug the device in before starting the house
    hidraw = device: map (n: "/dev/${device}-hidraw${toString n}") (lib.range 0 15);
    video = map (n: "/dev/video${toString n}") (lib.range 0 7);

    houseTitle = {
      programs.zsh = {
        enable = true;
        initContent = lib.mkAfter ''
          house-title() { print -Pn '\e]2;%~\a'; }
          house-title-exec() { print -n "\e]2;''${1}\a"; }
          autoload -Uz add-zsh-hook
          add-zsh-hook precmd house-title
          add-zsh-hook preexec house-title-exec
        '';
      };
    };

    vaultGnupg = "${config.home.homeDirectory}/houses/vault/gnupg";
    vaultExtraSocket = "${vaultGnupg}/S.gpg-agent.extra";
    vaultSshSocket = "${vaultGnupg}/S.gpg-agent.ssh";

    gpgClient = {config, ...}: {
      programs.gpg = {
        enable = true;
        homedir = "${config.home.homeDirectory}/gnupg";
        settings.no-autostart = true;
        mutableKeys = false;
        mutableTrust = false;
        publicKeys = [
          {
            source = pkgs.writeText "pub.asc" inputs.self.keys."${user.name}Gpg";
            trust = "ultimate";
          }
        ];
      };
      home.file."gnupg/S.gpg-agent" = {
        source = config.lib.file.mkOutOfStoreSymlink vaultExtraSocket;
        force = true;
      };
      home.sessionVariables.SSH_AUTH_SOCK = vaultSshSocket;
    };

    vaultClientGrants = {
      socketFiles = [vaultExtraSocket vaultSshSocket];
    };

    houses = lib.filterAttrs (_: h: h.enable) config.housing.houses;
    focused = config.wayland.windowManager.sway.config.colors.focused;
    swaymsg = lib.getExe' config.wayland.windowManager.sway.package "swaymsg";
    client = c: "${c.border} ${c.background} ${c.text} ${c.indicator} ${c.childBorder}";
    tint = accent: let t = mix colors.gray accent 20; in "${t} ${t} ${focused.text} ${t} ${t}";
    tints =
      lib.mapAttrs' (name: _: lib.nameValuePair "house-${name}" (tint accents.${name})) houses
      // {"" = client focused;};
    houseTint = pkgs.writeShellScript "house-tint" ''
      ${swaymsg} -t subscribe -m '["window"]' \
        | ${lib.getExe pkgs.jq} --unbuffered -r --argjson tints ${lib.escapeShellArg (builtins.toJSON tints)} \
            'select(.change == "focus") | $tints[.container.sandbox_app_id // .container.app_id // ""] // $tints[""]' \
        | while read -r colors; do ${swaymsg} -q "client.focused $colors"; done
    '';

    portalOpen = pkgs.writeShellScript "portal-open" ''
      exec ${lib.getExe' pkgs.systemd "busctl"} --user --quiet call \
        org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
        org.freedesktop.portal.OpenURI OpenURI 'ssa{sv}' "" "$1" 0
    '';
    portalUrls = {
      xdg.desktopEntries.portal-open = {
        name = "Open on host";
        noDisplay = true;
        exec = "${portalOpen} %u";
        mimeType = ["text/html" "x-scheme-handler/http" "x-scheme-handler/https"];
      };
      xdg.configFile."mimeapps.list".force = true;
      xdg.mimeApps = {
        enable = true;
        defaultApplications =
          lib.genAttrs ["text/html" "x-scheme-handler/http" "x-scheme-handler/https"] (_: "portal-open.desktop")
          // lib.genAttrs ["x-scheme-handler/mailto" "x-scheme-handler/mid" "message/rfc822"] (_: "thunderbird.desktop")
          // {"x-scheme-handler/discord" = "vesktop.desktop";};
      };
    };

    portalOpenFile = pkgs.writeShellScript "portal-open-file" ''
      exec 3<"$1"
      exec ${lib.getExe' pkgs.systemd "busctl"} --user --quiet call \
        org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
        org.freedesktop.portal.OpenURI OpenFile 'sha{sv}' "" 3 0
    '';
    portalPdf = {
      xdg.desktopEntries.portal-open-file = {
        name = "Open file on host";
        noDisplay = true;
        exec = "${portalOpenFile} %f";
        mimeType = ["application/pdf"];
      };
      xdg.mimeApps.defaultApplications."application/pdf" = "portal-open-file.desktop";
      programs.thunderbird.profiles.default.settings."pdfjs.disabled" = true;
    };

    pdfHouse = "web-ephemeral";
    openPdf = let
      h = config.housing.houses.${pdfHouse};
    in
      intake.openPdf {
        name = "open-pdf";
        launch = "${h.runner}/bin/house-${pdfHouse} ${h.hm.homeManagerConfiguration.config.home.path}/bin/firefox --new-tab";
      };

    officeTypes = [
      "application/vnd.oasis.opendocument.text"
      "application/vnd.oasis.opendocument.spreadsheet"
      "application/vnd.oasis.opendocument.presentation"
      "application/vnd.oasis.opendocument.graphics"
      "application/msword"
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
      "application/vnd.ms-excel"
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
      "application/vnd.ms-powerpoint"
      "application/vnd.openxmlformats-officedocument.presentationml.presentation"
      "application/rtf"
    ];
    houseOpen = let
      h = config.housing.houses.personal;
      real = lib.replaceStrings ["$NIX_HOUSING_REAL_HOME"] [config.home.homeDirectory];
    in
      intake.houseOpen {
        name = "house-open";
        launch = "${h.runner}/bin/house-personal ${h.hm.homeManagerConfiguration.config.home.path}/bin/libreoffice";
        dirs = map real personalDirs ++ [personalIntake];
        drop = personalIntake;
      };

    projects = "$NIX_HOUSING_REAL_HOME/Projects";
    notebook = "$NIX_HOUSING_REAL_HOME/Notebook";
    personalDirs = [notebook "$NIX_HOUSING_REAL_HOME/Documents" drop];
    dillo = "$NIX_HOUSING_REAL_HOME/.dillo";
    drop = "$NIX_HOUSING_REAL_HOME/houses/shared/drop";
    papers = "$NIX_HOUSING_REAL_HOME/Documents/Papers";
    velesDir = "$NIX_HOUSING_REAL_HOME/houses/shared/veles";
    houseDir = name: config.housing.houses.${name}.houseHomeDir;
    personalIntake = "${houseDir "personal"}/intake";
    realProjects = "${config.home.homeDirectory}/Projects";
    agenticHouses = ["agentic" "agentic-ssh"];
    agenticWork = name: "${houseDir name}/work";
    agenticHouse = name: {
      hm.config.imports =
        base
        ++ [
          houseTitle
          aspects.agentic
          aspects.cliPackages
          aspects.devPackages
          aspects.helix
          aspects.veles
          {
            agentic.workspace = lib.mkForce (agenticWork name);
            agentic.additionalDirectories = ["/nix/nixops" "${realProjects}/Software/docs"];
            agentic.antigravity.enable = true;
          }
        ];
      capabilities = {
        namespacing.proc = true;
        landlock = {
          connectTcpPorts = [443];
          bindTcpPorts = [0];
          roDirs = ["/etc/claude-code"];
          roFiles = ["/var/secrets/eek/gateway-key"];
          rwDirs = [drop velesDir "/nix/nixops" "${projects}/Software/docs"];
          # fixed-output derivations fetch daemon-side, outside landlock — the 443 limit is not an exfiltration boundary
          socketFiles = ["/nix/var/nix/daemon-socket/socket"];
        };
      };
    };
    scratchHouses = agenticHouses ++ ["dev"];
    scratchTree = {config, ...}: {
      agentic.additionalDirectories = ["${config.home.homeDirectory}/scratch"];
    };
    projectsTree = {config, ...}: {
      home.file.Projects.source = config.lib.file.mkOutOfStoreSymlink realProjects;
      agentic.workspace = lib.mkForce realProjects;
    };

    intake = import ../_lib/house-intake.nix {inherit pkgs lib hardening config;};

    sharedDrop = let
      host = config;
      shared = "${host.home.homeDirectory}/houses/shared/drop";
    in
      {config, ...}: let
        # Thunar is a unique GApplication; on the shared bus it would hand folders to another house's instance
        bus = pkgs.writeText "thunar-bus.conf" ''
          <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
          <busconfig>
            <type>session</type>
            <listen>unix:tmpdir=${config.xdg.cacheHome}</listen>
            <auth>EXTERNAL</auth>
            <policy context="default">
              <allow send_destination="*"/>
              <allow own="*"/>
            </policy>
          </busconfig>
        '';
        thunar = pkgs.symlinkJoin {
          name = "thunar-private-bus";
          paths = [pkgs.thunar];
          postBuild = ''
            ln -sf ${pkgs.writeShellScript "thunar" ''
              mkdir -p ${config.xdg.cacheHome}
              exec ${pkgs.dbus}/bin/dbus-run-session --config-file=${bus} -- ${pkgs.thunar}/bin/thunar "$@"
            ''} $out/bin/thunar
          '';
        };
      in {
        xdg.configFile =
          lib.genAttrs ["gtk-3.0/settings.ini" "gtk-3.0/gtk.css" "gtk-4.0/settings.ini" "gtk-4.0/gtk.css"] (f: {inherit (host.xdg.configFile.${f}) source;})
          // {"gtk-3.0/bookmarks".text = "file://${shared} Shared\n";};
        programs.firefox.policies.DefaultDownloadDirectory = "${config.home.homeDirectory}/Downloads";
        home.packages = [thunar] ++ map (t: t.package) (with host.gtk; [theme iconTheme cursorTheme font]);
        xdg.mimeApps = {
          enable = true;
          defaultApplications."inode/directory" = "thunar.desktop";
        };
      };

    inherit (inputs.self.network) vpn;

    webCapabilities = {
      gui.enable = true;
      gpu.enable = true;
      pulseAudio.enable = true;
      namespacing.proc = true;
      sessionDbus.own = ["org.mozilla.firefox.*"];
      landlock = {
        connectTcpPorts = [53 80 443 8006 8080 8443 5900];
        rwDirs = [drop];
      };
    };
    refreshWaybar = "${pkgs.systemd}/bin/systemctl --user kill --kill-whom=main --signal=SIGRTMIN+13 waybar.service";
    ephemeralSocket = "ephemeral-socks.sock";
    caldav = "calendar.milberry.org";
    caldavSocket = "tasks-caldav.sock";
    privateShm = lib.hm.dag.entryBetween ["namespacingDrop"] ["namespacing"] ''
      set -eu
      ${pkgs.util-linux}/bin/mount -t tmpfs -o mode=1777,nosuid,nodev,noexec,size=512m tmpfs /dev/shm
      exec "$@"
    '';
  in {
    imports = [
      inputs.nix-housing.homeManagerModules.default
      {housing.houses = lib.genAttrs scratchHouses (_: {hm.config.imports = [scratchTree];});}
    ];

    systemd.user.sockets.ephemeral-socks = {
      Unit = {
        Description = "web-ephemeral session socket to the VLAN 140 SOCKS proxy";
        StopWhenUnneeded = true;
      };
      Socket = {
        ListenStream = "%t/${ephemeralSocket}";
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

    systemd.user.sockets.tasks-caldav = {
      Unit.Description = "tasks house relay socket to ${caldav}";
      Socket = {
        ListenStream = "%t/${caldavSocket}";
        SocketMode = "0600";
        RemoveOnStop = true;
      };
      Install.WantedBy = ["sockets.target"];
    };

    systemd.user.services.tasks-caldav = {
      Unit.Description = "Relay the tasks house to ${caldav}:443";
      Service =
        hardening.confined
        // {
          ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=10s ${caldav}:443";
        };
    };

    housing.enable = true;
    housing.shellPromptPrefix = false;
    housing.houses = {
      vault = {
        hm.config = {config, ...}: {
          imports = [aspects.gpg terminfo houseTitle];
          programs.gpg.homedir = "${config.home.homeDirectory}/gnupg";
          services.gpg-agent.pinentry.package = pkgs.pinentry-qt;
        };
        capabilities = {
          wayland.enable = true;
          landlock.socketDirs = ["/run/pcscd" "/var/run/pcscd"];
        };
      };

      passwords = {
        hm.config = {
          imports = base ++ [houseTitle];
          home.packages = [
            (pkgs.symlinkJoin {
              name = "bitwarden-desktop";
              paths = [pkgs.bitwarden-desktop];
              nativeBuildInputs = [pkgs.makeWrapper];
              postBuild = "wrapProgram $out/bin/bitwarden --prefix LD_LIBRARY_PATH : ${lib.getLib (import ../_lib/udev-chase.nix pkgs)}/lib";
            })
          ];
          home.sessionVariables.NIXOS_OZONE_WL = "1";
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          namespacing.proc = true;
          landlock = {
            connectTcpPorts = [443];
            deviceFiles = hidraw "yubikey";
          };
        };
      };

      dev = {
        hm.config.imports =
          base
          ++ [
            houseTitle
            gpgClient
            aspects.agentic
            aspects.cliPackages
            aspects.devPackages
            aspects.dvcs
            aspects.helix
            aspects.veles
            projectsTree
          ];
        capabilities.namespacing.proc = true;
        capabilities.landlock =
          vaultClientGrants
          // {
            connectTcpPorts = [22 443];
            bindTcpPorts = [0];
            roDirs = ["/etc/claude-code"];
            roFiles = ["/var/secrets/eek/gateway-key"];
            rwDirs = [projects drop velesDir];
          };
      };

      infra = {
        hm.config.dconf.enable = false;
        hm.config.programs.zsh.initContent = ''[[ -o login ]] && cd "${projects}/Software/home-infra"'';
        hm.config.imports =
          base
          ++ [
            houseTitle
            gpgClient
            aspects.devPackages
            aspects.infra
            aspects.k9s
            aspects.netshoot
            aspects.ssh
            aspects.stylix
            aspects.veles
          ];
        capabilities.landlock =
          vaultClientGrants
          // {
            connectTcpPorts = [22 6443];
            rwDirs = [projects drop velesDir];
          };
      };

      personal = {
        hm.config = {
          imports =
            base
            ++ [
              houseTitle
              portalUrls
              portalPdf
              sharedDrop
              aspects.calendar
              aspects.halloy
              aspects.iamb
              aspects.obsidian
              aspects.signal
              aspects.thunderbird
              aspects.vesktop
            ];
          home.packages = [pkgs.gimp pkgs.libreoffice];
          home.sessionVariables = {
            NIXOS_OZONE_WL = "1";
            XDG_SESSION_TYPE = "wayland";
          };
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          namespacing.proc = true;
          documentPortal.enable = true;
          sessionDbus.talk = ["org.freedesktop.portal.*" "org.freedesktop.Notifications" "org.freedesktop.secrets" "org.gnome.evolution.dataserver.*" "org.kde.StatusNotifierWatcher"];
          sessionDbus.own = ["org.freedesktop.StatusNotifierItem-2-1" "org.gnome.Calendar"];
          landlock = {
            # discord voice gateways use any cloudflare https port
            connectTcpPorts = [443 1025 1143 2053 2083 2087 2096 6697 8443];
            rwDirs = personalDirs ++ ["/dev/shm" "/tmp"];
          };
          # libreoffice binds its instance pipe in a hard-coded /tmp; give the house its own
          execWrappers = {
            inherit privateShm;
            privateTmp = lib.hm.dag.entryBetween ["namespacingDrop"] ["namespacing"] ''
              set -eu
              exec 3<"$NIX_HOUSING_HOUSE_TMPDIR"
              ${pkgs.util-linux}/bin/mount -t tmpfs -o mode=1777,nosuid,nodev,noexec,size=1g tmpfs /tmp
              ${pkgs.coreutils}/bin/mkdir -p "$NIX_HOUSING_HOUSE_TMPDIR"
              ${pkgs.util-linux}/bin/mount --bind /proc/self/fd/3 "$NIX_HOUSING_HOUSE_TMPDIR"
              exec 3<&-
              exec "$@"
            '';
          };
        };
      };

      social = {
        hm.config = {
          imports = base ++ [houseTitle portalUrls aspects.cinny aspects.fluxer];
          home.sessionVariables.XDG_SESSION_TYPE = "wayland";
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          namespacing.proc = true;
          documentPortal.enable = true;
          sessionDbus.talk = ["org.freedesktop.portal.*" "org.freedesktop.Notifications" "org.kde.StatusNotifierWatcher"];
          landlock = {
            # cinny uses 44548 for webview
            connectTcpPorts = [443 44548];
            bindTcpPorts = [44548];
            deviceFiles = video;
            readDirs = ["/dev"];
            rwDirs = ["/dev/shm"];
          };
          execWrappers.privateShm = privateShm;
        };
      };

      web-gemini = {
        hm.config.imports =
          base
          ++ [
            houseTitle
            sharedDrop
            aspects.dillo
          ];
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          namespacing.proc = true;
          landlock = {
            connectTcpPorts = [53 80 443];
            rwDirs = [drop dillo];
          };
        };
      };

      web = {
        hm.config = {
          imports =
            base
            ++ [
              houseTitle
              sharedDrop
              aspects.chromium
              aspects.firefox
            ];
          firefox.portalFilePicker = true;
        };
        exportDesktopEntries = true;
        capabilities = lib.recursiveUpdate webCapabilities {
          documentPortal.enable = true;
          landlock.connectTcpPorts =
            webCapabilities.landlock.connectTcpPorts
            ++ [
              (lib.toInt (lib.last (lib.splitString ":" config.services.syncthing.guiAddress)))
              config.d2.watchPort
            ];
          landlock.deviceFiles = hidraw "yubikey" ++ video;
        };
      };

      web-public = {
        hm.config = {
          imports =
            base
            ++ [
              houseTitle
              sharedDrop
              aspects.firefox
              aspects.zoom
            ];
          firefox.role = "public";
        };
        exportDesktopEntries = true;
        capabilities = lib.recursiveUpdate webCapabilities {
          sessionDbus.talk = ["org.freedesktop.Notifications"];
          landlock.deviceFiles = video;
        };
      };

      web-ephemeral = {
        hm.config = {
          imports =
            base
            ++ [
              houseTitle
              sharedDrop
              aspects.firefox
            ];
          firefox.role = "ephemeral";
          firefox.portalFilePicker = true;
          programs.firefox.profiles.ephemeral.settings = {
            "network.proxy.type" = 1;
            "network.proxy.socks" = "file:///run/user/${toString user.uid}/${ephemeralSocket}";
            "network.proxy.socks_version" = 5;
            "network.proxy.socks5_remote_dns" = true;
            "network.proxy.failover_direct" = false;
            "network.proxy.no_proxies_on" = "";
          };
        };
        exportDesktopEntries = true;
        capabilities = lib.recursiveUpdate webCapabilities {
          # loopback-only netns: the proxy socket is the only way out, for every protocol
          namespacing.net = true;
          documentPortal.enable = true;
          landlock.connectTcpPorts = [];
          landlock.roDirs = ["$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${intake.pdfStage}"];
          landlock.socketFiles = ["$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${ephemeralSocket}"];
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
              -p Wants=ephemeral-socks.socket -p After=ephemeral-socks.socket -- "$@"
          '';
        };
      };

      agentic = agenticHouse "agentic";

      agentic-ssh = lib.mkMerge [
        (agenticHouse "agentic-ssh")
        {
          hm.config.imports = [gpgClient aspects.ssh];
          capabilities.landlock = vaultClientGrants // {connectTcpPorts = [22];};
        }
      ];

      media = {
        hm.config = {config, ...}: {
          imports = base ++ [houseTitle aspects.fooyin aspects.stylix];
          dconf.enable = false;
          home.file.Music.source = config.lib.file.mkOutOfStoreSymlink "/mnt/m1/media/Music";
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          namespacing.proc = true;
          sessionDbus.own = ["org.mpris.MediaPlayer2.fooyin"];
          landlock.rwDirs = ["/mnt/m1/media"];
          execWrappers.qtLockSweep = lib.hm.dag.entryBetween ["namespacing"] ["dirSetup"] ''
            for l in "$NIX_HOUSING_HOUSE_TMPDIR"/kdsingleapp-*.lock; do
              [ -e "$l" ] && ${pkgs.util-linux}/bin/flock -n "$l" true && rm -f "$l" "''${l%.lock}"
            done
            exec "$@"
          '';
        };
      };

      remote = {
        hm.config.imports = base ++ [houseTitle aspects.remmina];
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          namespacing.proc = true;
          sessionDbus.own = ["org.remmina.Remmina"];
          landlock.connectTcpPorts = [3389 5900];
        };
      };

      stream = {
        hm.config = {
          imports = base ++ [houseTitle];
          home.packages = [pkgs.moonlight-qt];
          home.sessionVariables.SDL_JOYSTICK_DISABLE_UDEV = "1";
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          namespacing.proc = true;
          # GameStream control plane; video, audio, input and mDNS are UDP, which landlock does not govern
          landlock = {
            connectTcpPorts = [47984 47989 48010];
            deviceDirs = ["/dev/input"];
          };
        };
      };

      tasks = {
        hm.config.imports = base ++ [houseTitle aspects.planify];
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          namespacing.net = true;
          sessionDbus.own = ["io.github.alainm23.planify" "io.github.alainm23.planify.*"];
          landlock = {
            connectTcpPorts = [443];
            bindTcpPorts = [443];
            socketFiles = ["$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${caldavSocket}"];
          };
          execWrappers.caldavNet = lib.hm.dag.entryBetween ["namespacingDrop" "procMask"] ["namespacing"] ''
            set -eu
            ${pkgs.util-linux}/bin/mount --bind ${pkgs.writeText "tasks-hosts" "127.0.0.1 localhost ${caldav}\n::1 localhost\n"} /etc/hosts
            echo 0 > /proc/sys/net/ipv4/ip_unprivileged_port_start
            exec "$@"
          '';
          execWrappers.caldavRelay = lib.hm.dag.entryBetween ["envFilter"] ["landlock"] ''
            ${pkgs.systemd}/bin/systemd-socket-activate -l 127.0.0.1:443 \
              ${pkgs.systemd}/lib/systemd/systemd-socket-proxyd "$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${caldavSocket}" &
            exec "$@"
          '';
        };
      };

      research = {
        hm.config = {
          imports = base ++ [houseTitle portalUrls sharedDrop];
          home.packages = [pkgs.zotero];
          home.file.".zotero/zotero/profiles.ini".text = lib.generators.toINI {} {
            General.StartWithLastProfile = 1;
            Profile0 = {
              Name = "default";
              IsRelative = 1;
              Path = "default";
              Default = 1;
            };
          };
          home.file.".zotero/zotero/default/user.js".text = lib.concatStrings (lib.mapAttrsToList (k: v: "user_pref(${builtins.toJSON k}, ${builtins.toJSON v});\n") {
            "app.update.enabled" = false;
            "app.update.auto" = false;
            "datareporting.healthreport.uploadEnabled" = false;
            "datareporting.policy.dataSubmissionEnabled" = false;
            "toolkit.telemetry.enabled" = false;
            "toolkit.telemetry.unified" = false;
            "toolkit.telemetry.server" = "";
            "dom.security.https_only_mode" = true;
            "network.dns.disablePrefetch" = true;
            "network.prefetch-next" = false;
            "network.predictor.enabled" = false;
            "network.http.speculative-parallel-limit" = 0;
            "network.captive-portal-service.enabled" = false;
            "network.connectivity-service.enabled" = false;
            "extensions.zotero.httpServer.enabled" = false;
            "extensions.zotero.autoRecognizeFiles" = false;
            "extensions.zotero.reportTranslationFailure" = false;
            "extensions.zotero.automaticScraperUpdates" = false;
          });
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          namespacing.proc = true;
          sessionDbus.talk = ["org.freedesktop.portal.*"];
          landlock = {
            connectTcpPorts = [443];
            roDirs = ["$NIX_HOUSING_REAL_HOME/Documents"];
            rwDirs = [drop papers] ++ map (d: "/mnt/m1/media/${d}") ["Books" "Papers" "Specifications"];
          };
        };
      };

      tools = {
        hm.config = {
          imports = base ++ [houseTitle aspects.keyboard aspects.supercellWx aspects.y2dl];
        };
        exportDesktopEntries = true;
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          namespacing.proc = true;
          landlock = {
            connectTcpPorts = [80 443];
            deviceFiles = hidraw "vial";
            rwDirs = ["/dev/shm" "/mnt/m1/media/Videos"];
          };
          execWrappers.privateShm = privateShm;
        };
      };

      untrusted = {
        hm.config.imports = [terminfo houseTitle sharedDrop];
        capabilities = {
          gui.enable = true;
          gpu.enable = true;
          pulseAudio.enable = true;
          landlock.rwDirs = [drop];
        };
      };
    };

    systemd.user.services.vault-agent = {
      Unit.Description = "gpg-agent inside the vault house";
      Service = {
        ExecStart = "${config.housing.houses.vault.runner}/bin/house-vault ${pkgs.gnupg}/bin/gpg-agent --daemon --no-detach";
        Restart = "on-failure";
      };
      Unit.After = ["graphical-session.target"];
      Install.WantedBy = ["graphical-session.target"];
    };

    systemd.user.services."house-promote@" = {
      Unit.Description = "Copy pending %i house files into the host";
      Service = intake.service {mode = "promote";};
    };

    systemd.user.services.veles-accept = {
      Unit.Description = "Apply staged veles patches into their init repos";
      Service =
        hardening.airgapped
        // {
          Type = "oneshot";
          ExecStart = "${lib.getExe (import ../_lib/veles.nix pkgs)} accept";
          Environment = "XDG_STATE_HOME=%S";
          ProtectHome = "tmpfs";
          BindPaths = ["%S/veles" "-%h/Projects"];
          ReadWritePaths = ["-${flakePath}"];
        };
    };

    systemd.user.services."house-dismiss@" = {
      Unit.Description = "Mark pending %i house files as seen";
      Service = intake.service {mode = "dismiss";};
    };

    systemd.user.tmpfiles.rules =
      [
        "d %h/houses/shared 0700 - - -"
        "d %h/houses/shared/drop 0700 - - -"
        "d %h/houses/shared/veles 0700 - - -"
        "d %h/Documents/Papers 0700 - - -"
        "d %t/${intake.pdfStage} 0700 - - -"
        "d ${personalIntake} 0700 - - -"
      ]
      ++ map (h: "d ${agenticWork h} 0700 - - -") agenticHouses
      ++ map (h: "d ${houseDir h}/scratch 0700 - - 7d") scratchHouses
      ++ map (h: "d %S/house-intake/${h} 0700 - - -") intake.houses;

    xdg.desktopEntries =
      lib.mapAttrs' (name: h:
        lib.nameValuePair "house-${name}" {
          name = "kitty [${name}]";
          genericName = "Terminal";
          comment = "Login shell inside the ${name} house";
          icon = "kitty";
          exec = "${lib.getExe pkgs.kitty} --class house-${name} -o shell=${h.runner}/bin/house-${name}";
          categories = ["System" "TerminalEmulator"];
        })
      houses
      // {
        open-pdf = {
          name = "PDF [${pdfHouse}]";
          noDisplay = true;
          exec = "${lib.getExe openPdf} %f";
          mimeType = ["application/pdf"];
        };
        house-open = {
          name = "LibreOffice [personal]";
          noDisplay = true;
          exec = "${lib.getExe houseOpen} %F";
          mimeType = officeTypes;
        };
      };

    xdg.mimeApps.defaultApplications = lib.genAttrs officeTypes (_: "house-open.desktop");

    xdg.dataFile."applications/iamb.house-personal.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=iamb [personal]
      GenericName=Matrix Client [personal]
      Icon=iamb
      Categories=Network;InstantMessaging;Chat;
      Exec=${lib.getExe pkgs.kitty} --class house-personal --title iamb ${config.housing.houses.personal.runner}/bin/house-personal iamb
    '';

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
  };
}
