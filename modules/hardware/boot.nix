# @desc: Boot configuration
{...}: {
  flake.modules.nixos.secureBoot = {
    inputs,
    lib,
    pkgs,
    ...
  }: {
    imports = [inputs.lanzaboote.nixosModules.lanzaboote];

    environment.systemPackages = [pkgs.sbctl];

    boot = {
      loader = {
        systemd-boot.enable = lib.mkForce false;
        systemd-boot.editor = false;
        efi.canTouchEfiVariables = true;
      };
      lanzaboote = {
        enable = true;
        pkiBundle = "/var/lib/sbctl";
      };
    };
  };

  flake.modules.nixos.boot = {
    inputs,
    pkgs,
    ...
  }: let
    kernelPkgs = inputs.nixpkgs-kernel.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  in {
    nixpkgs.overlays = [(_: _: {inherit (kernelPkgs) linux-firmware;})];

    boot = {
      #loader.systemd-boot.memtest86.enable = true;

      kernelPackages = kernelPkgs.linuxPackages_latest;
      # Pin a kernel if the latest breaks:
      #kernelPackages = kernelPkgs.linuxPackagesFor kernelPkgs.linuxKernel.kernels.linux_6_17;

      initrd.luks.cryptoModules = [
        "aes"
        # "aes_generic"
        "blowfish"
        "twofish"
        "serpent"
        "cbc"
        "xts"
        "lrw"
        "sha1"
        "sha256"
        "sha512"
        "af_alg"
        "algif_skcipher"
        "cryptd"
        "input_leds" # for capslock LED on most keyboards in case decryption requires password
      ];
    };
  };
}
