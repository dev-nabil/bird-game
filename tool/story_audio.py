#!/usr/bin/env python3
"""Generates the story music and call cues for Skyglide (তিনটি ডাক).

Standard library only. Output matches the other game sounds:
22050 Hz, mono, 16-bit PCM in android/app/src/main/res/raw/.

The motif is the chicks' call: two notes, a pause, then the late third.
Every theme states it differently. After the loss the third note never
comes; in the reunion it arrives after a silence timed to the film.

Run from the skyglide folder:  python3 tool/story_audio.py
"""

import math
import os
import random
import struct
import sys
import wave

RATE = 22050
RAW = os.path.join(os.path.dirname(__file__), '..', 'android', 'app', 'src',
                   'main', 'res', 'raw')

NOTE = {}
for octave in range(1, 8):
    for i, name in enumerate(
            ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'Bb', 'B']):
        NOTE[f'{name}{octave}'] = 440 * 2 ** ((octave - 4) + (i - 9) / 12)


class Track:
    def __init__(self, seconds):
        self.buf = [0.0] * int(seconds * RATE)

    def add(self, start, samples):
        i0 = int(start * RATE)
        buf = self.buf
        for i, v in enumerate(samples):
            j = i0 + i
            if 0 <= j < len(buf):
                buf[j] += v

    # Plucked music-box tine: slightly inharmonic, quick attack, long decay.
    def box(self, start, note, amp=.22, decay=1.1):
        f = NOTE[note]
        n = int(decay * 3.2 * RATE)
        partials = ((1, 1, 1), (2.0, .32, .55), (3.01, .11, .35),
                    (5.43, .05, .22))
        out = []
        for i in range(n):
            t = i / RATE
            attack = min(1, t / .004)
            v = 0.0
            for ratio, a, k in partials:
                v += a * math.sin(2 * math.pi * f * ratio * t) * math.exp(
                    -t / (decay * k))
            out.append(amp * attack * v)
        self.add(start, out)

    # Struck bell for the reunion's third call.
    def bell(self, start, note, amp=.26, decay=3.2):
        f = NOTE[note]
        n = int(decay * 2.6 * RATE)
        partials = ((1, 1, 1), (2.76, .42, .45), (5.40, .20, .25),
                    (8.93, .08, .14), (.5, .25, 1.4))
        out = []
        for i in range(n):
            t = i / RATE
            attack = min(1, t / .006)
            v = 0.0
            for ratio, a, k in partials:
                v += a * math.sin(2 * math.pi * f * ratio * t) * math.exp(
                    -t / (decay * k))
            out.append(amp * attack * v)
        self.add(start, out)

    # Bansuri-like flute: soft attack, delayed vibrato and a little breath.
    def flute(self, start, note, length, amp=.2, rng=random.Random(7)):
        f = NOTE[note]
        release = .22
        n = int((length + release) * RATE)
        phase = 0.0
        noise = 0.0
        out = []
        for i in range(n):
            t = i / RATE
            attack = min(1, t / .09)
            env = attack * (1 if t < length else max(0, 1 - (t - length) /
                                                       release))
            vib = 1 + .0045 * min(1, max(0, (t - .28) / .4)) * math.sin(
                2 * math.pi * 5.1 * t)
            phase += 2 * math.pi * f * vib / RATE
            noise += (rng.uniform(-1, 1) - noise) * .18
            breath = noise * (.05 + .16 * math.exp(-t / .07))
            v = math.sin(phase) + .22 * math.sin(2 * phase) + .07 * math.sin(
                3 * phase)
            out.append(amp * env * (v + breath))
        self.add(start, out)

    # Warm sustained chord: detuned sines with slow swell and release.
    def pad(self, start, notes, length, amp=.06, swell=1.2, release=1.4):
        n = int((length + release) * RATE)
        voices = []
        for note in notes:
            for detune in (-.0028, .0031):
                voices.append(NOTE[note] * (1 + detune))
        out = []
        for i in range(n):
            t = i / RATE
            if t < swell:
                env = math.sin(.5 * math.pi * t / swell)**2
            elif t < length:
                env = 1
            else:
                env = max(0, 1 - (t - length) / release)**2
            v = 0.0
            for k, f in enumerate(voices):
                v += math.sin(2 * math.pi * f * t + k)
            out.append(amp * env * v / len(voices) * 2)
        self.add(start, out)

    def gate(self, a, b, fade=.08):
        """Silences [a, b] with short fades: the pause before the late call."""
        for i in range(int((a - fade) * RATE), int((b + fade) * RATE)):
            if not 0 <= i < len(self.buf):
                continue
            t = i / RATE
            g = 0 if a <= t <= b else (a - t) / fade if t < a else (t -
                                                                     b) / fade
            self.buf[i] *= max(0, min(1, g))

    def reverb(self, wet=.28, feedback=.78):
        dry = self.buf
        combs = (778, 808, 745, 711)
        acc = [0.0] * len(dry)
        for d in combs:
            line = [0.0] * d
            low = 0.0
            for i, x in enumerate(dry):
                y = line[i % d]
                low = y * .72 + low * .28
                line[i % d] = x + low * feedback
                acc[i] += y
        for d in (278, 112):
            line = [0.0] * d
            for i, x in enumerate(acc):
                y = line[i % d]
                line[i % d] = x + y * .5
                acc[i] = y - x * .5
        self.buf = [x + wet * a / len(combs) for x, a in zip(dry, acc)]

    def finish(self, peak, tail=.35):
        buf = self.buf
        top = max(1e-9, max(abs(v) for v in buf))
        k = peak / top
        n = len(buf)
        fade = int(tail * RATE)
        out = []
        for i, v in enumerate(buf):
            g = k
            if i < 64:
                g *= i / 64
            if i > n - fade:
                g *= (n - i) / fade
            out.append(max(-1, min(1, v * g)))
        return out


