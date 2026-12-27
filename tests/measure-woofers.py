#!/usr/bin/env python3
"""Measure what the woofer amps send to the woofers: sudo tests/measure-woofers.py

Plays 150 Hz on the left, then the right, then silence, at the current volume, and records
the TAS2770s' own voltage and current sense (codec pin 0x18 -> selector 0x24 -> ADC 0x07).
The method is from rg422's tools/vi_sense.py. Amp settings are not changed. The sense data
temporarily takes the microphone's place; the recording is deleted afterwards.
"""
import array, math, os, subprocess, sys, tempfile, time, wave

RATE, FREQ, SEG = 48000, 150, 3
LIB = "/usr/local/lib/xps-woofers"
SINK = "alsa_output.pci-0000_00_1f.3.analog-stereo"
PARTS = ("left", "right", "silence")  # any other name plays on both sides
SKIP = 1.0  # seconds to ignore at the start of each part
ARECORD = ["arecord", "-q", "-D", "hw:0,0", "-t", "raw", "-f", "S32_LE", "-c", "2", "-r", str(RATE)]


def make_tone(path):
    a = array.array("h")
    for part in PARTS:
        for i in range(SEG * RATE):
            v = int(0.25 * 32767 * math.sin(2 * math.pi * FREQ * i / RATE))
            a.extend((v if part not in ("right", "silence") else 0,
                      v if part not in ("left", "silence") else 0))
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(a.tobytes())


def level(x):
    """dBFS of the FREQ component of x."""
    n = len(x)
    s = c = 0.0
    for i, v in enumerate(x):
        p = 2 * math.pi * FREQ * i / RATE
        s += v * math.sin(p); c += v * math.cos(p)
    return 20 * math.log10(2 * math.hypot(s, c) / n / 32768 + 1e-9)


def split(raw):
    """Each 32-bit word is two 16-bit sense values; left word = amp 0x41, right = 0x42."""
    h = array.array("h"); h.frombytes(raw[:len(raw) // 8 * 8])
    return {"left amp A": h[1::4], "left amp B": h[0::4],
            "right amp A": h[3::4], "right amp B": h[2::4]}


def report(raw, start):
    ch = split(raw)
    print("%-26s" % "150 Hz level" + "".join("%14s" % k for k in ch))
    for k, part in enumerate(PARTS):
        a = int((start + k * SEG + SKIP) * RATE)
        vals = [level(v[a:a + RATE]) if len(v) >= a + RATE else float("nan") for v in ch.values()]
        print("%-26s" % part + "".join("%11.1f dB" % v for v in vals))


def main(prepare=None, on_part=None):
    """prepare(codec) returns extra (nid, verb, value) to restore; on_part(codec, k) runs as part k starts."""
    uid, user = os.environ.get("SUDO_UID"), os.environ.get("SUDO_USER")
    if os.geteuid() or not user:
        sys.exit("run with sudo from your own account")
    sys.path.insert(0, LIB)
    from hda import Codec
    tmp = tempfile.mkdtemp()
    os.chmod(tmp, 0o755)
    tone, recf = os.path.join(tmp, "tone.wav"), os.path.join(tmp, "sense.raw")
    make_tone(tone)
    c = Codec(use_helper=False)
    rec = player = None
    restore = []
    try:
        # the sound card is busy for a few seconds after waking, or while an app uses the mic
        for _ in range(15):
            rec = subprocess.Popen(ARECORD + [recf], stderr=subprocess.DEVNULL)
            for _ in range(20):
                time.sleep(0.05)
                if rec.poll() is not None or (os.path.exists(recf) and os.path.getsize(recf)):
                    break
            if rec.poll() is None and os.path.exists(recf) and os.path.getsize(recf):
                break
            if rec.poll() is None:
                rec.terminate(); rec.wait()
            time.sleep(1)
        else:
            sys.exit("the microphone input stayed busy: close apps that use it and retry")
        stream = c.verb(0x08, 0xF06, 0) & 0xFF
        if not stream:
            sys.exit("the microphone is not on ADC 0x08, cannot measure")
        fmt = c.verb(0x08, 0xA00, 0) & 0xFFFF
        amp = [c.verb(0x07, 0xB00 | s, 0) & 0xFF for s in (0x20, 0x00)]  # left, right
        restore = [(0x08, 0x706, stream), (0x07, 0x360, amp[0]), (0x07, 0x350, amp[1]),
                   (0x07, 0x706, 0), (0x24, 0x701, c.verb(0x24, 0xF01, 0) & 0xFF),
                   (0x18, 0x707, c.verb(0x18, 0xF07, 0) & 0xFF)]
        if prepare:
            restore += prepare(c)
        c.verb(0x08, 0x706, 0)
        c.verb(0x07, 0x200 | (fmt >> 8), fmt & 0xFF)
        c.verb(0x07, 0x370, 0x17)  # unmute, 0 dB
        c.verb(0x24, 0x701, 2)     # -> pin 0x18
        c.verb(0x18, 0x707, 0x20)  # input
        c.verb(0x07, 0x706, stream)
        t_mark, f_mark = time.time(), os.path.getsize(recf)
        player = subprocess.Popen(["runuser", "-u", user, "--", "env", "XDG_RUNTIME_DIR=/run/user/" + uid,
                                   "pw-play", "--target", SINK, tone])
        for _ in range(100):
            if c.verb(0x02, 0xF06, 0) & 0xFF:
                break
            time.sleep(0.02)
        t0 = time.time()
        start = f_mark / (8 * RATE) + t0 - t_mark
        for k in range(len(PARTS) if on_part else 0):
            time.sleep(max(0, t0 + k * SEG - time.time()))
            on_part(c, k)
        player.wait(timeout=SEG * len(PARTS) + 5)
        time.sleep(1)
    finally:
        if player and player.poll() is None:
            player.terminate()
        for nid, verb, val in reversed(restore):
            c.verb(nid, verb, val)
        c.close()
        if rec:
            rec.terminate(); rec.wait()
        raw = open(recf, "rb").read() if os.path.exists(recf) else b""
        for f in (tone, recf):
            if os.path.exists(f):
                os.unlink(f)
        os.rmdir(tmp)
    vol = subprocess.run(["runuser", "-u", user, "--", "env", "XDG_RUNTIME_DIR=/run/user/" + uid,
                          "wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], capture_output=True, text=True)
    print(vol.stdout.strip())
    report(raw, start)
    print("A and B are voltage and current. A working woofer shows a level far above 'silence' in both.")


if __name__ == "__main__":
    main()
