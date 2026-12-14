# Layout:
#   /             tmpfs             (ephemeral)
#   /dev/sda
#     ├─ p1  bios   1M    grub core (x86 BIOS)
#     ├─ p2  ESP    512M  vfat → /boot
#     └─ p3  luks   rest
#         └─ btrfs
#             ├─ /@nix      → /nix
#             ├─ /@persist  → /persist
#             └─ /@log      → /var/log
{
  disko.devices = {
    nodev."/" = {
      fsType = "tmpfs";
      mountOptions = ["mode=755" "size=512M" "nosuid" "nodev"];
    };

    disk.main = {
      type = "disk";
      device = "/dev/sda";
      content = {
        type = "gpt";
        partitions = {
          bios = {
            priority = 1;
            size = "1M";
            type = "EF02";
          };
          ESP = {
            priority = 2;
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = ["fmask=0077" "dmask=0077"];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "luks";
              name = "crypt";
              passwordFile = "/tmp/disk.key";
              settings.allowDiscards = true;
              content = {
                type = "btrfs";
                extraArgs = ["-f"];
                subvolumes = {
                  "/@nix" = {
                    mountpoint = "/nix";
                    mountOptions = ["compress=zstd" "noatime" "nosuid" "nodev"];
                  };
                  "/@persist" = {
                    mountpoint = "/persist";
                    mountOptions = ["compress=zstd" "noatime" "nosuid" "nodev" "noexec"];
                  };
                  "/@log" = {
                    mountpoint = "/var/log";
                    mountOptions = ["compress=zstd" "noatime" "nosuid" "nodev" "noexec"];
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
