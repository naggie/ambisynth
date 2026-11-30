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
