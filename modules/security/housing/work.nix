# @desc: work house: mail, calendar, notes and office
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.housing.houses.work) capabilitiesEvaluated hm houseHomeDir runner;
    dirs = ["$NIX_HOUSING_REAL_HOME/Notebook" "$NIX_HOUSING_REAL_HOME/Documents" house.drop];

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
      launch = "${runner}/bin/house-work ${hm.homeManagerConfiguration.config.home.path}/bin/libreoffice";
      inherit (capabilitiesEvaluated.documentPortal) appId;
      dirs = [houseHomeDir] ++ map (lib.replaceStrings ["$NIX_HOUSING_REAL_HOME"] [config.home.homeDirectory]) dirs;
    };
  in {
    housing.houses.work = {
      accent = "#d4b106";
      hm.config = {
        imports =
          house.base
          ++ [
            house.portalUrls
            house.portalPdf
            house.sharedDrop
            aspects.calendar
            aspects.obsidian
            aspects.thunderbird
          ];
        home.packages = [pkgs.gimp pkgs.libreoffice];
        home.activation.linkNotebook = lib.hm.dag.entryBefore ["obsidianAdopt" "checkLinkTargets"] ''
          if [ ! -e "$HOME/Notebook" ] && [ ! -L "$HOME/Notebook" ]; then
            ln -s "$NIX_HOUSING_REAL_HOME/Notebook" "$HOME/Notebook"
          fi
        '';
        programs.thunderbird.profiles.default.settings."pdfjs.disabled" = true;
        xdg.mimeApps.defaultApplications =
          lib.genAttrs ["x-scheme-handler/mailto" "x-scheme-handler/mid" "message/rfc822"] (_: lib.mkForce "thunderbird.desktop");
        home.sessionVariables = {
          NIXOS_OZONE_WL = "1";
          XDG_SESSION_TYPE = "wayland";
        };
      };
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        namespacing.proc = true;
        documentPortal.enable = true;
        sessionDbus.talk = ["org.freedesktop.portal.*" "org.freedesktop.Notifications" "org.gnome.evolution.dataserver.*" "org.kde.StatusNotifierWatcher"];
        sessionDbus.own = ["org.gnome.Calendar" "org.mozilla.thunderbird.*"];
        landlock = {
          # Protonmail Bridge (SMTP 1025, IMAP 1143) + HTTPS (CalDAV/CardDAV/Obsidian Sync)
          connectTcpPorts = [443 1025 1143];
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
        d = "workspace 6:d; exec house-work obsidian";
        e = "workspace 3:e; exec house-work thunderbird";
      };
      assigns = {
        "3:e" = [{app_id = "thunderbird";}];
        "6:d" = [{app_id = "md.Obsidian";}];
      };
    };

    xdg.desktopEntries.house-open = {
      name = "LibreOffice [work]";
      noDisplay = true;
      exec = "${lib.getExe houseOpen} %F";
      mimeType = officeTypes;
    };
    xdg.mimeApps.defaultApplications = lib.genAttrs officeTypes (_: "house-open.desktop");
  };
}
