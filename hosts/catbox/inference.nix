{
  config,
  hardening,
  inputs,
  lib,
  pkgs,
  user,
  ...
}: let
  inherit (inputs.self.network) cluster home;
  pkgsStable = inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  shadercSources = pkgs.runCommand "llama-cpp-shaderc-sources" {} ''
    cp -r --no-preserve=mode ${pkgs.shaderc.src} $out
    ln -s ${pkgs.glslang.src} $out/third_party/glslang
    ln -s ${pkgs.spirv-tools.src} $out/third_party/spirv-tools
    ln -s ${pkgs.spirv-headers.src} $out/third_party/spirv-headers
  '';
  # Backport of nixpkgs#605331, drop once in nixos-unstable
  llama-cpp = pkgs.llama-cpp-vulkan.overrideAttrs (o: {
    nativeBuildInputs = o.nativeBuildInputs ++ [pkgs.python3];
    cmakeFlags = o.cmakeFlags ++ [(lib.cmakeFeature "GGML_VULKAN_SHADERC_SOURCE_DIR" "${shadercSources}")];
  });
  modelDir = "/var/lib/llama-models";
  wolWake = config.systemd.services.wol-wake-detect.serviceConfig.RuntimeDirectory;
  wolWakeDir = "/run/${wolWake}";
  internalPort = home.aiPort + 1;
  sunshinePort = toString config.services.sunshine.settings.port;
  blockInference = {
    "Steam game" = "reaper";
    RetroDECK = "retrodeck";
    PCSX2 = "\\.?pcsx2-qt.*";
    PPSSPP = "ppsspp(qt|sdl)?";
    "Prism Launcher" = "prismlauncher";
    "Ace Combat 6" = "acecombat6";
  };
  vramLimitBytes = 2 * 1024 * 1024 * 1024;

  models = {
    "gemma-4-26b-a4b" = {
      files."gemma-4-26B-A4B-it-Q4_K_M.gguf" = "52a0b0e52aa3117a26bd1a6db4f96ebad833be38199778f575d2a97b3e83939a";
      source = "google/gemma-4-26B-A4B-it@4d7ae4984b7db7de8f8457170b3f1a419ee76d52";
      ctx = 32768;
      chatTemplate = ./data/gemma-4-26B-A4B-it-chat-template.jinja;
    };
    "qwen4-35b-a3b" = {
      files = {
        "Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf" = "9ac1d6d207656af457571f7acd06896f0af1a71c40cd14ea1c99d2c1d2bd1832";
        "Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf" = "419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4";
      };
      source = "unsloth/Qwen4-35B-A3B-GGUF@3260a77d6f04ad2a5b227b1915b6a1d148140fad";
      ctx = 32768;
      chatTemplate = ./data/Qwen4-35B-A3B-chat-template.jinja;
      args = ["-ncmoe 6" "-ot per_layer_token_embd=CPU"];
    };
  };

  manifest = pkgs.writeText "llama-models.tsv" (
    lib.concatMapAttrsStringSep "" (_: m:
      lib.concatMapAttrsStringSep "" (key: sha: "${key}\t${sha}\n") m.files)
    models
  );

  llamaSwapConfig = builtins.toJSON {
    healthCheckTimeout = 120;
    startPort = 10001;
    globalTTL = 240;
    sendLoadingState = true;
    apiKeys = [config.sops.placeholder."inference/api-key"];
    models =
      lib.mapAttrs (_: m: {
        proxy = "http://127.0.0.1:\${PORT}";
        cmd = lib.concatStringsSep " " ([
            "${gate}"
            "${llama-cpp}/bin/llama-server"
            "--host 127.0.0.1"
            "--port \${PORT}"
            "--no-webui"
            "-m ${modelDir}/${lib.head (lib.attrNames m.files)}"
            "--device Vulkan0"
            "-ngl 99"
            "-fa on"
            "-ctk q8_0"
            "-ctv q8_0"
            "-c ${toString m.ctx}"
            "--jinja"
            "--chat-template-file ${m.chatTemplate}"
          ]
          ++ m.args or []);
      })
      models;
  };

  tvOn = pkgs.writeShellScript "tv-on" ''
    case $(${pkgs.curl}/bin/curl -fsS -m 1 "http://${home.hosts.tv}:${toString home.tvPort}/query/device-info" || true) in
      *"<power-mode>PowerOn</power-mode>"*) exit 0 ;;
    esac
    exit 1
  '';

  checkActivity = checkVram:
    pkgs.writeShellScript "llama-check-activity" ''
      set -euo pipefail
      if ${tvOn} && ! ${pkgs.procps}/bin/pgrep -x '\.?plasmashell.*' >/dev/null; then
        echo "busy: TV PowerOn outside Plasma"
        exit 1
      fi
      sun=$(${pkgs.curl}/bin/curl -fsS -m 1 "http://127.0.0.1:${sunshinePort}/serverinfo" || true)
      case $sun in
        *SERVER_BUSY*) echo "busy: Sunshine active"; exit 1 ;;
      esac
      ${lib.concatLines (lib.mapAttrsToList (name: re: ''
          if ${pkgs.procps}/bin/pgrep -ix '${re}' >/dev/null; then echo "busy: ${name}"; exit 1; fi
        '')
        blockInference)}
      ${lib.optionalString checkVram ''
        for f in /sys/class/drm/card*/device/mem_info_vram_used; do
          [ -r "$f" ] || continue
          read -r used <"$f" || continue
          if [ "''${used:-0}" -gt ${toString vramLimitBytes} ]; then
            echo "busy: VRAM used ''${used} bytes"
            exit 1
          fi
        done
      ''}
    '';

  gate = pkgs.writeShellScript "llama-gate" ''
    ${checkActivity true} >&2 && exec "$@"
  '';

  guardServiceConfig =
    hardening.confined
    // {
      ProtectProc = "default";
      ProcSubset = "all";
      RestrictAddressFamilies = ["AF_INET" "AF_UNIX"];
      IPAddressDeny = "any";
      IPAddressAllow = ["127.0.0.1/32" home.hosts.tv];
    };
