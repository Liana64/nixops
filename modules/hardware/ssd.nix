# @desc: SSD tuning (fstrim)
{...}: {
  flake.modules.nixos.ssd = {
    lib,
    config,
    utils,
    hardening,
    ...
  }: let
    scrubCfg = config.services.btrfs.autoScrub;
    scrubUnits = map (fs: "btrfs-scrub-${utils.escapeSystemdPath fs}") scrubCfg.fileSystems;
  in {
    systemd.timers = lib.mkIf scrubCfg.enable (lib.genAttrs scrubUnits (_: {
      wantedBy = ["suspend.target"];
      after = ["suspend.target"];
    }));

    services.fstrim.enable = lib.mkDefault true;
    services.smartd.enable = true;

    systemd.services = lib.mkMerge [
      {
        # NVMe SMART ioctls need CAP_SYS_ADMIN (SATA would need SYS_RAWIO);
        # wall notifications are local, so the network can go entirely
        smartd.serviceConfig =
          hardening.base
          // {
            ProtectHome = true;
            PrivateNetwork = true;
            CapabilityBoundingSet = "CAP_SYS_RAWIO CAP_SYS_ADMIN";
            RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK"];
            RestrictNamespaces = true;
            SystemCallArchitectures = "native";
          };
      }
      # scrub works through CAP_SYS_ADMIN ioctls on the mount point, never /dev
      # or the network; status lands in /var/lib/btrfs (writable under full)
      (lib.mkIf scrubCfg.enable (lib.genAttrs scrubUnits (_: {
        serviceConfig =
          hardening.base
          // {
            ProtectHome = true;
            PrivateNetwork = true;
            PrivateDevices = true;
            CapabilityBoundingSet = "CAP_SYS_ADMIN";
            RestrictAddressFamilies = "AF_UNIX";
            RestrictNamespaces = true;
            SystemCallArchitectures = "native";
          };
      })))
    ];
  };
}
