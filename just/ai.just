# List models in m1 S3
[group('ai')]
model-ls:
    @ssh {{ m1 }} aws s3 ls s3://models/

# List Hugging Face repo files, sizes, and LFS SHA-256s at a pinned commit
[group('ai')]
model-tree repo rev='':
    #!/usr/bin/env bash
    set -euo pipefail
    repo={{ quote(repo) }} rev={{ quote(rev) }}
    hf() { printf '%s' "${HF_TOKEN:+header = \"Authorization: Bearer $HF_TOKEN\"}" | curl -K - "$@"; }
    [ -n "$rev" ] || rev=$(hf -fsSL "https://huggingface.co/api/models/$repo" | jq -er .sha)
    echo "pinned: $repo@$rev" >&2
    hf -fsSL "https://huggingface.co/api/models/$repo/tree/$rev?recursive=true" \
      | jq -r '.[] | select(.type=="file") | [.path, (.size | tostring), (.lfs.oid // "-")] | @tsv' \
      | column -t -s $'\t' -N PATH,BYTES,LFS_SHA256

# Verify, bwrap-quantize locally (framework), and stream a HF model to m1 S3
[group('ai')]
model-ingest repo quant='' gguf='' rev='':
    #!/usr/bin/env bash
    set -euo pipefail
    repo={{ quote(repo) }} quant={{ quote(quant) }} gguf={{ quote(gguf) }} rev={{ quote(rev) }}
    if [ -n "$quant" ] && [ -n "$gguf" ] || [ -z "$quant$gguf" ]; then
      echo "specify exactly one of quant= or gguf=" >&2
      exit 2
    fi

    key=${gguf##*/}
    [ -n "$key" ] || key="${repo##*/}-$quant.gguf"
    case $key in *[!A-Za-z0-9._-]*) echo "invalid key: $key" >&2; exit 2 ;; esac
    ssh {{ m1 }} aws s3api head-bucket --bucket models >/dev/null
    if ssh {{ m1 }} "aws s3api head-object --bucket models --key '$key'" >/dev/null 2>&1; then
      echo "exists: s3://models/$key" >&2
      exit 1
    fi

    hf() { printf '%s' "${HF_TOKEN:+header = \"Authorization: Bearer $HF_TOKEN\"}" | curl -K - "$@"; }

    cache="${XDG_CACHE_HOME:-$HOME/.cache}"
    mkdir -p "$cache"
    work=$(mktemp -d "$cache/model-ingest.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    mkdir -p "$work/src" "$work/out"

    [ -n "$rev" ] || rev=$(hf -fsSL "https://huggingface.co/api/models/$repo" | jq -er .sha)
    echo "pinned: $repo@$rev" >&2

    manifest=$(hf -fsSL "https://huggingface.co/api/models/$repo/tree/$rev?recursive=true" \
      | jq -r --arg g "$gguf" '
          .[] | select(.type=="file")
          | select(.path | test("^\\.\\.|/\\.\\.|^/") | not)
          | select(if $g != "" then .path == $g else (.path | test("^([^/]+\\.(safetensors|json)|tokenizer\\.model|chat_template\\.jinja)$")) end)
          | [.path, (.lfs.oid // "-"), .oid] | @tsv')
    [ -n "$manifest" ] || { echo "no allowlisted files matched" >&2; exit 1; }

    while IFS=$'\t' read -r path lfs oid; do
      f="$work/src/$path"
      mkdir -p "${f%/*}"
      hf -fL --retry 3 -o "$f" "https://huggingface.co/$repo/resolve/$rev/$path"
      if [ "$lfs" != "-" ]; then
        want=$lfs got=$(sha256sum <"$f")
      else
        want=$oid got=$({ printf 'blob %s\0' "$(stat -c%s "$f")"; cat "$f"; } | sha1sum)
      fi
      [ "${got%% *}" = "$want" ] || { echo "hash mismatch: $path" >&2; exit 1; }
      echo "verified: $path" >&2
    done <<<"$manifest"

    if [ -n "$gguf" ]; then
      out="$work/src/$gguf"
    else
      out="$work/out/$key"
      nixpkgs="(builtins.getFlake \"{{ nixops_path }}\").inputs.nixpkgs.legacyPackages.{{ system }}"
      llama_src=$(nix build --impure --no-link --print-out-paths --expr "$nixpkgs.llama-cpp.src")
      env=$(nix build --impure --no-link --print-out-paths --expr "
        let p = $nixpkgs;
        in p.symlinkJoin {
          name = \"model-ingest-env\";
          paths = [
            p.bubblewrap
            p.llama-cpp
            (p.python3.withPackages (py: [py.numpy py.safetensors py.torch py.transformers py.sentencepiece py.protobuf py.pyyaml]))
            p.bash
            p.coreutils
          ];
        }
      ")

      "$env/bin/bwrap" \
        --ro-bind /nix/store /nix/store \
        --ro-bind "$work/src" /in \
        --bind "$work/out" /out \
        --proc /proc --dev /dev --tmpfs /tmp \
        --unshare-all --new-session --die-with-parent --clearenv \
        --setenv PATH "$env/bin" \
        --setenv PYTHONPATH "$llama_src/gguf-py" \
        --setenv HOME /tmp \
        --setenv TMPDIR /tmp \
        --setenv XDG_CACHE_HOME /tmp \
        --setenv HF_HUB_OFFLINE 1 \
        --setenv TRANSFORMERS_OFFLINE 1 \
        -- "$env/bin/bash" -euo pipefail -c '
          python3 "$1/convert_hf_to_gguf.py" /in --outtype bf16 --outfile /out/bf16.gguf
          llama-quantize /out/bf16.gguf "/out/$2" "$3"
          rm -f /out/bf16.gguf
        ' _ "$llama_src" "$key" "$quant"
    fi

    size=$(stat -c%s "$out")
    sha=$(sha256sum "$out" | cut -d' ' -f1)
    ssh {{ m1 }} "aws s3 cp - 's3://models/$key' --expected-size $size" <"$out" >&2

    if [ -r "$work/src/chat_template.jinja" ]; then
      tmpl="{{ nixops_path }}/hosts/catbox/data/${repo##*/}-chat-template.jinja"
      install -Dm0644 "$work/src/chat_template.jinja" "$tmpl"
      echo "saved template: $tmpl" >&2
    fi

    cat <<EOF
    {
      objectKey = "$key";
      sha256 = "$sha";
      source = "$repo@$rev";
    }
    EOF
