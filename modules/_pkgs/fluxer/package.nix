{
  lib,
  stdenv,
  appimageTools,
  fetchurl,
  autoPatchelfHook,
  alsa-lib,
  at-spi2-atk,
  cups,
  gtk3,
  libgbm,
  libGL,
  libnotify,
  libpulseaudio,
  libva,
  libxkbcommon,
  nss,
  pipewire,
  systemdLibs,
  libxcomposite,
  libxdamage,
  libxrandr,
}: let
  pname = "fluxer";
  version = "2026.1206.41017";
  appimage = fetchurl {
    url = "https://github.com/fluxerapp/fluxer/releases/download/fluxer-desktop-stable%40${version}/Fluxer-${version}-linux-x86_64.AppImage";
    hash = "sha256-ITPctJfYit8gY6al/NiEZHQfD2d2fcqbOpz57QUh5Do=";
  };
in
  stdenv.mkDerivation {
    inherit pname version;
    src = appimageTools.extractType2 {
      inherit pname version;
      src = appimage;
    };

    nativeBuildInputs = [autoPatchelfHook];
    buildInputs = [alsa-lib at-spi2-atk cups gtk3 libgbm libxkbcommon nss pipewire libxcomposite libxdamage libxrandr];
    runtimeDependencies = map lib.getLib [libGL libnotify libpulseaudio libva systemdLibs];

    installPhase = ''
      mkdir -p $out/bin $out/share/applications
      cp -r . $out/lib
      rm -rf $out/lib/{usr,AppRun,chrome-sandbox,fluxer.png,.DirIcon,*.desktop}
      cp -r usr/share/icons $out/share
      substitute app.fluxer.FluxerDesktop.desktop $out/share/applications/app.fluxer.FluxerDesktop.desktop \
        --replace-fail 'Exec=AppRun' 'Exec=fluxer' \
        --replace-fail '"/opt/Fluxer/fluxer"' 'fluxer'
      ln -s $out/lib/fluxer $out/bin/fluxer
    '';

    meta = {
      description = "Fluxer instant messaging and VoIP client";
      homepage = "https://fluxer.com";
      license = lib.licenses.unfree;
      platforms = ["x86_64-linux"];
      mainProgram = "fluxer";
    };
  }
