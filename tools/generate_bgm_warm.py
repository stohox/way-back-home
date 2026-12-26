"""Generate warm, stereo, seamless-looping felt-piano BGM tracks for Way Back Home.

Produces:
  - assets/audio/music/bgm_homecoming_piano.wav  (Menu fallback, F Major)
  - assets/audio/music/bgm_2008.wav              (Summer childhood, G Major)
  - assets/audio/music/bgm_2026.wav              (Homecoming dusk, A minor / C Major)

All tracks use 24 kHz stereo 16-bit PCM (~3.5-4.5 MB each) with soft felt-hammer
envelopes, harmonic overtones, gentle stereo panning, warm pad beds, Schroeder-style
hall reverb, and exact-wrap seamless looping.
"""
from __future__ import annotations

import math
import os
import wave
import numpy as np

SR = 24000
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "audio", "music")


def midi_to_hz(m: float) -> float:
    return 440.0 * (2.0 ** ((m - 69.0) / 12.0))


def one_pole_lp(sig: np.ndarray, cutoff_hz: float) -> np.ndarray:
    alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff_hz / SR)
    out = np.empty_like(sig)
    y = 0.0
    for i in range(len(sig)):
        y += alpha * (sig[i] - y)
        out[i] = y
    return out


def felt_piano_note(freq: float, dur: float, vel: float = 0.6) -> np.ndarray:
    n = max(1, int(dur * SR))
    t = np.arange(n, dtype=np.float32) / SR
    # Soft felt hammer attack (~14ms) and warm natural decay
    attack = np.clip(t / 0.016, 0.0, 1.0)
    attack = np.sin(attack * math.pi * 0.5)
    decay_rate = 0.85 + 0.0022 * freq  # lows ring longer, highs decay gently
    env = attack * np.exp(-t * decay_rate)
    # Slight release tail to prevent end clicks
    rel = min(n, int(0.18 * SR))
    if rel > 0:
        env[-rel:] *= np.linspace(1.0, 0.0, rel, dtype=np.float32)

    # Warm felt overtones (subtly detuned double-string chorus on fundamental)
    s = (
        0.78 * np.sin(2.0 * math.pi * freq * t)
        + 0.22 * np.sin(2.0 * math.pi * (freq * 1.0014) * t + 0.3)
        + 0.24 * np.sin(2.0 * math.pi * freq * 2.0 * t) * np.exp(-t * 1.8)
        + 0.08 * np.sin(2.0 * math.pi * freq * 3.0 * t) * np.exp(-t * 3.4)
        + 0.025 * np.sin(2.0 * math.pi * freq * 4.0 * t) * np.exp(-t * 5.2)
    )
    # Very gentle wooden key thump
    thump = np.sin(2.0 * math.pi * 120.0 * t) * np.exp(-t * 48.0) * 0.035
    return (s * env + thump) * vel


def warm_pad_chord(freqs: list[float], dur: float, vel: float = 0.10) -> np.ndarray:
    n = max(1, int(dur * SR))
    t = np.arange(n, dtype=np.float32) / SR
    fade_in = np.clip(t / 1.4, 0.0, 1.0)
    fade_out = np.clip((dur - t) / 1.6, 0.0, 1.0)
    env = np.sin(fade_in * math.pi * 0.5) * np.sin(fade_out * math.pi * 0.5)
    sig = np.zeros(n, dtype=np.float32)
    for idx, f in enumerate(freqs):
        det = 1.0 + (idx - 1.5) * 0.0018
        sig += (
            0.70 * np.sin(2.0 * math.pi * f * t)
            + 0.24 * np.sin(2.0 * math.pi * f * det * t + 0.7 * idx)
            + 0.10 * np.sin(2.0 * math.pi * f * 2.0 * t)
        )
    sig /= max(1.0, len(freqs) * 0.85)
    return sig * env * vel


def add_stereo_wrapped(buf_l: np.ndarray, buf_r: np.ndarray, start_sec: float, clip: np.ndarray, pan: float = 0.0) -> None:
    """Wrap-add clip into stereo loop buffer so loop seams carry natural tails."""
    total = len(buf_l)
    start_i = int(round(start_sec * SR)) % total
    gain_l = math.cos((pan + 1.0) * math.pi * 0.25)
    gain_r = math.sin((pan + 1.0) * math.pi * 0.25)
    cl = len(clip)
    idx = (np.arange(cl) + start_i) % total
    np.add.at(buf_l, idx, clip * gain_l)
    np.add.at(buf_r, idx, clip * gain_r)


