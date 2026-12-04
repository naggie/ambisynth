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
#   make audio    renders/ambient-drone.ogg and ambient-drone-dread.ogg,
#                 each with its .flac (for the video) and .jsonl state
#   make video    their 4K VP9 videos (Linux), .mkv, from those
#   make preview  1 min 720p H.264 previews, .mp4, cut from the videos at
#                 the minute of most dread (then fullest)
#   make          all three
#   make dread    renders/ambient-drone-dread.mkv, dread wandering on its own
#   make install  copies the renders to the NAS: audio to the music library,
#                 videos beside the YouTube ambient archive. Copies what is
#                 there, renders nothing; unchanged files are skipped
#   make clean    removes renders/
# HOURS sets the length (default 2), e.g. `make video HOURS=0.1`
HOURS ?= 2
OUT := renders

all: video preview

audio: $(OUT)/ambient-drone.ogg $(OUT)/ambient-drone-dread.ogg

video: $(OUT)/ambient-drone.mkv $(OUT)/ambient-drone-dread.mkv

preview: $(OUT)/ambient-drone-preview.mp4 $(OUT)/ambient-drone-dread-preview.mp4

dread: $(OUT)/ambient-drone-dread.mkv

# the piece is the .scd of the same name. Each render depends on its
# sources, else an edit leaves "Nothing to be done" while the render is stale
$(OUT)/%.ogg $(OUT)/%.flac $(OUT)/%.jsonl &: %.scd dronelib.scd
	mkdir -p $(OUT)
	ambisynth-render-audio $(OUT)/$*.ogg $(HOURS) $*

$(OUT)/%.mkv: $(OUT)/%.flac $(OUT)/%.jsonl $(wildcard visualiser/*)
	ambisynth-render-video $< $@

$(OUT)/%-preview.mp4: $(OUT)/%.mkv $(OUT)/%.jsonl preview-start.py
	ambisynth-render-preview $< $@

# /data is the NAS over sshfs; unmounted, there is no /data/shared
install:
	test -d /data/shared || { echo "make install: no /data/shared, NAS not mounted" >&2; exit 1; }
	cp -pv --update $(wildcard $(OUT)/*.ogg) /data/shared/music/ambient/
	cp -pv --update $(wildcard $(OUT)/*.mkv) /data/shared/youtube/music/ambient/

clean:
	rm -rf $(OUT)

# keep the audio and video: make would delete them as intermediates of the
# .mkv and the preview
.PRECIOUS: $(OUT)/%.ogg $(OUT)/%.flac $(OUT)/%.jsonl $(OUT)/%.mkv

.PHONY: all audio video preview dread install clean
