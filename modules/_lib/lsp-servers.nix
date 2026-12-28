# @desc: language servers confined by nix-housing, keyed by helix server name (not imported; consumed by helix/lsp.nix and agentic.nix)
{
  pkgs,
  housing,
  flakePath,
}: let
  inherit (pkgs) lib;
  inherit ((housing.lib {inherit pkgs;})) confine;
in
  lib.mapAttrs (name: args: confine ({inherit name;} // args)) {
    # runs whichever server it is handed
    any.name = "env";

    bash-language-server.package = pkgs.bash-language-server;
    lua-language-server.package = pkgs.lua-language-server;
    marksman = {
      package = pkgs.marksman;
      roDirs = ["/proc"];
    };
    # schemas are fetched out here, into a cache the server can read but not plant symlinks in
    yaml-language-server = {
      package = pkgs.yaml-language-server.overrideAttrs (old: {
        postInstall =
          (old.postInstall or "")
          + ''
            substituteInPlace $out/lib/node_modules/yaml-language-server/out/server/src/languageservice/services/schemaRequestHandler.js \
              --replace-fail "if (scheme === 'http' || scheme === 'https') {" \
              "if (scheme === 'http' || scheme === 'https') { return fs.readFile((0, path_1.join)(process.env.YAML_SCHEMAS, encodeURIComponent(uri)), 'UTF-8');"
          '';
      });
      prelude = ''
        export YAML_SCHEMAS=''${XDG_CACHE_HOME:-$HOME/.cache}/yaml-schemas
        ${pkgs.coreutils}/bin/mkdir -p "$YAML_SCHEMAS"
        { [ -z "$root" ] || ${lib.getExe pkgs.ripgrep} --no-config --hidden -oIN -g '*.{yaml,yml}' -r '$1' '^\s*#.*\$schema=(https://[^\s#]+)' "$root" || true; } \
          | ${lib.getExe pkgs.nodejs} ${../bin/yaml-schemas.js} "$YAML_SCHEMAS" || true
      '';
      roDirs = ["$YAML_SCHEMAS"];
    };

    gopls = {
      package = pkgs.gopls;
      prelude = ''
        export GOMODCACHE=''${GOMODCACHE:-''${GOPATH:-$HOME/go}/pkg/mod} GOPROXY=off
      '';
      roDirs = ["$GOMODCACHE"];
    };

    nixd = {
      package = pkgs.nixd;
      # its own client poll, against getppid; 0 is always alive and stdin EOF still ends it
      args = ["--clientProcessId=0"];
      # the system registry pins nixpkgs, the global one is a download
      prelude = ''
        export NIX_CONFIG="''${NIX_CONFIG:-}"$'\nflake-registry ='
      '';
      roDirs = [flakePath "/etc/nix"];
      socketFiles = ["/nix/var/nix/daemon-socket/socket"];
    };

    # target/ stays private: artifacts built in here must never be run by an outside cargo
    rust-analyzer = {
      package = pkgs.rust-analyzer;
      prelude = ''
        export CARGO_SHARED=''${CARGO_HOME:-$HOME/.cargo}
        export CARGO_HOME=$CONFINE_HOME/cargo CARGO_TARGET_DIR=$CONFINE_HOME/target CARGO_NET_OFFLINE=true
        ${pkgs.coreutils}/bin/mkdir -p "$CARGO_HOME"/{registry,git}
        ${pkgs.coreutils}/bin/ln -sfn "$CARGO_SHARED"/registry/{cache,index} "$CARGO_HOME/registry"
        ${pkgs.coreutils}/bin/ln -sfn "$CARGO_SHARED/git/db" "$CARGO_HOME/git"
      '';
      roDirs = ["$CARGO_SHARED/registry/cache" "$CARGO_SHARED/registry/index" "$CARGO_SHARED/git/db"];
    };
  }
