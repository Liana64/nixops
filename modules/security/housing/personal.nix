# @desc: personal house: mail, calendar, chat, notes and office
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.housing.houses.personal) hm houseHomeDir runner;
    intakeDir = "${houseHomeDir}/intake";
    dirs = ["$NIX_HOUSING_REAL_HOME/Notebook" "$NIX_HOUSING_REAL_HOME/Documents" house.drop];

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
    houseOpen = house.intake.houseOpen {
      name = "house-open";
      launch = "${runner}/bin/house-personal ${hm.homeManagerConfiguration.config.home.path}/bin/libreoffice";
      dirs = map (lib.replaceStrings ["$NIX_HOUSING_REAL_HOME"] [config.home.homeDirectory]) dirs ++ [intakeDir];
      drop = intakeDir;
    };
  in {
    housing.houses.personal = {
      accent = "#d4b106";
      hm.config = {
        imports =
          house.base
          ++ [
            house.portalUrls
            portalPdf
            house.sharedDrop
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
          rwDirs = dirs ++ ["/dev/shm" "/tmp"];
        };
        # libreoffice binds its instance pipe in a hard-coded /tmp; give the house its own
        execWrappers = {
          inherit (house) privateShm;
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

    wayland.windowManager.sway.config = {
      keybindings = house.binds {
        d = "workspace 6:d; exec house-personal obsidian";
        e = "workspace 3:e; exec house-personal thunderbird";
        i = "workspace 5:s; exec kitty --class house-personal --title iamb house-personal iamb";
        v = "workspace 5:s; exec house-personal vesktop";
      };
      assigns = {
        "3:e" = [{app_id = "thunderbird";}];
        "5:s" = [
          {app_id = "org.squidowl.halloy";}
          {app_id = "signal";}
          {app_id = "vesktop";}
          {
            app_id = "house-personal";
            title = "^iamb";
          }
        ];
        "6:d" = [{app_id = "md.Obsidian";}];
      };
    };

    systemd.user.tmpfiles.rules = ["d ${intakeDir} 0700 - - -"];

    xdg.desktopEntries.house-open = {
      name = "LibreOffice [personal]";
      noDisplay = true;
      exec = "${lib.getExe houseOpen} %F";
      mimeType = officeTypes;
    };
    xdg.mimeApps.defaultApplications = lib.genAttrs officeTypes (_: "house-open.desktop");

    xdg.dataFile."applications/iamb.house-personal.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=iamb [personal]
      GenericName=Matrix Client [personal]
      Icon=iamb
      Categories=Network;InstantMessaging;Chat;
      Exec=${lib.getExe pkgs.kitty} --class house-personal --title iamb ${runner}/bin/house-personal iamb
    '';
  };
}
