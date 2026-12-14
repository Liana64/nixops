{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (inputs.self.network) offsite cluster;
  keys = inputs.self.keys.wireguard.offsite;
  wan = "en*";

  peers = {
    opnsense = ["${offsite.hosts.opnsense}/32" cluster.subnet];
    framework = ["${offsite.hosts.framework}/32"];
  };
  admins = [offsite.hosts.framework];
  subscribers = admins ++ [offsite.hosts.opnsense];
  addr = offsite.hosts.${config.networking.hostName};
  psk = name: "network/wireguard/${name}.psk";
  port = config.sops.placeholder."network/wireguard/port";
  portNft = config.sops.templates."wg-port.nft".path;

  egress = {
    systemd-resolve = "tcp dport 853";
    chrony = "meta l4proto { tcp, udp } th dport { 123, 4460 }";
    acme = "meta l4proto { tcp, udp } th dport { 53, 443 }";
  };
in {
  networking = {
    useDHCP = false;
    useNetworkd = true;
    firewall.enable = false;
    nftables = {
      enable = true;
      tables.filter = {
        family = "inet";
        content = ''
          include "${portNft}"

          chain input {
            type filter hook input priority filter; policy drop;
            ct state established,related accept
            ct state invalid drop
            iif lo accept
            iifname "${wan}" udp dport $wgport accept
            iifname "wg0" meta l4proto { icmp, ipv6-icmp } accept
            iifname "wg0" ip saddr { ${lib.concatStringsSep ", " admins} } tcp dport { 22, 2222, 3000 } accept
            iifname "wg0" ip saddr { ${lib.concatStringsSep ", " (subscribers ++ cluster.nodes)} } tcp dport 2586 accept
            limit rate 10/minute log prefix "nft-in-drop: " level warn
          }

          chain forward {
            type filter hook forward priority filter; policy drop;
          }

          chain output {
            type filter hook output priority filter; policy drop;
            ct state established,related accept
            ct state invalid drop
            oif lo accept
            oifname "wg0" accept
            oifname "${wan}" udp sport $wgport accept
            oifname "${wan}" udp sport 68 udp dport 67 accept
            ${lib.concatStrings (lib.mapAttrsToList (user: rule: ''
              oifname "${wan}" meta skuid ${user} ${rule} accept
            '')
            egress)}
            limit rate 10/minute log prefix "nft-out-drop: " level warn
          }

          chain prerouting {
            type nat hook prerouting priority dstnat;
            iifname "wg0" tcp dport 443 redirect to :3000
          }
        '';
      };
    };
  };

  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNS = ["9.9.9.9#dns.quad9.net" "149.112.112.112#dns.quad9.net"];
      DNSSEC = true;
      DNSOverTLS = true;
      FallbackDNS = [];
      LLMNR = false;
      MulticastDNS = false;
    };
  };

  sops.secrets = lib.genAttrs (["network/wireguard/offsite-1.key" "network/wireguard/port"] ++ map psk (lib.attrNames peers)) (_: {
    owner = "systemd-network";
    mode = "0400";
    restartUnits = ["systemd-networkd.service"];
  });

  sops.templates = {
    "wg-port.nft" = {
      content = "define wgport = ${port}\n";
      restartUnits = ["nftables.service"];
    };
    "wg-port.netdev" = {
      content = ''
        [WireGuard]
        ListenPort = ${port}
      '';
      owner = "systemd-network";
      restartUnits = ["systemd-networkd.service"];
    };
  };

  networking.nftables.preCheckRuleset = ''
    sed -e 's|include "${portNft}"|define wgport = 1|' -e 's/skuid [a-z-]*/skuid root/' -i ruleset.conf
  '';

  environment.etc."systemd/network/20-wg0.netdev.d/port.conf".source = config.sops.templates."wg-port.netdev".path;

  boot.kernelModules = ["wireguard"];

  systemd.network = {
    enable = true;
    networks."10-wan" = {
      matchConfig.Name = wan;
      networkConfig = {
        DHCP = "ipv4";
        IPv6AcceptRA = false;
        LinkLocalAddressing = "no";
      };
      dhcpV4Config.UseDNS = false;
    };

    netdevs."20-wg0" = {
      netdevConfig = {
        Kind = "wireguard";
        Name = "wg0";
      };
      wireguardConfig = {
        PrivateKeyFile = config.sops.secrets."network/wireguard/offsite-1.key".path;
        RouteTable = "main";
      };
      wireguardPeers =
        lib.mapAttrsToList (name: allowed: {
          PublicKey = keys.${name};
          PresharedKeyFile = config.sops.secrets.${psk name}.path;
          AllowedIPs = allowed;
        })
        peers;
    };
    networks."20-wg0" = {
      matchConfig.Name = "wg0";
      address = ["${addr}/32"];
    };
  };
}
