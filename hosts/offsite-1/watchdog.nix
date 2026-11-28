{
  config,
  hardening,
  inputs,
  pkgs,
  ...
}: let
  addr = inputs.self.network.offsite.hosts.${config.networking.hostName};
  url = "http://${addr}:2586";
  topic = config.networking.hostName;
  notify = msg: ''curl -fsS -H "Title: ${topic}" -H "Priority: urgent" -d "${msg}" ${url}/${topic}'';
in {
  systemd.services.watchdog = {
    after = ["ntfy-sh.service"];
    path = [pkgs.curl];
    script = ''
      silent=$RUNTIME_DIRECTORY/silent
      if [ -n "$(curl -fsS '${url}/watchdog/json?poll=1&since=10m')" ]; then
        [ -e "$silent" ] && rm "$silent" && ${notify "cluster alerting recovered"}
        exit 0
      fi
      [ -e "$silent" ] || { ${notify "cluster alerting silent: no Watchdog for 10m"} && touch "$silent"; }
    '';
    serviceConfig =
      hardening.confined
      // {
        Type = "oneshot";
        DynamicUser = true;
        RestrictAddressFamilies = ["AF_INET"];
        IPAddressDeny = "any";
        IPAddressAllow = addr;
        RuntimeDirectory = "watchdog";
        RuntimeDirectoryPreserve = true;
      };
  };
  systemd.timers.watchdog = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "15min";
      OnUnitActiveSec = "5min";
    };
  };
}