in {
  motd.status = [
    ''
      if systemctl -q is-active llama-swap.service; then
        printf ' \e[32m●\e[0m inference active\n'
      fi
    ''
  ];

  sops = {
    secrets = lib.genAttrs [
      "seaweedfs/catbox/access-key"
      "seaweedfs/catbox/secret-key"
      "inference/api-key"
      "inference/tls-cert"
      "inference/tls-key"
    ] (_: {});
    templates = {
      "llama-model-sync.curl".content = ''
        user = "${config.sops.placeholder."seaweedfs/catbox/access-key"}:${config.sops.placeholder."seaweedfs/catbox/secret-key"}"
      '';
      "llama-swap.yaml".content = llamaSwapConfig;
    };
  };

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "llama-stop" "exec ${pkgs.systemd}/bin/systemctl start llama-preempt.service")
  ];

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "llama-preempt.service" &&
          action.lookup("verb") == "start" &&
          (subject.user == "${config.jovian.steam.user}" || subject.user == "${user.name}")) {
        return polkit.Result.YES;
      }
    });
  '';

  networking.firewall.extraInputRules = ''
    ip saddr { ${lib.concatStringsSep ", " cluster.nodes} } tcp dport ${toString home.aiPort} accept
  '';

  systemd = {
    sockets.llama-swap-proxy = {
      description = "On-demand TLS inference proxy socket";
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenStream = "${home.hosts.catbox}:${toString home.aiPort}";
        FreeBind = true;
        IPAddressDeny = "any";
        IPAddressAllow = [home.hosts.catbox] ++ cluster.nodes;
      };
    };

    services = {
      llama-model-sync = {
        description = "Sync SHA-256 verified model weights from m1 S3";
        wantedBy = ["multi-user.target"];
        after = ["network-online.target"];
        wants = ["network-online.target"];
        path = [pkgs.coreutils pkgs.curl];
        script = ''
          set -euo pipefail
          dir=${modelDir}
          tmp=
          trap 'if [ -n "$tmp" ]; then rm -f "$tmp"; fi' EXIT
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
            curl -fsS --connect-timeout 10 --speed-limit 1 --speed-time 60 --retry 3 \
              --aws-sigv4 "aws:amz:us-east-1:s3" \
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
            RemainAfterExit = true;
            TimeoutStartSec = "30min";
            Nice = 10;
            IOSchedulingClass = "idle";
            StateDirectory = "llama-models";
            StateDirectoryMode = "0755";
            LoadCredential = "s3-auth:${config.sops.templates."llama-model-sync.curl".path}";
            RestrictAddressFamilies = ["AF_INET"];
            IPAddressDeny = "any";
            IPAddressAllow = cluster.hosts.m1;
            UMask = "0022";
          };
      };

      llama-swap = {
        description = "Hardened local LLM inference proxy (llama-swap + llama-cpp-vulkan)";
        wants = ["llama-model-sync.service"];
        after = ["llama-model-sync.service"];
        unitConfig = {
          StopWhenUnneeded = true;
          StartLimitIntervalSec = 0;
        };
        environment = {
          HOME = "/var/cache/llama-swap";
          XDG_CACHE_HOME = "/var/cache/llama-swap";
          MESA_SHADER_CACHE_DIR = "/var/cache/llama-swap/mesa";
        };
        serviceConfig =
          hardening.confined
          // {
            Type = "simple";
            SuccessExitStatus = "SIGKILL";
            DynamicUser = true;
            PrivateIPC = true;
            PrivateMounts = true;
            ProtectProc = "default";
            ProcSubset = "all";
            NoExecPaths = "/";
            ExecPaths = "/nix/store";
            CacheDirectory = "llama-swap";
            SystemCallErrorNumber = "EPERM";
            PrivateDevices = false;
            DevicePolicy = "closed";
            DeviceAllow = ["/dev/dri/renderD128 rw" "/dev/dri/renderD129 rw"];
            SupplementaryGroups = ["render"];
            RestrictAddressFamilies = ["AF_INET" "AF_UNIX"];
            IPAddressDeny = "any";
            IPAddressAllow = ["127.0.0.1/32" home.hosts.tv];
            LoadCredential = [
              "config:${config.sops.templates."llama-swap.yaml".path}"
              "tls-cert:${config.sops.secrets."inference/tls-cert".path}"
              "tls-key:${config.sops.secrets."inference/tls-key".path}"
            ];
            RuntimeMaxSec = "4h";
            MemoryMax = "24G";
            TasksMax = 128;
            Nice = 10;
            IOSchedulingClass = "idle";
            ExecStart = "${pkgsStable.llama-swap}/bin/llama-swap -config %d/config -listen 127.0.0.1:${toString internalPort} -tls-cert-file %d/tls-cert -tls-key-file %d/tls-key";
            ExecStartPost = pkgs.writeShellScript "llama-swap-ready" ''
              for _ in $(${pkgs.coreutils}/bin/seq 1 100); do
                ${pkgs.curl}/bin/curl -skf -o /dev/null https://127.0.0.1:${toString internalPort}/health && exit 0
                ${pkgs.coreutils}/bin/sleep 0.05
              done
              exit 1
            '';
          };
      };

      llama-swap-proxy = {
        description = "Socket-activated TLS passthrough proxy for llama-swap";
        requires = ["llama-swap-proxy.socket"];
        bindsTo = ["llama-swap.service"];
        after = ["llama-swap.service" "llama-swap-proxy.socket"];
        unitConfig.StartLimitIntervalSec = 0;
        serviceConfig =
          hardening.confined
          // {
            DynamicUser = true;
            PrivateIPC = true;
            NoExecPaths = "/";
            ExecPaths = "/nix/store";
            RestrictAddressFamilies = ["AF_INET"];
            IPAddressDeny = "any";
            IPAddressAllow = "127.0.0.1/32";
            ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=5min 127.0.0.1:${toString internalPort}";
          };
      };

      llama-preempt = {
        description = "Stop local inference and clear WoL wake marker";
        serviceConfig =
          hardening.confined
          // {
            Type = "oneshot";
            RestrictAddressFamilies = ["AF_UNIX"];
            IPAddressDeny = "any";
            RuntimeDirectory = wolWake;
            RuntimeDirectoryMode = "0755";
            RuntimeDirectoryPreserve = true;
            UMask = "0022";
            ExecStart = pkgs.writeShellScript "llama-preempt" ''
              rm -f ${wolWakeDir}/active
              ${pkgs.systemd}/bin/systemctl kill --signal=SIGKILL llama-swap.service
              ${pkgs.systemd}/bin/systemctl stop --no-block llama-swap.service
            '';
          };
      };

      llama-watchdog = {
        description = "Preempt inference if TV, Sunshine, or a game becomes active";
        wantedBy = ["llama-swap.service"];
        partOf = ["llama-swap.service"];
        after = ["llama-swap.service"];
        script = ''
          set -euo pipefail
          while true; do
            if ! ${checkActivity false}; then
              ${pkgs.systemd}/bin/systemctl start --no-block llama-preempt.service
              exit 0
            fi
            ${pkgs.coreutils}/bin/sleep 15
          done
        '';
        serviceConfig = guardServiceConfig;
      };

      llama-wol-sleep = {
        description = "Return catbox to S3 sleep when idle after a WoL wake";
        unitConfig.ConditionPathExists = "${wolWakeDir}/active";
        script = ''
          set -euo pipefail
          now=$(${pkgs.coreutils}/bin/date +%s)
          woke=$(${pkgs.coreutils}/bin/stat -c %Y ${wolWakeDir}/active)
          [ $((now - woke)) -ge 300 ] || exit 0
          if ${pkgs.systemd}/bin/systemctl -q is-active llama-swap.service llama-swap-proxy.service; then
            exit 0
          fi
          if [ "$(${pkgs.systemd}/bin/systemctl show -p ActiveState --value llama-model-sync.service)" = "activating" ]; then
            exit 0
          fi
          if [ -n "$(${pkgs.iproute2}/bin/ss -Htn state established '( sport = :22 )')" ]; then
            exit 0
          fi
          ! ${tvOn} || exit 0
          ${checkActivity true} >/dev/null || exit 0
          echo "idle after WoL wake, suspending"
          exec ${pkgs.systemd}/bin/systemctl suspend
        '';
        serviceConfig =
          guardServiceConfig
          // {
            Type = "oneshot";
            RestrictAddressFamilies = ["AF_INET" "AF_UNIX" "AF_NETLINK"];
          };
      };
    };

    timers.llama-wol-sleep = {
      description = "Periodic idle check to return WoL-woken catbox to S3";
      wantedBy = ["timers.target"];
      timerConfig.OnCalendar = "*:0/2";
    };
  };
}
