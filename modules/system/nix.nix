# @desc: Nix daemon: gc, optimise, flake registry
{...}: {
  flake.modules.nixos.nixDaemon = {
    config,
    lib,
    inputs,
    hardening,
    ...
  }: let
    maintenance =
      hardening.base
      // {
        CapabilityBoundingSet = "CAP_SYS_ADMIN CAP_SYS_PTRACE CAP_DAC_READ_SEARCH";
        RestrictNamespaces = "mnt";
        ProtectProc = "default";
        ProtectHome = "read-only";
        PrivateNetwork = true;
        PrivateDevices = true;
        RestrictAddressFamilies = "AF_UNIX";
        SystemCallArchitectures = "native";
      };
  in {
    systemd.services.nix-gc.serviceConfig =
      maintenance
      // {
        PrivateTmp = false;
        CapabilityBoundingSet = "${maintenance.CapabilityBoundingSet} CAP_DAC_OVERRIDE CAP_FOWNER";
      };
    systemd.services.nix-optimise.serviceConfig = maintenance;

    nix = let
      flakeInputs = lib.filterAttrs (_: lib.isType "flake") (removeAttrs inputs ["self"]);
      gib = n: n * 1024 * 1024 * 1024;
    in {
      optimise.automatic = true;
      gc = {
        automatic = true;
        dates = "Fri 11:00";
        options = "--delete-older-than 30d";
      };
      settings = {
        experimental-features = ["nix-command" "flakes"];
        warn-dirty = false;
        fallback = true;
        connect-timeout = 1;
        allowed-users = ["@wheel"];
        min-free = lib.mkDefault (gib 2);
        max-free = lib.mkDefault (gib 5);
      };

      channel.enable = false;
      registry = lib.mapAttrs (_: flake: {inherit flake;}) (removeAttrs flakeInputs ["nixpkgs"]);
      nixPath = lib.mapAttrsToList (n: _: "${n}=flake:${n}") flakeInputs;
    };

    assertions = [
      {
        assertion = lib.subtractLists (lib.optional config.nix.sshServe.trusted "nix-ssh") (config.nix.settings.trusted-users or ["root"]) == ["root"];
        message = "nix.settings.trusted-users grew beyond root and nix-ssh";
      }
    ];

    nixpkgs.config.allowUnfree = true;

    # Fix `man -k`
    documentation.man.cache.enable = true;
  };

  flake.modules.nixos.nixCache = {
    config,
    inputs,
    lib,
    ...
  }: {
    nix.settings.extra-trusted-public-keys =
      lib.mkIf (lib.elem config.networking.hostName inputs.self.builders.m1) [inputs.self.keys.nixBuilder.m1];
    # let
    #   inherit (inputs.self.network) cluster;
    # in
    # nix.settings = {
    #   extra-substituters = ["http://${cluster.hosts.m1}:${toString cluster.atticPort}/${cluster.atticCache}"];
    #   extra-trusted-public-keys = [
    #     "nix-cache:wnijbSpDYnfK/YTwUZg56MEOPNU48zUOyjDKXDnK6Ds="
    #     "m1-1:Ch8uFRHh+boo9N/i897dq7JogITyh87joo1OAAzoN8c="
    #   ];
    # };
  };

  flake.modules.nixos.remoteBuilds = {inputs, ...}: {
    # let
    #   inherit (inputs.self) keys;
    #   m1 = inputs.self.network.mgmt.hosts.m1;
    # in
    # sops.secrets."nix/builder-key".mode = "0400";
    #
    # programs.ssh.knownHosts.m1 = {
    #   hostNames = [m1];
    #   publicKey = keys.hosts.m1;
    # };

    nix = {
      # distributedBuilds = true;
      # buildMachines = [
      #   {
      #     hostName = m1;
      #     sshUser = "nix-ssh";
      #     sshKey = config.sops.secrets."nix/builder-key".path;
      #     protocol = "ssh-ng";
      #     system = "x86_64-linux";
      #     maxJobs = 2;
      #     supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
      #   }
      # ];
      daemonCPUSchedPolicy = "idle";
      daemonIOSchedClass = "idle";
      settings = {
        # builders-use-substitutes = true;
        max-jobs = 1;
        cores = 6;
        extra-trusted-public-keys = [inputs.self.keys.nixBuilder.m1];
      };
    };
  };
}
