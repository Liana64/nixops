# @desc: Confine everything Helix spawns for a language: servers, formatters, debuggers
{inputs, ...}: {
  flake.modules.homeManager.helix = {
    config,
    lib,
    pkgs,
    ...
  }: let
    servers = import ../../_lib/lsp-servers.nix {
      inherit pkgs;
      inherit (config.nixd) flakePath;
      housing = inputs.nix-housing;
    };
    ours = (pkgs.formats.toml {}).generate "languages-ours.toml" config.programs.helix.languages;
  in {
    # a repo's own .helix/ would be merged over ours, replacing any confined command
    programs.helix.package = pkgs.helix.override {
      helix-unwrapped = pkgs.helix-unwrapped.overrideAttrs (old: {
        postPatch =
          (old.postPatch or "")
          + ''
            substituteInPlace helix-loader/src/config.rs \
              --replace-fail 'crate::find_workspace().0.join(".helix"),' ""
            substituteInPlace helix-term/src/config.rs \
              --replace-fail 'fs::read_to_string(helix_loader::workspace_config_file())' \
              'Err::<String, _>(std::io::Error::from(std::io::ErrorKind::NotFound))'
          '';
      });
    };

    programs.helix.languages.language-server =
      lib.mapAttrs (_: server: {command = lib.getExe server;}) (removeAttrs servers ["any" "golangci-lint" "hlint"]);

    xdg.configFile."helix/languages.toml".source = lib.mkForce (pkgs.runCommand "languages.toml" {nativeBuildInputs = [pkgs.jq pkgs.remarshal];} ''
      toml2json < ${pkgs.helix-unwrapped.src}/languages.toml > defaults.json
      toml2json < ${ours} > ours.json
      jq -s --arg any ${lib.getExe servers.any} '
        def confined: {command: $any, args: ([.command] + (.args // []))};
        (.[0]["language-server"] | map_values(confined)) as $servers
        | (.[0].language | map({name, formatter, debugger} | with_entries(select(.value)))) as $languages
        | .[1]
        | .["language-server"] |= ($servers * . + map_values(select(.command)))
        | .language |= ($languages + . | group_by(.name) | map(add | select(length > 1)
            | (.formatter, .debugger | select(.command?)) |= (. + confined)))
      ' defaults.json ours.json | json2toml > $out
    '');
  };
}
