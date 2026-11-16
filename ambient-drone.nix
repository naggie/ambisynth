# Generative ambient drone (ambient-drone.scd). `ambient-drone` plays it until
# Ctrl+C; `ambient-drone <file.opus>` renders 2 h to that file.
# nixpkgs' supercollider is linux-only (meta.platforms, stable and unstable),
# so on darwin sclang comes from the official app bundle instead.
{
  _7zz,
  coreutils,
  fetchurl,
  ffmpeg-headless,
  lib,
  opus-tools,
  pipewire,
  stdenvNoCC,
  supercollider,
  writeShellApplication,
}:

let
  supercolliderApp = stdenvNoCC.mkDerivation rec {
    pname = "supercollider-app";
    version = "3.14.1";
    src = fetchurl {
      url = "https://github.com/supercollider/supercollider/releases/download/Version-${version}/SuperCollider-${version}-macOS-universal.dmg";
      hash = "sha256-7SZLMnUtJ/yG5QbdCn6zbefBnrznPD/fLtVRT4xz8C4=";
    };
    nativeBuildInputs = [ _7zz ];
    unpackPhase = ''
      7zz x -bso0 -bsp0 $src
    '';
    installPhase = ''
      mkdir -p $out/Applications
      cp -R SuperCollider/SuperCollider.app $out/Applications/
    '';
    # leave the signed bundle untouched: stripping or patching breaks its
    # code signature
    dontFixup = true;
  };
in
writeShellApplication {
  name = "ambient-drone";
  # coreutils: GNU mktemp on darwin too. On linux sclang boots scsynth from
  # PATH ("exec: scsynth: not found" without it); the darwin bundle finds its
  # own
  runtimeInputs = [
    coreutils
    ffmpeg-headless
    opus-tools
  ]
  ++ lib.optionals stdenvNoCC.isLinux [
    pipewire.jack
    supercollider
  ];
  text =
    (
      if stdenvNoCC.isDarwin then
        # plays through CoreAudio's default output. No QT_QPA_PLATFORM: the
        # bundle ships only the cocoa platform plugin
        ''
          sclang=${supercolliderApp}/Applications/SuperCollider.app/Contents/MacOS/sclang
          play=()
        ''
      else
        # scsynth talks JACK; pw-jack points it at PipeWire. sclang is a Qt
        # build, offscreen lets it start without a display (SSH, tty)
        ''
          export QT_QPA_PLATFORM=offscreen
          sclang=sclang
          play=(pw-jack)
        ''
    )
    + ''
      if [ $# -eq 0 ]; then
          exec "''${play[@]}" "$sclang" ${./ambient-drone.scd}
      fi

      # NRT renders FLAC, then opusenc converts. The temp files sit beside the
      # output: 2 h of 24-bit stereo FLAC is ~0.7 GB, too much for a tmpfs /tmp
      flac=$(mktemp --suffix=.flac -p "$(dirname "$1")")
      cover=$(mktemp --suffix=.jpg -p "$(dirname "$1")")
      trap 'rm -f "$flac" "$cover"' EXIT
      "$sclang" ${./ambient-drone.scd} "$flac"
      # cover art: spectrogram of this render, log frequency up to 2 kHz.
      # Resampled to 4 kHz first: showspectrumpic's start/stop options left
      # the partials squashed into the bottom few pixels
      ffmpeg -v error -y -i "$flac" -lavfi \
          "aresample=4000,showspectrumpic=s=1400x1400:legend=0:mode=combined:color=magma:scale=log:fscale=log:drange=70" \
          -frames:v 1 -q:v 2 "$cover"
      opusenc --quiet --bitrate 128 --picture "$cover" "$flac" "$1"
    '';
  meta.platforms = lib.platforms.linux ++ lib.platforms.darwin;
}
