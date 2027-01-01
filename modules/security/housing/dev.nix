# @desc: dev house: agents and tooling over ~/Projects
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    lib,
    ...
  }: {
    housing.houses.dev = {
      accent = "#4b9bff";
      hm.config.imports =
        house.base
        ++ [
          house.gpgClient
          house.scratchTree
          aspects.agentic
          aspects.cliPackages
          aspects.devPackages
          aspects.dvcs
          aspects.helix
          aspects.veles
          ({config, ...}: {
            home.file.Projects.source = config.lib.file.mkOutOfStoreSymlink house.realProjects;
            agentic.workspace = lib.mkForce house.realProjects;
          })
        ];
      capabilities.namespacing.proc = true;
      capabilities.landlock =
        house.vaultClientGrants
        // {
          connectTcpPorts = [22 443];
          bindTcpPorts = [0];
          roDirs = ["/etc/claude-code"];
          roFiles = ["/var/secrets/eek/gateway-key"];
          rwDirs = [house.projects house.drop house.velesDir];
        };
    };

    systemd.user.tmpfiles.rules = ["d ${config.housing.houses.dev.houseHomeDir}/scratch 0700 - - 7d"];
  };
}
