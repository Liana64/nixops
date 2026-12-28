# @desc: GNOME Calendar (housed in personal) and its confined host backend
{...}: {
  flake.modules.homeManager.calendar = {pkgs, ...}: {
    home.packages = [
      (pkgs.symlinkJoin {
        name = "gnome-calendar";
        paths = [pkgs.gnome-calendar];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = "wrapProgram $out/bin/gnome-calendar --set GSETTINGS_BACKEND keyfile";
      })
    ];
  };

  flake.modules.nixos.calendar = {
    lib,
    pkgs,
    hardening,
    ...
  }: let
    # the gtk4 build is planify's (no webkit 4.1, prompter, or alarm-notify)
    eds = pkgs.evolution-data-server-gtk4;
    edsDirs = ["%h/.config/evolution" "%h/.local/share/evolution" "%h/.cache/evolution"];
  in {
    services.dbus.packages = [eds];
    systemd.packages = [eds];
    systemd.user.tmpfiles.rules = map (d: "d ${d} 0700 - - -") edsDirs;
    systemd.user.services = lib.genAttrs ["evolution-source-registry" "evolution-calendar-factory" "evolution-addressbook-factory"] (_: {
      serviceConfig =
        hardening.confined
        // {
          ProtectHome = "tmpfs";
          SystemCallFilter = hardening.confined.SystemCallFilter ++ ["@chown"];
          BindPaths = ["%t/bus" "-%t/dconf"] ++ edsDirs;
          BindReadOnlyPaths = "-%h/.config/dconf";
        };
    });
  };
}
