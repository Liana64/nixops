{
  config,
  hardening,
  inputs,
  lib,
  pkgs,
  ...
}: let
  inherit (inputs.self.network) offsite;
  addr = offsite.hosts.${config.networking.hostName};
  topic = config.networking.hostName;
  list = name: xs: pkgs.writeText name (lib.concatLines xs);
  users = list "users" (lib.attrNames config.users.users);
  peers = list "peers" (map (p: p.PublicKey) config.systemd.network.netdevs."20-wg0".wireguardPeers);
  alt = xs: "(${lib.concatMapStringsSep "|" lib.escapeRegex xs})";
  login = "^Accepted [a-z-]+ for ${alt config.services.openssh.settings.AllowUsers} from ${alt [offsite.hosts.framework]} ";
in {
  systemd.services.tripwire = {
    after = ["ntfy-sh.service"];
    path = with pkgs; [curl gawk wireguard-tools];
    script = ''
      cursor=$RUNTIME_DIRECTORY/cursor
      cursor_new=$RUNTIME_DIRECTORY/cursor.new
      if [ -f "$cursor" ]; then cp -- "$cursor" "$cursor_new"; else rm -f -- "$cursor_new"; fi
      alerts=$(
        cut -d: -f1 /etc/passwd | grep -vxF -f ${users} | sed 's/^/unknown user: /'
        awk -F: '$3 == 0 && $1 != "root" { print "uid 0: " $1 }' /etc/passwd
        wg show wg0 peers | grep -vxF -f ${peers} | sed 's/^/unknown wg peer: /'
        journalctl -b -q -u sshd -o cat -g '^Accepted ' --cursor-file="$cursor_new" | grep -vE '${login}' || true
        for f in /var/lib/audit-wall/alerts/*; do
          [ -s "$f" ] && printf '%s: %s\n' "''${f##*/}" "$(cat "$f")"
        done
      )
      last=$RUNTIME_DIRECTORY/last
      if [ -n "$alerts" ] && [ "$alerts" != "$(cat "$last" 2>/dev/null)" ]; then
        curl -fsS -H "Title: ${topic}" -H "Priority: urgent" -d "$alerts" http://${addr}:2586/${topic} || exit 1
        printf '%s' "$alerts" > "$last"
      fi
      [ -f "$cursor_new" ] && mv -f -- "$cursor_new" "$cursor" || true
    '';
    serviceConfig =
      hardening.confined
      // {
        Type = "oneshot";
        CapabilityBoundingSet = "CAP_NET_ADMIN";
        SupplementaryGroups = ["systemd-journal"];
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_NETLINK"];
        IPAddressDeny = "any";
        IPAddressAllow = addr;
        RuntimeDirectory = "tripwire";
        RuntimeDirectoryPreserve = true;
      };
  };
  systemd.timers.tripwire = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
    };
  };
}
