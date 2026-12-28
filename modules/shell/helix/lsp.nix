# @desc: Confine Helix language servers
{inputs, ...}: {
  flake.modules.homeManager.helix = {
    config,
    lib,
    pkgs,
    flakePath,
    ...
  }: let
    servers = import ../../_lib/lsp-servers.nix {
      inherit pkgs flakePath;
      housing = inputs.nix-housing;
    };
    ours = (pkgs.formats.toml {}).generate "languages-ours.toml" config.programs.helix.languages;
  in {
    programs.helix.languages.language-server =
      lib.mapAttrs (_: server: {command = lib.getExe server;}) (removeAttrs servers ["any"]);

    xdg.configFile."helix/languages.toml".source = lib.mkForce (pkgs.runCommand "languages.toml" {nativeBuildInputs = [pkgs.jq pkgs.yj];} ''
      yj -tj < ${pkgs.helix-unwrapped.src}/languages.toml > defaults.json
      yj -tj < ${ours} > ours.json
      jq -s --arg any ${lib.getExe servers.any} '
        (.[0]["language-server"] | map_values({command: $any, args: ([.command] + (.args // []))})) as $defaults
        | .[1] | .["language-server"] |= ($defaults * . + map_values(select(.command)))
      ' defaults.json ours.json | yj -jt > $out
    '');
  };
}
