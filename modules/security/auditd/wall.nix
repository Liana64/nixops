# @desc: audit wall: polls audit keys, lock, disk and failed units into a banner and desktop notification
{...}: {
  flake.modules.nixos.auditdWorkstation = {
    pkgs,
    config,
    hardening,
    ...
  }: let
    austatus = pkgs.writeShellScriptBin "austatus" (builtins.readFile ../../bin/austatus);
    wallKeys = ["usbguard" "gnupg-secrets" "gnupg-tamper" "code-injection" "data-injection" "register-injection" "ptrace-attach" "32bit-abi" "exec-scratch" "memfd-exec"];
  in {
    environment.systemPackages = [austatus];

    systemd.tmpfiles.rules = [
      "d /var/lib/audit-wall 0755 root root -"
      "d /var/lib/audit-wall/alerts 0755 root root -"
      "d /var/lib/audit-wall/latch 0755 root root -"
    ];

    systemd.services.audit-wall = {
      path = [config.security.audit.package];
      environment = {
        BOOT_ID = "%b";
        LC_TIME = "C";
      };
      script = ''
        ack=/var/lib/audit-wall/ack
        banner=/run/audit-wall/banner
        [ -s "$ack" ] || date '+%m/%d/%Y %T' > "$ack"
        summary=""
        status=$(auditctl -s 2>/dev/null)
        # a rule that fails at boot drops the -e 2 lock silently
        echo "$status" | grep -qx 'enabled 2' || summary="$summary audit-unlocked"
        apid=$(echo "$status" | sed -n 's/^pid //p')
        if [ "''${apid:-0}" -eq 0 ]; then summary="$summary auditd-dead"; fi
        lost=$(echo "$status" | sed -n 's/^lost //p')
        lost=''${lost:-0}
        boot=$BOOT_ID
        base=/var/lib/audit-wall/lost
        read -r bboot blost 2>/dev/null < "$base" || true
        if ! [ "$base" -nt "$ack" ]; then
          bboot=$boot blost=$lost
        elif [ "$bboot" != "$boot" ]; then
          bboot=$boot blost=0
        fi
        echo "$bboot $blost" > "$base"
        if [ "$lost" -gt "$blost" ]; then summary="$summary audit-lost:$((lost - blost))"; fi
        # Rule (re)loads tag the key on a CONFIG_CHANGE bundled with an auditctl
        # SYSCALL keyed (null); match key on SYSCALL so reboots/switches don't trip.
        # $ack is "date time": -ts needs it as two args, so it must stay unquoted
        keys=$(ausearch -ts $(cat "$ack") 2>/dev/null | grep '^type=SYSCALL' | grep -oE 'key="[^"]*"' || true)
        for key in ${toString wallKeys}; do
          count=$(printf '%s\n' "$keys" | grep -cx "key=\"$key\"" || true)
          latch=/var/lib/audit-wall/latch/$key
          if [ "$latch" -nt "$ack" ] && [ "$(cat "$latch")" -gt "$count" ]; then count=$(cat "$latch"); fi
          if [ "$count" -gt 0 ]; then
            echo "$count" > "$latch"
            summary="$summary $key:$count"
          fi
        done
        for f in /var/lib/audit-wall/alerts/*; do
          if [ -s "$f" ]; then summary="$summary ''${f##*/}:$(wc -l <"$f")"; fi
        done
        failed=$(systemctl list-units --failed --no-legend --plain | wc -l)
        if [ "$failed" -gt 0 ]; then summary="$summary failed-units:$failed"; fi
        # stateless df poll instead of auditd exec actions, banner self-clears
        free=$(df --output=avail -m /var/log | tail -n1 | tr -d ' ')
        if [ "$free" -lt ${toString config.security.auditd.settings.space_left} ]; then summary="$summary audit-disk:''${free}MB-free"; fi
        new=""
        if [ -n "$summary" ]; then
          new="audit wall: $summary (austatus for details, 'austatus ack' clears)"
        fi
        # unchanged rewrites would retrigger the notify path unit below
        if [ "$new" != "$(cat "$banner" 2>/dev/null)" ]; then
          if [ -n "$new" ]; then echo "$new" > "$banner"; else : > "$banner"; fi
        fi
      '';
      serviceConfig =
        hardening.confined
        // {
          Type = "oneshot";
          CapabilityBoundingSet = "CAP_AUDIT_CONTROL";
          RestrictAddressFamilies = ["AF_UNIX" "AF_NETLINK"];
          ReadWritePaths = ["/var/lib/audit-wall"];
          RuntimeDirectory = "audit-wall";
          RuntimeDirectoryMode = "0755";
          RuntimeDirectoryPreserve = true;
          ProtectProc = "default";
          UMask = "0022";
        };
    };
    systemd.timers.audit-wall = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "10min";
      };
    };
  };

  flake.modules.homeManager.auditd = {
    pkgs,
    hardening,
    ...
  }: {
    systemd.user.paths.audit-wall-notify = {
      Unit.Description = "Watch the audit wall banner";
      Path.PathChanged = "/run/audit-wall/banner";
      Install.WantedBy = ["graphical-session.target"];
    };
    systemd.user.services.audit-wall-notify = {
      Unit.Description = "Audit wall desktop notification";
      Unit.After = ["graphical-session.target"];
      Install.WantedBy = ["graphical-session.target"];
      Service =
        hardening.base
        // {
          Type = "oneshot";
          ExecStart = pkgs.writeShellScript "audit-wall-notify" ''
            banner=/run/audit-wall/banner
            idf=$XDG_RUNTIME_DIR/audit-wall-notify.id
            if [ -s "$banner" ]; then
              id=$(cat "$idf" 2>/dev/null || echo 0)
              ${pkgs.libnotify}/bin/notify-send -p -r "$id" -u critical -a audit-wall -t 0 \
                "Audit wall" "$(cat "$banner")" > "$idf"
            elif [ -s "$idf" ]; then
              ${pkgs.glib}/bin/gdbus call --session --dest org.freedesktop.Notifications \
                --object-path /org/freedesktop/Notifications \
                --method org.freedesktop.Notifications.CloseNotification \
                "$(cat "$idf")" > /dev/null || true
              rm -f "$idf"
            fi
          '';
        };
    };
  };
}
