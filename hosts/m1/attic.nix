{
  config,
  inputs,
  lib,
  pkgs,
  hardening,
  user,
  ...
}: let
  net = inputs.self.network;
  addr = net.cluster.hosts.m1;
  port = net.cluster.atticPort;
  store = "/tank/cluster/nix-cache";
in {
  motd.commands = [["sudo atticd-atticadm make-token --sub <name> --validity 30d --pull <cache>" "attic token"]];

  sops = {
    secrets."attic/token-rs256" = {};
    templates."atticd.env" = {
      restartUnits = ["atticd.service"];
      content = ''
        ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=${config.sops.placeholder."attic/token-rs256"}
      '';
    };
  };

  services.atticd = {
    enable = true;
    environmentFile = config.sops.templates."atticd.env".path;
    settings = {
      listen = "${addr}:${toString port}";
      api-endpoint = "http://${addr}:${toString port}/";
      storage = {
        type = "local";
        path = store;
      };
      garbage-collection.default-retention-period = "3 months";
    };
  };

  services.prometheus.exporters.node.extraFlags = ["--collector.textfile.directory=/run/attic-metrics"];

  users = {
    users.attic-metrics = {
      isSystemUser = true;
      group = "attic-metrics";
    };
    groups.attic-metrics = {};
  };

  systemd = {
    tmpfiles.rules = ["Z /var/lib/atticd - atticd atticd -"];

    services.attic-metrics = {
      after = ["atticd.service"];
      path = [pkgs.sqlite pkgs.gawk];
      serviceConfig =
        hardening.sealed
        // {
          Type = "oneshot";
          User = "attic-metrics";
          Group = "attic-metrics";
          SupplementaryGroups = ["atticd"];
          PrivateUsers = "identity";
          TemporaryFileSystem = ["/var:ro" "/tank:ro"];
          BindReadOnlyPaths = "/var/lib/atticd:/var/lib/attic-db";
          RuntimeDirectory = "attic-metrics";
          RuntimeDirectoryMode = "0755";
          RuntimeDirectoryPreserve = true;
          UMask = "0022";
          MemoryMax = "128M";
          TasksMax = 8;
          TimeoutStartSec = "1min";
        };
      script = ''
        set -o pipefail
        d=$RUNTIME_DIRECTORY
        db=/var/lib/attic-db/server.db
        [ -e $db-wal ] || db="file:$db?immutable=1"
        q="FROM object o JOIN cache c ON c.id = o.cache_id JOIN nar n ON n.id = o.nar_id WHERE c.name = '${net.cluster.atticCache}'"
        sqlite3 -readonly -separator ' ' "$db" "
          SELECT 'total', count(*), coalesce(sum(n.nar_size), 0), coalesce(max(strftime('%s', o.created_at)), 0), coalesce(max(strftime('%s', o.last_accessed_at)), 0), coalesce(sum(CASE WHEN o.last_accessed_at IS NOT NULL THEN 1 ELSE 0 END), 0), coalesce(sum(CASE WHEN o.last_accessed_at IS NOT NULL THEN n.nar_size ELSE 0 END), 0) $q;
          SELECT 'system', o.store_path, strftime('%s', o.created_at), coalesce(strftime('%s', o.last_accessed_at), 0) $q AND o.store_path LIKE '%-nixos-system-%';
        " | awk -v cache=${net.cluster.atticCache} '
          $1 == "total" {n = $2; bytes = $3; last_push = $4; last_pull = $5; pulled_n = $6; pulled_bytes = $7; next}
          {
            h = $2
            sub(/.*-nixos-system-/, "", h)
            sub(/-[0-9]+\.[0-9]+\..*$/, "", h)
            gens[h]++
            ts = $3 + 0
            acc = $4 + 0
            if (ts > sys_push[h]) sys_push[h] = ts
            if (acc > sys_pull[h]) sys_pull[h] = acc
          }
          END {
            print "# HELP attic_objects Store paths in the cache."
            print "# TYPE attic_objects gauge"
            printf "attic_objects{cache=\"%s\"} %d\n", cache, n
            print "# HELP attic_pulled_objects Store paths downloaded at least once."
            print "# TYPE attic_pulled_objects gauge"
            printf "attic_pulled_objects{cache=\"%s\"} %d\n", cache, pulled_n
            print "# HELP attic_nar_size_bytes Uncompressed NAR size of all store paths in the cache."
            print "# TYPE attic_nar_size_bytes gauge"
            printf "attic_nar_size_bytes{cache=\"%s\"} %d\n", cache, bytes
            print "# HELP attic_pulled_nar_size_bytes Uncompressed NAR size of store paths downloaded at least once."
            print "# TYPE attic_pulled_nar_size_bytes gauge"
            printf "attic_pulled_nar_size_bytes{cache=\"%s\"} %d\n", cache, pulled_bytes
            print "# HELP attic_last_push_time_seconds Time the newest store path was pushed."
            print "# TYPE attic_last_push_time_seconds gauge"
            printf "attic_last_push_time_seconds{cache=\"%s\"} %d\n", cache, last_push
            print "# HELP attic_last_pull_time_seconds Time a store path was last downloaded."
            print "# TYPE attic_last_pull_time_seconds gauge"
            printf "attic_last_pull_time_seconds{cache=\"%s\"} %d\n", cache, last_pull
            print "# HELP attic_system_last_push_time_seconds Time the newest NixOS system of a machine was pushed."
            print "# TYPE attic_system_last_push_time_seconds gauge"
            for (h in sys_push) printf "attic_system_last_push_time_seconds{cache=\"%s\",machine=\"%s\"} %d\n", cache, h, sys_push[h]
            print "# HELP attic_system_last_pull_time_seconds Time a NixOS system of a machine was last downloaded."
            print "# TYPE attic_system_last_pull_time_seconds gauge"
            for (h in sys_pull) if (sys_pull[h] > 0) printf "attic_system_last_pull_time_seconds{cache=\"%s\",machine=\"%s\"} %d\n", cache, h, sys_pull[h]
            print "# HELP attic_system_generations Cached NixOS system generations per machine."
            print "# TYPE attic_system_generations gauge"
            for (h in gens) printf "attic_system_generations{cache=\"%s\",machine=\"%s\"} %d\n", cache, h, gens[h]
          }
        ' >$d/attic.prom.tmp
        mv $d/attic.prom.tmp $d/attic.prom
      '';
    };

    timers.attic-metrics = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "5min";
      };
    };

    services.atticd = {
      requires = ["zfs-datasets.service"];
      after = ["zfs-datasets.service"];
      serviceConfig = {
        DynamicUser = lib.mkForce false;
        IPAddressDeny = "any";
        IPAddressAllow =
          [addr net.mgmt.subnet net.home.hosts.catbox net.offsite.hosts.offsite-1 net.offsite.hosts.framework]
          ++ net.cluster.nodes
          ++ net.clients.${user.name};
        SocketBindAllow = "tcp:${toString port}";
        SocketBindDeny = "any";
        PrivateIPC = true;
        UMask = lib.mkForce "0027";
        TemporaryFileSystem = "/tank";
        BindPaths = store;
        MemoryMax = "4G";
        TasksMax = 256;
        CPUWeight = 50;
        IOWeight = 50;
      };
    };
  };

  networking.firewall.interfaces.cluster.allowedTCPPorts = [port];
}
