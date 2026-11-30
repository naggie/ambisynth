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
// Dread (0 calm, the default, to 1) is a live control, set with an OSC
// /dread <float> to UDP port 57130 while playing; a minute after the last
// set it goes back to 0. /fullness, /cello and /engine <float> override
// those levers the same way (see ~lever). On the server, through a
// control bus smoothed over 20 s, dread widens partial drift (+-8 -> +-40
// cents, plus a random per-partial detune up to +-70 from 0.7) and
// bandwidth (0.4x -> 1.0x measured: the nervous flutter), doubles
// swell rates, drops the partials 14 dB, opens the master low-pass, makes
// the fan louder and its bearing catch worse, and fades out the rain,
// the wash and the clinks. In the routines, read at each decision, it
// brings in off-scale ghosts (0 -> 40%) and shortens the gaps between
// ghosts and background layers. Above 0 it also fires the removed "dread"
// events and a distant emergency alert, by chance, every 15-40 s. Further
// up the scale come a heartbeat (0.3), a 10-100 Hz rumble (0.3), metal
// groans (0.3), tape wow on everything (0.3), quiet falling chords after
// the darksky.io background (0.4), and finally the signal degrading
// (0.8). Tried and removed: shortwave radio (static, tuning whistles,
// beeps), and a Geiger counter (ticks above 0.2, after darksky.io; as
// pitched tinks, taps and counter-like noise bursts it never fit).
//
// Events, after Peep (Gilfix and Couch, LISA 2000): an OSC /sound <level>
// takes a Python logging level (critical, error, warning, info, debug) and
// plays a short industrial sound picked for it, a random variant each time:
// click (soft tick), bonk (struck metal), clang (heavy pipe struck),
// screech (metal on metal), scrape (metal dragged), hiss (air or steam let
// go), pop (relay or pneumatic). One plays at a time, from a queue of 3
// ordered by severity. They share a distant reverb and join after the
// master low-pass so they stay clear. The drone gets quieter as events
// play: up to 10 dB at 30 a minute, averaged over about a minute.
//
// This is ambient-drone.scd's instrument (dronelib.scd, where dread's
// effects and the levers live) with its controls and event sounds added
// here. ambient-drone.scd plays the same instrument untouched and renders.
// Usage: `sclang ambient-drone-interactive.scd` plays until Ctrl+C. /dread
// and /sound are only accepted from localhost.
(
(thisProcess.nowExecutingPath.dirname +/+ "dronelib.scd").load;
// a load error is printed but does not stop the script, which then sat
// idle with nothing defined
if(~start.isNil) { "dronelib.scd failed to load".error; 1.exit };

// events, by name. Each picks its own variant, carries its own small
// reverb and frees itself; db sets the peak through the master (+39 dB)

// click: a soft tick, a short pulse ringing a small body at a random pitch
~defs = ~defs.add(SynthDef(\click, { |out = 0, db = -70|
    var pulse = Decay2.ar(Impulse.ar(0), 0.0003, 0.004);
    var f = Rand(1500, 3500);
    var sig = (Ringz.ar(pulse, f, 0.008) * 0.2) + (Ringz.ar(pulse, f * Rand(0.3, 0.45), 0.012) * 0.1);
    sig = Pan2.ar(LPF.ar(sig, 5000), Rand(-0.4, 0.4));
    Line.kr(0, 0, 2, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// bonk: struck metal, the modes of a free bar (1, 2.756, 5.404, 8.933) at a
// random size, ringing up to ~1.5 s
~defs = ~defs.add(SynthDef(\bonk, { |out = 0, db = -70|
    var base = ExpRand(180, 420);
    var exc = Decay2.ar(Impulse.ar(0), 0.001, 0.01) * LPF.ar(WhiteNoise.ar, 3000);
    var sig = Klank.ar(`[[1, 2.756, 5.404, 8.933] * base, [1, 0.5, 0.3, 0.15],
        [1.5, 0.8, 0.4, 0.2] * Rand(0.4, 1)], exc * 0.05);
    sig = Pan2.ar(sig, Rand(-0.5, 0.5));
    Line.kr(0, 0, 5, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// screech: metal dragged on metal, stick-slip pulses at a jittery 300-700 Hz
// driving high plate modes that bend down as it slows, 0.6-1.6 s
~defs = ~defs.add(SynthDef(\screech, { |out = 0, db = -70|
    var dur = Rand(0.6, 1.6);
    var env = EnvGen.kr(Env([0, 1, 0.8, 0], [0.15, dur, 0.5], \sin));
    var slip = Impulse.ar(Rand(300, 700) * LFNoise1.kr(15).range(0.9, 1.1));
    var exc = (Decay2.ar(slip, 0.0002, 0.002) + (WhiteNoise.ar * 0.05)) * env;
    var bend = Line.kr(1, Rand(0.8, 0.95), dur + 0.6);
    var sig = DynKlank.ar(`[[1, 1.47, 2.09, 2.56] * ExpRand(900, 1600) * bend, [1, 0.6, 0.4, 0.3],
        [0.3, 0.25, 0.2, 0.15]], exc * 0.02);
    sig = Pan2.ar(HPF.ar(sig, 600), Rand(-0.5, 0.5));
    Line.kr(0, 0, dur + 4, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// clang: a heavy steel pipe or girder struck. Low free-bar modes, each
// paired with a slightly detuned twin so it shimmers, ringing 3-5 s
~defs = ~defs.add(SynthDef(\clang, { |out = 0, db = -70|
    var base = ExpRand(80, 200);
    var ratios = [1, 2.756, 5.404, 8.933, 13.34];
    var exc = Decay2.ar(Impulse.ar(0), 0.0005, 0.005) * LPF.ar(WhiteNoise.ar, 6000);
    var ring = Rand(3, 5);
    var sig = Klank.ar(`[ratios * base ++ (ratios * base * 1.003), [1, 0.6, 0.4, 0.25, 0.15] ! 2,
        ([1, 0.7, 0.5, 0.35, 0.25] * ring) ! 2], exc * 0.03);
    sig = Pan2.ar(sig, Rand(-0.5, 0.5));
    Line.kr(0, 0, ring + 4, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// hiss: compressed air or steam let go. Band-passed noise with turbulent
// wobble; as the pressure drops the level and pitch fall together
~defs = ~defs.add(SynthDef(\hiss, { |out = 0, db = -70|
    var dur = Rand(0.3, 1.5);
    var pressure = EnvGen.kr(Env([0, 1, 0], [0.02, dur], -3));
    var centre = ExpRand(3000, 6000) * pressure.linlin(0, 1, 0.5, 1);
    var sig = BPF.ar(WhiteNoise.ar(1 ! 2), centre, 0.8) * LFNoise2.kr(30 ! 2).range(0.6, 1);
    sig = HPF.ar(sig, 1000) * pressure;
    Line.kr(0, 0, dur + 2, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// pop: a relay or pneumatic pop, a sharp click over a short thump that drops
// in pitch
~defs = ~defs.add(SynthDef(\pop, { |out = 0, db = -70|
    var thump = SinOsc.ar(ExpRand(80, 140) * EnvGen.ar(Env([2, 1], [0.03], -4)))
        * EnvGen.ar(Env.perc(0.002, 0.06, curve: -4));
    var click = HPF.ar(Decay2.ar(Impulse.ar(0), 0.0002, 0.003) * WhiteNoise.ar, 2000) * 0.5;
    var sig = Pan2.ar(thump + click, Rand(-0.5, 0.5));
    Line.kr(0, 0, 2, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// scrape: metal dragged slowly over metal, lower and rougher than screech:
// grainy stick-slip friction through low resonances, uneven, 1-3 s
~defs = ~defs.add(SynthDef(\scrape, { |out = 0, db = -70|
    var dur = Rand(1, 3);
    var env = EnvGen.kr(Env([0, 1, 0.7, 0], [0.2, dur, 0.4], \sin));
    var grain = LFNoise0.kr(LFNoise1.kr(2).range(20, 60)).range(0.2, 1);
    var exc = BPF.ar(WhiteNoise.ar, ExpRand(400, 900), 1.5) * grain * env;
    var base = ExpRand(200, 500);
    var sig = Klank.ar(`[[1, 1.59, 2.14, 2.83, 3.6] * base, [1, 0.7, 0.5, 0.35, 0.25],
        [0.4, 0.3, 0.25, 0.2, 0.15]], exc * 0.05) + (exc * 0.3);
    sig = Pan2.ar(LPF.ar(sig, 4000), Line.kr(Rand(-0.6, 0), Rand(0, 0.6), dur));
    Line.kr(0, 0, dur + 3, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// one shared space for the events, so they sound far off in the room
// rather than up close: dry dulled and 8 dB down under a long, dark tail.
// Each event had its own small FreeVerb2 (room 0.25-0.45) and they sounded
// dry and in-your-face against the drone
~defs = ~defs.add(SynthDef(\eventverb, { |in, out = 0|
    var dry = LPF.ar(In.ar(in, 2), 4500);
    var wet = GVerb.ar(LPF.ar(dry.sum, 3000) * 0.5, roomsize: 60, revtime: 6, damping: 0.6,
        inputbw: 0.4, drylevel: 0, earlyreflevel: 0.3, taillevel: 0.6);
    Out.ar(out, (dry * -8.dbamp) + wet);
}));

// commands arrive on a fixed port of our own. sclang's default, 57120, goes
// to whichever sclang starts first and the next takes 57121, 57122...: with
// a render running, set-dread and play-sound went to the render and did
// nothing. A second copy of this script exits here instead
if(thisProcess.openUDPPort(57130).not) {
    "UDP port 57130 is taken: is ambisynth-drone-interactive already running?".error;
    1.exit;
};

~play.({
    var local = NetAddr("127.0.0.1", nil); // any port, localhost only
    // the events' shared reverb, just before the master so it feeds the
    // master's post-low-pass input
    s.sendMsg('/s_new', \eventverb, ~newID.(), 2, ~masterID, \in, ~eventBus, \out, ~postBus);

    // overrides: /dread, /fullness, /cello and /engine <0-1> each hold
    // their control at that value until a minute passes with no input for
    // it, then it goes back to automatic: dread to 0, the levers to their
    // own wandering
    ~setDread = { |v|
        ~dread = v;
        s.sendMsg('/c_set', ~dreadBus, v);
    };
    ~lastSet = ();
    ~override = { |name, v|
        ~lastSet[name] = Main.elapsedTime;
        if(name == \dread) { ~setDread.(v) } {
            s.sendMsg('/n_set', ~levers[name], \hold, 1, \value, v);
        };
        (name ++ " " ++ v).postln;
    };
    [\dread, \fullness, \cello, \engine].do { |name|
        OSCdef(name, { |msg| ~override.(name, msg[1].asFloat.clip(0, 1)) },
            ("/" ++ name).asSymbol, local);
    };
    Routine {
        loop {
            1.wait;
            ~lastSet.keys.copy.do { |name|
                if(Main.elapsedTime - ~lastSet[name] > 60) {
                    ~lastSet.removeAt(name);
                    if(name == \dread) { ~setDread.(0) } {
                        s.sendMsg('/n_set', ~levers[name], \hold, 0);
                    };
                    (name ++ " automatic").postln;
                };
            };
        };
    }.play;

    // event sounds and levels: db = target peak through the master - 39 dB
    // master gain - raw peak (measured silently at db 0). All but click
    // raised 4 dB: too quiet against the drone
    ~eventDb = (
        click: -67, // raw +1.7, peak ~ -26 dBFS, soft
        bonk: -32, // raw -19.3, ~ -12
        clang: -38, // raw -11.3, ~ -10
        screech: -51, // raw -1.9, ~ -14
        scrape: -49, // raw -5.9, ~ -16
        hiss: -51, // raw -7.9, ~ -20, long
        pop: -48, // raw -6.6, ~ -16
    );

    // severity, after Python's logging level names, most severe first, and
    // the sounds each picks from at random
    ~levels = [
        critical: [\screech, \clang],
        error: [\bonk, \scrape],
        warning: [\pop, \hiss],
        info: [\click],
        debug: [\click],
    ];

    // events play one at a time: the next starts when the last one's synth
    // ends (/n_end). Overlapping events piled up into a mess. Waiting are
    // up to 3, most severe first; a fourth bumps the least severe, or is
    // dropped if it is no more severe than all of them
    ~eventRate = 0;
    ~queue = List.new; // [rank, sound]
    ~playing = nil;
    ~next = {
        if(~playing.isNil and: { ~queue.notEmpty }) {
            var name = ~queue.removeAt(0)[1];
            var id = ~newID.();
            ~playing = id;
            ~eventRate = ~eventRate + 1;
            s.sendMsg('/s_new', name, id, 0, 0, \out, ~eventBus, \db, ~eventDb[name]);
            // a lost /n_end must not stall the queue: the longest event
            // (clang) lives 9 s
            SystemClock.sched(15, { if(~playing == id) { ~playing = nil; ~next.() }; nil });
        };
    };
    OSCdef(\eventEnd, { |msg|
        if(msg[1] == ~playing) { ~playing = nil; ~next.() };
    }, '/n_end', s.addr);
    OSCdef(\sound, { |msg|
        var level = msg[1].asSymbol;
        var rank = ~levels.indexOf(level);
        if(rank.isNil) { ("unknown level" + level).postln } {
            var at = ~queue.detectIndex { |e| e[0] > rank } ? ~queue.size;
            if(at < 3) {
                ~queue.insert(at, [rank, ~levels[rank + 1].choose]);
                if(~queue.size > 3) { ~queue.pop };
            };
            ~next.();
        };
    }, '/sound', local);

    // activity: events per minute, decaying with a ~60 s time constant; 30 a
    // minute takes the drone down the full 10 dB
    Routine {
        loop {
            1.wait;
            ~eventRate = ~eventRate * exp(-1 / 60);
            s.sendMsg('/c_set', ~activityBus, (~eventRate / 30).clip(0, 1));
        };
    }.play;
});
)
