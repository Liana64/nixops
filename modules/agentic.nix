# @desc: Agent harnesses (Claude Code, Antigravity) — the agentic flake wired into this config
{inputs, ...}: {
  flake.modules.homeManager.agentic = {
    lib,
    nixpkgs-unstable,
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
  in {
    imports = [inputs.agentic.homeModules.default];

    agentic.workspace = flakePath;
    agentic.antigravity.package = nixpkgs-unstable.antigravity-cli;
    agentic.claude = {
      enable = true;
      package = nixpkgs-unstable.claude-code;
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
          "Bash(frame verify)"
          "Bash(helm history *)"
          "Bash(helm list *)"
          "Bash(helm status *)"
          "Bash(infra)"
          "Bash(infra list)"
          "Bash(kubectl describe *)"
          "Bash(kubectl get *)"
          "Bash(kubectl logs *)"
          "Bash(kubectl top *)"
          "Read(~/Notebook/Files/18 Recipes/**)"
        ]
        ++ cargoDevshell;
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
