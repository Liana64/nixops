# @desc: Podman + skopeo
{...}: {
  flake.modules.nixos.virtualization = {pkgs, ...}: {
    virtualisation.podman = {
      enable = true;
      dockerCompat = false;
    };

    environment.systemPackages = [pkgs.skopeo];
  };
}
