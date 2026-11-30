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
# Renders into renders/, using the commands from `nix develop`:
#   make audio    renders/ambient-drone.opus and its .jsonl state
#   make video    renders/ambient-drone.mkv, 4K AV1 (Linux), from those
#   make          both
#   make clean    removes renders/
# HOURS sets the length (default 2), e.g. `make video HOURS=0.1`
HOURS ?= 2
OUT := renders

all: video

audio: $(OUT)/ambient-drone.opus

video: $(OUT)/ambient-drone.mkv

$(OUT)/ambient-drone.opus $(OUT)/ambient-drone.jsonl &:
	mkdir -p $(OUT)
	ambisynth-render-audio $(OUT)/ambient-drone.opus $(HOURS)

$(OUT)/ambient-drone.mkv: $(OUT)/ambient-drone.opus $(OUT)/ambient-drone.jsonl
	ambisynth-render-video $< $@

clean:
	rm -rf $(OUT)

.PHONY: all audio video clean
