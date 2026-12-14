# ambisynth

Generative ambient drone in SuperCollider, played live or rendered, with
short industrial sound events for log messages and a three.js visualiser.

Moved out of naggie's dotfiles (`lib/ambisynth/`), history included. Dotfiles
consumes it as a flake input.

## Commands

`nix run` or install `packages.<system>.default` for:

- `ambisynth-drone` plays `ambient-drone.scd` until Ctrl+C
- `ambisynth-render-audio <out.ogg> [hours] [piece]` renders it offline,
  2 h unless hours is given, and writes `<out>.flac` (lossless stereo, for
  the video) and `<out>.jsonl` beside it: the instrument's state (dread, fullness, cello, engine, activity, rain), one
  line per video frame at 30 fps. `piece` picks another `.scd`, e.g.
  `ambient-drone-dread`
- `ambisynth-render-video <render.flac> [out.mkv]` (Linux) makes a 4K
  30 fps video (10-bit SDR VP9, BT.709) from a render's `.flac` and
  `.jsonl`: the visualiser is stepped frame by frame from the state, so no
  frame is dropped. On orcbrute it runs at ~37 fps when calm and ~15 fps
  with dread. 10-bit so the dark sky does not band without dither. HDR made
  the sun look wrong. The audio stays FLAC: YouTube
  re-encodes all audio, so Opus would be compressed twice
- `ambisynth-render-preview <render.mkv> [out.mp4]` (Linux) cuts a 1 min
  720p H.264 preview from a video, at its minute of most dread (then
  fullest) per the `.jsonl` beside it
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
`make` renders both pieces, `ambient-drone` and `ambient-drone-dread`
(dread wandering on its own), into `renders/`: each `.ogg`, `.flac`, its
`.jsonl` state, the 4K video `.mkv` and a 1 min 720p preview
`-preview.mp4`. `make audio` stops at the sound; `make preview` makes only
the previews; `make
dread` renders only `renders/ambient-drone-dread.mkv`; `make install` copies the renders to the NAS (audio
to `/data/shared/music/ambient/`, videos to
`/data/shared/youtube/music/ambient/`), skipping unchanged files;
`HOURS=0.1` sets the length (default 2). Re-enter `nix develop` after
editing for the changes to take.

## YouTube

Title and description for uploading a 2 h render. Watch the render first:
the night and the rain are random. A sample 2 h render had the sun down
20% of the time (two night spells, 10 and 3 min) and audible rain 31%;
drop those lines if a render has none.

Title:

> Ambient Drone for Deep Focus | 2 Hours, Soft Rain and Slow Drifting Clouds (4K)

Description:

> Two hours of slow, evolving ambient drone with soft rain and distant machinery, under a sky that drifts from day to night with the music. For deep work, studying, reading or falling asleep.
>
> Nothing here loops: no two minutes are the same. Rain, a far-off fan and the hum of a dishwasher drift in and out beneath the drone, and now and then a quiet cello chord rises and falls away.
>
> When the music thins out the sun sets and the stars come up; when it fills back in, the day returns. Clouds move on the wind, and the rain falls when you hear it.
>
> If it helps you focus or sleep, a like or a subscribe helps more people find it.
>
> \#ambient #drone #focusmusic #sleepmusic #studymusic #rainsounds #generativemusic #4k

Tags: ambient drone, ambient music, deep focus music, sleep music, study
music, rain sounds, generative music, drone music, calm music, 4k ambient,
relaxing sky, background music for work

### Dread render

For `ambient-drone-dread`. Dread wanders at random, so watch the render
first: a render that stays calm for long spells may not earn the title.

Title:

> Apocalyptic Ambient Drone | 2 Hours of Dread, Lava and a Dying Sky (4K)

Description:

> Two hours of slow ambient drone that keeps sliding from calm into dread and back. For a while it is soft rain under a drifting sky. Then the sky drains to black and red, the view sinks to a field of lava, meteors fall and a heartbeat rises under it all.
>
> Nothing here loops. Dread comes and goes on its own, in long swells of several minutes. As it rises the drone drifts out of tune, low notes beat against each other, a deep rumble grows and the tape starts to warble. Now and then the cellos leave their chord for wrong notes. When the dread falls away they glide back, the rain returns and the sun comes up again.
>
> For dark focus sessions, writing, tabletop games, or days when the world feels like this.
>
> If you like it, a like or a subscribe helps more people find it.
>
> \#darkambient #ambient #drone #apocalyptic #horrorambient #dronemusic #generativemusic #4k

Tags: dark ambient, apocalyptic ambient, ambient drone, drone music, horror
ambient, dread, dark focus music, tabletop rpg ambience, generative music,
lava, meteors, 4k ambient, end of the world

## NixOS module

`nixosModules.default` (`service.nix`) adds user services, off by default:

- `ambisynth-drone` runs the interactive drone
- `ambisynth-dread` holds it at full dread while running
- `ambisynth-journal` plays an event for each journal entry at warning or
  worse
- `ambisynth-failed`, started with `ambisynth-journal`, holds it at full
  dread while any system or user unit has failed

## Files

- `ambisynth.nix` builds the commands; its header documents them in full
- `dronelib.scd` is the instrument: synths, tables, the schedule
  (`~start`) and the live and offline runners (`~play`, `~render`)
- `ambient-drone.scd` plays the instrument as it is, and renders;
  `ambient-drone-dread.scd` adds dread wandering like the fullness lever,
  for a special-case render;
  `ambient-drone-interactive.scd` adds the live controls (dread, lever
  overrides over OSC) and the event sounds. `thx.scd` stands alone. Each is
  documented at the top
- `visualiser/` is the page, `main.js` documents the scene and its render
  mode
- `state-jsonl.py`, `render-video.py` and `preview-start.py` are the render commands' Python
  halves
- `docs/ambisynth-visualiser/` holds the staged design docs for wiring the
  visualiser to the synth and rendering video

## Licence

GPLv3 or later, see `LICENSE`. three.js, fetched at build time and served
with the visualiser, is MIT licensed.