def save(name, samples):
    path = os.path.join(RAW, f'{name}.wav')
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(
            struct.pack('<h', int(round(v * 32767))) for v in samples))
    print(f'{name}.wav  {len(samples) / RATE:5.2f}s')


def load(name):
    with wave.open(os.path.join(RAW, f'{name}.wav')) as w:
        assert w.getframerate() == RATE and w.getnchannels() == 1
        data = w.readframes(w.getnframes())
    return [v / 32768 for v in struct.unpack(f'<{len(data) // 2}h', data)]


def clip(samples, a, b, fade=.012):
    part = samples[int(a * RATE):int(b * RATE)]
    f = int(fade * RATE)
    n = len(part)
    return [
        v * min(1, i / f, (n - 1 - i) / f) if f else v
        for i, v in enumerate(part)
    ]


def resample(samples, speed):
    out = []
    pos = 0.0
    while pos < len(samples) - 1:
        i = int(pos)
        u = pos - i
        out.append(samples[i] * (1 - u) + samples[i + 1] * u)
        pos += speed
    return out


def theme_dawn():
    s = Track(8.2)
    s.pad(0, ['D4', 'F#4', 'A4'], 3.8, amp=.05)
    s.pad(3.9, ['G3', 'B3', 'D4'], 2.0, amp=.05)
    s.pad(5.9, ['A3', 'D4', 'E4'], 1.6, amp=.045, release=1.0)
    for t, n in [(.4, 'D4'), (2.4, 'A3'), (4.4, 'G3'), (6.4, 'A3')]:
        s.box(t, n, amp=.12, decay=1.4)
    melody = [(.4, 'F#5'), (.8, 'F#5'), (1.6, 'A5'), (2.4, 'A5'),
              (2.8, 'F#5'), (3.2, 'E5'), (3.6, 'D5'), (4.4, 'G5'),
              (4.8, 'G5'), (5.6, 'B5'), (6.4, 'A5')]
    for t, n in melody:
        s.box(t, n)
    s.box(7.0, 'E5', amp=.16, decay=1.5)  # left hanging, never resolved
    s.reverb(wet=.3)
    return s.finish(.34, tail=.9)


def theme_loss():
    s = Track(11.2)
    s.pad(0, ['D3', 'A3'], 10.0, amp=.045, swell=1.8, release=1.2)
    s.pad(.2, ['D3', 'F3', 'A3'], 4.6, amp=.035, swell=1.6)
    s.pad(4.9, ['Bb2', 'D3', 'F3'], 2.4, amp=.035)
    s.pad(7.4, ['D3', 'F3', 'A3'], 2.6, amp=.035, release=1.2)
    # Two calls ... and the third never comes. The line falls instead.
    s.flute(.8, 'A4', .85, amp=.19)
    s.flute(2.0, 'A4', .85, amp=.17)
    s.flute(4.6, 'G4', .7, amp=.15)
    s.flute(5.4, 'F4', .7, amp=.15)
    s.flute(6.2, 'E4', 1.1, amp=.15)
    s.flute(7.6, 'D4', 2.4, amp=.14)
    s.reverb(wet=.42, feedback=.82)
    return s.finish(.32, tail=1.4)


