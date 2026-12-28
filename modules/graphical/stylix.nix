# @desc: Stylix theming (home)
{user, ...}: {
  flake.modules.homeManager.stylix = {
    inputs,
    config,
    pkgs,
    lib,
    colors,
    ...
  }: let
    # base16 palette comes from the active colors theme.
    inherit (colors) base16;

    # Named aliases for readability in overrides below.
    background = base16.base00;
    mbg = base16.base01;
    foreground = base16.base05;
    white = base16.base07;
    red = base16.base08;
    orange = base16.base09;
    green = base16.base0B;
    highlight = base16.base0D;
    emerald = base16.base0F;

    mix = import ../_lib/mix.nix lib;
  in {
    imports = [inputs.stylix.homeModules.stylix];

    stylix = {
      enable = true;
      polarity = "dark";
      image = ../../share/wallpapers/flower.png;

      base16Scheme = lib.mapAttrs (_: lib.removePrefix "#") base16;

      fonts = {
        monospace = {
          package = pkgs.nerd-fonts.jetbrains-mono;
          name = "JetBrainsMono Nerd Font";
        };
        sansSerif = {
          package = pkgs.cantarell-fonts;
          name = "Cantarell";
        };
        serif = {
          package = pkgs.noto-fonts;
          name = "Noto Serif";
        };
        emoji = {
          package = pkgs.noto-fonts-color-emoji;
          name = "Noto Color Emoji";
        };
      };

      cursor = {
        package = pkgs.bibata-cursors;
        name = "Bibata-Modern-Classic";
        size = 16;
      };

      icons = {
        enable = true;
        package = pkgs.papirus-icon-theme;
        dark = "Papirus-Dark";
        light = "Papirus";
      };

      # Modules with manual theming today — migrate one at a time.
      targets = {
        gnome.colors.enable = false;
        waybar.enable = false;
        halloy.enable = false;
        kitty.enable = false;
        neovim.enable = false;
        helix.enable = false;
        swaylock.enable = false;
        mako.enable = false;
        obsidian.enable = false;
        firefox.profileNames = [user.name];

        # Thunar (and other GTK apps) use these named colors for view/window bg.
        gtk.extraCss = ''
          @define-color window_bg_color ${colors.background};
          @define-color view_bg_color ${colors.background};
        '';
      };
    };

    qt.kvantum.themes = let
      render = template: extension:
        config.lib.stylix.colors {
          template = builtins.readFile "${inputs.stylix}/modules/qt/${template}";
          inherit extension;
        };
    in
      lib.mkForce [
        (pkgs.runCommandLocal "base16-kvantum" {} ''
          d=$out/share/Kvantum/Base16Kvantum
          mkdir -p $d
          sed -e 's/^highlight\.color=.*/highlight.color=${highlight}/' \
              -e 's/^highlight\.text\.color=.*/highlight.text.color=${foreground}/' \
            ${render "kvconfig.mustache" ".kvconfig"} > $d/Base16Kvantum.kvconfig
          sed '/id="itemview-\(toggled\|pressed\)/,+1 s/fill:${base16.base04}/fill:${colors.gray}/' \
            ${render "kvantum.svg.mustache" ".svg"} > $d/Base16Kvantum.svg
        '')
      ];

    # Dark mode for electron flatpaks
    gtk.gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
    gtk.gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;

    wayland.windowManager.sway.config.colors = let
      flat = bg: {
        border = bg;
        background = bg;
        text = foreground;
        indicator = bg;
        childBorder = bg;
      };
      active = flat (mix colors.gray emerald 20) // {text = white;};
      inactive = flat (mix background emerald 10);
    in {
      focused = lib.mkForce active;
      focusedInactive = lib.mkForce inactive;
      unfocused = lib.mkForce inactive;
      urgent = lib.mkForce {
        border = red;
        background = red;
        text = white;
        indicator = red;
        childBorder = red;
      };
    };

    # Swaylock: highlight ring, dark inside. Swaylock wants RRGGBBAA (no #).
    programs.swaylock.settings = let
      rgba = hex: (lib.removePrefix "#" hex) + "ff";
      transparent = "00000000";
    in {
      image = "${../../share/wallpapers/flower.png}";
      color = rgba background;
      ring-color = rgba highlight;
      inside-color = rgba mbg;
      text-color = rgba foreground;
      line-color = transparent;
      separator-color = transparent;
      key-hl-color = rgba green;
      bs-hl-color = rgba red;

      ring-ver-color = rgba orange;
      inside-ver-color = rgba mbg;
      text-ver-color = rgba foreground;

      ring-wrong-color = rgba red;
      inside-wrong-color = rgba mbg;
      text-wrong-color = rgba foreground;

      ring-clear-color = rgba green;
      inside-clear-color = rgba mbg;
      text-clear-color = rgba foreground;

      caps-lock-key-hl-color = rgba orange;
      caps-lock-bs-hl-color = rgba red;
    };
  };
}
