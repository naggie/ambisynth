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
// ambient-drone.scd with dread wandering on its own, for a special-case
// render. Dread moves like the fullness lever (dronelib.scd): a random low
// or high start, then holds of 5-9 min and sine fades of 3-9 min to a new
// level, alternating low (0 outright 40% of the time, else -0.2-0.6) and
// high (0.4-1.2), clipped to 0-1. Run in sclang, not as a lever synth:
// the routines (ghosts, dread events, layers, bloom) read ~dread, and a
// render cannot read a server bus back. Stepped once a second; dbus readers
// lag 10-20 s, which smooths the steps; the state tap ramps them for the video.
//
// Usage as ambient-drone.scd: `sclang ambient-drone-dread.scd` plays live;
// `sclang ambient-drone-dread.scd out.flac [seconds] [state]` renders.
(
(thisProcess.nowExecutingPath.dirname +/+ "dronelib.scd").load;
if(~start.isNil) { "dronelib.scd failed to load".error; 1.exit };
~startCalm = ~start;
~start = { |server|
    ~startCalm.(server);
    ~fork.(Routine {
        var low = { if(0.4.coin) { 0 } { rrand(-0.2, 0.6) } };
        var high = { rrand(0.4, 1.2) };
        var picks = [low, high].scramble;
        var set = { |v| ~dread = v; ~emit.(['/c_set', ~dreadBus, v]) };
        var level = picks[0].value.clip(0, 1);
        set.(level);
        rrand(300.0, 540.0).wait;
        inf.do { |i|
            var next = picks[(i + 1) % 2].value.clip(0, 1);
            var fade = rrand(180.0, 540.0).round;
            fade.do { |t|
                set.(level + ((next - level) * (1 - cos(pi * (t + 1) / fade)) / 2));
                1.wait;
            };
            level = next;
            rrand(300.0, 540.0).wait;
        };
    });
};
if(thisProcess.argv.isEmpty) { ~play.() } {
    var args = thisProcess.argv;
    ~render.(args[0], (args[1] ? (2 * 3600)).asFloat, args[2] == "state");
};
)
