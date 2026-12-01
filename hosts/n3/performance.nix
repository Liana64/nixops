{pkgs, ...}: let
  port = 9738;
in {
  # PCM test: client IMC bandwidth needs /dev/mem and MSR writes
  hardening.lockdown = "none";
  boot.kernelParams = ["iomem=relaxed"];
  hardware.cpu.x86.msr = {
    enable = true;
    settings.allow-writes = "on";
  };

  environment.systemPackages = [pkgs.pcm];
  networking.firewall.interfaces.mgmt.allowedTCPPorts = [port];

  systemd.services.pcm-sensor-server = {
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      ExecStart = "${pkgs.pcm}/bin/pcm-sensor-server -p ${toString port} -r";
      Restart = "on-failure";
    };
  };
}
