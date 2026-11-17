# ambisynth: generative ambient drone, three commands.
# ambisynth-drone plays ambient-drone.scd:
#   ambisynth-drone              play until Ctrl+C
#   ambisynth-drone <file.opus>  render 2 h to that file
# ambisynth-drone-interactive plays ambient-drone-interactive.scd, a live,
# controllable version after Peep, the network auralizer (Gilfix and Couch,
# LISA 2000): states as continuous sound, events as short ones.
#   ambisynth-drone-interactive                    play until Ctrl+C
#   ambisynth-drone-interactive set-dread <0-1>    state: calm to dread
#   ambisynth-drone-interactive play-sound <name>  event: click, bonk, clang,
#                                                  screech, scrape, hiss, pop
#   ambisynth-drone-interactive play-sound         list the sounds
# ambisynth-thx plays thx.scd, a recreation of the THX Deep Note, once.
# The interactive subcommands send OSC to the playing sclang on its own port,
# 57130 (see the .scd), which only accepts messages from localhost.
# On darwin sclang comes from the official app bundle (../supercollider-app.nix).
{
  callPackage,
  coreutils,
  ffmpeg-headless,
  lib,
  liblo,
  opus-tools,
  pipewire,
  stdenvNoCC,
  supercollider,
  symlinkJoin,
  writeShellApplication,
}:

let
  supercolliderApp = callPackage ../supercollider-app.nix { };
  # on linux sclang boots scsynth from PATH ("exec: scsynth: not found"
  # without it); the darwin bundle finds its own
  playInputs = lib.optionals stdenvNoCC.isLinux [
    pipewire.jack
    supercollider
  ];
  setup =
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
      '';

  ambisynth-drone = writeShellApplication {
    name = "ambisynth-drone";
    # coreutils: GNU mktemp on darwin too
    runtimeInputs = [
      coreutils
      ffmpeg-headless
      opus-tools
    ]
    ++ playInputs;
    text = setup + ''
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
  };

  ambisynth-drone-interactive = writeShellApplication {
    name = "ambisynth-drone-interactive";
    runtimeInputs = [ liblo ] ++ playInputs;
    text = setup + ''
      case "''${1:-}" in
      "")
          exec "''${play[@]}" "$sclang" ${./ambient-drone-interactive.scd}
          ;;
      set-dread)
          exec oscsend localhost 57130 /dread f "''${2:?usage: ambisynth-drone-interactive set-dread <0-1>}"
          ;;
      play-sound)
          if [ -z "''${2:-}" ]; then
              # names straight from the level table in the .scd, so the list
              # cannot drift from what sclang accepts
              sed -n '/~eventDb = (/,/);/s/^ *\([a-z]*\):.*/\1/p' ${./ambient-drone-interactive.scd}
              exit 0
          fi
          exec oscsend localhost 57130 /sound s "$2"
          ;;
      *)
          echo "usage: ambisynth-drone-interactive [set-dread <0-1> | play-sound <name>]" >&2
          exit 2
          ;;
      esac
    '';
  };

  ambisynth-thx = writeShellApplication {
    name = "ambisynth-thx";
    runtimeInputs = playInputs;
    text = setup + ''
      exec "''${play[@]}" "$sclang" ${./thx.scd}
    '';
  };
in
symlinkJoin {
  name = "ambisynth";
  paths = [
    ambisynth-drone
    ambisynth-drone-interactive
    ambisynth-thx
  ];
  meta.platforms = lib.platforms.linux ++ lib.platforms.darwin;
}
