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
# (one JSON line per frame), and pipes the AV1 the page encodes, as IVF, into
# ffmpeg, which muxes in the audio without re-encoding either.
# Usage: render-video.py <site dir> <state.jsonl> <audio.opus> <out.mkv> <chromium>
import base64
import functools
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
# YouTube's guide for 4K30 uploads is 35-45 Mbps (H.264); AV1 needs less
BITRATE = 30_000_000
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
        + b"AV01"
        + WIDTH.to_bytes(2, "little")
        + HEIGHT.to_bytes(2, "little")
        + FPS.to_bytes(4, "little")
        + (1).to_bytes(4, "little")
        + frames.to_bytes(4, "little")
        + bytes(4)
    )


written = 0


def write(chunks):
    global written
    for _key, data in chunks:
        b = base64.b64decode(data)
        ffmpeg.stdin.write(len(b).to_bytes(4, "little") + written.to_bytes(8, "little") + b)
        written += 1


handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=site)
handler.log_message = lambda *args: None
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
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
    size = page.evaluate("c => renderInit(c)", {"fps": FPS, "bitrate": BITRATE})
    ffmpeg.stdin.write(ivf_header(len(rows)))
    print(f"rendering {len(rows)} frames at {size}, {FPS} fps", file=sys.stderr)

    started = time.monotonic()
    for first in range(0, len(rows), BATCH):
        batch = rows[first : first + BATCH]
        write(
            page.evaluate(
                "r => Promise.race([renderBatch(r), new Promise((_, no) =>"
                " setTimeout(() => no(new Error('batch of frames took over 10 min')), 600000))])",
                batch,
            )
        )
        done = first + len(batch)
        rate = done / (time.monotonic() - started)
        eta = (len(rows) - done) / rate
        print(
            f"\r{done}/{len(rows)} frames, {rate:.1f} fps, {eta / 3600:.1f} h left ",
            end="",
            file=sys.stderr,
        )
    write(page.evaluate("renderEnd()"))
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
