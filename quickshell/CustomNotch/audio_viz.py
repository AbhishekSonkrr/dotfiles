#!/usr/bin/env python3
"""Lightweight 12-band FFT audio visualizer reading from @DEFAULT_MONITOR@ via parec."""

import json
import math
import subprocess
import sys
import numpy as np

RATE = 22050
CHUNK = 882  # ~25 fps
BANDS = 12

def main() -> int:
    proc = subprocess.Popen(
        ["parec", "-d", "@DEFAULT_MONITOR@", f"--rate={RATE}", "--channels=1", "--format=s16le", "--latency-msec=35"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    if not proc.stdout:
        return 1

    window = np.hanning(CHUNK)
    freqs = np.fft.rfftfreq(CHUNK, 1.0 / RATE)
    edges = np.geomspace(55.0, 8500.0, BANDS + 1)
    masks = [(freqs >= edges[i]) & (freqs < edges[i + 1]) for i in range(BANDS)]
    prev = np.zeros(BANDS, dtype=np.float64)
    nbytes = CHUNK * 2

    try:
        while True:
            raw = proc.stdout.read(nbytes)
            if not raw or len(raw) < nbytes:
                break
            samples = np.frombuffer(raw, dtype=np.int16).astype(np.float64) / 32768.0
            spec = np.abs(np.fft.rfft(samples * window))

            vals = np.zeros(BANDS, dtype=np.float64)
            for i, m in enumerate(masks):
                if np.any(m):
                    mag = float(np.mean(spec[m]))
                    # Log compression for natural musical response
                    vals[i] = max(0.0, min(1.0, math.log1p(mag * 1.4) / 3.2))

            # Fast attack, smooth decay
            for i in range(BANDS):
                if vals[i] >= prev[i]:
                    prev[i] = 0.65 * vals[i] + 0.35 * prev[i]
                else:
                    prev[i] = 0.28 * vals[i] + 0.72 * prev[i]

            sys.stdout.write(json.dumps([round(float(x), 3) for x in prev]) + "\n")
            sys.stdout.flush()
    except (BrokenPipeError, KeyboardInterrupt):
        pass
    finally:
        proc.terminate()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
