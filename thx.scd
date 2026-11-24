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
// The THX "Deep Note" (James A. Moorer, 1983). Started from Batuhan
// Bozkurt's SuperCollider recreation (earslap.com, "Recreating the THX Deep
// Note"), then fitted to a 96 kHz capture of the original (SoundCloud,
// michael-carleton/thx-deepnote-96khz-32bit-pcm) by comparing band levels
// over time and the energy in each partial of the final chord.
//
// 30 voices start at random pitches 150-450 Hz and wander, then glide over
// ~16 s to a just-intoned chord on D, A and F# across six octaves. The root
// is MIDI 26.5, 37.8 Hz, a quarter tone sharp of D1, as measured. Each voice
// keeps a slow detune on arrival so the chord beats.
//
// Differences from Bozkurt's version, each from the measurements. With
// them, the final chord's partials sit within ~3-6 dB of the capture's
// (renders vary by that much: the three D1 voices beat), and the swell
// within ~2 dB:
// - the root is 37.8 Hz. Bozkurt's MIDI 14.5 is 18.9 Hz, an octave low:
//   every partial then lands on the capture's harmonic grid at double the
//   spacing, which hides the error in a band comparison
// - voices are a cello-like waveform of 12 partials, not saws: Moorer used
//   one cycle of a digitised cello with ~12 audible harmonics. The levels
//   are fitted to the capture; its weak 3rd partial (A1's is ~35 dB down)
//   stands out
// - the chord is just-intoned (integer multiples of the root, so partials
//   coincide) with D, A and F# after Ge Wang's ChucK version (Artful
//   Design, ch. 4), plus the A1 and lower As the capture has
// - starts span 150-450 Hz, not 200-400: the capture's opening has energy
//   from 120 Hz, most of it at 360-720 Hz
// - the glide is in log frequency with a smaller first stage. Bozkurt's,
//   linear in Hz, lifted the low starts ~360 Hz in the first 6 s on their
//   way to the top notes, emptying 90-180 Hz, which the capture holds for
//   10 s
// - the opening is darker: master low-pass from 1.2 kHz at Q 0.7, not
//   2 kHz at Q 2, which was ~9 dB hot at 1.4-2.9 kHz. An 800 Hz start at
//   Q 2 left a resonant hump at 760-1200 Hz. It opens to 10 kHz, not
//   20 kHz: 20 kHz left 5.7 kHz up 4-7 dB hot
// - it swells: the capture opens ~23 dB under the final chord and climbs
//   20 dB between 10 and 16 s. Bozkurt's held within 3 dB throughout,
//   which made it sound thin
// - voices tilt -0.6 dB per octave of target
// - the fade runs 7 s from 21 s, as measured, not 3 s from 24 s
// - voices alternate sides: random pans gave L/R correlation 0.57-0.9
//   (capture 0.34), because the voices sharing a bass note, where most
//   energy is, landed close together
// - a low shelf at 120 Hz lifts D1-D2 above the capture, by request. A
//   160 Hz corner reached the D3-D4 partials and left 300-750 Hz 5-11 dB
//   low against the bass. The gain leaves the limiter shaving ~1 dB off
//   the odd peak: riding it 5 dB pumped
//
// Usage: `sclang thx.scd` plays once (~29 s), then exits.
(
s.waitForBoot {
    var numVoices = 30;
    // highest start pitch goes to the lowest target, so the voices cross on
    // the way down
    var fundamentals = ({ exprand(150.0, 450.0) } ! numVoices).sort.reverse;
    // just-intoned multiples of the root, MIDI 26.5 (37.8 Hz): D, A and F#
    var finalPitches = [
        1, 1, 1, 1.5,
        2, 2, 2, 3,
        4, 4, 4, 6, 6,
        8, 8, 8, 12, 12,
        16, 16, 16, 24, 24, 24,
        32, 32, 32, 40,
        48, 48
    ] * 26.5.midicps;
    // partial levels of the voice waveform, dB
    var partials = [0, -2, -20, -10, -11, -14, -12, -18, -24, -24, -23, -32].dbamp;

    // too big for one OSC packet (360 sines), which {}.play sends it in;
    // load goes through a def file
    SynthDef(\thx, { |quit = 0|
        var outerEnv = EnvGen.kr(Env([0, 0.1, 1], [9.5, 4], [2, 4]));
        var ampEnv = EnvGen.kr(
            Env([0, 0.12, 0.17, 1, 1, 0], [3, 8.5, 5.5, 5, 7], [2, 0, 1.5, 0, -1]),
            doneAction: 2
        );
        var snd = Mix.fill(numVoices, { |i|
            // wander shrinks for the higher-numbered voices
            var start = fundamentals[i] + LFNoise2.kr(0.5, 6 * (numVoices - (i + 1)));
            var dest = finalPitches[i] + LFNoise2.kr(0.1, i / 3);
            var sweep = EnvGen.kr(Env(
                [0, rrand(0.03, 0.06), 1],
                [rrand(6.5, 7), rrand(9, 9.5)],
                [rrand(2.0, 3.0), rrand(4.0, 5.0)]
            ));
            var freq = start * ((dest / start) ** sweep);
            // -0.6 dB per octave of target
            var amp = (finalPitches[i] / finalPitches[0]) ** -0.1;
            // alternate sides, so the voices sharing a bass note split L/R
            var pan = [-1, 1].wrapAt(i) * rrand(0.5, 1.0);
            // partials past 20 kHz would alias
            var harm = freq * (1..partials.size);
            var sig = SinOsc.ar(harm, { 2pi.rand } ! partials.size, partials * (harm < 20000)).sum;
            Pan2.ar(sig, pan, amp) / numVoices
        });
        snd = BLowPass.ar(snd, 1200 + (outerEnv * 8800), 1.4, (0.75 + (0.45 * outerEnv)) * ampEnv);
        snd = BLowShelf.ar(snd, 120, 1, 15);
        // quit: set to 1 by the wrapper on Ctrl+C, fades out over ~2 s
        Out.ar(0, Limiter.ar(snd, 0.95) * (1 - quit).lag(2));
    }).load(s);
    s.sync;
    Synth(\thx);

    // 29 s of envelope plus a little for the limiter's lookahead
    30.wait;
    0.exit;
};
)
