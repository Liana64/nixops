# @desc: auditd audit logging
{...}: {
  flake.modules.nixos.auditd = {
    config,
    lib,
    hardening,
    ...
  }: {
    security.auditd.enable = true;
    security.auditd.settings = {
      max_log_file = 16;
      max_log_file_action = "rotate";
      num_logs = 5;
      priority_boost = 0;
      space_left = 2048;
      space_left_action = "syslog";
      admin_space_left_action = "syslog";
      disk_full_action = "syslog";
      disk_error_action = "syslog";
    };
    security.audit = {
      enable = lib.mkDefault true;
      backlogLimit = 8192;
      rules = lib.mkBefore (
        [
          "-a never,exit -F gid=${toString config.ids.gids.nixbld}"
          "-a never,exclude -F msgtype=BPF -F pid=1"
        ]
        ++ map (f: "-w ${f} -p wa -k identity") (["/etc/passwd" "/etc/group" "/etc/shadow"] ++ lib.optional (config.environment.etc ? sudoers) "/etc/sudoers")
        ++ [
          "-w /var/log/audit -p wa -k audit-tamper"
          "-a always,exit -F arch=b64 -S init_module,finit_module -k module-load"
          "-a always,exit -F arch=b64 -S delete_module -k module-unload"
          # skip systemd's own MS_REMOUNT|MS_RDONLY sandbox mounts, catch any rw remount
          "-a never,exit -F arch=b64 -S mount -F auid=unset -F a3&=0x21"
          "-a always,exit -F arch=b64 -S mount -F euid=0 -F a3&0x20 -k store-remount"
          "-a always,exit -F arch=b64 -S mount_setattr -F auid!=unset -F euid=0 -k store-remount"
        ]
      );
    };

    # Watch targets must exist when rules load at sysinit, or auditctl -R aborts
    # and drops every rule after the failing line, including the -e 2 lock
    systemd.tmpfiles.rules = ["d /var/log/audit 0700 root root -"];
    # no seccomp filter, a SIGSYS'd auditd at boot means no audit trail, and
    # RefuseManualStop blocks --live probes; PrivateNetwork would sever the
    # init-namespace audit netlink, CAP_CHOWN covers log_group rotation chowns
    systemd.services.auditd.serviceConfig =
      builtins.removeAttrs hardening.confined ["SystemCallFilter" "MemoryDenyWriteExecute" "ProcSubset" "UMask"]
      // {
        RestrictAddressFamilies = "AF_UNIX AF_NETLINK";
        CapabilityBoundingSet = "CAP_AUDIT_CONTROL CAP_AUDIT_READ CAP_AUDIT_WRITE CAP_CHOWN";
        Nice = -4;
      };
  };
}
