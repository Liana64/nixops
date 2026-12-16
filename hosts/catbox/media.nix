{
  config,
  hardening,
  inputs,
  lib,
  pkgs,
  user,
  ...
}: let
  inherit (inputs.self.network) home clients;
  preempt = "${pkgs.systemd}/bin/systemctl start --no-block llama-preempt.service 2>/dev/null || true";
  ecpUrl = "http://${home.hosts.tv}:${toString home.tvPort}";
  tv = pkgs.writeShellScriptBin "tv" ''
    ecp() { ${pkgs.curl}/bin/curl -fsS -m 5 --retry 15 --retry-delay 1 --retry-all-errors -X POST "${ecpUrl}/$1"; }
    query() { ${pkgs.curl}/bin/curl -fsS -m 2 "${ecpUrl}/query/$1"; }
    powered() { case $(query device-info) in *"<power-mode>PowerOn</power-mode>"*) ;; *) return 1 ;; esac; }
    case $1 in
      on)
        ${preempt}
        for _ in 1 2 3 4 5; do
          ecp keypress/PowerOn
          ${pkgs.coreutils}/bin/sleep 2
          powered && exit 0
        done
        exit 1
        ;;
      off) ecp keypress/PowerOff ;;
      powered) powered ;;
      showing) powered && case $(query active-app) in *'id="tvinput.hdmi1"'*) ;; *) exit 1 ;; esac ;;
      *) ecp "$1" ;;
    esac
  '';
  tvResume = "$XDG_RUNTIME_DIR/tv-resume";
  tvServiceConfig =
    hardening.confined
    // {
      Type = "oneshot";
      DynamicUser = true;
      RestrictAddressFamilies = ["AF_INET"];
      IPAddressDeny = "any";
      IPAddressAllow = home.hosts.tv;
    };
  tile = name: icon: exec:
    pkgs.makeDesktopItem {
      inherit name icon exec;
      desktopName = name;
    };
  webapp = name: icon: url: tile name icon "plasma-bigscreen-webapp --name ${name} ${url}";
  steamosctl = "${pkgs.jovianPackages.steamos-manager}/bin/steamosctl";
  gaming = "${pkgs.systemd}/bin/systemctl --user -q is-active gamescope-session.service";
  sessionToggle = pkgs.writeShellScript "session-toggle" ''
    ${preempt}
    if ${gaming}
    then exec ${steamosctl} switch-to-desktop-mode
    else exec ${steamosctl} switch-to-game-mode
    fi
  '';
  steamMenu = "${pkgs.systemd}/bin/systemctl start steam-menu.service";
  shortcut = name: "${pkgs.systemd}/bin/busctl --user call org.kde.kglobalaccel /component/plasmashell org.kde.kglobalaccel.Component invokeShortcut s '${name}'";
  homeKey = pkgs.writeShellScript "home-key" ''
    ${preempt}
    if ${gaming}; then exec ${steamMenu}; fi
  '';
  menu = pkgs.writeShellScript "menu" ''
    ${preempt}
    if ${gaming}
    then exec ${steamMenu}
    else exec ${shortcut "Toggle Bigscreen Home Overlay"}
    fi
  '';
  settingsShortcut = pkgs.writeShellScript "bigscreen-settings" ''
    ${preempt}
    exec ${shortcut "Toggle Bigscreen Settings"}
  '';
  flircKeys = pkgs.writeText "flirc-keys.conf" ''
    KEY_HOMEPAGE 1 ${homeKey}
    KEY_PROG1 1 ${sessionToggle}
    KEY_PROG2 1 ${menu}
    KEY_PROG3 1 ${settingsShortcut}
  '';
  flirc = ''ATTRS{idVendor}=="20a0", ATTRS{idProduct}=="0006"'';
  wolWakeDir = "/run/wol-wake";
  nicCount = ''
    nic_count() {
      c=
      read -r c </sys/class/net/enp7s0/device/power/wakeup_active_count || true
      printf '%s\n' "''${c:-0}"
    }
  '';
  wolWakeServiceConfig =
    hardening.confined
    // {
      Type = "oneshot";
      RestrictAddressFamilies = "none";
      IPAddressDeny = "any";
      RuntimeDirectory = "wol-wake";
      RuntimeDirectoryMode = "0755";
      RuntimeDirectoryPreserve = true;
      UMask = "0022";
    };
  icons = {
    youtube = pkgs.runCommand "youtube.svg" {} "cp ${pkgs.papirus-icon-theme}/share/icons/Papirus/64x64/apps/youtube.svg $out";
  };
