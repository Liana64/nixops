# @desc: Mixxx
{...}: {
  flake.modules.homeManager.mixxx = {pkgs, ...}: {
    home.packages = [pkgs.mixxx];

    home.file.".asoundrc".text = ''
      pcm_type.pulse.libs.native ${pkgs.alsa-plugins}/lib/alsa-lib/libasound_module_pcm_pulse.so
      pcm.!default.type pulse
      pcm.speakers.type pulse
      pcm.phones {
        type pulse
        device "alsa_output.pci-0000_c1_00.6.analog-stereo"
      }
    '';

    # upstream launches through `sh -c pasuspender`, which housing cannot wrap
    xdg.desktopEntries."org.mixxx.Mixxx" = {
      name = "Mixxx";
      genericName = "Digital DJ";
      exec = "mixxx";
      icon = "mixxx";
      categories = ["AudioVideo" "Audio" "Midi" "Mixer" "Player" "Recorder"];
    };
  };
}
