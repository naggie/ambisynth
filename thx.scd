// The THX "Deep Note" (James A. Moorer, 1983), after Batuhan Bozkurt's
// SuperCollider recreation (earslap.com, "Recreating the THX Deep Note").
//
// 30 band-limited saws start at random pitches 200-400 Hz and wander, then
// glide over ~15 s to a chord on D stacked across six octaves. The target
// is MIDI 14.5, a quarter tone sharp of D, as in the original recording.
// Each voice keeps a slow detune on arrival so the chord beats. Lower voices
// are louder; the master low-pass opens 2 to 20 kHz as the voices converge.
//
// Usage: `sclang thx.scd` plays once (~27 s), then exits.
(
s.waitForBoot {
    var numVoices = 30;
    // highest start pitch goes to voice 0, whose target is the lowest, so
    // the voices cross on the way down
    var fundamentals = ({ rrand(200.0, 400.0) } ! numVoices).sort.reverse;
    var finalPitches = (numVoices.collect { |nv| (nv / (numVoices / 6)).round * 12 } + 14.5).midicps;

    {
        var outerEnv = EnvGen.kr(Env([0, 0.1, 1], [8, 4], [2, 4]));
        var ampEnv = EnvGen.kr(Env([0, 1, 1, 0], [3, 21, 3], [2, 0, -4]), doneAction: 2);
        var snd = Mix.fill(numVoices, { |i|
            // wander shrinks for the higher-numbered voices
            var start = fundamentals[i] + LFNoise2.kr(0.5, 6 * (numVoices - (i + 1)));
            var dest = finalPitches[i] + LFNoise2.kr(0.1, i / 3);
            var sweep = EnvGen.kr(Env(
                [0, rrand(0.1, 0.2), 1],
                [rrand(5.5, 6), rrand(8.5, 9)],
                [rrand(2.0, 3.0), rrand(4.0, 5.0)]
            ));
            var freq = ((1 - sweep) * start) + (sweep * dest);
            Pan2.ar(
                BLowPass.ar(Saw.ar(freq), freq * 6, 0.6),
                rrand(-0.5, 0.5),
                (1 - (1 / (i + 1))) * 1.5
            ) / numVoices
        });
        Limiter.ar(BLowPass.ar(snd, 2000 + (outerEnv * 18000), 0.5, (2 + outerEnv) * ampEnv));
    }.play;

    // 27 s of envelope plus a little for the limiter's lookahead
    28.wait;
    0.exit;
};
)
