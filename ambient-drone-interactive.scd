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
// This is the live, controllable copy of ambient-drone.scd, which stays
// fixed (no dread, no events) and also renders. Usage: `sclang
// ambient-drone-interactive.scd` plays until Ctrl+C. /dread and /sound are
// only accepted from localhost.
(
~defs = [];
// overrides: fullness, cello and engine each take hold (0 automatic, 1
// overridden) and value. The override fades in and back out over ~10 s and
// a new value slews over ~2 s, so a set never jumps; the automatic lever
// keeps running underneath. Set from sclang, which drops a hold after a
// minute without input (see ~override)
~lever = { |auto, hold, value| (auto * (1 - hold.lag(10))) + (value.lag(2) * hold.lag(10)) };
// fullness, 0 to 1, wandering on its own over ~15-30 min: the drone moves
// between its first version (0: partials swelling -30 to 0 dB, upper
// partials silent, darker low-pass, ~4 dB quieter) and the fuller one
// measured against the reference (1). One shared bus, so it moves as one;
// all-full sounded too full on all the time. Starts on a random low or high
// pick (starting full every time got samey), then alternates
// holds of 5-9 min with sine fades of 3-9 min to a new random level; levels
// past 0 and 1 clip, so the ends come up often. LFNoise2 drifted with no
// steady spells and fades could run past 9 min. Readers map 0.2-1 onto the
// old 0-1; below 0.2 the drone thins further and the fillers come in.
// Picks alternate low (0 outright 40% of the time, else -0.2-0.6) and high
// (0.4-1.2), so every fade moves: with free picks, runs of picks at the same
// end left the drone near silent for up to 52 min and full for 32. Near 0
// (under 0.05) ~20% of the time, full ~7%; near-silent spells run up to
// ~12 min with the quiet ends of the fades, full ones 9 (simulated, 200 h)
~defs = ~defs.add(SynthDef(\fullness, { |out = 0, hold = 0, value = 0|
    var low = Dwrand([0, Dwhite(-0.2, 0.6, 1)], [0.4, 0.6], 1);
    var high = Dwhite(0.4, 1.2, 1);
    var level = Dstutter(2, Drand([Dseq([low, high], inf), Dseq([high, low], inf)], 1));
    var dur = Dseq([Dwhite(300, 540, 1), Dseq([Dwhite(180, 540, 1), Dwhite(300, 540, 1)], inf)]);
    Out.kr(out, ~lever.(DemandEnvGen.kr(level, dur, 3).clip(0, 1), hold, value));
}));

// cello, 0 to 1: the level of the cello chord (\cellos), a lever of its
// own so the chord comes and goes apart from fullness. Same holds and fades
// as fullness, but starts off and lands on a level only 8% of the time,
// which with the fades has it up ~10% of the time (simulated over 200 h): a
// steady string chord all the time would tire. Was 30%, on 25-36%: too much
// A second channel gates the dread voices the same way, landing on 1 20% of
// the time, so up ~25%: full dread is not always cellos
~defs = ~defs.add(SynthDef(\cello, { |out = 0, hold = 0, value = 0|
    var dur = { Dseq([Dwhite(300, 540, 1), Dseq([Dwhite(180, 540, 1), Dwhite(300, 540, 1)], inf)]) };
    var calm = Dseq([0, 0, Dstutter(2, Dwrand([0, Dwhite(0.4, 1, 1)], [0.92, 0.08], inf))]);
    var dread = Dseq([0, 0, Dstutter(2, Dwrand([0, 1], [0.8, 0.2], inf))]);
    // an override sets both channels
    Out.kr(out, ~lever.([DemandEnvGen.kr(calm, dur.value, 3), DemandEnvGen.kr(dread, dur.value, 3)], hold, value));
}));

// chord swell: one group of partials (~chords) comes up together, then
// goes back. Out.kr overwrites a control bus at its first write per block
// and the value holds after the synth ends, so the envelope ends on 0
~defs = ~defs.add(SynthDef(\chord, { |out = 0, atk = 120, hold = 60, rel = 150|
    Out.kr(out, EnvGen.kr(Env([0, 1, 1, 0], [atk, hold, rel], \sin), doneAction: 2));
}));

// engine, 0 to 1: the engine-room mode, after a 17 s loop of a starship
// engine-room hum (nccAmbient.mp3). Stretches of 2-5 min (30 s fades, 1-4
// min held) with 1-10 min gaps, only while the drone is near silent
// (fullness under 0.05), so it stands in for the drone there and never sits
// under the full drone. The fillers make way while it plays, which keeps
// the near-silent spells from getting busy
~defs = ~defs.add(SynthDef(\engine, { |out = 0, fbus = 0, hold = 0, value = 0|
    var level = Dseq([0, Dseq([0, 1, 1, 0], inf)]);
    var dur = Dseq([Dwhite(60, 600, 1), 30, Dwhite(60, 240, 1), 30], inf);
    // an override plays whatever the fullness
    Out.kr(out, ~lever.(DemandEnvGen.kr(level, dur, 3) * In.kr(fbus).linlin(0, 0.05, 1, 0), hold, value));
}));

// fillers: rain and wash standing in for the thin drone below fullness 0.2,
// each on and off by its own slow wander (on ~75% of the time), so one or
// both play most of the time, except while the engine mode plays. Two
// channels, mapped onto the amp of a rain and a wash synth
~defs = ~defs.add(SynthDef(\filler, { |out = 0, fbus = 0, ebus = 0|
    var thin = In.kr(fbus).linlin(0, 0.2, 1, 0);
    Out.kr(out, thin * (1 - In.kr(ebus)) * LFNoise2.kr(1 / 180 ! 2).range(-0.5, 1.5).clip(0, 1));
}));

~defs = ~defs.add(SynthDef(\partial, { |out = 0, dbus = 0, abus = 0, fbus = 0, upper = 0, main = 0, cbus = 0, chord = 0, freq = 65.5, bw = 0.55, db = 0,
    rate = 0.002, gate = 1, atk = 30, rel = 20, drift = 0.08, glide = 1, glideTime = 60|
    var env = EnvGen.kr(Env.asr(atk, 1, rel), gate, doneAction: 2);
    var dread = In.kr(dbus).lag(20);
    var activity = In.kr(abus).lag(10);
    var r = rate * (1 + dread);
    var d = drift * (1 + (4 * dread));
    // from dread 0.7, each partial also goes out of tune by its own random
    // amount, up to +-70 cents at 1, the amount itself wandering over ~20 s
    var detune = Rand(-0.7, 0.7) * LFNoise2.kr(1 / 20).range(0.4, 1) * dread.linlin(0.7, 1, 0, 1);
    var f = freq * (LFNoise2.kr(r).range(d.neg, d) + detune).midiratio * Line.kr(1, glide, glideTime);
    // Resonz has unity gain at centre, so the output PSD peak tracks `db`
    // directly, matching the measured spectrum peaks
    var widen = 1 + (1.5 * dread);
    var sig = Resonz.ar(WhiteNoise.ar(1 ! 2), f, bw * widen / f);
    // -10 to 0 dB at full fullness: at -30 to 0 the strongest partials spent
    // 18% of the time within 10 dB of full (reference 56%), the level lurched
    // (1 s RMS std 6.0 dB vs 2.4) and the chord sounded thin
    // fullness 0.2-1 spans what was 0-1; below 0.2 the main drone (the table
    // partials, main = 1) and the ghosts fade a further 25 dB (30 was a
    // touch too faint), so fullness 0 leaves layers, fillers and clinks over a
    // trace of drone: the steady drone wore on the ear with nothing else
    // going on, 12 dB down still read as the drone, and cutting the main
    // partials outright left the bed too empty
    // (dread lifts the ghost fade: its wrong notes are ghosts too)
    var raw = In.kr(fbus);
    var full = raw.linlin(0.2, 1, 0, 1);
    var swell = LFNoise2.kr(r).range(full.linlin(0, 1, -30, -10), 0).dbamp;
    // the drone backs off 14 dB at full dread (8 was not enough), leaving
    // room for the alarms.
    // Band power grows with width, so widen.sqrt.reciprocal holds the level
    // first: without it the 2.5x width ate most of the cut (measured -16.7
    // dBFS at 0, -18.1 at 1). Event activity takes up to 10 dB more
    // -5.5 dB at full holds the level at the reference's -18.7 dBFS RMS once
    // the swell is shallower. Upper partials fade in with fullness. Chord
    // swells add up to 9 dB, scaled by fullness (reference groups swing 6-11)
    var gain = ((upper * full) + (1 - upper))
        * (db + full.linlin(0, 1, 0, -5.5)
            + (raw.linlin(0, 0.2, 1, 0) * -25 * (main + ((1 - main) * (1 - dread))))
            + (9 * full * chord * In.kr(cbus).min(1))
            - (14 * dread) - (10 * activity)).dbamp;
    Out.ar(out, sig * env * gain * widen.sqrt.reciprocal * swell);
}));

// engine-room hum: low rumble peaking ~30 Hz with a 1.4 Hz throb, flat-ish
// to 250 Hz and gone by 1 kHz, fitted to the reference's spectrum (within
// ~4 dB 20-250 Hz). Synthesised: the reference is a 17 s loop, which would
// repeat audibly over a 5 min stretch. Resonz on white noise leaks 6 dB/oct
// skirts, and a 2-pole 300 Hz low-pass left 700 Hz-1 kHz 20-30 dB hot, hence
// the low-pass on the whole sum
~defs = ~defs.add(SynthDef(\hum, { |out = 0, db = -53, amp = 0|
    var pulse = 1 + (0.3 * SinOsc.kr(1.4 * LFNoise2.kr(0.02).range(0.97, 1.03)))
        + (0.15 * SinOsc.kr(0.8 * LFNoise2.kr(0.02).range(0.97, 1.03)));
    var throb = (Resonz.ar(WhiteNoise.ar(1 ! 2), 29, 0.15) * 8)
        + (Resonz.ar(WhiteNoise.ar(1 ! 2), 58, 0.3) * 3)
        + (Resonz.ar(WhiteNoise.ar(1 ! 2), 20.6, 0.1) * 6);
    var tones = SinOsc.ar([135, 145, 160] * LFNoise2.kr(0.05 ! 3).range(0.995, 1.005), 0, 0.01).sum;
    var sig = (BrownNoise.ar(1 ! 2) * 0.04) + (throb * pulse) + tones;
    sig = LPF.ar(LPF.ar(LPF.ar(sig, 300), 300), 450);
    Out.ar(out, sig * amp * db.dbamp);
}));

~defs = ~defs.add(SynthDef(\brown, { |out = 0, db = -67, atk = 60, rel = 60, gate = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2);
    var sig = LPF.ar(BrownNoise.ar(1 ! 2), 500);
    Out.ar(out, sig * env * db.dbamp);
}));

