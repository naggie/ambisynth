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
// and the master low-pass wanders 800 Hz - 2.5 kHz. Off-scale ghosts and
// timed "dread" events (sinking partial, semitone cluster, tritone) were
// tried and removed: too tense. Brown noise, muffled rain and an industrial
// fan with a bad bearing fade in and out at random, quietly, independent of
// each other; the drone ducks under them, 6 dB per layer up to ~9 dB,
// following their fades.
//
// Stereo: decorrelated above 120 Hz, mono below.
//
// Usage: `sclang ambient-drone.scd` plays live until Ctrl+C;
// `sclang ambient-drone.scd out.flac` renders 2 h offline (NRT) to out.flac.
// One schedule drives both: routines send server messages through ~emit and
// start other routines through ~fork. Live, those go straight to the server
// and the clock. Rendering, a loop steps the routines through virtual time
// and collects the messages into a Score.
(
~defs = [];
~defs = ~defs.add(SynthDef(\partial, { |out = 0, freq = 65.5, bw = 0.55, db = 0, rate = 0.002, gate = 1,
    atk = 30, rel = 20, drift = 0.08|
    var env = EnvGen.kr(Env.asr(atk, 1, rel), gate, doneAction: 2);
    var f = freq * LFNoise2.kr(rate).range(drift.neg, drift).midiratio;
    // Resonz has unity gain at centre, so the output PSD peak tracks `db`
    // directly, matching the measured spectrum peaks
    var sig = Resonz.ar(WhiteNoise.ar(1 ! 2), f, bw / f);
    var swell = LFNoise2.kr(rate).range(-30, 0).dbamp;
    Out.ar(out, sig * env * db.dbamp * swell);
}));

~defs = ~defs.add(SynthDef(\brown, { |out = 0, db = -67, atk = 60, rel = 60, gate = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2);
    var sig = LPF.ar(BrownNoise.ar(1 ! 2), 500);
    Out.ar(out, sig * env * db.dbamp);
}));

// drops: Dust impulses ringing a Resonz at a random pitch each, over a
// soft hiss. The master low-pass muffles it, like rain heard from indoors
~defs = ~defs.add(SynthDef(\rain, { |out = 0, db = -34, atk = 60, rel = 60, gate = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2);
    var density = LFNoise2.kr(1 / 30).exprange(20, 120);
    var drops = {
        var t = Dust.ar(density);
        Resonz.ar(t * TRand.ar(0.2, 1, t), TExpRand.ar(600, 3000, t), 0.15)
    } ! 2;
    var hiss = BPF.ar(PinkNoise.ar(1 ! 2), 1200, 1.5) * 0.3;
    Out.ar(out, (drops * 4 + hiss) * env * db.dbamp);
}));

// industrial fan, bad bearing: 50 Hz induction motor hum, blade-pass air,
// a per-turn knock that skips and judders, and an outer-race grind
~defs = ~defs.add(SynthDef(\fan, { |out = 0, db = -47, atk = 60, rel = 60, gate = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2);
    // 4-pole induction motor on 50 Hz: ~1440 rpm with slip, wandering
    var rot = 24 * LFNoise2.kr(0.1).range(0.99, 1.01);
    // magnetostriction hum at twice mains
    var hum = (SinOsc.ar(100) + (SinOsc.ar(200) * 0.3) + (SinOsc.ar(300) * 0.1)) * 0.04;
    // air: 5 blades pulse the turbulence at blade pass
    var air = LPF.ar(PinkNoise.ar(1 ! 2), 700) * (1 + (0.35 * SinOsc.ar(rot * 5)));
    // bad bearing: a knock once per turn, sometimes skipped, stuttering
    // at 4-8 Hz, with spells every few seconds where it catches worse
    var catch = LFNoise2.kr(0.2).range(0, 1).squared;
    var judder = LFNoise1.kr(LFNoise1.kr(0.3).range(4, 8)).range(0.2, 1);
    var knocks = {
        var t = CoinGate.ar(0.5 + (0.4 * catch), Impulse.ar(rot));
        // a dull thud: short low-passed noise burst, not a one-sample
        // impulse (which rang Ringz as a digital click, heard as crackle)
        var burst = Decay2.ar(t * TRand.ar(0.3, 1, t), 0.002, 0.03)
            * LPF.ar(WhiteNoise.ar, 600);
        var hit = burst * judder * (0.3 + catch);
        (Ringz.ar(hit, 180, 0.08) + (Ringz.ar(hit, 420, 0.04) * 0.5)) * 0.5
    } ! 2;
    // outer race defect grind at ~3.5x shaft, amplitude-modulated per turn
    var grind = BPF.ar(WhiteNoise.ar(1 ! 2), rot * 3.5, 0.2)
        * (0.5 + (0.5 * SinOsc.ar(rot))) * (0.3 + catch);
    var sig = hum + (air * 0.3) + (knocks * 0.15) + (grind * 0.6);
    Out.ar(out, sig * env * db.dbamp);
}));