def theme_vow():
    s = Track(7.0)
    s.pad(0, ['D3', 'A3', 'D4'], 2.6, amp=.04, swell=1.4)
    s.pad(2.6, ['G3', 'B3', 'D4'], 1.4, amp=.05, swell=.6)
    s.pad(3.8, ['D3', 'F#3', 'A3', 'D4'], 2.2, amp=.06, swell=.5,
          release=.9)
    # The motif, finally whole, then rising.
    s.flute(.4, 'A4', .38, amp=.18)
    s.flute(.9, 'A4', .38, amp=.18)
    s.flute(1.8, 'D5', .95, amp=.2)
    s.flute(3.0, 'E5', .35, amp=.19)
    s.flute(3.4, 'F#5', .35, amp=.2)
    s.flute(3.8, 'A5', 2.0, amp=.21)
    for t, n in [(1.8, 'D6'), (3.8, 'A5'), (4.3, 'D6'), (4.8, 'F#6')]:
        s.box(t, n, amp=.08, decay=1.2)
    s.reverb(wet=.36)
    return s.finish(.34, tail=1.0)


def theme_reunion():
    s = Track(16.5)
    s.pad(0, ['D4', 'A4', 'E5'], 3.4, amp=.035, swell=1.5, release=1.0)
    for t, n in [(.6, 'A5'), (1.6, 'E5'), (2.6, 'F#5'), (3.2, 'D5')]:
        s.box(t, n, amp=.07, decay=1.0)
    # Two calls together, then a held breath.
    s.box(4.0, 'F#5', amp=.2)
    s.box(4.4, 'F#5', amp=.2)
    s.pad(4.0, ['D4', 'F#4', 'A4'], 2.0, amp=.035, swell=.6, release=.5)
    s.gate(7.0, 8.55)
    # The late third call.
    s.bell(8.65, 'A5', amp=.24)
    s.pad(9.4, ['D3', 'A3', 'D4', 'F#4'], 3.4, amp=.05, swell=1.4)
    s.pad(12.6, ['G3', 'B3', 'D4', 'G4'], 1.8, amp=.055, swell=.5)
    s.pad(14.4, ['D3', 'A3', 'D4', 'F#4', 'A4'], .9, amp=.06, swell=.4,
          release=1.4)
    tune = [(9.8, 'F#4', .35), (10.2, 'F#4', .35), (11.0, 'A4', .7),
            (11.8, 'A4', .35), (12.2, 'F#4', .35), (12.6, 'G4', .35),
            (13.0, 'B4', .35), (13.4, 'D5', .7), (14.4, 'D5', 1.2)]
    for t, n, length in tune:
        s.flute(t, n, length, amp=.17)
    for t, n in [(9.8, 'D6'), (11.0, 'A5'), (12.6, 'B5'), (13.4, 'F#6'),
                 (14.4, 'D6'), (14.8, 'A5'), (15.2, 'F#5')]:
        s.box(t, n, amp=.09, decay=1.2)
    s.reverb(wet=.34)
    s.gate(7.0, 8.55, fade=.05)  # keep the reverb tail out of the pause
    return s.finish(.34, tail=1.6)


def memory_chime():
    s = Track(2.7)
    s.pad(0, ['D4', 'A4'], 1.2, amp=.03, swell=.5, release=1.0)
    s.box(.05, 'D4', amp=.1, decay=1.2)
    s.box(.05, 'F#5')
    s.box(.4, 'F#5')
    s.box(1.0, 'A5', amp=.24, decay=1.3)
    s.reverb(wet=.34)
    return s.finish(.4, tail=.8)


def main():
    if not os.path.isdir(RAW):
        sys.exit(f'missing {RAW}')
    save('theme_dawn', theme_dawn())
    save('theme_loss', theme_loss())
    save('theme_vow', theme_vow())
    save('theme_reunion', theme_reunion())
    save('memory_chime', memory_chime())
    calls = load('nest_call')
    save('calls_two', clip(calls, 0, .85))
    save('call_last', clip(calls, .95, 1.47))
    save('parent_calls', resample(calls, .78))


if __name__ == '__main__':
    main()