// drops: Dust impulses ringing a Resonz at a random pitch each, over a
// soft hiss. The master low-pass muffles it, like rain heard from indoors.
// Rain soothes, so it fades out with dread: none at 1
~defs = ~defs.add(SynthDef(\rain, { |out = 0, dbus = 0, db = -34, atk = 60, rel = 60, gate = 1, amp = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2) * (1 - In.kr(dbus).lag(20));
    var density = LFNoise2.kr(1 / 30).exprange(20, 120);
    var drops = {
        var t = Dust.ar(density);
        Resonz.ar(t * TRand.ar(0.2, 1, t), TExpRand.ar(600, 3000, t), 0.15)
    } ! 2;
    var hiss = BPF.ar(PinkNoise.ar(1 ! 2), 1200, 1.5) * 0.3;
    Out.ar(out, (drops * 4 + hiss) * env * amp * db.dbamp);
}));

// industrial fan, bad bearing: 50 Hz induction motor hum, blade-pass air,
// a per-turn knock that skips and judders, and an outer-race grind
~defs = ~defs.add(SynthDef(\fan, { |out = 0, dbus = 0, db = -47, atk = 60, rel = 60, gate = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2);
    var dread = In.kr(dbus).lag(20);
    // 4-pole induction motor on 50 Hz: ~1440 rpm with slip, wandering
    var rot = 24 * LFNoise2.kr(0.1).range(0.99, 1.01);
    // magnetostriction hum at twice mains
    var hum = (SinOsc.ar(100) + (SinOsc.ar(200) * 0.3) + (SinOsc.ar(300) * 0.1)) * 0.04;
    // air: 5 blades pulse the turbulence at blade pass
    var air = LPF.ar(PinkNoise.ar(1 ! 2), 700) * (1 + (0.35 * SinOsc.ar(rot * 5)));
    // bad bearing: a knock once per turn, sometimes skipped, stuttering
    // at 4-8 Hz, with spells every few seconds where it catches worse
    var catch = LFNoise2.kr(0.2).range(0, 1).squared.linlin(0, 1, 0.5 * dread, 1);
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
    Out.ar(out, sig * env * (db + (6 * dread)).dbamp);
}));

