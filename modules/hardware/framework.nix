# @desc: Framework AMD AI 300 hardware module + firmware
{config, ...}: let
  inherit (config.flake.modules.nixos) hardwareTools;
in {
  flake.modules.nixos.frameworkHardware = {
    config,
    inputs,
    lib,
    pkgs,
    ...
  }: let
    passwordFirst = svc: {
      fprintAuth = true;
      rules.auth.fprintd.order = config.security.pam.services.${svc}.rules.auth.unix.order + 10;
    };
    lidOpen = pkgs.writeShellScript "lid-open" ''
      exec ${lib.getExe pkgs.gnugrep} -qs open /proc/acpi/button/lid/*/state
    '';
    fingerFirst = svc: let
      unix = config.security.pam.services.${svc}.rules.auth.unix.order;
    in {
      fprintAuth = true;
      rules.auth.lidOpen = {
        order = unix - 20;
        control = "[success=ignore default=1]";
        modulePath = "${pkgs.pam}/lib/security/pam_exec.so";
        args = ["quiet" "${lidOpen}"];
      };
      rules.auth.fprintd = {
        order = unix - 10;
        settings.timeout = 10;
      };
    };
  in {
    imports = [
      inputs.nixos-hardware.nixosModules.framework-amd-ai-300-series
      hardwareTools
    ];

    # To get the latest firmware, run:
    # $ fwupdmgr refresh
    # $ fwupdmgr update
    services.fwupd.enable = true;

    # Exposes battery charge limit, privacy switches, and LEDs as driver interfaces
    hardware.framework.enableKmod = true;
    services.fprintd.enable = true;

    security.pam.services = lib.genAttrs ["swaylock" "greetd" "login"] passwordFirst // lib.genAttrs ["sudo" "sudo-i"] fingerFirst;

    hardware.fw-fanctrl = {
      enable = true;
      config = {
        defaultStrategy = "brisk";
        strategies.brisk = {
          fanSpeedUpdateFrequency = 2;
          movingAverageInterval = 10;
          speedCurve = [
            {
              temp = 0;
              speed = 0;
            }
            {
              temp = 45;
              speed = 0;
            }
            {
              temp = 55;
              speed = 15;
            }
            {
              temp = 65;
              speed = 30;
            }
            {
              temp = 72;
              speed = 45;
            }
            {
              temp = 78;
              speed = 65;
            }
            {
              temp = 82;
              speed = 82;
            }
            {
              temp = 86;
              speed = 100;
            }
          ];
        };
      };
    };

    services.hardware.bolt.enable = true;
    environment.systemPackages = with pkgs; [
      sbctl # Sign our own EFI shim
      inotify-tools # Use inotify
    ];

    boot.kernelParams = [
      "quiet"
      "splash"
      "udev.log_level=3"
      "rd.systemd.show_status=auto"
      "video=eDP-1:1920x1200"
      "efi=disable_early_pci_dma"
      "iommu.strict=1"
      "amd_iommu=force_isolation"
    ];

    services.keyd = {
      enable = true;
      keyboards = {
        default = {
          ids = ["0001:0001:09b4e68d"];
          settings = {
            main = {
              "capslock" = "layer(control)";
            };
          };
        };
      };
    };

    # In case upstream ever changes
    systemd.services.keyd.serviceConfig = {
      PrivateNetwork = true;
      ProtectHome = true;
    };

    console = {
      font = "ter-v16n";
      packages = [pkgs.terminus_font];
    };

    # Keep boot console quiet so kernel/udev messages don't overwrite tuigreet
    boot.consoleLogLevel = 3;
    boot.initrd.verbose = false;
  };
}
