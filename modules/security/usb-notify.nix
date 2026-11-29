# @desc: ntfy alert on USB device hotplug (coldplug and boot-time enumeration skipped)
{...}: {
  flake.modules.nixos.usbNotify = {
    config,
    hardening,
    pkgs,
    ...
  }: {
    sops.secrets."ntfy/usb" = {};

    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{SYNTH_UUID}!="?*", TAG+="systemd", ENV{SYSTEMD_WANTS}+="usb-notify@%k.service"
    '';

    systemd.services."usb-notify@" = {
      wants = ["network-online.target"];
      after = ["network-online.target"];
      path = [pkgs.curl];
      scriptArgs = "%i";
      script = ''
        [ "$(systemctl is-system-running)" = starting ] && exit 0
        dev=$1
        attr() { cat "/sys/bus/usb/devices/$dev/$1" 2>/dev/null; }
        curl -fsS -m 10 --retry 5 --retry-all-errors -K "$CREDENTIALS_DIRECTORY/ntfy" \
          -H "Title: ${config.networking.hostName}: usb $dev" -H "Priority: high" -H "Tags: electric_plug" \
          -d "$(attr idVendor):$(attr idProduct) $(attr manufacturer) $(attr product) $(attr serial)"
      '';
      serviceConfig =
        hardening.confined
        // {
          Type = "oneshot";
          DynamicUser = true;
          LoadCredential = "ntfy:${config.sops.secrets."ntfy/usb".path}";
          RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        };
    };
  };
}