// UK/US emergency alert (see home/include/scripts/eas), far away: 853 + 960
// Hz, 2 s on, 0.5 off, 1, 0.5, 1, 0.5, twice. Overdrive for the 107 Hz
// difference tone and intermod, then drowned in its own long reverb
~defs = ~defs.add(SynthDef(\eas, { |out = 0, db = -60, detune = 0, frag = 10.5|
    var ramp = 0.02;
    var levels = [0];
    var times = [];
    var cadence, keep, tone, sig;
    ([2, 0.5, 1, 0.5, 1, 0.5] ! 2).flat.do { |d, i|
        if(i.even) {
            levels = levels ++ [1, 1, 0];
            times = times ++ [ramp, d - (2 * ramp), ramp];
        } {
            levels = levels ++ [0];
            times = times ++ [d];
        };
    };
    cadence = EnvGen.ar(Env(levels, times));
    // frag cuts the sequence short: 2.5 keeps only the first burst
    keep = EnvGen.ar(Env([1, 1, 0], [frag, 0.01]));
    tone = (SinOsc.ar([853, 960] * detune.midiratio) * [0.8, 1]).sum;
    tone = (tone * 3).tanh * 0.3;
    sig = GVerb.ar(tone * cadence * keep, roomsize: 200, revtime: 25, damping: 0.5,
        inputbw: 0.5, drylevel: 0.05, earlyreflevel: 0.2, taillevel: 1);
    // free once the tail has died
    Line.kr(0, 0, 10.5 + 45, doneAction: 2);
    Out.ar(out, sig * db.dbamp);
}));

// rumble from dread 0.3, loud at 1: brown noise in 10-100 Hz and a 12-28
// Hz tone, both throbbing at 0.3-1.2 Hz, felt more than heard. Joins after
// the master's 20 Hz high-pass (via the event bus), so its own 10 Hz one
// sets the floor. db: ~ -18 dBFS RMS through the master at 1 (raw RMS -1.4
// dB, + 39 master, + 4 low shelf); louder pumps the limiter (crest ~13 dB)
~defs = ~defs.add(SynthDef(\rumble, { |out = 0, dbus = 0, db = -60|
    var dread = In.kr(dbus).lag(20).linlin(0.3, 1, 0, 1);
    var throb = SinOsc.kr(LFNoise2.kr(0.05).range(0.3, 1.2)).range(0.3, 1);
    var noise = HPF.ar(LPF.ar(LPF.ar(BrownNoise.ar, 100), 100), 10) * 4;
    var sub = SinOsc.ar(LFNoise2.kr(0.05).range(12, 28)) * 0.7;
    var swell = LFNoise2.kr(1 / 8).range(0.4, 1);
    Out.ar(out, ((noise + sub) * throb * swell * dread * db.dbamp) ! 2);
}));

// falling chord after the darksky.io background: inharmonic partials
// (ratios and levels measured there) sliding down 0.6 octave over ~33 s,
// accelerating like a tape slowing (0.015 -> 0.029 oct/s measured). Chords
// overlap, so with dread it seems to sink forever
~defs = ~defs.add(SynthDef(\sag, { |out = 0, db = -78, f0 = 116.8, dur = 33, fall = 0.6|
    var ratios = [1, 2.318, 3.634, 1.219, 0.729, 0.952];
    var levels = [0, -13, -12, -14, -14, -15].dbamp;
    var oct = EnvGen.kr(Env([0, fall.neg], [dur], 2.5));
    var amp = EnvGen.kr(Env([0, 1, 1, 0], [3, dur - 7, 4], \sin), doneAction: 2);
    var sig = Mix.fill(ratios.size, { |i|
        SinOsc.ar(f0 * ratios[i] * (2 ** oct) * [1, 1.0008], Rand(0, 2pi)) * levels[i]
    });
    Out.ar(out, sig * amp * db.dbamp);
}));

// heartbeat, from dread 0.3: lub-dub, two soft pitched-down sub thumps
// 0.28 s apart, 48 -> 72 bpm and less regular with dread
~defs = ~defs.add(SynthDef(\heart, { |out = 0, dbus = 0, db = -59|
    var dread = In.kr(dbus).lag(20);
    var level = dread.linlin(0.3, 1, 0, 1);
    var irregular = dread.linlin(0.3, 1, 0.03, 0.15);
    var bpm = dread.linlin(0.3, 1, 48, 72);
    var t = Impulse.kr(bpm / 60 * LFNoise1.kr(0.5).range(1 - irregular, 1 + irregular));
    var thump = { |trig, f, a|
        SinOsc.ar(f * EnvGen.ar(Env([2, 1], [0.04], -4), trig))
            * EnvGen.ar(Env.perc(0.005, 0.2, curve: -4), trig) * a
    };
    var sig = LPF.ar(thump.(t, 48, 1) + thump.(TDelay.kr(t, 0.28), 42, 0.6), 150);
    Out.ar(out, (sig ! 2) * level * db.dbamp);
}));

