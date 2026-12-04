{
  config,
  hardening,
  inputs,
  lib,
  pkgs,
  ...
}: let
  inherit (inputs.self.network) cluster;
  modelDir = "/var/lib/llama-models";
  models = {
    "gemma-4-26b-a4b" = {
      objectKey = "gemma-4-26B-A4B-it-Q4_K_M.gguf";
      sha256 = "52a0b0e52aa3117a26bd1a6db4f96ebad833be38199778f575d2a97b3e83939a";
      source = "google/gemma-4-26B-A4B-it@4d7ae4984b7db7de8f8457170b3f1a419ee76d52";
    };
  };

  manifest = pkgs.writeText "llama-models.tsv" (lib.concatStrings (
    lib.mapAttrsToList (_: m: "${m.objectKey}\t${m.sha256}\n") models
  ));
in {
  sops = {
    secrets = lib.genAttrs ["seaweedfs/catbox/access-key" "seaweedfs/catbox/secret-key"] (_: {});
    templates."llama-model-sync.curl".content = ''
      user = "${config.sops.placeholder."seaweedfs/catbox/access-key"}:${config.sops.placeholder."seaweedfs/catbox/secret-key"}"
    '';
  };

  systemd.services.llama-model-sync = {
    description = "Sync SHA-256 verified model weights from m1 S3";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = [pkgs.coreutils pkgs.curl];
    script = ''
      set -euo pipefail
      dir=${modelDir}
      tmp=
      trap '[ -n "$tmp" ] && rm -f "$tmp"' EXIT
      rm -f "$dir"/.tmp-*

      declare -A wanted=()
      while IFS=$'\t' read -r key sha; do
        [ -n "$key" ] || continue
        wanted[$key]=1
        dst="$dir/$key"
        if [ -f "$dst" ] && printf '%s  %s\n' "$sha" "$dst" | sha256sum -c --status -; then
          continue
        fi
        tmp="$dir/.tmp-$key.$$"
        curl -fsS --retry 3 --aws-sigv4 "aws:amz:us-east-1:s3" \
          -K "$CREDENTIALS_DIRECTORY/s3-auth" \
          -o "$tmp" "http://${cluster.hosts.m1}:${toString cluster.s3Port}/models/$key"
        printf '%s  %s\n' "$sha" "$tmp" | sha256sum -c -
        chmod 0444 "$tmp"
        mv -f "$tmp" "$dst"
        tmp=
      done <${manifest}

      shopt -s nullglob
      for f in "$dir"/*.gguf; do
        b=''${f##*/}
        [ -n "''${wanted[$b]+x}" ] || rm -f "$f"
      done
    '';
    serviceConfig =
      hardening.confined
      // {
        Type = "oneshot";
        StateDirectory = "llama-models";
        StateDirectoryMode = "0755";
        LoadCredential = "s3-auth:${config.sops.templates."llama-model-sync.curl".path}";
        RestrictAddressFamilies = ["AF_INET"];
        IPAddressDeny = "any";
        IPAddressAllow = cluster.hosts.m1;
        UMask = "0022";
      };
  };
}
