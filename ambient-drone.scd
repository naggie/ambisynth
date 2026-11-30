// Copyright (C) 2026 Cal Bryant
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//
// Generative ambient piece, resynthesised from analysis of a 61 min
// Paulstretch-style stretch of a startup sound.
//
// Paulstretch randomises phase per FFT bin, so each partial of the source
// becomes narrowband noise (measured 50 ms envelope CV 0.69, i.e. noise, not
// a tone) 0.3-8 Hz wide. Each partial then swells 30-60 dB on its own
// schedule (inter-partial envelope correlation median 0.17), slower in the
// bass (~10-20 min) than the top (~1-2 min). An earlier version built this
// from chord blocks of oscillators and sounded like a funeral organ: every
// note started and stopped together with a stable pitch.
//
// So: one long-lived synth per measured partial, white noise through a
// Resonz at the measured centre and bandwidth, independent noise per channel
// (reference L/R correlation 0.05), each with its own slow random swell.
//
// Entropy on top, so no two runs or stretches match: every partial drifts
// +-8 cents, transient "ghost" partials from the same pitch set come and go,
// and the master low-pass wanders 1.5 - 5 kHz. Off-scale ghosts and
// timed "dread" events (sinking partial, semitone cluster, tritone) were
// tried and removed: too tense. Brown noise, muffled rain, an industrial
// fan with a bad bearing and a dishwasher's wash fade in and out at random,
// quietly, independent of each other; the drone dips under them, 3 dB per
// layer up to 6 dB, following their fades. Clusters of dishwasher clinks
// come and go too.
// Every 10-30 min the startup chord itself blooms, 20-30x slower.
//
// Stereo: decorrelated above 120 Hz, mono below.
//
// Usage: `sclang ambient-drone.scd` plays live until Ctrl+C;
// `sclang ambient-drone.scd out.flac` renders 2 h offline (NRT) to out.flac.
// The instrument is dronelib.scd, shared with ambient-drone-interactive.scd,
// which adds live controls (dread, lever overrides) and event sounds; here
// it plays untouched, with dread at 0. The notes on each part of the
// instrument (fullness, cellos, engine room, layers) are in the library.
(
(thisProcess.nowExecutingPath.dirname +/+ "dronelib.scd").load;
if(thisProcess.argv.isEmpty) { ~play.() } { ~render.(thisProcess.argv[0], 2 * 3600) };
)
