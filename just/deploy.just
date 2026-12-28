_nh verb host local:
    #!/usr/bin/env sh
    set -e
    [ -n "{{ verb }}" ] || exit 0
    h={{ host }}
    b=
    # read -r sys cache <<EOF
    # $(nix eval --raw "{{ nixops_path }}#nixosConfigurations.${h:-$(hostname)}.config" --apply 'c: "${c.nixpkgs.hostPlatform.system} ${toString (c.nix.settings.extra-substituters or [])}"')
    # EOF
    # [ "$sys" = x86_64-linux ] && [ -z "{{ local }}" ] && b={{ m1 }}
    # [ -z "$h" ] && [ -n "$b" ] && ! curl -sfm 2 -o /dev/null "$cache/nix-cache-info" && b= && echo "nix-cache unreachable, building locally" >&2
    if [ -n "$h" ] && [ -z "{{ local }}" ] && nix eval --json "{{ nixops_path }}#builders.m1" | jq -e --arg h "$h" 'any(. == $h)' >/dev/null; then
        export NIX_SSHOPTS="-o ControlMaster=auto -o ControlPath=$XDG_RUNTIME_DIR/nixops-%C -o ControlPersist=60s"
        drv=$(nix eval --raw "{{ nixops_path }}#nixosConfigurations.$h.config.system.build.toplevel.drvPath")
        nix copy --to ssh-ng://{{ m1 }} "$drv"
        out=$(ssh $NIX_SSHOPTS {{ m1 }} nix build --no-link --print-out-paths "'$drv^*'")
        nix copy --from ssh-ng://{{ m1 }} --to "ssh-ng://{{ user }}@$h.{{ mgmt }}" --substitute-on-destination "$out"
    fi
    set -- {{ nixops_path }} --diff always
    [ -n "$h" ] && set -- "$@" -H "$h" --target-host "{{ user }}@$h.{{ mgmt }}" && [ -z "{{ local }}" ] && b=${b:-{{ user }}@$h.{{ mgmt }}}
    [ -n "$b" ] && set -- "$@" --build-host "$b" --use-substitutes
    set -- nh os {{ verb }} "$@"
    command -v rebuild-track >/dev/null && set -- rebuild-track "${h:-$(hostname)} {{ verb }}" "$@"
    exec "$@"

_lock-check:
    #!/usr/bin/env sh
    j="{{ just_executable() }} -f {{ justfile() }}"
    tty= red= off=
    [ -t 1 ] && tty=1
    [ -t 2 ] && [ -z "${NO_COLOR-}" ] && red=$(printf '\033[31m') off=$(printf '\033[0m')
    out=$(CLICOLOR_FORCE=$tty $j lock-review HEAD:) || { printf '%s\n' "$out"; echo "${red}flake.lock: git input failed verification${off}" >&2; exit 1; }
    git -C {{ nixops_path }} diff --quiet -- flake.lock && exit 0
    $j lock-review
    echo "${red}flake.lock has unreviewed changes: review, then git add flake.lock${off}" >&2
    exit 1

# Build and diff, local or remote; --local builds on this machine
[arg("local", long, value="1")]
[group('deploy')]
build host='' local='': (_nh "build" host local)

# Build and switch, local or remote; --local builds on this machine
[arg("local", long, value="1")]
[group('deploy')]
switch host='' local='': _lock-check (_nh (if host == "" { "" } else { "build" }) host local) (_silence host "10m" "switch") (_nh "switch" host local)

# Silence host's alerts, then reboot it
[group('deploy')]
reboot host: (_silence host "15m" "reboot")
    ssh -t {{ user }}@{{ host }}.{{ mgmt }} sudo systemctl reboot

_silence host dur comment:
    #!/usr/bin/env sh
    [ -n "{{ host }}" ] || exit 0
    for m in host node; do
        {{ kube }} -n observability exec sts/alertmanager-kube-prometheus-stack-alertmanager -c alertmanager -- \
            amtool --alertmanager.url=http://localhost:9093 silence add -d {{ dur }} -a frame -c {{ comment }} "$m={{ host }}" >/dev/null \
            || echo "alertmanager silence failed for $m={{ host }}, continuing" >&2
    done

# Build host's system and disko script on m1, pushing both to the cache
[group('deploy')]
prebuild host:
    #!/usr/bin/env sh
    set -e
    f={{ nixops_path }}#nixosConfigurations.{{ host }}
    [ "$(nix eval --raw "$f.config.nixpkgs.hostPlatform.system")" = x86_64-linux ] || exit 0
    nix build --no-link --eval-store auto --store ssh-ng://{{ m1 }} "$f.config.system.build.toplevel" "$f.config.system.build.diskoScript"

# Wipe and install host with the cwd included as --extra-files
[confirm("wipe + install now?")]
[group('deploy')]
install host ip *args: _lock-check (prebuild host) (_silence host "1h" "install")
    #!/usr/bin/env sh
    set -eu
    d={{ invocation_directory() }}
    die() { echo "$*" >&2; exit 1; }
    k=$d$(nix eval --raw {{ nixops_path }}#nixosConfigurations.{{ host }}.config.sops.age.keyFile)
    [ -f "$k" ] || die "missing $k"
    c=
    set -- {{ args }}
    for a do shift; [ "$a" = --check ] && c=1 || set -- "$@" "$a"; done
    if [ -n "$c" ]; then
        f=$(nix eval --raw {{ nixops_path }}#nixosConfigurations.{{ host }}.config.sops.defaultSopsFile)
        h=$(env -i PATH="$PATH" HOME="$d" SOPS_AGE_KEY_FILE="$k" sops -d --extract '["users"]["{{ user }}"]["password"]' "$f" 2>/dev/null) \
            || die "key.txt cannot decrypt $f"
        trap 'stty echo' EXIT
        stty -echo
        printf '{{ user }}@{{ host }} password: '
        read -r p
        stty echo
        echo
        [ "$(printf %s "$p" | mkpasswd -s -S "$h" 2>/dev/null)" = "$h" ] || die "password does not match $f"
    fi
    nix run nixpkgs#nixos-anywhere -- --flake {{ nixops_path }}#{{ host }} --build-on remote --extra-files "$d" "$@" root@{{ ip }}
