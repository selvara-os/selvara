#!/usr/bin/env python3
"""A 30 second stereo WAV (a slowly pulsing 440 Hz tone) for the music player
of tests/perf/stress-4gb; the VM has no internet and no music. Usage: music.py OUT"""
import math
import struct
import sys
import wave

rate = 44100
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(rate)
    frames = bytearray()
    for i in range(rate * 30):
        v = int(8000 * math.sin(2 * math.pi * 440 * i / rate) * (0.6 + 0.4 * math.sin(2 * math.pi * 0.5 * i / rate)))
        frames += struct.pack("<hh", v, v)
    w.writeframes(bytes(frames))