def apply_hall_reverb_wrapped(sig_l: np.ndarray, sig_r: np.ndarray, wet: float = 0.34) -> tuple[np.ndarray, np.ndarray]:
    """Circular multi-tap lush stereo hall reverb preserving seamless loop integrity."""
    taps_l = [(0.089, 0.28), (0.143, 0.22), (0.211, 0.18), (0.317, 0.14), (0.443, 0.10), (0.619, 0.07), (0.857, 0.045)]
    taps_r = [(0.097, 0.28), (0.157, 0.22), (0.229, 0.18), (0.347, 0.14), (0.479, 0.10), (0.653, 0.07), (0.887, 0.045)]
    rv_l = np.zeros_like(sig_l)
    rv_r = np.zeros_like(sig_r)
    for d_s, g in taps_l:
        d = int(d_s * SR)
        rv_l += np.roll(sig_l, d) * g * 0.72 + np.roll(sig_r, d) * g * 0.28
    for d_s, g in taps_r:
        d = int(d_s * SR)
        rv_r += np.roll(sig_r, d) * g * 0.72 + np.roll(sig_l, d) * g * 0.28
    # Gentle low-pass on reverb tail for warm nostalgic hall tone
    rv_l = one_pole_lp(rv_l, 2400.0)
    rv_r = one_pole_lp(rv_r, 2400.0)
    out_l = sig_l * (1.0 - wet * 0.35) + rv_l * wet
    out_r = sig_r * (1.0 - wet * 0.35) + rv_r * wet
    return out_l, out_r


def finalize_and_save(path: str, buf_l: np.ndarray, buf_r: np.ndarray, target_rms: float = 0.085) -> None:
    # Subtle warm master low-pass (removes digital harshness above ~4.5 kHz)
    buf_l = one_pole_lp(buf_l, 4200.0)
    buf_r = one_pole_lp(buf_r, 4200.0)
    # Soft tanh saturation + RMS leveling for silky dynamics
    rms = float(np.sqrt(0.5 * (np.mean(buf_l ** 2) + np.mean(buf_r ** 2))))
    if rms > 1e-6:
        gain = target_rms / rms
        buf_l = buf_l * gain
        buf_r = buf_r * gain
    buf_l = np.tanh(buf_l * 1.15) * 0.80
    buf_r = np.tanh(buf_r * 1.15) * 0.80

    peak = max(float(np.max(np.abs(buf_l))), float(np.max(np.abs(buf_r))), 1e-6)
    if peak > 0.78:
        s = 0.78 / peak
        buf_l *= s
        buf_r *= s

    inter = np.empty(len(buf_l) * 2, dtype=np.int16)
    inter[0::2] = np.clip(buf_l * 32767.0, -32767, 32767).astype(np.int16)
    inter[1::2] = np.clip(buf_r * 32767.0, -32767, 32767).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(inter.tobytes())
    kb = os.path.getsize(path) / 1024.0
    print(f"Saved {os.path.basename(path)}: {len(buf_l)/SR:.2f}s stereo {SR}Hz ({kb:.1f} KB)")


