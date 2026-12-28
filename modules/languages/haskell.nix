# @desc: Haskell devshell
{inputs, ...}: {
  perSystem = {
    pkgs,
    lib,
    ...
  }: let
    tools = import ../_lib/lsp-servers.nix {
      inherit pkgs;
      housing = inputs.nix-housing;
    };
  in {
    devShells.haskell = pkgs.mkShell {
      packages = with pkgs; [
        cabal-install
        ghc
        haskell-language-server
        (writeShellScriptBin "hlint" ''exec ${lib.getExe tools.hlint} "$@"'')
        ormolu
      ];
    };
  };

  flake.modules.homeManager.helix = {
    programs.helix.languages.language = [
      {
        name = "haskell";
        auto-format = true;
      }
    ];
  };
}