// level from captures: 28 dB gave -26.7 dBFS RMS vs the reference's -18.7;
// +4 dB more after the 0.4x bandwidth cut below
~defs = ~defs.add(SynthDef(\master, { |in, win, out = 0, level = 39, mix = 0.25, gain = 1|
    var weather = In.ar(win, 2);
    // duck the drone 6 dB per weather layer at full level, lagged so it
    // follows the slow fades. One layer is ~ -71 dB RMS per channel (see
    // ~start); summing two decorrelated channels adds 3 dB
    var layers = (weather.squared.sum.lag(3).sqrt / -68.dbamp).clip(0, 1.5);
    var duck = (layers * -6).dbamp.lag(15);
    var dry = ((In.ar(in, 2) * duck) + weather) * level.dbamp;
    var wet = [
        GVerb.ar(dry[0], roomsize: 80, revtime: 8, damping: 0.7, inputbw: 0.3,
            drylevel: 0, earlyreflevel: 0.1, taillevel: 1)[0],
        GVerb.ar(dry[1], roomsize: 80, revtime: 8, damping: 0.7, inputbw: 0.3,
            drylevel: 0, earlyreflevel: 0.1, taillevel: 1)[1],
    ];
    var sig = HPF.ar((dry * (1 - mix)) + (wet * mix), 20);
    sig = LPF.ar(sig, LFNoise2.kr(1 / 240).exprange(800, 2500));
    // capture was 1-4 dB light below 120 Hz vs the reference, plus more bass asked for
    sig = BLowShelf.ar(sig, 120, 1, 4);
    // mono below 120 Hz: per-ear random bass feels like head pressure on
    // headphones. Cascaded Butterworths = Linkwitz-Riley 4, which sums
    // flat; sqrt(0.5) keeps the power of the decorrelated sum.
    sig = (LPF.ar(LPF.ar(sig, 120), 120).sum * 0.5.sqrt)
        + HPF.ar(HPF.ar(sig, 120), 120);
    Out.ar(out, Limiter.ar(sig * gain.lag(20), 0.9));
}));


// measured: centre Hz, peak level dB rel. strongest, -3 dB bandwidth Hz.
// Bandwidths are used at 0.4x: the long-term measurement includes the
// source's pitch drift, and at full width the capture had 1.5-3x the
// reference's >2 Hz amplitude flutter, which sounded nervous
~partials = [
    [27.5, -12.4, 0.61], [32.7, -7.0, 0.24], [35.6, -9.8, 0.37],
    [40.7, -22.3, 0.85], [48.8, -12.5, 0.73], [57.2, -14.4, 0.55],
    [65.5, 0.0, 0.55], [73.8, -12.2, 1.40], [82.7, -7.5, 0.55],
    [90.2, -21.9, 1.22], [98.3, -12.4, 3.30], [114.4, -21.7, 3.85],
    [124.1, -7.8, 2.99], [146.8, -17.5, 4.03], [164.9, -14.0, 3.42],
    [185.2, -11.1, 2.50], [196.0, -18.1, 4.64], [219.4, -13.0, 3.48],
    [246.9, -7.2, 4.33], [294.6, -16.1, 4.39], [332.9, -17.9, 6.23],
    [370.9, -9.2, 4.82], [393.9, -23.4, 5.68], [439.9, -15.6, 4.21],
    [491.8, -12.7, 7.69], [588.0, -17.2, 7.45], [663.8, -22.3, 14.16],
    [741.3, -14.5, 4.82], [992.2, -20.5, 6.41], [1481.7, -22.8, 7.87],
];


~nodeID = 1000;
~newID = { ~nodeID = ~nodeID + 1 };

