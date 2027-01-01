# @desc: agentic-ssh house: agentic plus vault keys and ssh
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.agentic-ssh = {
      accent = "#08979c";
      hm.config.imports = [house.gpgClient aspects.ssh];
      capabilities.landlock = house.vaultClientGrants // {connectTcpPorts = [22];};
    };
  };
}
