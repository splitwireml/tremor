#!/usr/bin/env python3
"""
Synthesizes a 30.00-second minimalist startup explainer soundtrack for Tremor
with warm dark-ambient synth chords, a restrained 112 BPM pulse, and beat-synced
micro-SFX aligned to the storyboard transitions.
"""

import math
import os
import random
import struct
import wave

SAMPLE_RATE = 48000
DURATION = 30.0
NUM_SAMPLES = int(SAMPLE_RATE * DURATION)
BPM = 112.0
BEAT_SEC = 60.0 / BPM


def clamp(v: float, lo: float = -1.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge1 <= edge0:
        return 1.0 if x >= edge1 else 0.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def midi_to_hz(midi: float) -> float:
    return 440.0 * (2.0 ** ((midi - 69.0) / 12.0))


def add_pad_chord(buf_l, buf_r, start_s: float, end_s: float, midis, gain: float = 0.055):
    fade_in = 0.75
    fade_out = 1.05
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int(end_s * SAMPLE_RATE))
    freqs = [midi_to_hz(m) for m in midis]
    for i in range(i0, i1):
        t = i / SAMPLE_RATE
        env = smoothstep(start_s, start_s + fade_in, t) * (1.0 - smoothstep(end_s - fade_out, end_s, t))
        # Subtle breathing LFO
        lfo = 0.86 + 0.14 * math.sin(2.0 * math.pi * 0.22 * t)
        val_l = 0.0
        val_r = 0.0
        for idx, f in enumerate(freqs):
            detune = 1.0 + (idx - (len(freqs) - 1) / 2.0) * 0.0018
            p1 = 2.0 * math.pi * f * detune * t
            p2 = 2.0 * math.pi * f * (2.0 - detune) * t
            voice = (
                0.68 * math.sin(p1)
                + 0.22 * math.sin(2.0 * p1 + 0.4)
                + 0.10 * math.sin(3.0 * p1)
            )
            voice_r = (
                0.68 * math.sin(p2 + 0.25)
                + 0.22 * math.sin(2.0 * p2 + 0.7)
                + 0.10 * math.sin(3.0 * p2 + 0.3)
            )
            pan = 0.35 + 0.30 * (idx / max(1, len(freqs) - 1))
            val_l += voice * (1.0 - pan * 0.35)
            val_r += voice_r * (0.65 + pan * 0.35)
        scale = (gain / len(freqs)) * env * lfo
        buf_l[i] += val_l * scale
        buf_r[i] += val_r * scale


def add_bass_note(buf_l, buf_r, start_s: float, end_s: float, midi: float, gain: float = 0.12):
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int(end_s * SAMPLE_RATE))
    f = midi_to_hz(midi)
    for i in range(i0, i1):
        t = i / SAMPLE_RATE
        env = smoothstep(start_s, start_s + 0.25, t) * (1.0 - smoothstep(end_s - 0.45, end_s, t))
        v = 0.82 * math.sin(2.0 * math.pi * f * t) + 0.18 * math.sin(4.0 * math.pi * f * t)
        s = v * env * gain
        buf_l[i] += s
        buf_r[i] += s


def add_pluck(buf_l, buf_r, start_s: float, midi: float, dur: float = 0.9, gain: float = 0.08, pan: float = 0.5):
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int((start_s + dur) * SAMPLE_RATE))
    f = midi_to_hz(midi)
    for i in range(i0, i1):
        dt = i / SAMPLE_RATE - start_s
        if dt < 0:
            continue
        attack = min(1.0, dt / 0.008)
        decay = math.exp(-dt * 4.8)
        harmonic_decay = math.exp(-dt * 12.0)
        sig = (
            0.78 * math.sin(2.0 * math.pi * f * dt)
            + 0.22 * math.sin(4.0 * math.pi * f * dt) * harmonic_decay
        ) * attack * decay * gain
        buf_l[i] += sig * (1.0 - 0.4 * pan)
        buf_r[i] += sig * (0.6 + 0.4 * pan)


def add_soft_kick(buf_l, buf_r, start_s: float, gain: float = 0.13):
    dur = 0.19
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int((start_s + dur) * SAMPLE_RATE))
    phase = 0.0
    for i in range(i0, i1):
        dt = i / SAMPLE_RATE - start_s
        if dt < 0:
            continue
        freq = 48.0 + 78.0 * math.exp(-dt * 28.0)
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        env = min(1.0, dt / 0.004) * math.exp(-dt * 18.0)
        sig = math.sin(phase) * env * gain
        buf_l[i] += sig
        buf_r[i] += sig


