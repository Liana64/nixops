{lib, ...}: {
  services.snapper = {
    persistentTimer = true;
    configs = lib.genAttrs ["home" "persist"] (n: {
      SUBVOLUME = "/${n}";
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = 48;
      TIMELINE_LIMIT_DAILY = 30;
      TIMELINE_LIMIT_MONTHLY = 0;
      TIMELINE_LIMIT_YEARLY = 0;
    });
  };
}
