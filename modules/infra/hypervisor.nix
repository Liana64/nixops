# @desc: Libvirt/ZFS hypervisor base: sanoid, scrub, smartd, exporters
{user, ...}: {
  flake.modules.nixos.hypervisor = {
    config,
    inputs,
    options,
    pkgs,
    lib,
    hardening,
    ...
  }: let
    zfsJob = hardening.zfs // {CapabilityBoundingSet = "CAP_SYS_ADMIN";};
    cpu = config.hypervisor.cpu;
  in {
    imports = [inputs.nixvirt.nixosModules.default];

    options.hypervisor.cpu = lib.mkOption {type = lib.types.enum ["intel" "amd"];};

    config =
      lib.optionalAttrs (options ? motd) {
        motd.commands = [
          ["virsh -c qemu:///system list --all" "VMs"]
          ["virsh -c qemu:///system console <vm>" "serial console + sd-boot menu, Ctrl+] exits"]
          ["zpool status -x" "pool health"]
          ["zfs list -t snapshot" "sanoid snapshots"]
        ];
      }
      // {
        _module.args.libvirt = import ../_lib/libvirt {inherit inputs pkgs lib;};

        virtualisation = {
          libvirtd = {
            qemu.runAsRoot = false;
            onBoot = "ignore";
            onShutdown = "shutdown";
          };
          libvirt = {
            enable = true;
            swtpm.enable = true;
          };
        };

        users.users.${user.name}.extraGroups = ["libvirtd"];

        security.lockKernelModules = true;

        boot = {
          kernelModules = [
            "bridge"
            "configfs"
            "fuse"
            "ip6t_rpfilter"
            "ipt_rpfilter"
            "nft_compat"
            "tap"
            "tun"
            "vhost_net"
            "xt_conntrack"
            "xt_pkttype"
            "xt_tcpudp"
            "zram"
          ];
          supportedFilesystems = ["zfs"];
          zfs.devNodes = "/dev/disk/by-id";
          zfs.forceImportRoot = false;
          kernelParams = lib.optional (cpu == "intel") "intel_iommu=on" ++ ["efi=disable_early_pci_dma"];
        };

        hardware.cpu.intel.updateMicrocode = cpu == "intel";
        hardware.cpu.amd.updateMicrocode = cpu == "amd";

        networking.firewall.interfaces.mgmt.allowedTCPPorts = [22 9100 9134 9633];

        zramSwap = {
          enable = true;
          memoryPercent = 10;
        };

        environment.systemPackages = [pkgs.smartmontools];

        services = {
          openssh.enable = true;
          zfs.autoScrub = {
            enable = true;
            interval = "monthly";
          };
          zfs.trim.enable = true;
          sanoid = {
            enable = true;
            templates.daily = {
              autosnap = true;
              autoprune = true;
              hourly = 0;
              daily = 7;
              monthly = 0;
            };
          };
          smartd.enable = true;
          prometheus.exporters = {
            node = {
              enable = true;
              enabledCollectors = ["systemd"];
              extraFlags = [
                "--collector.textfile.directory=/var/lib/zfs-metrics"
                "--collector.systemd.unit-include=(restic-.*|sanoid|nix-store-verify|store-ro|zfs-scrub|zpool-trim|zfs-zed|smartd|nfs-server|nfs-ganesha|atticd|attic-metrics)\\.service"
              ];
            };
            smartctl.enable = true;
            zfs = {
              enable = true;
              extraFlags = ["--properties.dataset-filesystem=available,logicalused,quota,refquota,referenced,used,usedbydataset,usedbysnapshots,written"];
            };
          };
        };

        systemd = {
          tmpfiles.rules = ["d /var/lib/zfs-metrics 0755 root root"];
          services.zfs-scrub.serviceConfig = zfsJob;
          services.zpool-trim.serviceConfig = zfsJob;
          services.zfs-zed.serviceConfig = zfsJob;
          services.sanoid.serviceConfig = hardening.zfs;
          services.smartd.serviceConfig =
            hardening.base
            // {
              ProtectSystem = "strict";
              ProtectHome = true;
              ProtectControlGroups = true;
              RestrictNamespaces = true;
              SystemCallArchitectures = "native";
              CapabilityBoundingSet = "CAP_SYS_ADMIN CAP_SYS_RAWIO";
              RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK"];
              IPAddressDeny = "any";
            };
          services.systemd-rfkill.enable = false;
          sockets.systemd-rfkill.enable = false;
          services.zfs-snapshot-metrics = {
            path = [config.boot.zfs.package pkgs.gawk];
            serviceConfig =
              hardening.confined
              // {
                Type = "oneshot";
                PrivateDevices = false;
                IPAddressDeny = "any";
                RestrictAddressFamilies = ["AF_UNIX"];
                ReadWritePaths = ["/var/lib/zfs-metrics"];
                UMask = "0022";
              };
            script = ''
              d=/var/lib/zfs-metrics
              {
                zfs list -Hpo name -t filesystem
                echo ---
                zfs list -Hpo name,creation -t snapshot
              } | awk -F'\t' '
                /^---$/ {snap = 1; next}
                !snap {count[$1] = 0; next}
                {split($1, a, "@"); count[a[1]]++; if ($2 > latest[a[1]]) latest[a[1]] = $2}
                END {
                  print "# HELP zfs_snapshot_count Snapshots per dataset."
                  print "# TYPE zfs_snapshot_count gauge"
                  for (ds in count) printf "zfs_snapshot_count{dataset=\"%s\"} %d\n", ds, count[ds]
                  print "# HELP zfs_snapshot_latest_time_seconds Creation time of the newest snapshot."
                  print "# TYPE zfs_snapshot_latest_time_seconds gauge"
                  for (ds in latest) printf "zfs_snapshot_latest_time_seconds{dataset=\"%s\"} %d\n", ds, latest[ds]
                }
              ' >$d/zfs-snapshots.prom.tmp
              mv $d/zfs-snapshots.prom.tmp $d/zfs-snapshots.prom
            '';
          };
          timers.zfs-snapshot-metrics = {
            wantedBy = ["timers.target"];
            timerConfig = {
              OnBootSec = "2min";
              OnUnitActiveSec = "15min";
            };
          };
        };
      };
  };
}
