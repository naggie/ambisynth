// The THX "Deep Note" (James A. Moorer, 1983). Started from Batuhan
// Bozkurt's SuperCollider recreation (earslap.com, "Recreating the THX Deep
// Note"), then fitted to a 96 kHz capture of the original (SoundCloud,
// michael-carleton/thx-deepnote-96khz-32bit-pcm) by comparing band levels
// over time and the final chord's spectral peaks.
//
// 30 band-limited saws start at random pitches 135-400 Hz and wander, then
// glide over ~16 s to a chord on D and A across seven octaves. The root is
// MIDI 14.5, 37.8 Hz, a quarter tone sharp of D, as measured. Each voice
// keeps a slow detune on arrival so the chord beats.
//
// Differences from Bozkurt's version, each from the measurements. With
// them the final chord is within 1.5 dB of the capture per octave band
// above 180 Hz, the swell within 3 dB and L/R correlation ~0.3 (capture
// 0.34):
// - the chord has an A (1.5x) in every octave but the top: the capture has
//   a peak at 56.5 Hz, which no harmonic of 37.8 Hz explains. Bozkurt's is
//   D octaves only, with the lowest voice at zero gain
// - starts span 135-400 Hz, not 200-400: the capture's opening has energy
//   from 120 Hz up
// - the glide is in log frequency with a smaller first stage. Bozkurt's,
//   linear in Hz, lifted the low starts ~360 Hz in the first 6 s on their
//   way to the top notes, emptying 90-180 Hz, which the capture holds for
//   10 s
// - the opening is darker: master low-pass from 1.2 kHz at Q 0.7, not
//   2 kHz at Q 2, which was ~9 dB hot at 1.4-2.9 kHz. An 800 Hz start at
//   Q 2 left a resonant hump at 760-1200 Hz
// - it swells: the capture opens ~23 dB under the final chord and climbs
//   20 dB between 10 and 16 s. Bozkurt's held within 3 dB throughout,
//   which made it sound thin
// - voices tilt -1.2 dB per octave of target: equal gains left 720 Hz-5.7
//   kHz 3-5 dB hot
// - the fade runs 7 s from 21 s, as measured, not 3 s from 24 s
// - voices alternate sides: random pans gave L/R correlation 0.57-0.9,
//   because the voices sharing a bass note, where most energy is, landed
//   close together
// - a low shelf adds ~3 dB below 120 Hz beyond the capture, by request.
//   The gain sits where the limiter shaves ~2 dB off peaks; 2.5 dB more had
//   it shaving 5 dB, enough to pump
//
// Usage: `sclang thx.scd` plays once (~29 s), then exits.
(
s.waitForBoot {
    var numVoices = 30;
    // highest start pitch goes to the lowest target, so the voices cross on
    // the way down
    var fundamentals = ({ exprand(135.0, 400.0) } ! numVoices).sort.reverse;
    // semitones above the root: D and A per octave, an extra D in the
    // bottom three octaves and at the top
    var finalPitches = ([
        0, 0, 0, 7, 7,
        12, 12, 12, 19, 19,
        24, 24, 24, 31, 31,
        36, 36, 43, 43,
        48, 48, 55, 55,
        60, 60, 67, 67,
        72, 72, 72
    ] + 14.5).midicps;

    {
        var outerEnv = EnvGen.kr(Env([0, 0.1, 1], [9.5, 4], [2, 4]));
        var ampEnv = EnvGen.kr(
            Env([0, 0.1, 0.13, 1, 1, 0], [3, 8.5, 5.5, 5, 7], [2, 0, 1.5, 0, -1]),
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
            // -1.2 dB per octave of target
            var amp = (finalPitches[i] / finalPitches[0]) ** -0.2;
            // alternate sides, so the voices sharing a bass note split L/R
            var pan = [-1, 1].wrapAt(i) * rrand(0.5, 1.0);
            Pan2.ar(BLowPass.ar(Saw.ar(freq), freq * 6, 0.6), pan, amp) / numVoices
        });
        snd = BLowPass.ar(snd, 1200 + (outerEnv * 18800), 1.4, (3.5 + (2 * outerEnv)) * ampEnv);
        snd = BLowShelf.ar(snd, 120, 1, 8);
        Limiter.ar(snd, 0.95);
    }.play;

    // 29 s of envelope plus a little for the limiter's lookahead
    30.wait;
    0.exit;
};
)
