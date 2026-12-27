#!/usr/bin/env python3
"""Measure the speakers with a phone or microphone: play sine sweeps, record them, show the response.

  tests/sweep-mic.py ab                       play sweeps with EasyEffects, PipeWire, EasyEffects again
  tests/sweep-mic.py play                     play sweeps through the current tuning only
  tests/sweep-mic.py split FILE NAME...       find the sweeps in a recording, 3 for each name
  tests/sweep-mic.py compare A B              difference between two of those names
Run as your own user. Don't move the phone or laptop, or change the volume, during a recording.
Results go to ~/.cache/xps15-sweeps. The response includes the room and the microphone; differences don't.
"""
import argparse, os, subprocess, sys, tempfile, time
import numpy as np

SR, SECS, F0, F1, LEVEL, REPEATS, GAP = 48000, 6, 60, 20000, 0.2, 3, 1.0
OUT = os.path.expanduser("~/.cache/xps15-sweeps")
SINK = "alsa_output.pci-0000_00_1f.3.analog-stereo"
BANDS = 1000 * 2.0 ** (np.arange(-11, 13) / 3)


def sweep():
    t = np.arange(SR * SECS) / SR
    k = np.log(F1 / F0)
    x = LEVEL * np.sin(2 * np.pi * F0 * SECS / k * (np.exp(t * k / SECS) - 1))
    n = SR // 20
    fade = 0.5 - 0.5 * np.cos(np.pi * np.arange(n) / n)
    x[:n] *= fade
    x[-n:] *= fade[::-1]
    return x


def bands(power, freqs):
    return np.array([power[(freqs >= c / 2 ** (1 / 6)) & (freqs < c * 2 ** (1 / 6))].mean() for c in BANDS])


def respond(sweeps, quiet, x):
    """Response (dB) in 1/3-octave bands for each sweep, and the noise measured the same way."""
    n = 2 ** int(np.ceil(np.log2(len(x) * 2 + SR * 2)))
    X = np.fft.rfft(x, n)
    inv = np.conj(X) / (np.abs(X) ** 2 + 1e-6 * np.max(np.abs(X)) ** 2)
    pre, post, f = SR // 100, SR // 5, np.fft.rfftfreq(SR, 1 / SR)

    def level(w):
        return 10 * np.log10(bands(np.abs(np.fft.rfft(w, SR)) ** 2, f) + 1e-20)
    out = []
    for seg in sweeps:
        h = np.fft.irfft(np.fft.rfft(seg, n) * inv, n)
        p = int(np.argmax(np.abs(h[:SR])))
        w = np.take(h, np.arange(p - pre, p + post), mode="wrap")
        w[-SR // 20:] *= np.linspace(1, 0, SR // 20)
        out.append(level(w))
    h = np.fft.irfft(np.fft.rfft(quiet[-len(x):], n) * inv, n)
    return np.array(out), level(h[:pre + post])


def show(name, resp, noise):
    np.savez(f"{OUT}/{name}.npz", resp=resp, noise=noise)
    m = resp.mean(0)
    ref = m[(BANDS > 400) & (BANDS < 2500)].mean()
    print(f"\n{name}\n{'Hz':>6} {'level':>7} {'repeat':>7} {'above noise':>12}")
    for hz, a, d, q in zip(BANDS, m, np.ptp(resp, axis=0), m - noise):
        print(f"{hz:6.0f} {a - ref:+7.1f} {d:7.1f} {q:12.0f}{'  too noisy' if q < 10 else ''}")


def play(x):
    default = subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True).stdout.strip()
    if default != SINK:
        sys.exit(f"the default output is {default}, not the built-in speakers")
    gap = np.zeros(int(SR * GAP))
    y = np.concatenate([gap] + [np.concatenate([x, gap]) for _ in range(REPEATS)])
    with tempfile.TemporaryDirectory() as d:
        np.repeat(y[:, None], 2, 1).astype("<f4").tofile(f"{d}/play.raw")
        subprocess.run(["pw-cat", "-p", "--raw", "--format", "f32", "--rate", str(SR), "--channels", "2",
                        f"{d}/play.raw"], check=True)


def ab():
    """EasyEffects, PipeWire, EasyEffects, while a phone records it all."""
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    x = sweep()
    print("1/3 EasyEffects", flush=True)
    play(x)
    try:
        subprocess.run([f"{here}/pipewire/install.sh"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print("2/3 PipeWire", flush=True)
        play(x)
    finally:
        subprocess.run([f"{here}/pipewire/uninstall.sh"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(6)
    print("3/3 EasyEffects again", flush=True)
    play(x)
    print("done: stop the recording")


def split(path, names):
    """Find the sweeps in one long recording and save them as NAMES, REPEATS sweeps each."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         stdout=subprocess.PIPE, check=True).stdout
    r = np.frombuffer(raw, "<f4").astype(float)
    if np.abs(r).max() > 0.98:
        print("warning: the recording may be clipped, move the phone back a little")
    x = sweep()
    n = 2 ** int(np.ceil(np.log2(len(r) + len(x))))
    X = np.fft.rfft(x, n)
    m = np.abs(np.fft.irfft(np.fft.rfft(r, n) * np.conj(X) / (np.abs(X) + 1e-3 * np.abs(X).max()), n)[:len(r)])
    found, left = [], m.copy()
    for _ in range(REPEATS * len(names)):
        k = int(np.argmax(left))
        found.append(k)
        left[max(0, k - SR * SECS // 2):k + SR * SECS // 2] = 0
    found.sort()
    if min(m[found]) < 0.2 * max(m[found]) or left.max() > 0.5 * min(m[found]):
        sys.exit(f"expected {REPEATS * len(names)} clear sweeps, found something else: record the whole test again")
    print("sweeps at", " ".join(f"{k / SR:.1f}s" for k in found))
    os.makedirs(OUT, exist_ok=True)
    lead = SR // 5
    quiet = r[:max(SR // 4, found[0] - lead)]
    for i, name in enumerate(names):
        parts = [np.pad(r[max(0, k - lead):k + len(x) + SR // 2], (0, SR)) for k in found[i * REPEATS:(i + 1) * REPEATS]]
        show(name, *respond(parts, quiet, x))


def compare(a, b):
    A, B = (np.load(f"{OUT}/{n}.npz") for n in (a, b))
    print(f"{'Hz':>6} {b + ' - ' + a:>20}   repeatability")
    for i, f in enumerate(BANDS):
        d = B["resp"][:, i].mean() - A["resp"][:, i].mean()
        s = max(np.ptp(A["resp"][:, i]), np.ptp(B["resp"][:, i]))
        bad = min(A["resp"][:, i].mean() - A["noise"][i], B["resp"][:, i].mean() - B["noise"][i]) < 10
        note = "too noisy" if bad else "DIFFERENT" if abs(d) > max(1.0, 2 * s) else ""
        print(f"{f:6.0f} {d:+17.1f} dB   {s:5.1f} dB   {note}")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    c = p.add_subparsers(dest="cmd", required=True)
    c.add_parser("ab")
    c.add_parser("play")
    q = c.add_parser("split")
    q.add_argument("file")
    q.add_argument("names", nargs="+")
    q = c.add_parser("compare")
    q.add_argument("a")
    q.add_argument("b")
    o = p.parse_args()
    if o.cmd == "ab":
        ab()
    elif o.cmd == "play":
        play(sweep())
    elif o.cmd == "split":
        split(o.file, o.names)
    else:
        compare(o.a, o.b)
