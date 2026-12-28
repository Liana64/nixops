# @desc: D2 diagrams
{lib, ...}: let
  d2 = import ../_lib/d2.nix;
  fmt = pkgs:
    pkgs.writeShellApplication {
      name = "d2-fmt";
      runtimeInputs = [(d2 pkgs)];
      text = ''
        in=$(cat)
        out=$(printf '%s\n' "$in" | d2 fmt -)
        printf '%s\n' "''${out:-$in}"
      '';
    };
in {
  perSystem = {
    pkgs,
    config,
    ...
  }: let
    src = lib.fileset.toSource {
      root = ../..;
      fileset = lib.fileset.fileFilter (f: f.hasExt "d2") ../..;
    };
  in {
    packages.diagrams = pkgs.runCommand "diagrams" {nativeBuildInputs = [(d2 pkgs)];} ''
      cd ${src}
      find . -name '*.d2' | while read -r f; do
        mkdir -p "$out/$(dirname "$f")"
        d2 "$f" "$out/''${f%.d2}.svg"
      done
    '';

    checks.diagrams = config.packages.diagrams;

    checks.d2-fmt = pkgs.runCommand "d2-fmt-check" {nativeBuildInputs = [(fmt pkgs)];} ''
      [ "$(printf 'a -> b\n' | d2-fmt)" = "a -> b" ]
      [ "$(printf 'a->b\n' | d2-fmt)" = "a -> b" ]
      touch $out
    '';
  };

  flake.modules.homeManager.d2 = {
    config,
    pkgs,
    ...
  }: {
    options.d2.watchPort = lib.mkOption {
      type = lib.types.port;
      default = 8485;
    };

    config = {
      home.packages = [(d2 pkgs)];
      home.shellAliases.d2w = "d2 --watch --port ${toString config.d2.watchPort} --browser ${pkgs.writeShellScript "d2-browser" ''setsid -f xdg-open "$@" >/dev/null 2>&1''}";
    };
  };

  flake.modules.homeManager.helix = {pkgs, ...}: {
    programs.helix.languages.language = [
      {
        name = "d2";
        scope = "source.d2";
        file-types = ["d2"];
        comment-token = "#";
        formatter.command = lib.getExe (fmt pkgs);
        auto-format = true;
      }
    ];
  };
}
