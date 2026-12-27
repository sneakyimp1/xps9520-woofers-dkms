#!/usr/bin/env python3
"""Can the woofers get a different signal from the tweeters? sudo tests/probe-split.py

Plays one steady 150 Hz tone (20 s) and, while it runs, moves only the woofers (pin 0x17) from
DAC 0x02, which they share with the tweeters, to DAC 0x03. Then it turns DAC 0x03 down, then off,
without touching DAC 0x02. If the woofer amps follow DAC 0x03, a crossover is possible.
Everything is put back at the end. Unplug headphones first: they normally use DAC 0x03.
"""
import importlib.util, os, sys

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "measure", os.path.join(os.path.dirname(os.path.abspath(__file__)), "measure-woofers.py"))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

m.PARTS = ("shared DAC (now)", "own DAC, same level", "own DAC, 12 dB lower", "own DAC, no signal")
m.SEG, m.SKIP = 5, 3.7  # the driver re-checks the amps every 3 s if the switch stops them
PIN, DAC_T, DAC_W = 0x17, 0x02, 0x03
STEPS_12DB = 16         # 0.75 dB each


def gain(c, nid):
    return [c.verb(nid, 0xB00 | s, 0) & 0x7F for s in (0xA0, 0x80)]  # output amp: left, right


def prepare(c):
    if c.verb(0x21, 0xF07, 0) & 0x40 and not c.verb(0x21, 0xB80, 0) & 0x80:
        sys.exit("headphones are in use: unplug them and retry")
    left, right = gain(c, DAC_W)
    return [(DAC_W, 0x3A0, left), (DAC_W, 0x390, right),
            (DAC_W, 0x706, c.verb(DAC_W, 0xF06, 0) & 0xFF),
            (PIN, 0x701, c.verb(PIN, 0xF01, 0) & 0xFF)]


def on_part(c, k):
    level = min(gain(c, DAC_T))
    stream = c.verb(DAC_T, 0xF06, 0) & 0xFF
    if k == 1:
        c.verb(DAC_W, 0x3B0, level)
        c.verb(DAC_W, 0x706, stream)
        c.verb(PIN, 0x701, 1)  # connection 1 = DAC 0x03
    elif k == 2:
        c.verb(DAC_W, 0x3B0, max(0, level - STEPS_12DB))
    elif k == 3:
        c.verb(DAC_W, 0x3B0, level)
        c.verb(DAC_W, 0x706, 0)


if __name__ == "__main__":
    m.main(prepare, on_part)
