# @desc: Shell LSP + linters
{...}: {
  flake.modules.homeManager = {
    helix = {
      pkgs,
      lib,
      ...
    }: {
      programs.helix = {
        languages.language-server.bash-language-server.config.bashIde.backgroundAnalysisMaxFiles = 0;

        languages.language = [
          {
            name = "bash";
            formatter = {
              command = lib.getExe pkgs.shfmt;
              args = ["-i" "2" "-ci" "-"];
            };
          }
        ];
      };
    };

    devPackages = {pkgs, ...}: {
      home.packages = with pkgs; [shellcheck shfmt];
    };
  };
}
