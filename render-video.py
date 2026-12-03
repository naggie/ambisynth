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
# The video half of ambisynth-render-video (see ambisynth.nix), which runs
# this inside a headless weston so Chromium gets the GPU: serves the
# visualiser, steps it through the state ambisynth-render-audio recorded
# (one JSON line per frame), and has the page POST the 10-bit HDR VP9 it
# encodes, as IVF frames, to pipe into ffmpeg, which muxes in the audio and
# tags the video PQ/BT.2020 without re-encoding either. The VP9 bitstream has
# no field for the transfer function, so the tags go in the container, which
# YouTube reads. No ST 2086 mastering metadata or MaxCLL: without them
# YouTube assumes a 1000 nit BT.2020 display (Sony BVM-X300), the peak the
# page grades to.
# Usage: render-video.py <site dir> <state.jsonl> <audio.flac> <out.mkv> <chromium>
import http.server
import json
import subprocess
import sys
import threading
import time

from playwright.sync_api import sync_playwright

FPS = 30
WIDTH = 3840
HEIGHT = 2160
# VP9 quantizer for every frame, 0-63, lower is better (see renderInit).
# On 10 s of full-dread lava: 30 ran to 252 Mbps, 45 to 86, 50 to 66, 55 to
# 51; 15 made batches too big for Chromium ("Cannot create a string longer
# than 0x1fffffe8 characters")
QUANTIZER = 50
BATCH = FPS * 2

site, state_path, audio, out, chromium = sys.argv[1:]

with open(state_path) as f:
    rows = [json.loads(line) for line in f]
for row in rows:
    del row["t"]

ffmpeg = subprocess.Popen(
    [
        "ffmpeg",
        "-hide_banner",
        "-loglevel",
        "error",
        "-y",
        "-f",
        "ivf",
        "-i",
        "-",
        "-i",
        audio,
        "-map",
        "0:v",
        "-map",
        "1:a",
        "-c",
        "copy",
        "-color_primaries",
        "bt2020",
        "-color_trc",
        "smpte2084",
        "-colorspace",
        "bt2020nc",
        "-color_range",
        "tv",
        "-shortest",
        out,
    ],
    stdin=subprocess.PIPE,
)


def ivf_header(frames):
    # IVF: a 32 byte file header, then each frame as size, timestamp, bytes
    return (
        b"DKIF"
        + (0).to_bytes(2, "little")
        + (32).to_bytes(2, "little")
        + b"VP90"
        + WIDTH.to_bytes(2, "little")
        + HEIGHT.to_bytes(2, "little")
        + FPS.to_bytes(4, "little")
        + (1).to_bytes(4, "little")
        + frames.to_bytes(4, "little")
        + bytes(4)
    )


class Handler(http.server.SimpleHTTPRequestHandler):
    # a socket read that stalls fails the request, and so the batch
    timeout = 60

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=site, **kwargs)

    def log_message(self, *args):
        pass

    # the page POSTs each batch's encoded frames here, already IVF frames
    def do_POST(self):
        ffmpeg.stdin.write(self.rfile.read(int(self.headers["Content-Length"])))
        self.send_response(204)
        self.end_headers()


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()

with sync_playwright() as p:
    browser = p.chromium.launch(
        executable_path=chromium,
        headless=False,
        args=[
            "--no-sandbox",
            "--ozone-platform=wayland",
            f"--window-size={WIDTH},{HEIGHT}",
        ],
    )
    page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT}, device_scale_factor=1)
    # a hang fails the render instead of stalling it for ever. evaluate takes
    # no timeout of its own, so a batch races one in the page
    page.set_default_timeout(120_000)
    page.on("pageerror", lambda e: print(f"page error: {e}", file=sys.stderr))
    page.goto(f"http://127.0.0.1:{server.server_port}/?render")
    page.wait_for_function("typeof window.renderInit === 'function'")
    size = page.evaluate("c => renderInit(c)", {"fps": FPS, "quantizer": QUANTIZER})
    ffmpeg.stdin.write(ivf_header(len(rows)))
    print(f"rendering {len(rows)} frames at {size}, {FPS} fps", file=sys.stderr)

    started = time.monotonic()
    for first in range(0, len(rows), BATCH):
        batch = rows[first : first + BATCH]
        page.evaluate(
            "r => Promise.race([renderBatch(r), new Promise((_, no) =>"
            " setTimeout(() => no(new Error('batch of frames took over 10 min')), 600000))])",
            batch,
        )
        done = first + len(batch)
        rate = done / (time.monotonic() - started)
        eta = (len(rows) - done) / rate
        print(
            f"\r{done}/{len(rows)} frames, {rate:.1f} fps, {eta / 3600:.1f} h left ",
            end="",
            file=sys.stderr,
        )
    page.evaluate("renderEnd()")
    print(file=sys.stderr)
    browser.close()

ffmpeg.stdin.close()
# the encoder is fed as fast as it encodes, so little is left once the input
# ends
try:
    code = ffmpeg.wait(timeout=600)
except subprocess.TimeoutExpired:
    ffmpeg.kill()
    sys.exit("render-video: ffmpeg did not finish within 10 min of the last frame")
sys.exit(code)
