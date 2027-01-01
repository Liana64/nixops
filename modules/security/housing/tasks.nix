# @desc: tasks house: Planify, with CalDAV relayed over a unix socket as its only way out
{...}: {
  flake.modules.homeManager.housing = {
    aspects,
    hardening,
    house,
    lib,
    pkgs,
    ...
  }: let
    caldav = "calendar.milberry.org";
    socket = "tasks-caldav.sock";
  in {
    housing.houses.tasks = {
      accent = "#ff85c0";
      hm.config.imports = house.base ++ [aspects.planify];
      exportDesktopEntries = true;
      capabilities = {
        gui.enable = true;
        gpu.enable = true;
        namespacing.net = true;
        sessionDbus.own = ["io.github.alainm23.planify" "io.github.alainm23.planify.*"];
        landlock = {
          connectTcpPorts = [443];
          bindTcpPorts = [443];
          socketFiles = ["$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${socket}"];
        };
        execWrappers.caldavNet = lib.hm.dag.entryBetween ["namespacingDrop" "procMask"] ["namespacing"] ''
          set -eu
          ${pkgs.util-linux}/bin/mount --bind ${pkgs.writeText "tasks-hosts" "127.0.0.1 localhost ${caldav}\n::1 localhost\n"} /etc/hosts
          echo 0 > /proc/sys/net/ipv4/ip_unprivileged_port_start
          exec "$@"
        '';
        execWrappers.caldavRelay = lib.hm.dag.entryBetween ["envFilter"] ["landlock"] ''
          ${pkgs.systemd}/bin/systemd-socket-activate -l 127.0.0.1:443 \
            ${pkgs.systemd}/lib/systemd/systemd-socket-proxyd "$NIX_HOUSING_REAL_XDG_RUNTIME_DIR/${socket}" &
          exec "$@"
        '';
      };
    };

    wayland.windowManager.sway.config.keybindings = house.binds {a = "workspace 4:a; exec house-tasks planify";};

    systemd.user.sockets.tasks-caldav = {
      Unit.Description = "tasks house relay socket to ${caldav}";
      Socket = {
        ListenStream = "%t/${socket}";
        SocketMode = "0600";
        RemoveOnStop = true;
      };
      Install.WantedBy = ["sockets.target"];
    };

    systemd.user.services.tasks-caldav = {
      Unit.Description = "Relay the tasks house to ${caldav}:443";
      Service =
        hardening.confined
        // {
          ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=10s ${caldav}:443";
        };
    };
  };
}
