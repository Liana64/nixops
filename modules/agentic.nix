# @desc: Agent harnesses (Claude Code, Antigravity) — the agentic flake wired into this config
{inputs, ...}: {
  flake.modules.nixos.agentic = inputs.agentic.nixosModules.default;

  flake.modules.homeManager.agentic = {
    lib,
    nixpkgs-unstable,
    pkgs,
    hardening,
    flakePath,
    ...
  }: let
    cargoDevshell =
      lib.concatMap
      (sel:
        lib.concatMap (cmd: [
          "Bash(nix develop ${sel}-c cargo ${cmd})"
          "Bash(nix develop ${sel}-c cargo ${cmd} *)"
        ]) ["build" "check" "clippy" "fmt" "test"])
      ["" ". "];
    lspServers = import ./_lib/lsp-servers.nix {
      inherit pkgs flakePath;
      housing = inputs.nix-housing;
    };
    kubectlReads =
      lib.concatMap
      (ns: map (verb: "Bash(kubectl -n ${ns} ${verb} *)") ["describe" "get" "logs" "rollout status" "top" "wait"])
      ["ai" "database" "default" "flux-system" "fluxer" "home" "kube-system" "labs" "matrix" "media" "networking" "observability" "office" "openebs" "remote" "security" "test" "volsync-system"];
  in {
    imports = [inputs.agentic.homeModules.default];

    agentic.workspace = flakePath;
    agentic.antigravity.package = nixpkgs-unstable.antigravity-cli;
    agentic.claude = {
      enable = true;
      package = nixpkgs-unstable.claude-code;
      lspCommand = server: lib.getExe lspServers.${server.meta.mainProgram};
      # host tooling the base list cannot know about; nix develop -c pins only cargo
      permissions.allow =
        [
          "Bash(boltctl domains *)"
          "Bash(boltctl list *)"
          "Bash(cilium status *)"
          "Bash(flux --context milberry get *)"
          "Bash(flux get *)"
          "Bash(flux logs *)"
          "Bash(flux tree *)"
          "Bash(frame --help)"
          "Bash(frame --list)"
          "Bash(frame verify)"
          "Bash(helm history *)"
          "Bash(helm list *)"
          "Bash(helm status *)"
          "Bash(infra)"
          "Bash(infra list)"
          "Bash(just --fmt --check --unstable)"
          "Bash(just --list)"
          "Bash(just --list --unsorted)"
          "Bash(kubectl describe *)"
          "Bash(kubectl get *)"
          "Bash(kubectl logs *)"
          "Bash(kubectl top *)"
          "Bash(task --list)"
          "Bash(task --list-all)"
          "Read(~/houses/work/Notebook/Files/18 Recipes/**)"
        ]
        ++ cargoDevshell
        ++ kubectlReads;
      # ProtectHome hides /run/user with it, severing the session bus;
      # tmpfs + bind exposes only the socket (verified: hardening-probe)
      serviceHardening =
        hardening.airgapped
        // {
          ProtectHome = "tmpfs";
          BindPaths = ["%t/bus"];
        };
    };
  };
}
