# @desc: JavaScript/TypeScript devshell
_: {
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
