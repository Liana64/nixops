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

# Load a model into catbox and start inference
[group('ai')]
model-load model: (_catbox-proxy "/upstream/" + model + "/health")

# Benchmark a model on catbox
[group('ai')]
model-bench model runs='3': (model-load model)
    #!/usr/bin/env bash
    set -euo pipefail
    for _ in $(seq {{ runs }}); do
      jq -n --arg model {{ quote(model) }} --arg prompt "$(seq -s ' ' 1000)" '{
          $model, messages: [{role: "user", content: $prompt}],
          max_tokens: 512, ignore_eos: true, cache_prompt: false, temperature: 0
        }' \
        | {{ just_executable() }} -f {{ justfile() }} _catbox-proxy /v1/chat/completions --json @- \
        | jq -r '.timings | [.prompt_n, .prompt_ms / 1000, .prompt_per_second, .predicted_n, .predicted_per_second]
            | map(. * 100 | round / 100) | @tsv'
    done | column -t -s $'\t' -N PROMPT,PREFILL_S,PREFILL_TPS,OUTPUT,DECODE_TPS

_catbox-proxy path *args:
    #!/usr/bin/env bash
    set -euo pipefail
    exec 3< <(exec {{ kube }} -n ai port-forward deploy/catbox-proxy :8080)
    trap 'kill "$!" 2>/dev/null || true' EXIT
    read -r _ _ addr _ <&3
    curl -sS --fail-with-body {{ args }} "http://$addr"{{ quote(path) }}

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
    cache="${XDG_CACHE_HOME:-$HOME/.cache}"
    mkdir -p "$cache"
    work=$(mktemp -d "$cache/model-ingest.XXXXXX")
    m1() { ssh -S "$work/ssh" {{ m1 }} "$@"; }
    trap 'm1 -O exit 2>/dev/null; rm -rf "$work"' EXIT
    mkdir -p "$work/src" "$work/out"

    m1 -fNM -o ServerAliveInterval=30
    m1 aws s3api head-bucket --bucket models >/dev/null
    if m1 "aws s3api head-object --bucket models --key '$key'" >/dev/null 2>&1; then
      echo "exists: s3://models/$key" >&2
      exit 1
    fi

    hf() { printf '%s' "${HF_TOKEN:+header = \"Authorization: Bearer $HF_TOKEN\"}" | curl -K - "$@"; }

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
    m1 "aws s3 cp - 's3://models/$key' --expected-size $size" <"$out" >&2
    got=$(m1 "aws s3api head-object --bucket models --key '$key' --query ContentLength --output text")
    if [ "$got" != "$size" ]; then
      m1 "aws s3 rm 's3://models/$key'" >&2
      echo "size mismatch: s3://models/$key $got != $size, removed" >&2
      exit 1
    fi

    if [ -r "$work/src/chat_template.jinja" ]; then
      tmpl="{{ nixops_path }}/hosts/catbox/data/${repo##*/}-chat-template.jinja"
      install -Dm0644 "$work/src/chat_template.jinja" "$tmpl"
      echo "saved template: $tmpl" >&2
    fi

    cat <<EOF
    {
      files."$key" = "$sha";
      source = "$repo@$rev";
    }
    EOF
