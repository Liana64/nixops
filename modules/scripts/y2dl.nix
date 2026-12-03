# @desc: y2dl — yt-dlp into the m1 media share
{...}: {
  flake.modules.homeManager.y2dl = {pkgs, ...}: {
    home.packages = [
      (import ../_lib/shell-app.nix pkgs "y2dl" {runtimeInputs = with pkgs; [yt-dlp ffmpeg];})
    ];
  };
}
