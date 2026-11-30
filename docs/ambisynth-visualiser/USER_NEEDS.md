# ambisynth visualiser: user needs

Users: naggie, listening to ambisynth while working, and publishing long
ambisynth pieces. Renders run on orcbrute, the most powerful machine.

No earlier user needs exist to reuse. Related existing behaviour:
`ambisynth-drone <file.opus>` already renders 2 h of audio offline
(`ambisynth.nix`). Both pieces play one instrument, `dronelib.scd`:
`ambient-drone.scd` as it is, `ambient-drone-interactive.scd` with live
controls and events.

1. N1: As an ambisynth listener, I want a picture of the interactive drone
   in a browser, coming up whenever the drone plays live, so that what I see
   follows what I hear
2. N2: As an ambisynth publisher, I want to render an audio-visual video of
   ambisynth, as long as I ask for in hours, for YouTube and for local
   playback, so that I can publish or play it without watching over the
   render, however long the render takes