def add_shaker_tick(buf_l, buf_r, start_s: float, gain: float = 0.022, pan: float = 0.55):
    dur = 0.045
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int((start_s + dur) * SAMPLE_RATE))
    rng = random.Random(int(start_s * 1000))
    prev = 0.0
    for i in range(i0, i1):
        dt = i / SAMPLE_RATE - start_s
        if dt < 0:
            continue
        n = rng.uniform(-1.0, 1.0)
        hp = n - prev * 0.75
        prev = n
        env = min(1.0, dt / 0.002) * math.exp(-dt * 75.0)
        sig = hp * env * gain
        buf_l[i] += sig * (1.15 - 0.5 * pan)
        buf_r[i] += sig * (0.65 + 0.5 * pan)


def add_whoosh(buf_l, buf_r, start_s: float, dur: float = 0.38, gain: float = 0.05, sweep_up: bool = True):
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int((start_s + dur) * SAMPLE_RATE))
    rng = random.Random(int(start_s * 10000) + 17)
    lp = 0.0
    for i in range(i0, i1):
        dt = i / SAMPLE_RATE - start_s
        if dt < 0:
            continue
        u = dt / dur
        env = math.sin(math.pi * u) ** 1.6
        cutoff = (0.04 + 0.25 * u) if sweep_up else (0.28 - 0.22 * u)
        n = rng.uniform(-1.0, 1.0)
        lp = lp + cutoff * (n - lp)
        sig = lp * env * gain
        pan = 0.35 + 0.3 * u
        buf_l[i] += sig * (1.1 - 0.4 * pan)
        buf_r[i] += sig * (0.7 + 0.4 * pan)


def add_sonar_ping(buf_l, buf_r, start_s: float, freq: float = 987.77, gain: float = 0.11):
    dur = 1.25
    i0 = max(0, int(start_s * SAMPLE_RATE))
    i1 = min(NUM_SAMPLES, int((start_s + dur) * SAMPLE_RATE))
    for i in range(i0, i1):
        dt = i / SAMPLE_RATE - start_s
        if dt < 0:
            continue
        env = min(1.0, dt / 0.006) * math.exp(-dt * 3.4)
        sig = (
            0.75 * math.sin(2.0 * math.pi * freq * dt)
            + 0.25 * math.sin(2.0 * math.pi * freq * 2.0 * dt) * math.exp(-dt * 6.0)
        ) * env * gain
        buf_l[i] += sig * 0.92
        buf_r[i] += sig * 1.05


def add_hud_chime(buf_l, buf_r, start_s: float, gain: float = 0.10):
    # Clean two-tone macOS-inspired calm alert chime
    add_sonar_ping(buf_l, buf_r, start_s, freq=783.99, gain=gain * 0.85)
    add_sonar_ping(buf_l, buf_r, start_s + 0.11, freq=1046.50, gain=gain)