// metal stress: a large structure groaning, inharmonic plate modes driven by
// rough friction, bending down in pitch over a few seconds
~defs = ~defs.add(SynthDef(\metal, { |out = 0, db = -83, dur = 6, base = 55, bend = 0.93|
    var env = EnvGen.kr(Env([0, 1, 0.7, 0], [dur * 0.3, dur * 0.4, dur * 0.3], \sin));
    var stretch = Line.kr(1, bend, dur);
    var stick = LFNoise0.kr(LFNoise1.kr(1).range(8, 30)).range(0.3, 1);
    var exc = LPF.ar(BrownNoise.ar, 500) * stick * env;
    var modes = [1, 1.83, 2.94, 4.21, 5.65, 7.3, 9.1] * base * stretch;
    var sig = DynKlank.ar(`[modes, [1, 0.7, 0.5, 0.4, 0.3, 0.2, 0.15], [1.2, 1, 0.8, 0.7, 0.5, 0.4, 0.3]], exc * 0.01);
    Line.kr(0, 0, dur + 3, doneAction: 2);
    Out.ar(out, Pan2.ar(LPF.ar(sig, 1500), Rand(-0.6, 0.6)) * db.dbamp);
}));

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

// dishwasher, after theambientdishwasher.mp3: noise swelling as a spray arm
// sweeps past, a 0.13-0.75 Hz wander (measured 0.2-1.5 Hz; that sounded too
// fast), a low slosh, now and then a 4-7 Hz rattle. Channels mostly share
// the noise (L/R correlation ~0.5): independent noise sounded too wide.
// Calm only, like rain: fades out with dread
~defs = ~defs.add(SynthDef(\wash, { |out = 0, dbus = 0, db = -50, atk = 60, rel = 60, gate = 1, amp = 1|
    var env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2) * (1 - In.kr(dbus).lag(20));
    var rate = LFNoise2.kr(1 / 40).exprange(0.13, 0.75);
    var swish = SinOsc.kr(rate, [0, 0.5]).range(0, 1).squared;
    var depth = LFNoise2.kr(1 / 30).range(0.3, 0.9);
    var rattle = 1 + (LFNoise2.kr(1 / 20).range(-1, 1).max(0) * 0.6
        * SinOsc.kr(LFNoise2.kr(1 / 10).range(4, 7)));
    var n = (PinkNoise.ar ! 2) + PinkNoise.ar(0.5 ! 2);
    var cf = LFNoise2.kr(1 / 25).exprange(900, 2500) * (1 + (0.3 * swish));
    var sig = BPF.ar(n, cf, 1.2) + (0.3 * BPF.ar(n, cf * 2.2, 1.5))
        + (0.5 * BPF.ar((BrownNoise.ar ! 2) + BrownNoise.ar(0.5 ! 2), 250, 1));
    sig = LPF.ar(sig, 5000);
    Out.ar(out, sig * env * amp * (1 - (depth * (1 - swish))) * rattle * db.dbamp);
}));

// clink: cutlery or crockery, a noise burst (a one-sample impulse into Ringz
// crackled, see the fan) ringing four inharmonic modes 30-150 ms
~defs = ~defs.add(SynthDef(\clink, { |out = 0, db = -70, freq = 3000, ring = 0.08, pan = 0|
    var exc = EnvGen.ar(Env.perc(0.0005, 0.004)) * WhiteNoise.ar(1);
    var ratios = [1, 2.32, 4.25, 6.63];
    var sig = Mix.fill(4, { |i|
        Ringz.ar(exc, freq * ratios[i] * Rand(0.98, 1.02), ring * [1, 0.7, 0.5, 0.3][i])
            * [1, 0.6, 0.4, 0.25][i] });
    sig = Pan2.ar(HPF.ar(sig, 400) * 0.05, pan);
    Line.kr(0, 0, ring + 2, doneAction: 2);
    Out.ar(out, FreeVerb2.ar(sig[0], sig[1], 0.3, 0.4, 0.5) * db.dbamp);
}));

// bloom: the startup chord this piece is a stretch of (o98.wav, 7.9 s),
// replayed 20-30x slower: each of its 15 strongest notes as narrowband
// noise following its own measured envelope (dB rel. the loudest, 0.5 s
// steps). Bass and middle swell first, the top (B5, F#6, A6) arrives late
// and brightens it, then it fades from the top down. Calm only: any dread fades it out
~defs = ~defs.add(SynthDef(\bloom, { |out = 0, dbus = 0, freq = 65, db = -33, stretch = 20|
    var lv = NamedControl.kr(\lv, 0 ! 15);
    var env = EnvGen.kr(Env([0] ++ lv.dbamp ++ [0], (0.5 * stretch) ! 16, \sin), doneAction: 2);
    var f = freq * LFNoise2.kr(0.05).range(-0.05, 0.05).midiratio;
    var sig = Resonz.ar(WhiteNoise.ar(1 ! 2), f, (1.5 + (f * 0.002)) / f);
    Out.ar(out, sig * env * db.dbamp * (In.kr(dbus) <= 0).lag(10));
}));

// bloom notes: Hz, envelope dB per 0.5 s of the original
~bloom = [
    [65, [-26, -9, -3, -1, -7, -7, -1, -0, 0, -4, -10, -14, -17, -21, -31]],
    [97, [-30, -20, -17, -8, -7, -7, -11, -7, -8, -12, -22, -22, -23, -31, -40]],
    [130, [-24, -16, -13, -11, -11, -7, -12, -14, -16, -18, -18, -28, -31, -37, -44]],
    [164, [-40, -27, -17, -16, -12, -12, -10, -18, -13, -16, -23, -23, -29, -33, -45]],
    [196, [-35, -20, -15, -11, -10, -9, -11, -13, -12, -13, -18, -21, -31, -38, -46]],
    [261, [-36, -25, -11, -9, -9, -12, -14, -9, -13, -15, -18, -21, -29, -47, -48]],
    [293, [-39, -27, -14, -12, -11, -9, -5, -13, -13, -19, -20, -25, -41, -51, -49]],
    [331, [-39, -19, -15, -9, -6, -4, -5, -10, -15, -14, -18, -24, -30, -40, -44]],
    [393, [-36, -19, -18, -19, -15, -12, -11, -14, -14, -15, -20, -26, -26, -37, -44]],
    [495, [-49, -29, -19, -9, -6, -4, -3, -7, -17, -16, -21, -27, -33, -40, -53]],
    [587, [-44, -25, -22, -18, -15, -15, -10, -15, -16, -15, -20, -26, -28, -37, -41]],
    [872, [-60, -27, -23, -27, -22, -17, -20, -21, -22, -20, -18, -23, -28, -35, -44]],
    [985, [-49, -33, -25, -16, -12, -9, -7, -12, -14, -12, -12, -17, -25, -30, -40]],
    [1475, [-60, -40, -28, -23, -19, -15, -19, -21, -19, -18, -15, -17, -25, -32, -40]],
    [1755, [-53, -37, -30, -22, -20, -25, -25, -24, -28, -30, -30, -33, -36, -44, -53]],
];

// level from captures: 28 dB gave -26.7 dBFS RMS vs the reference's -18.7;
// +4 dB more after the 0.4x bandwidth cut below
// cellos: the THX Deep Note's voices (thx.scd), 12 copies of its cello-like
// waveform (12 partials, levels fitted there) on a just-intoned chord on C,
// C3 up: C E G D B as integer multiples of C1, so partials coincide, each
// voice with a slow +-4 cent detune so the chord beats. -0.6 dB per octave,
// voices on alternate sides, as in thx.scd. The first version, steady sines
// stacked in octaves and fifths from C2, sounded like a church organ: now
// they are bowed, with vibrato, each partial's level flickering and each
// voice swelling in and out on its own, so the voicing keeps changing, and
// they sit in a long reverb of their own on top of the master's. Level from
// the cello lever, 6 dB down at fullness 0 so it follows fullness a little:
// a quiet string chord under the noise partials
~celloChord = [4, 5, 6, 8, 9, 10, 12, 15, 16, 18, 20, 24];
~celloPartials = [0, -2, -20, -10, -11, -14, -12, -18, -24, -24, -23, -32].dbamp;
// With dread the voices leave the chord for random 150-450 Hz pitches,
// each wandering +-1 semitone, and swell to 14 dB over the calm level
// (calm halved by request), gated by the lever's dread channel; as
// dread falls they glide back in log frequency, the Deep Note's resolution.
// Pitch follows dread over ~10 s, level over 20 s up and 40 s down, so the
// glide home is heard before they fade
~defs = ~defs.add(SynthDef(\cellos, { |out = 0, dbus = 0, fbus = 0, cellobus = 0, db = -66|
    var dread = In.kr(dbus);
    var spread = dread.lag(10);
    var calm = In.kr(cellobus) * In.kr(fbus).linlin(0, 1, 0.5, 1);
    var amp = max(dread.lagud(20, 40) * In.kr(cellobus + 1), calm * -14.dbamp);
    var sig = ~celloChord.collect { |m, i|
        // vibrato 4.5-6 Hz at 5-15 cents; partial levels flicker; the voice
        // swells in and out (on ~60% of the time) with a slight bow tremble
        var vib = SinOsc.kr(Rand(4.5, 6), Rand(0, 2pi)) * LFNoise2.kr(0.3).range(0.05, 0.15);
        var flick = LFNoise2.kr({ ExpRand(0.3, 2) } ! 12).range(0.4, 1.2);
        var bow = LFNoise2.kr(1 / Rand(10, 30)).range(-0.6, 1).max(0) * LFNoise1.kr(7).range(0.85, 1);
        var dest = m * 32.7 * LFNoise2.kr(0.1).range(-0.04, 0.04).midiratio;
        var start = ExpRand(150, 450) * LFNoise2.kr(0.5).range(-1, 1).midiratio;
        var freq = dest * ((start / dest) ** spread) * vib.midiratio;
        var harm = freq * (1..12);
        Pan2.ar(SinOsc.ar(harm, { 2pi.rand } ! 12, ~celloPartials * flick).sum * bow,
            [-1, 1].wrapAt(i) * Rand(0.5, 1.0), (m / 4) ** -0.1)
    }.sum;
    var verb = GVerb.ar(sig.sum, roomsize: 150, revtime: 14, damping: 0.5, inputbw: 0.4,
        drylevel: 0, earlyreflevel: 0.2, taillevel: 1);
    Out.ar(out, ((sig * 0.5) + verb) * amp * db.dbamp);
}));

~defs = ~defs.add(SynthDef(\master, { |in, win, gin, dbus = 0, out = 0, level = 39, mix = 0.25, gain = 1, space = 0, layers = 0, fbus = 0, quit = 0|
    var dread = In.kr(dbus).lag(20);
    var weather = In.ar(win, 2);
    // layers: how many background layers are playing, set by their routines.
    // The drone drops 3 dB per layer, up to 6, lagged over their slow fades.
    // Was a follower, 6 dB per layer at the layers' measured level: the
    // drone's slow level swung 11 dB (10 s RMS p10-p90; 2-3 dB without it,
    // reference 5-7) and sounded floppy
    var duck = (layers.clip(0, 2) * -3).dbamp.lag(40);
    // space: set by the bloom routine for the length of a bloom, the drone
    // drops 4 dB to make room. A fixed, scheduled dip: the first, too loud
    // bloom pumped the limiter and the whole drone sounded floppy
    var dry = ((In.ar(in, 2) * duck * (space.lag(20) * -4).dbamp) + weather) * level.dbamp;
    var wet = [
        GVerb.ar(dry[0], roomsize: 80, revtime: 8, damping: 0.7, inputbw: 0.3,
            drylevel: 0, earlyreflevel: 0.1, taillevel: 1)[0],
        GVerb.ar(dry[1], roomsize: 80, revtime: 8, damping: 0.7, inputbw: 0.3,
            drylevel: 0, earlyreflevel: 0.1, taillevel: 1)[1],
    ];
    var sig = HPF.ar((dry * (1 - mix)) + (wet * mix), 20);
    var wow, crush, steps, crushed;
    // wanders 800 Hz - 2.5 kHz at fullness 0 (8-11 dB short of the reference
    // at 1-4 kHz, dull) to 1.5 - 5 kHz at 1, opening 1.5x more at full dread
    sig = LPF.ar(sig, LFNoise2.kr(1 / 240).range(0, 1).linexp(0, 1,
        In.kr(fbus).linlin(0.2, 1, 800, 1500) * (1 + (0.5 * dread)),
        In.kr(fbus).linlin(0.2, 1, 2500, 5000) * (1 + (0.5 * dread))));
    // events, clinks and the rumble join after the low-pass and reverb: at
    // 1-5.5 kHz the wandering low-pass swallowed two thirds of the (since
    // removed) Geiger ticks, 2.5/s direct, 0.9/s through it
    sig = sig + (In.ar(gin, 2) * level.dbamp);
    // capture was 1-4 dB light below 120 Hz vs the reference, plus more bass asked for
    sig = BLowShelf.ar(sig, 120, 1, 4);
    // mono below 120 Hz: per-ear random bass feels like head pressure on
    // headphones. Cascaded Butterworths = Linkwitz-Riley 4, which sums
    // flat; sqrt(0.5) keeps the power of the decorrelated sum.
    sig = (LPF.ar(LPF.ar(sig, 120), 120).sum * 0.5.sqrt)
        + HPF.ar(HPF.ar(sig, 120), 120);
    // dread past 0.3: tape wow and flutter on the whole mix, both slow and
    // random: wow wanders at 0.2-0.7 Hz (up to ~35 cents), flutter at 1-2.5
    // Hz, smaller. A periodic 6 Hz flutter sounded like vibrato
    wow = dread.linlin(0.3, 1, 0, 1);
    sig = DelayC.ar(sig, 0.05, 0.01 + (wow * (LFNoise2.kr(LFNoise1.kr(0.1).range(0.2, 0.7)).range(0, 0.016)
        + LFNoise2.kr(LFNoise1.kr(0.3).range(1, 2.5)).range(-0.0002, 0.0002))));
    // past 0.8: the signal starts to break down, sample-rate and bit
    // reduction, up to 0.6 of a 4 kHz / 24-step crush. Random dropouts were
    // tried here too and removed: the gaps were jarring
    crush = dread.linlin(0.8, 1, 0, 0.6);
    steps = crush.linexp(0, 1, 32768, 24);
    crushed = (Latch.ar(sig, Impulse.ar(crush.linexp(0, 1, 48000, 4000))) * steps).round / steps;
    sig = XFade2.ar(sig, crushed, (crush * 2) - 1);
    // 4 dB down toward fullness 0, where only the background is left. 5 dB
    // down at full dread: rumble, cellos and events peaked at +3.8 dBFS
    // pre-limiter, over 0.9 in 21% of 100 ms windows (6% without the
    // cellos), and the limiter pumped; 4 dB left 0.1%, 5 dB none.
    // quit: set to 1 by the wrapper on Ctrl+C, fades out over ~2 s
    Out.ar(out, Limiter.ar(sig * gain.lag(20) * In.kr(fbus).linlin(0, 0.2, -4, 0).dbamp
        * (-5 * dread).dbamp, 0.9) * (1 - quit).lag(2));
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
    // the reference's peaks above 900 Hz, added later (levels 4 dB under a
    // 32k-point Welch measure, matching the two above; widths assumed): the
    // render had 1-4 kHz 18 dB under the reference and sounded dull. The
    // 1 marks them upper: they fade in with fullness
    [923.0, -34.0, 10.0, 1], [1105.0, -30.0, 10.0, 1], [1182.0, -31.0, 10.0, 1],
    [1232.0, -32.0, 10.0, 1], [1314.0, -29.0, 10.0, 1], [1568.0, -39.0, 10.0, 1],
    [1760.0, -34.0, 10.0, 1], [1972.0, -30.0, 10.0, 1], [1998.0, -33.0, 10.0, 1],
    [2215.0, -37.0, 10.0, 1], [2616.0, -38.0, 10.0, 1], [2968.0, -36.0, 10.0, 1],
    // C#5 and A5: peaks in the reference missing here, heard mostly when
    // their chord swells. Levels 7 dB under a per-minute max measure, as B4
    // compares; widths assumed
    [552.5, -30.0, 7.0, 1], [878.4, -26.0, 7.0, 1],
];

// chords: partials whose levels move together in the reference (per-minute
// spectra, correlation-clustered, r 0.52-0.59, 9-11 dB swings). With each
// partial swelling on its own the mix never changed chord; a group coming up
// reads as a new chord over the C. Mid is B minor 9, upper D6/9, low A D E B
~chords = [
    [185.2, 219.4, 246.9, 294.6, 370.9, 439.9, 552.5],
    [741.3, 878.4, 992.2, 1182.0, 1314.0, 1481.7],
    [27.5, 57.2, 73.8, 82.7, 124.1, 164.9],
];


// dread is 0 unless overridden (see ~override)
~dread = 0;
~levers = ();
~nodeID = 1000;
~newID = { ~nodeID = ~nodeID + 1 };

// everything after the buses exist; synths go to the head of the root node,
// the master to its tail, so it reads what they write
~start = { |server|
    var bus = Bus.audio(server, 2).index;
    var wbus = Bus.audio(server, 2).index;
    var gbus = Bus.audio(server, 2).index;
    var vbus = Bus.audio(server, 2).index;
    var fbus = Bus.control(server, 1).index;
    var lbus = Bus.control(server, 2).index;
    var cbus = Bus.control(server, 3).index;
    var cellobus = Bus.control(server, 2).index;
    var ebus = Bus.control(server, 1).index;
    var dbus = Bus.control(server, 1).index;
    var abus = Bus.control(server, 1).index;
    var pcs = [0, 4, 7, 11, 6, 2, 9]; // C E G B F# D A
    var wrong = [1, 5, 10, 3, 0.5, 6.5]; // Db F Bb Eb, quarter-tones
    // short partial that fades in over 40% of its life and out over the last
    // 40%, for ghosts and dread events
    var spawn = { |f, db, life, glide = 1|
        var id = ~newID.();
        ~emit.(['/s_new', \partial, id, 0, 0, \out, bus, \dbus, dbus, \abus, abus, \fbus, fbus,
            \freq, f,
            \db, db, \bw, f * 0.006, \rate, 2 / rrand(60, 200),
            \atk, life * 0.4, \rel, life * 0.4, \glide, glide, \glideTime, life]);
        ~fork.(Routine { (life * 0.6).wait; ~emit.(['/n_set', id, \gate, 0]) });
    };

    ~dreadBus = dbus;
    ~activityBus = abus;
    ~eventBus = vbus;
    ~emit.(['/c_set', dbus, ~dread]);
    ~masterID = ~newID.();
    ~layers = 0;
    // to the tail before the master, after the events at the head
    ~emit.(['/s_new', \eventverb, ~newID.(), 1, 0, \in, vbus, \out, gbus]);
    ~emit.(['/s_new', \master, ~masterID, 1, 0, \in, bus, \win, wbus, \gin, gbus, \dbus, dbus, \fbus, fbus]);
    ~levers[\fullness] = ~newID.();
    ~emit.(['/s_new', \fullness, ~levers[\fullness], 0, 0, \out, fbus]);
    ~levers[\cello] = ~newID.();
    ~emit.(['/s_new', \cello, ~levers[\cello], 0, 0, \out, cellobus]);
    ~emit.(['/s_new', \cellos, ~newID.(), 0, 0, \out, bus, \fbus, fbus, \dbus, dbus, \cellobus, cellobus]);
    // "c<bus>" maps a control to a control bus
    ~levers[\engine] = ~newID.();
    ~emit.(['/s_new', \engine, ~levers[\engine], 0, 0, \out, ebus, \fbus, fbus]);
    ~emit.(['/s_new', \hum, ~newID.(), 0, 0, \out, wbus, \amp, ("c" ++ ebus).asSymbol]);
    ~emit.(['/s_new', \filler, ~newID.(), 0, 0, \out, lbus, \fbus, fbus, \ebus, ebus]);
    ~emit.(['/s_new', \rain, ~newID.(), 0, 0, \out, wbus, \dbus, dbus, \amp, ("c" ++ lbus).asSymbol]);
    ~emit.(['/s_new', \wash, ~newID.(), 0, 0, \out, wbus, \dbus, dbus, \amp, ("c" ++ (lbus + 1)).asSymbol]);

    ~emit.(['/s_new', \rumble, ~newID.(), 0, 0, \out, gbus, \dbus, dbus]);
    ~emit.(['/s_new', \heart, ~newID.(), 0, 0, \out, bus, \dbus, dbus]);

    ~partials.do { |p|
        // measured swell periods by register; LFNoise2 picks a new target
        // every 1/rate s, so a full rise and fall spans ~2/rate
        var period = case
            { p[0] < 100 } { rrand(600, 1300) }
            { p[0] < 300 } { rrand(200, 700) }
            { rrand(50, 150) };
        var g = ~chords.detectIndex { |c| c.includes(p[0]) };
        ~emit.(['/s_new', \partial, ~newID.(), 0, 0, \out, bus, \dbus, dbus, \abus, abus,
            \fbus, fbus, \upper, p[3] ? 0, \freq, p[0], \db, p[1], \bw, p[2] * 0.4,
            \rate, 2 / period, \cbus, cbus + (g ? 0), \chord, g.notNil.binaryValue, \main, 1]);
    };

    // chord swells every 4-15 min, one group at a time: 1-3 min up, 0.5-2
    // min held, 1.5-4 min down (the reference's groups stay up 1-3 min)
    ~fork.(Routine {
        loop {
            exprand(240.0, 900.0).wait;
            ~emit.(['/s_new', \chord, ~newID.(), 0, 0, \out, cbus + 3.rand,
                \atk, rrand(60.0, 180.0), \hold, rrand(30.0, 120.0), \rel, rrand(90.0, 240.0)]);
        };
    });

    // ghosts: the reference's pitch set over C, random octave; with dread,
    // up to 40% off-scale and up to 8x as often
    ~fork.(Routine {
        loop {
            var oct = [1, 2, 3, 4, 5].wchoose([0.15, 0.3, 0.3, 0.15, 0.1]);
            var pc = if((0.4 * ~dread).coin) { wrong.choose } { pcs.choose };
            spawn.((pc + (12 * (oct + 1))).midicps, rrand(-22.0, -12.0), rrand(60.0, 300.0));
            (rrand(40.0, 150.0) * (1 - (0.87 * ~dread))).wait;
        };
    });

    // dread events, by chance (p = dread) every 15-40 s
    ~fork.(Routine {
        loop {
            rrand(15.0, 40.0).wait;
            if(~dread.coin) {
                [
                    { // a partial sinks a semitone over its life
                        spawn.(([0, 4, 7, 11].choose + 48).midicps, rrand(-16.0, -10.0),
                            rrand(90.0, 180.0), -1.midiratio) },
                    { // low semitone cluster, beats at a few Hz
                        var m = [24, 25, 30, 31, 35, 36].choose;
                        var life = rrand(120.0, 240.0);
                        spawn.(m.midicps, -10, life);
                        spawn.((m + 1).midicps, -12, life) },
                    { // tritone over the C bass
                        spawn.((42 + [0, 12].choose).midicps, rrand(-16.0, -10.0),
                            rrand(90.0, 200.0)) },
                ].choose.value;
            };
        };
    });

    // distant emergency alert, by chance (p = dread squared) every 15-40 s,
    // so near full dread one is nearly always ringing out somewhere. Raw RMS
    // -2.5 dB: -70 lands ~ -38 dBFS through the master (-68 to -62 was too
    // loud). Varies in pitch (+-50 cents), length (whole, or cut after the
    // first one or two bursts) and level
    ~fork.(Routine {
        loop {
            rrand(15.0, 40.0).wait;
            if(~dread.squared.coin) {
                ~emit.(['/s_new', \eas, ~newID.(), 0, 0, \out, bus,
                    \db, rrand(-74.0, -68.0), \detune, rrand(-0.5, 0.5),
                    \frag, [10.5, 2.5, 4.0].choose]);
            };
        };
    });

    // falling chords from dread 0.4, by chance every 18-30 s; quiet
    // (-78 measured ~ -36 dBFS while sounding)
    ~fork.(Routine {
        loop {
            rrand(18.0, 30.0).wait;
            if(~dread.linlin(0.4, 1, 0, 1).coin) {
                ~emit.(['/s_new', \sag, ~newID.(), 0, 0, \out, bus,
                    \f0, [65.41, 82.41, 98.0, 123.47, 130.81].choose]);
            };
        };
    });

    // metal groans from dread 0.3, by chance every 20-60 s
    ~fork.(Routine {
        loop {
            rrand(20.0, 60.0).wait;
            if(~dread.linlin(0.3, 1, 0, 1).coin) {
                ~emit.(['/s_new', \metal, ~newID.(), 0, 0, \out, bus,
                    \db, rrand(-86.0, -80.0), \dur, rrand(4.0, 8.0),
                    \base, rrand(45.0, 70.0), \bend, rrand(0.9, 0.97)]);
            };
        };
    });

    // background layer, now and then: 2-15 min off, slow fade in, 1-5 min
    // hold, slow fade out. db sits each layer ~12 dB under the partials
    // (raw RMS measured: brown -5 dB, rain -36 dB, fan -25 dB, wash -21 dB;
    // master adds 39 dB)
    [[\brown, -67], [\rain, -34], [\fan, -47], [\wash, -50]].do { |layer|
        ~fork.(Routine {
            loop {
                var fade = rrand(30.0, 90.0);
                var id = ~newID.();
                // gaps shrink and holds grow with dread
                (rrand(120.0, 900.0) * (1 - (0.85 * ~dread))).wait;
                ~emit.(['/s_new', layer[0], id, 0, 0, \out, wbus, \dbus, dbus,
                    \db, layer[1], \atk, fade, \rel, fade]);
                ~layers = ~layers + 1;
                ~emit.(['/n_set', ~masterID, \layers, ~layers]);
                (fade + (rrand(60.0, 300.0) * (1 + (2 * ~dread)))).wait;
                ~emit.(['/n_set', id, \gate, 0]);
                ~layers = ~layers - 1;
                ~emit.(['/n_set', ~masterID, \layers, ~layers]);
                fade.wait;
            };
        });
    };

    // bloom every 10-30 min, only at dread 0: it is too happy for dread.
    // asOSCArgArray packs the envelope array into the message
    ~fork.(Routine {
        loop {
            var stretch = rrand(20.0, 30.0);
            // measured ~4 dB under the drone at its peak. -6 to -10 drove
            // the limiter: 15 notes at once, each wider than a drone partial
            // and without its -10 to 0 dB swell
            var db = rrand(-35.0, -31.0);
            exprand(600.0, 1800.0).wait;
            if(~dread == 0) {
                ~bloom.do { |p|
                    ~emit.(['/s_new', \bloom, ~newID.(), 0, 0, \out, bus, \dbus, dbus,
                        \freq, p[0], \lv, p[1], \stretch, stretch, \db, db].asOSCArgArray);
                };
                ~emit.(['/n_set', ~masterID, \space, 1]);
                ~fork.(Routine { (7 * stretch).wait; ~emit.(['/n_set', ~masterID, \space, 0]) });
            };
        };
    });

    // dishwasher clinks: clusters of 3-12 around one pitch, 0.1-0.6 s apart,
    // 20 s - 4 min between. Measured clusters were mostly single clinks
    // (2-126 s apart, median 6 s; 22 in 20 min), which sounded scattered.
    // Into the post-low-pass bus, else the 1.5 - 5 kHz low-pass dulls
    // them. Calm only: a cluster plays with p = 1 - dread. db: target peak
    // ~ -28 dBFS - 39 master - raw peak -12.6
    ~fork.(Routine {
        loop {
            var f = exprand(1800, 4000);
            exprand(20.0, 240.0).wait;
            if((1 - ~dread).coin) {
                rrand(3, 12).do {
                    ~emit.(['/s_new', \clink, ~newID.(), 0, 0, \out, gbus,
                        \freq, f * rrand(0.9, 1.1), \ring, exprand(0.03, 0.15),
                        \pan, rrand(-0.8, 0.8), \db, rrand(-60.0, -54.0)]);
                    exprand(0.1, 0.6).wait;
                };
            };
        };
    });
};

// commands arrive on a fixed port of our own. sclang's default, 57120, goes
// to whichever sclang starts first and the next takes 57121, 57122...: with
// a render running, set-dread and play-sound went to the render and did
// nothing. A second copy of this script exits here instead
if(thisProcess.openUDPPort(57130).not) {
    "UDP port 57130 is taken: is ambisynth-drone-interactive already running?".error;
    1.exit;
};

// scsynth's real-time pool is fixed at boot (default 8 MB, whatever the
// machine's RAM): the GVerbs' delay lines plus overlapping layers ran it out,
// "FAILURE IN SERVER /s_new out of real time memory", and new synths went silent
s.options.memSize = 2 ** 18; // KB, 256 MB
s.waitForBoot {
    var local = NetAddr("127.0.0.1", nil); // any port, localhost only
    ~defs.do(_.add);
    s.sync;
    ~emit = { |msg| s.sendMsg(*msg) };
    ~fork = { |r| r.play };
    ~start.(s);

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
};
)
