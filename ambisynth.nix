# Copyright (C) 2026 Cal Bryant
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# ambisynth: generative ambient drone, three commands.
# ambisynth-drone plays ambient-drone.scd:
#   ambisynth-drone              play until Ctrl+C
#   ambisynth-drone <file.opus>  render 2 h to that file
# ambisynth-drone-interactive plays ambient-drone-interactive.scd, a live,
# controllable version after Peep, the network auralizer (Gilfix and Couch,
# LISA 2000): states as continuous sound, events as short ones.
#   ambisynth-drone-interactive                    play until Ctrl+C
#   ambisynth-drone-interactive set-dread <0-1>    state: calm to dread
#   ambisynth-drone-interactive set-fullness <0-1>  thin to full drone
#   ambisynth-drone-interactive set-cello <0-1>     cello chord level
#   ambisynth-drone-interactive set-engine <0-1>    engine-room hum level
# Each set holds its control for a minute after the last one, then it goes
# back to automatic: dread 0, the others wandering on their own.
#   ambisynth-drone-interactive play-sound <level>  event at a Python logging
#                                                   level: critical, error,
#                                                   warning, info, debug
#   ambisynth-drone-interactive play-sound          list the levels
# ambisynth-thx plays thx.scd, a recreation of the THX Deep Note, once.
# ambisynth-visualiser serves visualiser/ (three.js) on
# http://localhost:57140/. For now a control panel drives it, not the
# synth.
# The interactive subcommands send OSC to the playing sclang on its own port,
# 57130 (see the .scd), which only accepts messages from localhost.
# On darwin sclang comes from the official app bundle (supercollider-app.nix).
# Playing stops any other ambisynth player first (they share scsynth's port),
# fades out on Ctrl+C, and follows the default output device.
{
  callPackage,
  coreutils,
  fetchurl,
  ffmpeg-headless,
  lib,
  liblo,
  opus-tools,
  pipewire,
  procps,
  python3,
  runCommand,
  stdenvNoCC,
  supercollider,
  switchaudio-osx,
  symlinkJoin,
  wireplumber,
  writeShellApplication,
}:

