# @desc: WireGuard VPN
{user, ...}: {
  flake.modules.nixos.wireguard = {
    config,
    inputs,
    pkgs,
    lib,
    hardening,
    ...
  }: let
    inherit (inputs.self.network) mgmt home clients wg0 offsite;
    anchors = map (h: {
      ip = mgmt.hosts.${h};
      key = inputs.self.keys.hosts.${h};
    }) ["n1" "n2"];
    anchorIps = map (a: a.ip) anchors;
    anchorKnownHosts = pkgs.writeText "wg-anchors-known-hosts" (
      lib.concatMapStrings (a: "${a.ip} ${a.key}\n") anchors
    );
    homeSubnets = clients.ops ++ [mgmt.subnet home.subnet];
    peer = inputs.self.keys.wireguard.home.opnsense;
    secret = name: config.sops.placeholder."network/wireguard/${name}";
    mark = toString 51820;
    offsitePeers = ["offsite-1" "offsite-1-unlock"];
    offsiteSecret = name: "network/wireguard/offsite/${name}";
    offsitePlaceholder = name: config.sops.placeholder.${offsiteSecret name};
    wireguardConfigFile = config.sops.templates."wg0.conf".path;

    # openresolv first: systemd's resolvconf symlink resolves to resolvectl
    # otherwise, hijacking wg-quick's DNS setup and rolling the tunnel back.
    wgAutoconnect = pkgs.writeShellScript "wg-autoconnect" (''
        export PATH=${lib.makeBinPath [
          pkgs.openresolv
          pkgs.networkmanager
          pkgs.iproute2
          pkgs.wireguard-tools
          pkgs.openssh
          pkgs.socat
          pkgs.gnugrep
          pkgs.coreutils
        ]}:$PATH
        export WG_CONFIG="${wireguardConfigFile}"
        export WG_MARK="${mark}"
        export WG_ANCHORS="${lib.concatStringsSep " " anchorIps}"
        export WG_HOME_SUBNETS="${lib.concatStringsSep " " homeSubnets}"
        export WG_PROBE_USER="${user.name}"
        export WG_KNOWN_HOSTS="${anchorKnownHosts}"
      ''
      + builtins.readFile ../../modules/bin/wireguard-autoconnect);
  in
    lib.mkIf config.machineSecrets {
      sops.templates."wg0.conf".content = ''
        [Interface]
        Address = ${wg0.hosts.${config.networking.hostName}}/32
        DNS = ${wg0.gateway}
        PrivateKey = ${secret "private-key"}
        FwMark = ${mark}

        [Peer]
        PublicKey = ${peer}
        PresharedKey = ${secret "preshared-key"}
        Endpoint = ${secret "endpoint"}
        AllowedIPs = 0.0.0.0/0, ::/0
      '';

      sops.secrets = lib.genAttrs (map offsiteSecret (["private-key" "endpoint" "port"] ++ map (p: "${p}.psk") offsitePeers)) (_: {});

      sops.templates."wg-offsite.conf".content =
        ''
          [Interface]
          Address = ${offsite.hosts.${config.networking.hostName}}/32
          PrivateKey = ${offsitePlaceholder "private-key"}
          FwMark = ${mark}
        ''
        + lib.concatMapStrings (name: ''

          [Peer]
          PublicKey = ${inputs.self.keys.wireguard.offsite.${name}}
          PresharedKey = ${offsitePlaceholder "${name}.psk"}
          Endpoint = ${offsitePlaceholder "endpoint"}:${offsitePlaceholder "port"}
          AllowedIPs = ${offsite.hosts.${name}}/32
        '')
        offsitePeers;

      networking.wg-quick.interfaces.wg-offsite.configFile = config.sops.templates."wg-offsite.conf".path;

      # After spending a lot of time troubleshooting issues with wireguard that only seemed
      # to affect the linux clients, it turns out that you need to reload the wireguard server
      # service whenever you add a new peer. I hope that this comment helps someone, somewhere,
      # so that you don't have to go through what I did to figure this out. It hurt.

      networking.nftables.tables.wg-probe = {
        family = "ip";
        content = ''
          chain output {
            type filter hook output priority mangle; policy accept;
            meta skuid 0 oifname != "wg0" ip daddr { ${lib.concatStringsSep ", " anchorIps} } tcp dport 22 ct mark set ${mark}
          }
          chain prerouting {
            type filter hook prerouting priority mangle; policy accept;
            iifname != "wg0" ip saddr { ${lib.concatStringsSep ", " anchorIps} } tcp sport 22 ct mark ${mark} meta mark set ct mark
          }
        '';
      };

      systemd.services.wg-autoconnect = {
        description = "Auto-toggle WireGuard by network trust";
        after = ["NetworkManager.service" "nftables.service"];
        wants = ["NetworkManager.service"];
        wantedBy = ["multi-user.target"];
        serviceConfig =
          hardening.base
          // {
            ExecStart = wgAutoconnect;
            Restart = "always";
            RestartSec = 2;
            # wg-quick sysctls src_valid_mark (full tunnel) and openresolv rewrites
            # /etc/resolv.conf in place — /proc/sys and /etc must stay writable
            ProtectKernelTunables = false;
            ProtectSystem = true;
            ProtectHome = true;
            # DAC_READ_SEARCH: the sops-managed /var/secrets tree denies plain owner
            # traversal, so caps-restricted root can't stat the config without it
            CapabilityBoundingSet = "CAP_NET_ADMIN CAP_DAC_READ_SEARCH";
            RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK" "AF_INET" "AF_INET6"];
            RestrictNamespaces = true;
            SystemCallArchitectures = "native";
          };
      };

      networking.networkmanager.unmanaged = ["interface-name:wg0" "interface-name:wg-offsite"];

      # Manual VPN toggle for waybar — wg-quick directly so it mirrors the dispatcher.
      systemd.services.vpn-toggle = {
        description = "Toggle the WireGuard tunnel";
        serviceConfig =
          hardening.base
          // {
            Type = "oneshot";
            ProtectKernelTunables = false;
            ProtectSystem = true;
            ProtectHome = true;
            CapabilityBoundingSet = "CAP_NET_ADMIN CAP_DAC_READ_SEARCH";
            RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK" "AF_INET" "AF_INET6"];
            RestrictNamespaces = true;
            SystemCallArchitectures = "native";
            ExecStart = pkgs.writeShellScript "vpn-toggle" ''
              export PATH=${pkgs.openresolv}/bin:$PATH
              if ${pkgs.iproute2}/bin/ip link show wg0 &>/dev/null; then
                ${pkgs.wireguard-tools}/bin/wg-quick down "${wireguardConfigFile}"
              else
                ${pkgs.wireguard-tools}/bin/wg-quick up "${wireguardConfigFile}"
              fi
            '';
          };
      };

      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" &&
              action.lookup("unit") == "vpn-toggle.service" &&
              action.lookup("verb") == "start" &&
              subject.isInGroup("wheel")) {
            return polkit.Result.YES;
          }
        });
      '';
    };
}
