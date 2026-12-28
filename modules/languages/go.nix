# @desc: Go devshell
# Credit: https://github.com/Anomalocaridid/dotfiles/blob/43ee161efd20091009bc7833a230bb1dcc92a301/modules/development/languages/go.nix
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
    devShells.go = pkgs.mkShell {
      packages = with pkgs; [
        go
        (writeShellScriptBin "golangci-lint" ''exec ${lib.getExe tools.golangci-lint} "$@"'')
        gopls
        gotools
      ];
    };
  };

  flake.modules.homeManager.helix = {
    pkgs,
    lib,
    ...
  }: {
    programs.helix = {
      languages.language = [
        {
          name = "go";
          auto-format = true;
          formatter.command = lib.getExe' pkgs.gotools "goimports";
        }
      ];
    };
  };
}
