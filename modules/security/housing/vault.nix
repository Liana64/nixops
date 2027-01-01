# @desc: vault house: gpg-agent and its keys
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    config,
    house,
    pkgs,
    ...
  }: {
    housing.houses.vault = {
      accent = "#9254de";
      hm.config = {config, ...}: {
        imports = [aspects.gpg] ++ house.minimal;
        programs.gpg.homedir = "${config.home.homeDirectory}/gnupg";
        services.gpg-agent.pinentry.package = pkgs.pinentry-qt;
      };
      capabilities = {
        wayland.enable = true;
        landlock.socketDirs = ["/run/pcscd" "/var/run/pcscd"];
      };
    };

    systemd.user.services.vault-agent = {
      Unit.Description = "gpg-agent inside the vault house";
      Service = {
        ExecStart = "${config.housing.houses.vault.runner}/bin/house-vault ${pkgs.gnupg}/bin/gpg-agent --daemon --no-detach";
        Restart = "on-failure";
        Slice = "house-vault.slice";
      };
      Unit.After = ["graphical-session.target"];
      Install.WantedBy = ["graphical-session.target"];
    };
  };
}