def render_progression(
    chords: list[tuple[list[int], list[tuple[float, int, float]]]],
    beat_sec: float,
    beats_per_bar: int,
    pad_vel: float,
    arp_vel: float,
    wet: float,
    out_path: str,
) -> None:
    total_sec = len(chords) * beats_per_bar * beat_sec
    n = int(round(total_sec * SR))
    buf_l = np.zeros(n, dtype=np.float32)
    buf_r = np.zeros(n, dtype=np.float32)

    bar_sec = beats_per_bar * beat_sec
    for bar_idx, (voicing, melody) in enumerate(chords):
        t0 = bar_idx * bar_sec
        # Soft warm pad chord across the bar
        pad_freqs = [midi_to_hz(m) for m in voicing[:4]]
        pad = warm_pad_chord(pad_freqs, bar_sec * 1.18, pad_vel)
        add_stereo_wrapped(buf_l, buf_r, t0, pad, pan=-0.08 if bar_idx % 2 == 0 else 0.08)

        # Gentle broken piano accompaniment (root, fifth, ninth/tenth)
        arp_pattern = [
            (0.0, voicing[0], 1.0),
            (1.0, voicing[1], 0.72),
            (2.0, voicing[2], 0.78),
            (3.0, voicing[3] if len(voicing) > 3 else voicing[2] + 12, 0.66),
        ]
        for b_off, midi, v_mul in arp_pattern:
            if b_off >= beats_per_bar:
                continue
            pan = -0.30 + 0.18 * (midi - 52) / 24.0
            note = felt_piano_note(midi_to_hz(midi), beat_sec * 3.8, arp_vel * v_mul)
            add_stereo_wrapped(buf_l, buf_r, t0 + b_off * beat_sec, note, pan=float(np.clip(pan, -0.55, 0.55)))

        # Tender expressive melody notes
        for b_off, midi, vel in melody:
            pan = 0.05 + 0.22 * ((midi - 67) / 14.0)
            note = felt_piano_note(midi_to_hz(midi), beat_sec * 3.4, vel)
            add_stereo_wrapped(buf_l, buf_r, t0 + b_off * beat_sec, note, pan=float(np.clip(pan, -0.45, 0.55)))

    out_l, out_r = apply_hall_reverb_wrapped(buf_l, buf_r, wet=wet)
    finalize_and_save(out_path, out_l, out_r)


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)

    # 1. bgm_homecoming_piano.wav (Menu & fallback, F Major, 66 BPM, 8 bars ≈ 29s + lush loop tail)
    homecoming = [
        ([53, 60, 64, 69], [(0.0, 72, 0.48), (2.0, 74, 0.44), (3.0, 72, 0.38)]),          # Fmaj7
        ([52, 59, 62, 67], [(0.0, 71, 0.44), (2.5, 67, 0.40)]),                            # Em7
        ([50, 57, 60, 65], [(0.0, 69, 0.46), (1.5, 72, 0.42), (3.0, 69, 0.36)]),          # Dm7
        ([48, 55, 60, 64], [(0.0, 67, 0.44), (2.0, 69, 0.40), (3.0, 72, 0.38)]),          # Cmaj7
        ([46, 53, 57, 62], [(0.0, 74, 0.48), (2.0, 72, 0.42), (3.5, 69, 0.36)]),          # Bbmaj7
        ([45, 52, 57, 60], [(0.0, 69, 0.44), (2.0, 67, 0.38)]),                            # Am7
        ([43, 50, 55, 60], [(0.0, 65, 0.42), (1.5, 69, 0.40), (3.0, 67, 0.38)]),          # Gm7/add4
        ([48, 55, 58, 62], [(0.0, 67, 0.40), (2.0, 64, 0.36)]),                            # C9sus4
    ]
    render_progression(homecoming, beat_sec=60.0 / 64.0, beats_per_bar=4, pad_vel=0.14, arp_vel=0.32, wet=0.40,
                       out_path=os.path.join(OUT_DIR, "bgm_homecoming_piano.wav"))

    # 2. bgm_2008.wav (Sunlit childhood, G Major, 70 BPM, 8 bars ≈ 27.4s)
    summer_2008 = [
        ([55, 62, 66, 71], [(0.0, 74, 0.44), (1.5, 71, 0.38), (3.0, 74, 0.40)]),          # Gmaj7
        ([54, 62, 66, 69], [(0.0, 73, 0.40), (2.0, 69, 0.36)]),                            # D/F#
        ([52, 59, 62, 67], [(0.0, 71, 0.44), (1.5, 74, 0.40), (3.0, 76, 0.42)]),          # Em7
        ([48, 55, 60, 64], [(0.0, 74, 0.44), (2.0, 71, 0.38)]),                            # Cmaj7
        ([55, 62, 67, 71], [(0.0, 79, 0.42), (1.5, 76, 0.38), (2.5, 74, 0.38)]),          # G
        ([50, 57, 62, 66], [(0.0, 71, 0.42), (2.0, 69, 0.36)]),                            # D
        ([48, 55, 59, 64], [(0.0, 67, 0.40), (2.0, 71, 0.38), (3.0, 72, 0.36)]),          # Cmaj7
        ([50, 57, 60, 66], [(0.0, 69, 0.38), (2.0, 67, 0.34)]),                            # D7
    ]
    render_progression(summer_2008, beat_sec=60.0 / 68.0, beats_per_bar=4, pad_vel=0.11, arp_vel=0.30, wet=0.38,
                       out_path=os.path.join(OUT_DIR, "bgm_2008.wav"))

    # 3. bgm_2026.wav (Homecoming dusk, A minor / C Major, 60 BPM, 8 bars = 32s)
    dusk_2026 = [
        ([45, 52, 59, 64], [(0.0, 72, 0.46), (2.0, 71, 0.40)]),                            # Am9
        ([41, 48, 52, 57], [(0.0, 69, 0.44), (1.5, 72, 0.40), (3.0, 67, 0.36)]),          # Fmaj7
        ([48, 55, 59, 64], [(0.0, 67, 0.44), (2.0, 69, 0.40)]),                            # Cmaj7
        ([43, 50, 55, 59], [(0.0, 71, 0.42), (2.5, 67, 0.38)]),                            # G6
        ([45, 52, 57, 60], [(0.0, 76, 0.44), (1.5, 74, 0.40), (3.0, 72, 0.38)]),          # Am7
        ([41, 48, 53, 57], [(0.0, 72, 0.42), (2.0, 69, 0.38)]),                            # F
        ([50, 57, 60, 64], [(0.0, 67, 0.40), (2.0, 69, 0.38)]),                            # Dm9
        ([43, 50, 55, 62], [(0.0, 67, 0.38), (2.0, 64, 0.34)]),                            # Gsus4
    ]
    render_progression(dusk_2026, beat_sec=60.0 / 60.0, beats_per_bar=4, pad_vel=0.16, arp_vel=0.29, wet=0.44,
                       out_path=os.path.join(OUT_DIR, "bgm_2026.wav"))


if __name__ == "__main__":
    main()
