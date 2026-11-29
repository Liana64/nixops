{
  config,
  inputs,
  user,
  ...
}: let
  inherit (inputs.self.network) offsite;
  addr = offsite.hosts.offsite-1-unlock;
  link = "wg-unlock";
  credential = "network.wireguard.private.${link}";
  key = "/etc/${link}.key";
  networkctl = "${config.boot.initrd.systemd.package}/bin/networkctl";
in {
  boot.initrd = {
    availableKernelModules = ["virtio_pci" "virtio_net" "wireguard"];
    secrets.${key} = "/persist/etc/initrd/${link}.key";

    network = {
      enable = true;
      ssh = {
        enable = true;
        port = offsite.unlockPort;
        hostKeys = ["/persist/etc/initrd/ssh_host_ed25519_key"];
        authorizedKeys = inputs.self.keys.${user.name};
        extraConfig = ''
          ListenAddress ${addr}
          PubkeyAcceptedAlgorithms sk-ssh-ed25519@openssh.com
          PubkeyAuthOptions verify-required
          MaxAuthTries 2
          LoginGraceTime 20
        '';
      };
    };

    systemd = {
      users.root.shell = "/bin/systemd-tty-ask-password-agent";
      storePaths = [networkctl];

      network = {
        networks."10-wan" = config.systemd.network.networks."10-wan";
        netdevs."20-${link}" = {
          netdevConfig = {
            Kind = "wireguard";
            Name = link;
          };
          wireguardConfig = {
            PrivateKey = "@${credential}";
            ListenPort = offsite.port;
          };
          wireguardPeers = [
            {
              PublicKey = inputs.self.keys.wireguard.offsite.framework;
              AllowedIPs = ["${offsite.hosts.framework}/32"];
            }
          ];
        };
        networks."20-${link}" = {
          matchConfig.Name = link;
          address = ["${addr}/32"];
        };
      };

      services = {
        systemd-networkd = {
          after = ["initrd-nixos-copy-secrets.service"];
          serviceConfig.LoadCredential = "${credential}:${key}";
        };
        sshd = {
          unitConfig.StartLimitIntervalSec = 0;
          serviceConfig.RestartSec = 2;
        };
        "${link}-down" = {
          wantedBy = ["initrd-switch-root.target"];
          before = ["initrd-switch-root.service"];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${networkctl} delete ${link}";
          };
        };
      };
    };
  };
}
