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
# Prints the start, in whole seconds, of the minute of a render to cut as
# its preview, from the render's .jsonl state (state-jsonl.py) on stdin:
# the minute of most dread, ties to the fullest. Dread wanders at random,
# so a fixed offset could land a dread preview in a calm spell; the plain
# piece has no dread and gets its fullest minute.
import json
import sys

FPS = 30
WINDOW = 60 * FPS

rows = [json.loads(line) for line in sys.stdin]
dread = [0.0]
fullness = [0.0]
for row in rows:
    dread.append(dread[-1] + row["dread"])
    fullness.append(fullness[-1] + row["fullness"])
start = max(
    range(0, len(rows) - WINDOW + 1, FPS),
    key=lambda i: (dread[i + WINDOW] - dread[i], fullness[i + WINDOW] - fullness[i]),
)
print(start // FPS)
