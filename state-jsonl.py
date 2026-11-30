#!/usr/bin/env python3
# Copyright (C) 2026 Cal Bryant
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# Turns dronelib.scd's \tap channels, already resampled to one sample per
# video frame (30 fps, f32le, six interleaved), on stdin into one JSON line
# per frame on stdout, for ambisynth-render-video. Values are clipped to
# 0-1: the resampler's filter rings a little past the ends.
import json
import struct
import sys

FPS = 30
NAMES = ("dread", "fullness", "cello", "engine", "activity", "rain")

data = sys.stdin.buffer.read()
for i in range(len(data) // 24):
    values = struct.unpack_from("6f", data, i * 24)
    row = {"t": round(i / FPS, 4)}
    row.update((n, round(min(max(v, 0.0), 1.0), 4)) for n, v in zip(NAMES, values))
    print(json.dumps(row))
