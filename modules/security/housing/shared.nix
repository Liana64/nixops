# @desc: `house` and `aspects` module args: modules, grants and paths shared between houses
{config, ...}: let
  aspects = config.flake.modules.homeManager;
in {
  flake.modules.homeManager.housing = {
    inputs,
    config,
    lib,
    pkgs,
    colors,
    hardening,
    user,
    ...
  }: let
    terminfo.home.packages = [pkgs.kitty.terminfo];
    title.programs.zsh = {
      enable = true;
      initContent = lib.mkAfter ''
        house-title() { print -Pn '\e]2;%~\a'; }
        house-title-exec() { print -n "\e]2;''${1}\a"; }
        autoload -Uz add-zsh-hook
        add-zsh-hook precmd house-title
        add-zsh-hook preexec house-title-exec
      '';
    };

    vaultGnupg = "${config.home.homeDirectory}/houses/vault/gnupg";
    vaultExtraSocket = "${vaultGnupg}/S.gpg-agent.extra";
    vaultSshSocket = "${vaultGnupg}/S.gpg-agent.ssh";

    portalOpen = pkgs.writeShellScript "portal-open" ''
      exec ${lib.getExe' pkgs.systemd "busctl"} --user --quiet call \
        org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
        org.freedesktop.portal.OpenURI OpenURI 'ssa{sv}' "" "$1" 0
    '';

    portalOpenFile = pkgs.writeShellScript "portal-open-file" ''
      exec 3<"$1"
      exec ${lib.getExe' pkgs.systemd "busctl"} --user --quiet call \
        org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
        org.freedesktop.portal.OpenURI OpenFile 'sha{sv}' "" 3 0
    '';

    drop = "$NIX_HOUSING_REAL_HOME/houses/shared/drop";
  in {
    _module.args = {
      inherit aspects;
      house = {
        inherit drop;
        projects = "$NIX_HOUSING_REAL_HOME/Projects";
        realProjects = "${config.home.homeDirectory}/Projects";
        velesDir = "$NIX_HOUSING_REAL_HOME/houses/shared/veles";

        intake = import ../../_lib/house-intake.nix {inherit pkgs lib hardening config;};

        binds = lib.mapAttrs' (key: lib.nameValuePair "${config.wayland.windowManager.sway.config.modifier}+Control+Shift+${key}");

        # landlock resolves the udev symlink at launch: plug the device in before starting the house
        hidraw = device: map (n: "/dev/${device}-hidraw${toString n}") (lib.range 0 15);
        video = map (n: "/dev/video${toString n}") (lib.range 0 7);

        minimal = [terminfo title];
        base = with aspects; [aliases atuin shell starship terminfo {_module.args = {inherit colors;};} title];

        scratchTree = {config, ...}: {
          agentic.additionalDirectories = ["${config.home.homeDirectory}/scratch"];
        };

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
        vaultClientGrants.socketFiles = [vaultExtraSocket vaultSshSocket];

        portalUrls = {
          xdg.desktopEntries.portal-open = {
            name = "Open on host";
            noDisplay = true;
            exec = "${portalOpen} %u";
            mimeType = ["text/html" "x-scheme-handler/http" "x-scheme-handler/https" "x-scheme-handler/mailto" "x-scheme-handler/mid" "x-scheme-handler/discord"];
          };
          xdg.configFile."mimeapps.list".force = true;
          xdg.mimeApps = {
            enable = true;
            defaultApplications =
              lib.genAttrs ["text/html" "x-scheme-handler/http" "x-scheme-handler/https" "x-scheme-handler/mailto" "x-scheme-handler/mid" "x-scheme-handler/discord"] (_: "portal-open.desktop");
          };
        };

        portalPdf = {
          xdg.desktopEntries.portal-open-file = {
            name = "Open file on host";
            noDisplay = true;
            exec = "${portalOpenFile} %f";
            mimeType = ["application/pdf"];
          };
          xdg.mimeApps.defaultApplications."application/pdf" = "portal-open-file.desktop";
        };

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

        privateShm = lib.hm.dag.entryBetween ["namespacingDrop"] ["namespacing"] ''
          set -eu
          ${pkgs.util-linux}/bin/mount -t tmpfs -o mode=1777,nosuid,nodev,noexec,size=512m tmpfs /dev/shm
          exec "$@"
        '';
      };
    };
  };
}
