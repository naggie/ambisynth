# ambisynth

Generative ambient drone in SuperCollider, played live or rendered, with
short industrial sound events for log messages and a three.js visualiser.

Moved out of naggie's dotfiles (`lib/ambisynth/`), history included. Dotfiles
consumes it as a flake input.

## Commands

`nix run` or install `packages.<system>.default` for:

- `ambisynth-drone` plays `ambient-drone.scd` until Ctrl+C
- `ambisynth-render-audio <out.opus> [hours]` renders it offline, 2 h
  unless hours is given, and writes `<out>.jsonl` beside it: the
  instrument's state (dread, fullness, cello, engine, activity, rain), one
  line per video frame at 30 fps
- `ambisynth-render-video <render.opus> [out.mkv]` (Linux) makes a 4K
  30 fps AV1 video from a render's `.opus` and `.jsonl`: the visualiser is
  stepped frame by frame from the state, so no frame is dropped. On
  orcbrute it runs at 35-55 fps, so 2 h of video takes about 1.5 h
- `ambisynth-drone-interactive` plays `ambient-drone-interactive.scd`, the
  live, controllable copy. While it plays:
  - `ambisynth-drone-interactive set-dread|set-fullness|set-cello|set-engine <0-1>`
    holds a control for a minute after the last set, then hands it back to
    the piece
  - `ambisynth-drone-interactive play-sound <level>` plays an event for a
    Python logging level (`critical`, `error`, `warning`, `info`, `debug`);
    no level lists them
- `ambisynth-thx` plays `thx.scd`, a recreation of the THX Deep Note, once
- `ambisynth-visualiser` serves `visualiser/` on `http://localhost:57140/`.
  For now a control panel on the page drives it, not the synth

Players stop any other ambisynth player first, fade out on Ctrl+C and follow
the default output device. Linux plays through PipeWire's JACK; macOS takes
`sclang` from the official app bundle (`supercollider-app.nix`).

## Rendering from the repo

`nix develop` gives the commands, built from this checkout, and make; then
`make` renders `renders/ambient-drone.opus`, its `.jsonl` state and the
4K video `renders/ambient-drone.mkv`. `make audio` stops at the sound;
`HOURS=0.1` sets the length (default 2). Re-enter `nix develop` after
editing for the changes to take.

## NixOS module

`nixosModules.default` (`service.nix`) adds user services, off by default:

- `ambisynth-drone` runs the interactive drone
- `ambisynth-dread` holds it at full dread while running
- `ambisynth-journal` plays an event for each journal entry at warning or
  worse

## Files

- `ambisynth.nix` builds the commands; its header documents them in full
- `dronelib.scd` is the instrument: synths, tables, the schedule
  (`~start`) and the live and offline runners (`~play`, `~render`)
- `ambient-drone.scd` plays the instrument as it is, and renders;
  `ambient-drone-interactive.scd` adds the live controls (dread, lever
  overrides over OSC) and the event sounds. `thx.scd` stands alone. Each is
  documented at the top
- `visualiser/` is the page, `main.js` documents the scene and its render
  mode
- `state-jsonl.py` and `render-video.py` are the render commands' Python
  halves
- `docs/ambisynth-visualiser/` holds the staged design docs for wiring the
  visualiser to the synth and rendering video