// everything after the buses exist; synths go to the head of the root node,
// the master to its tail, so it reads what they write
~start = { |server|
    var bus = Bus.audio(server, 2).index;
    var wbus = Bus.audio(server, 2).index;
    var pcs = [0, 4, 7, 11, 6, 2, 9]; // C E G B F# D A

    ~masterID = ~newID.();
    ~emit.(['/s_new', \master, ~masterID, 1, 0, \in, bus, \win, wbus]);

    ~partials.do { |p|
        // measured swell periods by register; LFNoise2 picks a new target
        // every 1/rate s, so a full rise and fall spans ~2/rate
        var period = case
            { p[0] < 100 } { rrand(600, 1300) }
            { p[0] < 300 } { rrand(200, 700) }
            { rrand(50, 150) };
        ~emit.(['/s_new', \partial, ~newID.(), 0, 0, \out, bus, \freq, p[0],
            \db, p[1], \bw, p[2] * 0.4, \rate, 2 / period]);
    };

    // ghosts: the reference's pitch set over C, random octave. Each fades in
    // over 40% of its life and out over the last 40%
    ~fork.(Routine {
        loop {
            var oct = [1, 2, 3, 4, 5].wchoose([0.15, 0.3, 0.3, 0.15, 0.1]);
            var f = (pcs.choose + (12 * (oct + 1))).midicps;
            var life = rrand(60.0, 300.0);
            var id = ~newID.();
            ~emit.(['/s_new', \partial, id, 0, 0, \out, bus, \freq, f,
                \db, rrand(-22.0, -12.0), \bw, f * 0.006, \rate, 2 / rrand(60, 200),
                \atk, life * 0.4, \rel, life * 0.4]);
            ~fork.(Routine { (life * 0.6).wait; ~emit.(['/n_set', id, \gate, 0]) });
            rrand(40.0, 150.0).wait;
        };
    });

    // background layer, now and then: 2-15 min off, slow fade in, 1-5 min
    // hold, slow fade out. db sits each layer ~12 dB under the partials
    // (raw RMS measured: brown -5 dB, rain -36 dB, fan -25 dB; master adds
    // 39 dB)
    [[\brown, -67], [\rain, -34], [\fan, -47]].do { |layer|
        ~fork.(Routine {
            loop {
                var fade = rrand(30.0, 90.0);
                var id = ~newID.();
                rrand(120.0, 900.0).wait;
                ~emit.(['/s_new', layer[0], id, 0, 0, \out, wbus, \db, layer[1],
                    \atk, fade, \rel, fade]);
                (fade + rrand(60.0, 300.0)).wait;
                ~emit.(['/n_set', id, \gate, 0]);
                fade.wait;
            };
        });
    };
};

if(thisProcess.argv.isEmpty) {
    s.waitForBoot {
        ~defs.do(_.add);
        s.sync;
        ~emit = { |msg| s.sendMsg(*msg) };
        ~fork = { |r| r.play };
        ~start.(s);
    };
} {
    var path = thisProcess.argv[0];
    var duration = 2 * 3600;
    var options = ServerOptions.new.numOutputBusChannels_(2).numInputBusChannels_(0);
    var server = Server(\nrt, options: options);
    var score = List.new;
    var queue = PriorityQueue.new;
    ~defs.do { |d| score.add([0, ['/d_recv', d.asBytes]]) };
    ~now = 0;
    ~emit = { |msg| score.add([~now, msg]) };
    ~fork = { |r| queue.put(~now, r) };
    ~start.(server);
    // fade out over the last ~25 s (master gain lags 20 s)
    ~fork.(Routine { (duration - 25).wait; ~emit.(['/n_set', ~masterID, \gain, 0]) });
    // pops in time order, so the score needs no sort (which could put an
    // /s_new before the /d_recv it needs at t=0). A finished routine
    // returns nil and drops out
    while { queue.notEmpty and: { queue.topPriority < duration } } {
        var r;
        ~now = queue.topPriority;
        r = queue.pop;
        r.next !? { |delta| queue.put(~now + delta, r) };
    };
    Score(score).recordNRT(
        outputFilePath: path, sampleRate: 48000, headerFormat: "FLAC",
        sampleFormat: "int24", options: options, duration: duration,
        action: { |code| code.postln; code.exit }
    );
};
)
