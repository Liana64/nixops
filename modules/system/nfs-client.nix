# @desc: NFS v4 client + lazy automounts of m1 exports under /mnt/m1, armed and reconnected on link up
{
  lib,
  user,
  ...
}: {
  flake.modules.nixos.nfsClient = {
    config,
    pkgs,
    ...
  }: let
    mkMount = name: path: extraOptions: {
      type = "nfs4";
      what = "home.storage.milberry.org:/tank/${path}";
      where = "/mnt/m1/${name}";
      options = lib.concatStringsSep "," (["soft" "timeo=30" "retrans=2" "retry=0" "x-gvfs-notrash"] ++ extraOptions);
      mountConfig.TimeoutSec = "15s";
    };
    shares = [
      (mkMount user.name "users/stash/${user.name}" [])
      (mkMount "shared" "users/stash/shared" [])
      (mkMount "landfill" "users/stash/shared/landfill" [])
      (mkMount "photos" "cluster/photos" ["ro"])
      (mkMount "uploads" "cluster/uploads" [])
      (mkMount "media" "cluster/media" ["hard"])
    ];
  in {
    boot.supportedFilesystems = ["nfs"];
    services.rpcbind.enable = lib.mkForce false;

    systemd.mounts = shares;
    systemd.automounts =
      map (share: {
        inherit (share) where;
        wantedBy = ["m1-automounts.target"];
      })
      shares;
    systemd.targets.m1-automounts.description = "Automounts for m1 NFS shares";

    networking.networkmanager.dispatcherScripts = [
      {
        source = pkgs.writeShellScript "refresh-m1-mounts" ''
          [ "$2" = up ] && [ "$1" != lo ] || exit 0
          ${lib.getExe' pkgs.iproute2 "ss"} --tcp --kill dport = :2049
          exec ${lib.getExe' config.systemd.package "systemctl"} start --no-block m1-automounts.target
        '';
      }
    ];

    users.groups = {
      media.gid = 2000;
      documents.gid = 2100;
      uploads.gid = 2300;
    };
    users.users.${user.name}.extraGroups = ["media" "documents" "uploads"];

    systemd.services = lib.genAttrs ["systemd-suspend" "systemd-hibernate" "systemd-hybrid-sleep" "systemd-suspend-then-hibernate"] (_: {
      environment.SYSTEMD_SLEEP_FREEZE_USER_SESSIONS = "false";
    });
  };
}
