# Build the installer ISO in the cwd
[group('hardware')]
installer *args:
    cd {{ invocation_directory() }} && nix-build-installer {{ args }}

# Update firmware
[group('hardware')]
firmware:
    -fwupdmgr refresh
    fwupdmgr update

# Wake catbox
[group('hardware')]
catbox-on:
    #!/usr/bin/env sh
    set -eu
    set -- $(nix eval --raw {{ nixops_path }}#network.home --apply 'h: "${h.hosts.catbox} ${h.macs.catbox}"')
    nix run nixpkgs#wakeonlan -- -i "$1" "$2"

# Report SMART health
[group('hardware')]
smart:
    sudo smartctl -a /dev/nvme0n1
