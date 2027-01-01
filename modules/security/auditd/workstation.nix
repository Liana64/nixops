# @desc: workstation auditd rules
{user, ...}: let
  agentExe = "/var/lib/audit-exe/gpg-agent";
in {
  flake.modules.nixos.auditdWorkstation = {
    pkgs,
    config,
    lib,
    ...
  }: let
    home = config.users.users.${user.name}.home;
    gnupgDirs = [
      "${home}/.gnupg/private-keys-v1.d"
      "${home}/houses/vault/gnupg/private-keys-v1.d"
    ];
    agentSrc = "${config.home-manager.users.${user.name}.programs.gpg.package}/bin/gpg-agent";
    usbguard = config.services.usbguard;
    scratchDirs = ["/tmp" "/var/tmp"];
    usbguardIPC = "/var/lib/usbguard/IPCAccessControl.d";
    ptraceRequests = {
      ptrace-attach = ["0x10" "0x4206"];
      code-injection = ["0x4"];
      data-injection = ["0x5"];
      register-injection = ["0x6" "0xd" "0xf" "0x1e" "0x4205" "0x4210" "0x4212"];
    };
  in {
    security.audit = {
      enable = "lock";
      rules =
        lib.concatMap (d: [
          "-a never,exit -F arch=b64 -F dir=${d} -F perm=rwa -F exe=${agentExe}"
          "-a always,exit -F arch=b64 -F dir=${d} -F perm=r -k gnupg-secrets"
          "-a always,exit -F arch=b64 -F dir=${d} -F perm=wa -k gnupg-tamper"
        ])
        gnupgDirs
        ++ lib.optionals usbguard.enable [
          "-w ${usbguard.ruleFile} -p wa -k usbguard"
          "-w ${usbguardIPC} -p wa -k usbguard"
        ]
        ++ [
          "-a never,exit -F arch=b64 -F dir=/nix/var/nix/db -F perm=wa -F exe=${config.nix.package.nix-cli or config.nix.package}/bin/nix"
          "-a never,exit -F arch=b64 -F dir=/nix/var/nix/db -F perm=wa -F exe=${pkgs.nh-unwrapped}/bin/nh"
          "-a always,exit -F arch=b64 -F dir=/nix/var/nix/db -F perm=wa -k nix-db"

          "-a always,exit -F arch=b64 -S process_vm_writev -k data-injection"
        ]
        ++ lib.optionals (config.services.dbus.implementation == "broker") (
          map (exe: "-a never,exit -F arch=b64 -S memfd_create -F exe=${config.services.dbus.brokerPackage}/bin/${exe}") ["dbus-broker" "dbus-broker-launch"]
        )
        ++ [
          "-a always,exit -F arch=b64 -S memfd_create -F a1&0x10 -F success=1 -k memfd-exec"
          "-a always,exit -F arch=b32 -S all -k 32bit-abi"
        ]
        ++ lib.concatLists (lib.mapAttrsToList (key: map (req: "-a always,exit -F arch=b64 -S ptrace -F a0=${req} -k ${key}")) ptraceRequests)
        # dir= matches every inode a syscall touches, and the ELF interpreter lives
        # in /nix/store, so writable-tree execs must precede the store exclusion
        ++ map (exec: "-a always,exit -F arch=b64 -S execve,execveat ${exec}") (
          ["-F dir=/dev/shm -k exec-scratch"]
          ++ map (d: "-F dir=${d} -F auid=unset -k exec-scratch") scratchDirs
          ++ map (d: "-F dir=${d} -k exec-scratch-user") (scratchDirs ++ ["/run/user"])
          ++ ["-F dir=/home -k exec-home"]
        )
        ++ [
          "-a never,exit -F arch=b64 -S execve,execveat -F dir=${dirOf agentExe}"
          "-a never,exit -F arch=b64 -S execve,execveat -F dir=/var/lib/flatpak"
          "-a always,exit -F arch=b64 -S execve,execveat -F dir=/var -F success=1 -k exec-nonstore"
          "-a always,exit -F arch=b64 -S execve,execveat -F dir=/mnt -F success=1 -k exec-nonstore"
          "-a never,exit -F arch=b64 -S execve,execveat -F dir=/nix/store"
          "-a never,exit -F arch=b64 -S execve,execveat -F dir=/run/wrappers"
          "-a always,exit -F arch=b64 -S execve,execveat -F success=1 -k exec-nonstore"
          # euid is the init-namespace uid, so unprivileged userns mounts never match
          "-a always,exit -F arch=b64 -S mount,mount_setattr,move_mount,fsmount -F auid>=1000 -F auid!=unset -F euid=0 -k mount-tamper"
        ];
    };

    boot.kernel.sysctl."vm.memfd_noexec" = 1;

    system.activationScripts.audit-exe = ''
      install -d -m 0755 ${dirOf agentExe}
      if ! ${pkgs.diffutils}/bin/cmp -s ${agentSrc} ${agentExe}; then
        install -m 0555 ${agentSrc} ${agentExe}.tmp
        mv -f ${agentExe}.tmp ${agentExe}
      fi
    '';

    systemd.tmpfiles.rules =
      [
        "d ${dirOf agentExe} 0755 root root -"
        "d /mnt 0755 root root -"
      ]
      ++ lib.optional usbguard.enable "d ${usbguardIPC} 0755 root root -";

    systemd.services.audit-rules-nixos = {
      after = ["systemd-tmpfiles-setup.service"];
      restartIfChanged = false;
      serviceConfig.ExecCondition = pkgs.writeShellScript "audit-unlocked" ''
        ! ${config.security.audit.package}/bin/auditctl -s | ${pkgs.gnugrep}/bin/grep -qx 'enabled 2'
      '';
      serviceConfig.ExecStartPre = "-${config.systemd.package}/bin/systemd-tmpfiles --create ${pkgs.writeText "audit-gnupg.conf" (lib.concatLines (
        [
          "d ${home}/houses 0700 ${user.name} users -"
          "d ${home}/houses/vault 0700 ${user.name} users -"
        ]
        ++ lib.concatMap (d: [
          "d ${dirOf d} 0700 ${user.name} users -"
          "d ${d} 0700 ${user.name} users -"
        ])
        gnupgDirs
      ))}";
    };
  };

  flake.modules.homeManager.auditd = {
    config,
    lib,
    ...
  }: {
    systemd.user.services.gpg-agent = lib.mkIf config.services.gpg-agent.enable {
      Unit.X-Restart-Triggers = ["${config.programs.gpg.package}"];
      Service.ExecStart = lib.mkForce "${agentExe} --supervised";
    };

    housing.houses.vault.capabilities.landlock.roDirs = lib.mkIf (config.housing.houses.vault.enable or false) [(dirOf agentExe)];
    systemd.user.services.vault-agent = lib.mkIf (config.housing.houses.vault.enable or false) {
      Unit.X-Restart-Triggers = ["${config.programs.gpg.package}"];
      Service.ExecStart = lib.mkForce "${config.housing.houses.vault.runner}/bin/house-vault ${agentExe} --daemon --no-detach";
    };
  };
}
