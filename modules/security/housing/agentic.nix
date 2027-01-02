# @desc: agentic houses: agents confined to their own work tree (agentic-ssh.nix extends the second)
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    lib,
    ...
  }: let
    names = ["agentic" "agentic-ssh"];
    homeDir = name: config.housing.houses.${name}.houseHomeDir;
  in {
    housing.houses = lib.genAttrs names (name: {
      accent = lib.mkDefault "#13a8a8";
      hm.config.imports =
        house.base
        ++ [
          aspects.agentic
          aspects.cliPackages
          aspects.devPackages
          aspects.helix
          aspects.veles
          {
            agentic.workspace = lib.mkForce "${homeDir name}/work";
            agentic.additionalDirectories = ["${house.realCode}/git.milberry.org/liana/docs"];
            agentic.antigravity.enable = true;
            nixd.flakePath = "${homeDir name}/work/nixops";
            agentic.claude.permissions.allow = lib.optionals (name == "agentic") (
              map (cmd: "Bash(${cmd} *)") [
                "nix derivation show"
                "nix flake show"
                "nix log"
                "nix path-info"
                "nix why-depends"
                "nix-instantiate --parse"
              ]
            );
          }
          house.scratchTree
        ];
      capabilities = {
        namespacing.proc = true;
        landlock = {
          connectTcpPorts = [443];
          bindTcpPorts = [0];
          roDirs = ["/etc/claude-code"];
          roFiles = ["/var/secrets/eek/gateway-key"];
          rwDirs = [house.drop house.velesDir "${house.code}/git.milberry.org/liana/docs"];
          # fixed-output derivations fetch daemon-side, outside landlock — the 443 limit is not an exfiltration boundary
          socketFiles = ["/nix/var/nix/daemon-socket/socket"];
        };
      };
    });

    systemd.user.tmpfiles.rules =
      lib.concatMap (name: [
        "d ${homeDir name}/work 0700 - - -"
        "d ${homeDir name}/scratch 0700 - - 7d"
      ])
      names;
  };
}
