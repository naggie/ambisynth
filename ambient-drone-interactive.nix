# Live, controllable version of ambient-drone (ambient-drone-interactive.scd),
# after Peep, the network auralizer (Gilfix and Couch, LISA 2000): states as
# continuous sound, events as short ones.
#   ambient-drone-interactive                    play until Ctrl+C
#   ambient-drone-interactive set-dread <0-1>    state: calm to dread
#   ambient-drone-interactive play-sound <name>  event: click, bonk, clang,
#                                                screech, scrape, hiss, pop
#   ambient-drone-interactive play-sound         list the sounds
# The subcommands send OSC to the playing sclang on its own port, 57130 (see
# the .scd), which only accepts messages from localhost.
# On darwin sclang comes from the official app bundle (../supercollider-app.nix).
{
  callPackage,
  lib,
  liblo,
  pipewire,
  stdenvNoCC,
  supercollider,
  writeShellApplication,
}:

let
  supercolliderApp = callPackage ../supercollider-app.nix { };
in
writeShellApplication {
  name = "ambient-drone-interactive";
  # on linux sclang boots scsynth from PATH ("exec: scsynth: not found"
  # without it); the darwin bundle finds its own
  runtimeInputs = [
    liblo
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
      case "''${1:-}" in
      "")
          exec "''${play[@]}" "$sclang" ${./ambient-drone-interactive.scd}
          ;;
      set-dread)
          exec oscsend localhost 57130 /dread f "''${2:?usage: ambient-drone-interactive set-dread <0-1>}"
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
          echo "usage: ambient-drone-interactive [set-dread <0-1> | play-sound <name>]" >&2
          exit 2
          ;;
      esac
    '';
  meta.platforms = lib.platforms.linux ++ lib.platforms.darwin;
}
