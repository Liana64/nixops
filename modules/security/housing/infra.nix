# @desc: infra house: cluster and host administration
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    house,
    ...
  }: {
    housing.houses.infra = {
      accent = "#49aa19";
      hm.config.dconf.enable = false;
      hm.config.programs.zsh.initContent = ''[[ -o login ]] && cd "${house.code}/git.milberry.org/liana/home-infra"'';
      hm.config.imports =
        house.base
        ++ [
          house.gpgClient
          aspects.devPackages
          aspects.infra
          aspects.k9s
          aspects.netshoot
          aspects.ssh
          aspects.stylix
          aspects.veles
        ];
      capabilities.landlock =
        house.vaultClientGrants
        // {
          connectTcpPorts = [22 6443];
          rwDirs = [house.code house.drop house.velesDir];
        };
    };
  };
}