let
  supercolliderApp = callPackage ./supercollider-app.nix { };
  # the pieces in one directory: both drones load dronelib.scd from beside
  # themselves, which ${./file} (one store path per file) would break
  scd = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./ambient-drone-interactive.scd
      ./ambient-drone.scd
      ./dronelib.scd
      ./thx.scd
    ];
  };
  # on linux sclang boots scsynth from PATH ("exec: scsynth: not found"
  # without it); the darwin bundle finds its own
  playInputs = [
    coreutils
    liblo
    procps
  ]
  ++ lib.optionals stdenvNoCC.isLinux [
    pipewire
    pipewire.jack
    supercollider
    wireplumber
  ]
  ++ lib.optionals stdenvNoCC.isDarwin [ switchaudio-osx ];
  setup =
    (
      if stdenvNoCC.isDarwin then
        # plays through CoreAudio's default output. No QT_QPA_PLATFORM: the
        # bundle ships only the cocoa platform plugin
        ''
          sclang=${supercolliderApp}/Applications/SuperCollider.app/Contents/MacOS/sclang
          wrap=()
          output() { SwitchAudioSource -c -t output; }
          # scsynth stays on the device it booted on, so a switch takes a
          # restart; the piece starts over
          # (after scsynth's /quit, a moment for its port to free)
          follow() { stop; sleep 1; start; }
        ''
      else
        # scsynth talks JACK; pw-jack points it at PipeWire. sclang is a Qt
        # build, offscreen lets it start without a display (SSH, tty)
        ''
          export QT_QPA_PLATFORM=offscreen
          sclang=sclang
          wrap=(pw-jack)
          output() { wpctl inspect @DEFAULT_AUDIO_SINK@ | sed -n 's/^ *\*\{0,1\} *node.name = "\(.*\)"$/\1/p'; }
          # scsynth links itself to the default sink at boot and the links stay
          # put when the default changes, so move them
          follow() {
              # links to a device that went away went with it
              pw-link -d SuperCollider:out_1 "$1:playback_FL" 2>/dev/null || :
              pw-link -d SuperCollider:out_2 "$1:playback_FR" 2>/dev/null || :
              pw-link SuperCollider:out_1 "$2:playback_FL" || echo "ambisynth: cannot link to $2" >&2
              pw-link SuperCollider:out_2 "$2:playback_FR" || echo "ambisynth: cannot link to $2" >&2
          }
        ''
    )
    + ''
      # play <scd>: plays in the background so that this script can stop
      # other players first (they all use scsynth's port 57110), fade out on
      # Ctrl+C or SIGTERM, and follow the default output device. sclang and
      # scsynth, as background jobs, ignore the Ctrl+C SIGINT
      start() {
          "''${wrap[@]}" "$sclang" "$scd" &
          sc=$!
      }
      stop() {
          # quit is a master control; /n_set on group 0 reaches every node
          oscsend localhost 57110 /n_set isf 0 quit 1
          sleep 2.5
          # sclang leaves scsynth running when killed
          oscsend localhost 57110 /quit
          kill "$sc" 2>/dev/null || :
          wait "$sc" || :
      }
      play() {
          scd=$1
          # other players: no arguments after the command (renders and
          # subcommands have some, and are left alone)
          pids=$(pgrep -f '/bin/ambisynth-(drone|drone-interactive|thx)$') || [ $? -eq 1 ]
          others=()
          for pid in $pids; do
              [ "$pid" = $$ ] || others+=("$pid")
          done
          # SIGTERM: they fade out and quit in ~3 s. Any that has already
          # exited is fine
          kill "''${others[@]}" 2>/dev/null || :
          for _ in $(seq 50); do
              alive=0
              for pid in "''${others[@]}"; do
                  if kill -0 "$pid" 2>/dev/null; then alive=1; fi
              done
              [ $alive -eq 1 ] || break
              sleep 0.2
          done
          # no default output (all unplugged) reads as ""
          dev=$(output) || dev=""
          start
          trap 'stop; exit 0' INT TERM
          while kill -0 "$sc" 2>/dev/null; do
              sleep 2
              now=$(output) || now=""
              if [ -n "$now" ] && [ "$now" != "$dev" ]; then
                  follow "$dev" "$now"
                  dev=$now
              fi
          done
          # thx exits by itself, leaving scsynth
          oscsend localhost 57110 /quit
          wait "$sc"
      }
    '';

  ambisynth-drone = writeShellApplication {
    name = "ambisynth-drone";
    # coreutils: GNU mktemp on darwin too
    runtimeInputs = [
      ffmpeg-headless
      opus-tools
    ]
    ++ playInputs;
    text = setup + ''
      if [ $# -eq 0 ]; then
          play ${scd}/ambient-drone.scd
          exit
      fi

      # NRT renders FLAC, then opusenc converts. The temp files sit beside the
      # output: 2 h of 24-bit stereo FLAC is ~0.7 GB, too much for a tmpfs /tmp
      flac=$(mktemp --suffix=.flac -p "$(dirname "$1")")
      cover=$(mktemp --suffix=.jpg -p "$(dirname "$1")")
      trap 'rm -f "$flac" "$cover"' EXIT
      "$sclang" ${scd}/ambient-drone.scd "$flac"
      # cover art: spectrogram of this render, log frequency up to 2 kHz.
      # Resampled to 4 kHz first: showspectrumpic's start/stop options left
      # the partials squashed into the bottom few pixels
      ffmpeg -v error -y -i "$flac" -lavfi \
          "aresample=4000,showspectrumpic=s=1400x1400:legend=0:mode=combined:color=magma:scale=log:fscale=log:drange=70" \
          -frames:v 1 -q:v 2 "$cover"
      # Tags match thx-deep-note.opus in the music library. Without them
      # navidrome files the render under [Unknown Artist]/[Unknown Album]
      opusenc --quiet --bitrate 128 --picture "$cover" \
          --title "Ambient Drone" --artist naggie --album ambient-drone \
          --genre Ambient --comment ALBUMARTIST=naggie --comment tracknumber=1 \
          "$flac" "$1"
    '';
  };

  ambisynth-drone-interactive = writeShellApplication {
    name = "ambisynth-drone-interactive";
    runtimeInputs = playInputs;
    text = setup + ''
      case "''${1:-}" in
      "")
          play ${scd}/ambient-drone-interactive.scd
          ;;
      set-dread)
          exec oscsend localhost 57130 /dread f "''${2:?usage: ambisynth-drone-interactive set-dread <0-1>}"
          ;;
      set-fullness)
          exec oscsend localhost 57130 /fullness f "''${2:?usage: ambisynth-drone-interactive set-fullness <0-1>}"
          ;;
      set-cello)
          exec oscsend localhost 57130 /cello f "''${2:?usage: ambisynth-drone-interactive set-cello <0-1>}"
          ;;
      set-engine)
          exec oscsend localhost 57130 /engine f "''${2:?usage: ambisynth-drone-interactive set-engine <0-1>}"
          ;;
      play-sound)
          if [ -z "''${2:-}" ]; then
              # names straight from the level table in the .scd, so the list
              # cannot drift from what sclang accepts
              sed -n '/~levels = \[/,/\];/s/^ *\([a-z]*\):.*/\1/p' ${scd}/ambient-drone-interactive.scd
              exit 0
          fi
          exec oscsend localhost 57130 /sound s "$2"
          ;;
      *)
          echo "usage: ambisynth-drone-interactive [set-dread|set-fullness|set-cello|set-engine <0-1> | play-sound <level>]" >&2
          exit 2
          ;;
      esac
    '';
  };

  ambisynth-thx = writeShellApplication {
    name = "ambisynth-thx";
    runtimeInputs = playInputs;
    text = setup + ''
      play ${scd}/thx.scd
    '';
  };

  # three.js vendored beside the page (see its import map): the visualiser
  # fetches nothing from the network at runtime
  three = fetchurl {
    url = "https://registry.npmjs.org/three/-/three-0.187.0.tgz";
    hash = "sha256-/1QIMt7Qz+kZdk0ko9iPPioF8jMD+HZCPk+JOEHpByg=";
  };
  visualiser = runCommand "ambisynth-visualiser-site" { } ''
    mkdir -p $out/three
    cp ${./visualiser}/* $out/
    tar xzf ${three} -C $out/three --strip-components=1 package/build package/examples/jsm
  '';

  # ES modules do not load from file://, so the page needs a server
  ambisynth-visualiser = writeShellApplication {
    name = "ambisynth-visualiser";
    runtimeInputs = [ python3 ];
    text = ''
      echo "ambisynth-visualiser: http://localhost:57140/"
      exec python3 -m http.server --bind 127.0.0.1 --directory ${visualiser} 57140
    '';
  };
in
symlinkJoin {
  name = "ambisynth";
  paths = [
    ambisynth-drone
    ambisynth-drone-interactive
    ambisynth-thx
    ambisynth-visualiser
  ];
  meta.platforms = lib.platforms.linux ++ lib.platforms.darwin;
}
