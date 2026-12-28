# @desc: home-infra Taskfile toolchain (not imported; consumed by shell/infra.nix + flake/devshells.nix)
{
  pkgs,
  unstable,
}:
(with pkgs; [
  age
  cilium-cli
  fluxcd
  gitleaks
  go-task
  helmfile
  jq
  k9s
  ktop
  kubeconform
  kubectl
  kubernetes-helm
  kustomize
  pre-commit
  sops
  yq-go
])
++ (with unstable; [
  talhelper
  talosctl
])