in {
  jovian.steam.desktopSession = "plasma-bigscreen-wayland";
  nixpkgs.overlays = [
    (_: prev: {
      kdePackages = prev.kdePackages.overrideScope (_: p: {
        plasma-bigscreen = p.plasma-bigscreen.overrideAttrs (o: {
          buildInputs = lib.remove prev.libcec o.buildInputs;
          patches = (o.patches or []) ++ [../../patches/0004-plasma-bigscreen-misc-row.patch ../../patches/0005-plasma-bigscreen-ignore-steam.patch ../../patches/0006-plasma-bigscreen-remove-search.patch];
          postPatch =
            (o.postPatch or "")
            + ''
              substituteInPlace containments/homescreen/package/contents/ui/launcher/LauncherHome.qml \
                --replace-fail @misc@ '${builtins.toJSON ["steam.desktop" "systemsettings.desktop" "org.kde.kdeconnect.app.desktop" "syncthing-ui.desktop" "thunar.desktop" "llama-stop.desktop"]}' \
                --replace-fail 'visible: Plasmoid.configuration.showRecent && count > 0' 'visible: false'
            '';
        });
      });
      jellyfin-desktop = prev.jellyfin-desktop.overrideAttrs (o: {
        cmakeFlags = (o.cmakeFlags or []) ++ ["-DENABLE_CEC=OFF"];
        patches = (o.patches or []) ++ [../../patches/0007-jellyfin-desktop-raise-window.patch];
      });
    })
  ];
  programs.kde-pim.enable = false;
  programs.ydotool.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "steam-menu.service" &&
          action.lookup("verb") == "start" &&
          subject.user == "home") {
        return polkit.Result.YES;
      }
    });
  '';

  services = {
    desktopManager.plasma6.enable = true;
    displayManager = {
      sessionPackages = [pkgs.kdePackages.plasma-bigscreen];
      defaultSession = lib.mkForce config.jovian.steam.desktopSession;
    };
    udev = {
      packages = [
        (pkgs.writeTextDir "lib/udev/rules.d/70-flirc.rules" ''
          ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ${flirc}, ATTR{power/wakeup}="enabled", ATTR{../power/wakeup}="enabled"
          SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_INPUT_KEYBOARD}=="1", ${flirc}, SYMLINK+="input/flirc", TAG+="uaccess", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="flirc-keys.service"
        '')
      ];
      extraHwdb = ''
        evdev:input:b0003v20A0p0006*
         KEYBOARD_KEY_7004a=homepage
         KEYBOARD_KEY_70041=sleep
         KEYBOARD_KEY_70042=prog1
         KEYBOARD_KEY_70043=prog2
         KEYBOARD_KEY_70044=prog3
      '';
    };
    sunshine.settings.global_prep_cmd = builtins.toJSON [
      {
        do = "${pkgs.writeShellScript "sunshine-prep" ''
          ${preempt}
          rm -f "${tvResume}"
          if ${tv}/bin/tv powered; then
            touch "${tvResume}"
            ${tv}/bin/tv off || true
          fi
        ''}";
        undo = "${pkgs.writeShellScript "sunshine-undo" ''
          rm "${tvResume}" 2>/dev/null || exit 0
          exec ${tv}/bin/tv on
        ''}";
      }
    ];
  };

  systemd = {
    services."drkonqi-coredump-processor@".enable = false;
    user.services.tv-output = {
      description = "Scale the TV and mirror the Sunshine output onto it";
      wantedBy = ["plasma-workspace.target"];
      after = ["plasma-kwin_wayland.service"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.kdePackages.libkscreen}/bin/kscreen-doctor output.DP-3.scale.2 output.HDMI-A-1.mirror.DP-3";
      };
    };
    user.services.kdeconnectd = {
      description = "KDE Connect in the Steam session";
      wantedBy = ["gamescope-session.service"];
      partOf = ["gamescope-session.service"];
      serviceConfig.ExecStart = "${pkgs.kdePackages.kdeconnect-kde}/bin/kdeconnectd";
    };
    user.services.flirc-keys = {
      description = "Flirc remote actions";
      bindsTo = ["dev-input-flirc.device"];
      after = ["dev-input-flirc.device"];
      unitConfig.ConditionUser = "home";
      serviceConfig = {
        ExecStart = "${pkgs.triggerhappy}/bin/thd --triggers ${flircKeys} --deviceglob /dev/input/flirc";
        NoNewPrivileges = true;
        LockPersonality = true;
        RestrictRealtime = true;
        RestrictAddressFamilies = "AF_UNIX";
        SystemCallArchitectures = "native";
      };
    };
    user.services.gamescope-session.serviceConfig.ExecStartPre = "-${pkgs.systemd}/bin/systemctl --user stop app-org.kde.plasma.bigscreen.inputhandler@*.service";
    tmpfiles.rules = [
      "D /home/home/.local/share/applications 0555 home users -"
      "L+ /usr/share/wallpapers - - - - /run/current-system/sw/share/wallpapers"
      # config.d is read last, overriding what Steam writes to config.toml
      "d /home/home/.config/cecd - home users -"
      "L+ /home/home/.config/cecd/config.d/nixos.toml - - - - ${(pkgs.formats.toml {}).generate "cecd.toml" {
        osd_name = "catbox";
        wake_tv = false;
        suspend_tv = false;
        allow_standby = false;
      }}"
    ];
    services.steam-menu = {
      description = "Press Ctrl+1 to open the Steam menu";
      requires = ["ydotoold.service"];
      after = ["ydotoold.service"];
      environment.YDOTOOL_SOCKET = config.environment.variables.YDOTOOL_SOCKET;
      serviceConfig =
        hardening.airgapped
        // {
          Type = "oneshot";
          DynamicUser = true;
          SupplementaryGroups = [config.programs.ydotool.group];
          ExecStart = "${pkgs.ydotool}/bin/ydotool key 29:1 2:1 2:0 29:0";
          IPAddressDeny = "any";
        };
    };
    services.wol-wake-snapshot = {
      description = "Record wakeup counters before suspend";
      wantedBy = ["sleep.target"];
      before = ["sleep.target"];
      script = ''
        set -eu
        ${nicCount}
        rm -f ${wolWakeDir}/active
        nic_count >${wolWakeDir}/pre
      '';
      serviceConfig = wolWakeServiceConfig;
    };
    services.wol-wake-detect = {
      description = "Detect Wake-on-LAN boot or resume";
      wantedBy = ["multi-user.target" "suspend.target"];
      after = ["suspend.target"];
      before = ["tv-wake.service"];
      restartIfChanged = false;
      script = ''
        set -eu
        ${nicCount}
        if [ -r ${wolWakeDir}/pre ]; then
          read -r nic_pre <${wolWakeDir}/pre
          rm -f ${wolWakeDir}/pre
          nic_post=$(nic_count)
          echo "resume: enp7s0 $nic_pre->$nic_post"
          if [ "$nic_post" -gt "$nic_pre" ]; then
            printf 'resume\n' >${wolWakeDir}/active
          else
            rm -f ${wolWakeDir}/active
          fi
        else
          wake=$(${pkgs.dmidecode}/bin/dmidecode -t 1)
          case $wake in
            *"Wake-up Type: PCI PME#"*)
              echo "boot: PCI PME# (WoL)"
              printf 'boot\n' >${wolWakeDir}/active
              ;;
            *)
              echo "boot: non-WoL"
              rm -f ${wolWakeDir}/active
              ;;
          esac
        fi
      '';
      serviceConfig = wolWakeServiceConfig;
    };
    services.tv-wake = {
      description = "Wake the TV and switch it to catbox";
      wantedBy = ["multi-user.target" "suspend.target"];
      after = ["network-online.target" "suspend.target" "wol-wake-detect.service"];
      wants = ["network-online.target"];
      unitConfig.ConditionPathExists = "!${wolWakeDir}/active";
      serviceConfig =
        tvServiceConfig
        // {
          ExecStartPre = "+${pkgs.systemd}/bin/systemctl start --no-block llama-preempt.service";
          ExecStart = "${tv}/bin/tv on";
        };
    };
    services.tv-sleep = {
      description = "Turn off the TV if it shows catbox";
      wantedBy = ["sleep.target"];
      before = ["sleep.target"];
      serviceConfig =
        tvServiceConfig
        // {
          ExecStart = pkgs.writeShellScript "tv-sleep" ''
            if ${tv}/bin/tv showing; then exec ${tv}/bin/tv off; fi
          '';
        };
    };
  };

  networking.firewall.extraInputRules = ''
    ip saddr { ${lib.concatStringsSep ", " ([home.subnet] ++ clients.${user.name})} } meta l4proto { tcp, udp } th dport 1714-1764 accept
  '';

  environment = {
    plasma6.excludePackages = with pkgs.kdePackages; [ark discover dolphin dolphin-plugins elisa gwenview khelpcenter konsole okular qrca spectacle];
    etc."xdg/applications-blacklistrc".text = lib.generators.toINI {} {
      # plasma-bigscreen will overwrite this blacklist unless we make it immutable
      Applications."blacklist[$i]" = lib.concatStringsSep "," [
        "com.vysp3r.ProtonPlus"
        "cups"
        "dev.lizardbyte.app.Sunshine"
        "kdesystemsettings"
        "LocalSend"
        "net.retrodeck.retrodeck.Configurator"
        "nixos-manual"
        "org.jellyfin.JellyfinDesktop"
        "org.kde.drkonqi.coredump.gui"
        "org.kde.kdeconnect.nonplasma"
        "org.kde.kdeconnect.sms"
        "org.kde.kate"
        "org.kde.kinfocenter"
        "org.kde.kmenuedit"
        "org.kde.kwalletmanager"
        "org.kde.kwrite"
        "org.kde.plasma.bigscreen.inputhandler"
        "org.kde.plasma-systemmonitor"
        "org.kde.plasma.bigscreen.uvcviewer"
        "org.kde.plasma.emojier"
        "PCSX2"
        "plasma-bigscreen-swap-session"
        "protontricks"
        "thunar-bulk-rename"
        "thunar-settings"
      ];
    };
    etc."xdg/kwinrc".text = lib.generators.toINI {} {
      Wayland."InputMethod[$i]" = "/run/current-system/sw/share/applications/org.kde.plasma.keyboard.desktop";
    };
    etc."xdg/kdeglobals".text = lib.generators.toINI {} {
      General = {
        "font[$i]" = "Noto Sans,16";
        "menuFont[$i]" = "Noto Sans,16";
        "toolBarFont[$i]" = "Noto Sans,14";
        "smallestReadableFont[$i]" = "Noto Sans,12";
      };
      WM."activeFont[$i]" = "Noto Sans,16";
    };
    systemPackages = [
      tv
      pkgs.kdePackages.plasma-bigscreen
      pkgs.kdePackages.kdeconnect-kde
      pkgs.jellyfin-desktop
      (pkgs.makeDesktopItem {
        name = "Jellyfin";
        desktopName = "Jellyfin";
        icon = "org.jellyfin.JellyfinDesktop";
        exec = "env SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x0000/0x0000 ${lib.getExe pkgs.jellyfin-desktop} --fullscreen --tv";
      })
      (webapp "YouTube" icons.youtube "--agent \"Mozilla/5.0 (Linux; Android 12) Cobalt/22.2.3-gold (PS4)\" https://www.youtube.com/tv")
      (tile "SteamOS" "steam" "${pkgs.jovianPackages.steamos-manager}/bin/steamosctl switch-to-game-mode")
      (tile "llama-stop" "process-stop" "llama-stop")
    ];
  };
}
