# @desc: language servers confined by nix-housing, keyed by helix server name (not imported; consumed by helix/lsp.nix and agentic.nix)
{
  pkgs,
  housing,
  flakePath,
}: let
  inherit ((housing.lib {inherit pkgs;})) confine;
in
  pkgs.lib.mapAttrs (name: args: confine ({inherit name;} // args)) {
    # runs whichever server it is handed
    any.name = "env";

    bash-language-server.package = pkgs.bash-language-server;
    lua-language-server.package = pkgs.lua-language-server;
    marksman = {
      package = pkgs.marksman;
      roDirs = ["/proc"];
    };
    yaml-language-server.package = pkgs.yaml-language-server;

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
