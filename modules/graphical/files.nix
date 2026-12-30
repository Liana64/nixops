# @desc: Thunar file manager, one process per launch
{...}: {
  flake.modules.nixos.files = {...}: {
    programs.thunar.enable = true;
    nixpkgs.overlays = [
      (_: prev: {
        thunar-unwrapped = prev.thunar-unwrapped.overrideAttrs (old: {
          postPatch =
            (old.postPatch or "")
            + ''
              substituteInPlace thunar/thunar-application.c \
                --replace-fail "G_APPLICATION_HANDLES_COMMAND_LINE" "G_APPLICATION_HANDLES_COMMAND_LINE | G_APPLICATION_NON_UNIQUE"
            '';
        });
      })
    ];
  };
}