def main():
    out_path = os.path.join(os.path.dirname(__file__), "..", "build", "soundtrack.wav")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)

    buf_l = [0.0] * NUM_SAMPLES
    buf_r = [0.0] * NUM_SAMPLES

    # Warm dark-ambient chord progression matching each beat
    # Beat 1-2 (0.0-8.0s): Dm9 (D3, F3, A3, C4, E4)
    add_pad_chord(buf_l, buf_r, 0.0, 8.6, [50, 53, 57, 60, 64], gain=0.14)
    add_bass_note(buf_l, buf_r, 0.2, 8.2, 38, gain=0.11)

    # Beat 3 (8.0-14.0s): Bbmaj7 tension (Bb2, D3, F3, A3, C4)
    add_pad_chord(buf_l, buf_r, 7.8, 14.5, [46, 50, 53, 57, 60], gain=0.15)
    add_bass_note(buf_l, buf_r, 8.0, 14.0, 34, gain=0.12)

    # Beat 4 (14.0-18.5s): Fmaj7 lift (F3, A3, C4, E4, G4)
    add_pad_chord(buf_l, buf_r, 13.8, 19.0, [53, 57, 60, 64, 67], gain=0.145)
    add_bass_note(buf_l, buf_r, 14.0, 18.5, 41, gain=0.11)

    # Beat 5-6 (18.5-27.2s): Cmaj9 bright clarity (C3, E3, G3, B3, D4)
    add_pad_chord(buf_l, buf_r, 18.3, 27.6, [48, 52, 55, 59, 62], gain=0.145)
    add_bass_note(buf_l, buf_r, 18.5, 27.2, 36, gain=0.11)

    # Beat 7 (27.2-30.0s): Dsus2 / Dadd9 clean resolve (D3, A3, E4, F#4)
    add_pad_chord(buf_l, buf_r, 27.0, 30.0, [50, 57, 64, 66], gain=0.13)
    add_bass_note(buf_l, buf_r, 27.2, 29.8, 38, gain=0.10)

    # Restrained 112 BPM pulse (from 3.5s through 27.0s)
    beat_t = 3.5
    beat_idx = 0
    arp_notes = [69, 72, 76, 74, 72, 69, 67, 72]
    while beat_t < 27.0:
        # Soft sub-pulse on quarter beats
        kick_gain = 0.105 if (8.0 <= beat_t < 24.5) else 0.075
        add_soft_kick(buf_l, buf_r, beat_t, gain=kick_gain)
        # Subtle off-beat shaker
        if beat_t + BEAT_SEC * 0.5 < 27.0:
            add_shaker_tick(buf_l, buf_r, beat_t + BEAT_SEC * 0.5, gain=0.020, pan=0.35 if beat_idx % 2 == 0 else 0.65)
        # Delicate arpeggiated harmonic pluck every 2 beats
        if beat_idx % 2 == 0 and beat_t >= 4.0 and beat_t < 26.8:
            note = arp_notes[(beat_idx // 2) % len(arp_notes)]
            pan = 0.30 if (beat_idx % 4 == 0) else 0.70
            add_pluck(buf_l, buf_r, beat_t, note, dur=0.85, gain=0.042, pan=pan)
        beat_t += BEAT_SEC
        beat_idx += 1

    # Storyboard-synced micro-SFX
    add_sonar_ping(buf_l, buf_r, 0.65, freq=880.0, gain=0.11)      # Hero wave spike
    add_whoosh(buf_l, buf_r, 3.45, dur=0.36, gain=0.055)           # Menu bar & popover reveal
    add_pluck(buf_l, buf_r, 3.60, 74, dur=0.7, gain=0.06, pan=0.6)
    add_whoosh(buf_l, buf_r, 8.25, dur=0.40, gain=0.045)           # Tunnel tremor begins
    add_hud_chime(buf_l, buf_r, 10.35, gain=0.095)                 # Real HUD banner slides in
    add_whoosh(buf_l, buf_r, 14.00, dur=0.34, gain=0.055)          # Speed & data beat
    add_pluck(buf_l, buf_r, 14.20, 79, dur=0.8, gain=0.06, pan=0.4)
    add_whoosh(buf_l, buf_r, 18.45, dur=0.42, gain=0.06)           # Heat Map Rooms beat
    add_sonar_ping(buf_l, buf_r, 18.65, freq=659.25, gain=0.075)
    add_pluck(buf_l, buf_r, 21.45, 76, dur=0.9, gain=0.065, pan=0.65)  # Floor map parallax
    add_whoosh(buf_l, buf_r, 24.45, dur=0.32, gain=0.045)          # Craftsmanship strip
    add_sonar_ping(buf_l, buf_r, 27.30, freq=880.0, gain=0.085)    # Outro resolve
    add_sonar_ping(buf_l, buf_r, 27.42, freq=1318.51, gain=0.055)

    # Master fade-in (0.12s), smooth fade-out (28.5s -> 30.0s), soft limiter
    fade_in_n = int(0.12 * SAMPLE_RATE)
    fade_out_start = int(28.5 * SAMPLE_RATE)
    pcm = bytearray()
    for i in range(NUM_SAMPLES):
        env = 1.0
        if i < fade_in_n:
            env *= i / fade_in_n
        if i >= fade_out_start:
            u = (i - fade_out_start) / max(1, NUM_SAMPLES - fade_out_start)
            env *= max(0.0, (1.0 - u) ** 1.8)

        l = math.tanh(buf_l[i] * env * 1.15) * 0.92
        r = math.tanh(buf_r[i] * env * 1.15) * 0.92
        pcm += struct.pack("<hh", int(clamp(l) * 32767), int(clamp(r) * 32767))

    with wave.open(out_path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm)

    print(f"Generated {out_path} ({DURATION:.2f}s, {SAMPLE_RATE}Hz stereo)")


if __name__ == "__main__":
    main()
