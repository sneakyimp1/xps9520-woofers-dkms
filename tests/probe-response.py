#!/usr/bin/env python3
"""Does the codec treat the two DACs differently? sudo tests/probe-response.py

Plays quiet tones at several frequencies together (20 s) and measures what reaches the woofer
amps, first from DAC 0x02 (shared with the tweeters), then from DAC 0x03 at the same volume
setting. Each is measured at two signal levels, 12 dB apart, to show any level-dependent processing.
Everything is put back at the end. Unplug headphones first.
"""
import array, importlib.util, math, os, sys, wave

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "split", os.path.join(os.path.dirname(os.path.abspath(__file__)), "probe-split.py"))
split = importlib.util.module_from_spec(spec)
spec.loader.exec_module(split)
m = split.m

FREQS = (100, 150, 250, 400, 1000, 3000)
AMPL = 0.05  # each tone, loud part; the sum stays below 0.3 of full scale
m.PARTS = ("shared", "shared quiet", "own", "own quiet")


def make_tone(path):
    a = array.array("h")
    for part in m.PARTS:
        g = 32767 * AMPL * (10 ** (-12 / 20) if "quiet" in part else 1)
        one = [int(g * sum(math.sin(2 * math.pi * f * i / m.RATE + n) for n, f in enumerate(FREQS)))
               for i in range(m.RATE)]  # whole-number frequencies repeat every second
        for v in one:
            a.extend((v, v))
        a.extend(a[-2 * m.RATE:] * (m.SEG - 1))
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(m.RATE)
        w.writeframes(a.tobytes())


def report(raw, start):
    ch = m.split(raw)
    for side in ("left", "right"):
        x = ch[side + " amp A"]
        rows = []
        for k in range(len(m.PARTS)):
            a = int((start + k * m.SEG + m.SKIP) * m.RATE)
            seg = x[a:a + m.RATE]
            row = []
            for f in FREQS:
                m.FREQ = f
                row.append(m.level(seg) if len(seg) == m.RATE else float("nan"))
            rows.append(row)
        print("\n%-24s" % (side + " woofer, dB") + "".join("%8d Hz" % f for f in FREQS))
        for name, row in zip(m.PARTS, rows):
            print("%-24s" % name + "".join("%11.1f" % v for v in row))
        print("%-24s" % "own minus shared" + "".join("%+11.1f" % (o - s) for s, o in zip(rows[0], rows[2])))
        print("%-24s" % "same, quiet" + "".join("%+11.1f" % (o - s) for s, o in zip(rows[1], rows[3])))


def on_part(c, k):
    if k == 2:
        split.on_part(c, 1)  # woofers to DAC 0x03 at DAC 0x02's level


m.make_tone, m.report = make_tone, report
if __name__ == "__main__":
    m.main(split.prepare, on_part)
