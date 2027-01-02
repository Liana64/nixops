{
  inputs,
  flakePath,
  user,
  ...
}: let
  inherit (inputs.self.network) mgmt;
  localsendPort = 53317;
in {
  imports = [
    # inputs.disko.nixosModules.disko
    # ./disko.nix
    ./hardware-configuration.nix
  ];

  networking.hostName = "framework";
  theme = "kanagawa";
  impermanence = false;
  nushell = false;
  machineSecrets = true;

  networking.networkmanager.ensureProfiles.profiles = let
    mgmtVlan = id: parent: {
      connection = {
        inherit id;
        type = "vlan";
        interface-name = "${parent}.99";
      };
      vlan = {
        inherit parent;
        id = 99;
      };
      ipv4 = {
        method = "manual";
        address1 = mgmt.cidr.framework;
        never-default = true;
      };
      ipv6.method = "disabled";
    };
  in {
    mgmt = mgmtVlan "mgmt" "enp95s0";
    mgmt-usb = mgmtVlan "mgmt-usb" "enp195s0f0u2";
  };

  boot.kernel.sysctl = {
    "net.ipv4.conf.all.arp_ignore" = 1;
    "net.ipv4.conf.all.arp_announce" = 2;
  };

  systemd.tmpfiles.rules = [
    "d ${flakePath} 0700 ${user.name} users -"
    "d /nix/secretstore 0700 ${user.name} users -"
  ];

  zramSwap.enable = true;

  services.btrfs.autoScrub = {
    enable = true;
    interval = "Fri *-*-1..7 10:00:00";
  };

  networking.firewall = {
    allowedTCPPorts = [localsendPort];
    allowedUDPPorts = [localsendPort];
  };

  # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "23.05";
}
