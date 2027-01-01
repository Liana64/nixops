# @desc: House cgroup slices
{...}: {
  flake.modules.homeManager.housing = {
    lib,
    pkgs,
    ...
  }: {
    options.housing.houses = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({name, ...}: {
        capabilities.execWrappers.slice = lib.hm.dag.entryBefore ["dirSetup"] ''
          [ "''${SYSTEMD_EXEC_PID:-}" != "$$" ] && [ -S "$XDG_RUNTIME_DIR/systemd/private" ] || exec "$@"
          exec ${pkgs.systemd}/bin/systemd-run --user --scope --quiet --collect \
            --slice=house-${name}.slice --unit="house-${name}-$$" -- "$@"
        '';
      }));
    };
  };
}
