# @desc: JavaScript/TypeScript LSP + devshell
_: {
  flake.modules.homeManager.helix.programs.helix.languages.language = map (name: {
    inherit name;
    language-servers = ["oxfmt" "typescript-language-server" "oxlint"];
  }) ["javascript" "jsx" "typescript" "tsx"];

  perSystem = {pkgs, ...}: {
    devShells.javascript = pkgs.mkShell {
      packages = with pkgs; [
        nodejs_24
        pnpm
        typescript-language-server
      ];
    };
  };
}
