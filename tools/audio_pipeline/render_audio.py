#!/usr/bin/env python3
"""Offline synthwave soundtrack, cosmic ambience, and retro-modern SFX renderer.

Beeper timing envelopes are derived from reference/jetpac-sms/tools/gen_sfx.py
(laser sweep, chirp explosions, squarewave pickup/build cues, and thruster).
Outputs normalized 16-bit PCM .wav files into assets/audio/ and data/audio_manifest.json.
"""
import json
import shutil
import subprocess
import sys
import wave
from pathlib import Path
import numpy as np
from scipy.signal import butter, lfilter

ROOT = Path(__file__).resolve().parent.parent.parent
AUDIO_DIR = ROOT / "assets" / "audio"
MANIFEST_PATH = ROOT / "data" / "audio_manifest.json"
SR = 44100


def write_wav(path: Path, samples: np.ndarray, sr: int = SR) -> None:
    peak = float(np.max(np.abs(samples)))
    if peak > 0.95:
        samples = samples * (0.95 / peak)
    pcm = (np.clip(samples, -1.0, 1.0) * 32767.0).astype(np.int16)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def lowpass(x: np.ndarray, cutoff: float, sr: int = SR) -> np.ndarray:
    b, a = butter(3, min(cutoff / (sr * 0.5), 0.95), btype="low")
    return lfilter(b, a, x)


def add_shimmer_reverb(sig: np.ndarray, delay_ms: float = 42.0, decay: float = 0.35) -> np.ndarray:
    """Simple multi-tap feedback delay for lush modern arcade tail."""
    out = sig.copy()
    for tap, gain in ((1.0, decay), (1.7, decay * 0.55), (2.6, decay * 0.28)):
        d = int(SR * (delay_ms * tap) / 1000.0)
        if d < len(out):
            out[d:] += sig[:-d] * gain
    return out


def synth_laser() -> np.ndarray:
    """Modern sci-fi plasma pulse: sub-punch + detuned chorus sweep + airy shimmer."""
    dur = 0.22
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    # Punchy sub transient + smooth plasma glide
    sub_f = 220.0 * np.exp(-t * 38.0) + 65.0
    sub = np.sin(2.0 * np.pi * np.cumsum(sub_f) / SR) * np.exp(-t * 28.0) * 0.55
    freq = 1400.0 * np.exp(-t * 16.0) + 210.0
    ph1 = 2.0 * np.pi * np.cumsum(freq) / SR
    ph2 = 2.0 * np.pi * np.cumsum(freq * 1.008) / SR
    plasma = (np.sin(ph1) + 0.65 * np.sin(ph2) + 0.35 * np.sin(ph1 * 2.0)) * np.exp(-t * 17.0)
    rng = np.random.default_rng(11)
    air = lowpass(rng.uniform(-1.0, 1.0, len(t)), 5500.0) * np.exp(-t * 32.0) * 0.18
    sig = lowpass(sub + plasma * 0.55 + air, 6500.0)
    return add_shimmer_reverb(sig, 26.0, 0.22) * 0.80


def synth_chime(freqs: list[float], step_dur: float = 0.075) -> np.ndarray:
    """Lush polyphonic FM bell & shimmer chord arpeggio with reverb tail."""
    tail_sec = 0.32
    total_len = int(SR * (len(freqs) * step_dur + tail_sec))
    out = np.zeros(total_len, dtype=np.float32)
    for idx, f in enumerate(freqs):
        i0 = int(idx * step_dur * SR)
        dur = (len(freqs) - idx) * step_dur + tail_sec
        lt = np.linspace(0, dur, min(total_len - i0, int(SR * dur)), endpoint=False)
        mod = np.sin(2.0 * np.pi * (f * 2.0) * lt) * 0.9 * np.exp(-lt * 12.0)
        bell = (
            0.55 * np.sin(2.0 * np.pi * f * lt + mod)
            + 0.30 * np.sin(2.0 * np.pi * (f * 1.004) * lt)
            + 0.18 * np.sin(2.0 * np.pi * (f * 3.0) * lt) * np.exp(-lt * 16.0)
        )
        env = (1.0 - np.exp(-lt * 180.0)) * np.exp(-lt * 6.5)
        out[i0:i0 + len(lt)] += bell * env * 0.45
    return add_shimmer_reverb(out, 48.0, 0.32) * 0.85


def synth_explosion(deep: bool = False) -> np.ndarray:
    """Cinematic sci-fi impact: sub-bass drop + filtered noise + reverb tail."""
    dur = 0.65 if deep else 0.40
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    rng = np.random.default_rng(42 if deep else 99)
    noise = rng.uniform(-1.0, 1.0, len(t))
    noise_f = lowpass(noise, 950.0 if deep else 1600.0)
    sub_f = (95.0 if deep else 130.0) * np.exp(-t * 7.5) + 32.0
    sub = np.sin(2.0 * np.pi * np.cumsum(sub_f) / SR)
    env = np.exp(-t * (5.2 if deep else 8.5)) * (1.0 - np.exp(-t * 250.0))
    sig = (0.50 * noise_f + 0.50 * sub) * env
    return add_shimmer_reverb(sig, 38.0, 0.28) * 0.88


def synth_thruster(gentle: bool = False) -> np.ndarray:
    dur = 2.0
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    rng = np.random.default_rng(7 if gentle else 13)
    noise = rng.uniform(-1.0, 1.0, len(t))
    rumble = lowpass(noise, 260.0 if gentle else 480.0)
    mod = 0.8 + 0.2 * np.sin(2.0 * np.pi * 6.0 * t)
    hum = 0.25 * np.sin(2.0 * np.pi * (92.0 if gentle else 64.0) * t)
    sig = (rumble * 0.7 + hum) * mod
    # Seamless loop crossfade
    fade = int(SR * 0.05)
    w = np.linspace(0.0, 1.0, fade)
    sig[:fade] = sig[:fade] * w + sig[-fade:] * (1.0 - w)
    return sig * (0.28 if gentle else 0.65)


def synth_emp() -> np.ndarray:
    dur = 0.55
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    freq = 900.0 * np.exp(-t * 5.0) + 55.0
    sig = np.sin(2.0 * np.pi * np.cumsum(freq) / SR)
    return sig * np.exp(-t * 5.0) * 0.8


def synth_synthwave_loop(tier: int) -> np.ndarray:
    """Render an 8-bar 1980s space-synthwave loop per U1-U4 tier with bass, arp, lead, and drums."""
    bpm = 120.0 + tier * 6.0
    beat_dur = 60.0 / bpm
    n_bars = 8
    total_dur = n_bars * 4 * beat_dur
    n_samples = int(SR * total_dur)
    t = np.linspace(0, total_dur, n_samples, endpoint=False)

    roots_by_tier = [
        [45, 45, 41, 41, 48, 48, 43, 43],  # U1: Am - F - C - G
        [40, 40, 43, 43, 45, 45, 47, 47],  # U2: Em - G - Am - B
        [38, 38, 41, 41, 43, 43, 45, 45],  # U3: Dm - F - G - Am
        [45, 45, 48, 48, 50, 50, 52, 52],  # U4: Am - C - D - E
    ]
    roots = roots_by_tier[tier % 4]

    def midi_hz(m: float) -> float:
        return 440.0 * (2.0 ** ((m - 69.0) / 12.0))

    mix = np.zeros(n_samples, dtype=np.float32)
    rng = np.random.default_rng(100 + tier)

    # Driving 16th-note analog bassline + arpeggio
    step_dur = beat_dur / 4.0
    total_steps = n_bars * 16
    for s in range(total_steps):
        bar = s // 16
        root = roots[bar]
        i0 = int(s * step_dur * SR)
        i1 = min(n_samples, int((s + 1) * step_dur * SR))
        lt = np.linspace(0, (i1 - i0) / SR, i1 - i0, endpoint=False)

        b_freq = midi_hz(root - (0 if s % 2 == 0 else 12))
        b_phase = 2.0 * np.pi * b_freq * lt
        bass = (2.0 * ((b_phase / (2.0 * np.pi)) % 1.0) - 1.0) * np.exp(-lt * 10.0)
        mix[i0:i1] += lowpass(bass, 440.0 + tier * 110.0) * 0.36

        arp_offsets = [12, 15, 19, 24]
        a_freq = midi_hz(root + arp_offsets[s % 4])
        arp = np.sin(2.0 * np.pi * a_freq * lt) * 0.55 + np.sin(4.0 * np.pi * a_freq * lt) * 0.2
        mix[i0:i1] += arp * np.exp(-lt * 14.0) * (0.17 + 0.03 * tier)

        # Crisp 16th hi-hat on off-beats
        if s % 2 == 1:
            hat = rng.uniform(-1.0, 1.0, i1 - i0) * np.exp(-lt * 55.0)
            mix[i0:i1] += hat * 0.07

    # Soaring retro-synth lead melody (8th/quarter phrases)
    lead_pattern = [24, 27, 31, 29, 27, 24, 22, 24]
    for bar in range(n_bars):
        root = roots[bar]
        for q in range(4):
            i0 = int((bar * 4 + q) * beat_dur * SR)
            i1 = min(n_samples, int((bar * 4 + q + 0.85) * beat_dur * SR))
            lt = np.linspace(0, (i1 - i0) / SR, i1 - i0, endpoint=False)
            l_freq = midi_hz(root + lead_pattern[(bar + q) % len(lead_pattern)])
            lead = 0.6 * np.sin(2.0 * np.pi * l_freq * lt) + 0.3 * np.sin(2.0 * np.pi * l_freq * 1.004 * lt)
            env = (1.0 - np.exp(-lt * 45.0)) * np.exp(-lt * 3.5)
            mix[i0:i1] += lead * env * 0.20

    # Punchy kick on 1 & 3, gated 80s snare on 2 & 4
    for b in range(n_bars * 4):
        i0 = int(b * beat_dur * SR)
        if b % 2 == 0:
            k_len = min(int(0.14 * SR), n_samples - i0)
            kt = np.linspace(0, k_len / SR, k_len, endpoint=False)
            kf = 135.0 * np.exp(-kt * 26.0) + 42.0
            kick = np.sin(2.0 * np.pi * np.cumsum(kf) / SR) * np.exp(-kt * 16.0)
            mix[i0:i0 + k_len] += kick * 0.42
        else:
            s_len = min(int(0.16 * SR), n_samples - i0)
            st = np.linspace(0, s_len / SR, s_len, endpoint=False)
            snare = lowpass(rng.uniform(-1.0, 1.0, s_len), 3200.0) * np.exp(-st * 18.0)
            mix[i0:i0 + s_len] += snare * 0.22

    # Warm pad swell
    pad = np.sin(2.0 * np.pi * midi_hz(roots[0] + 12) * t) * 0.08
    mix += pad
    return mix * 0.78


def synth_space_ambience() -> np.ndarray:
    dur = 8.0
    t = np.linspace(0, dur, int(SR * dur), endpoint=False)
    rng = np.random.default_rng(2026)
    pink = lowpass(rng.uniform(-1.0, 1.0, len(t)), 320.0)
    shimmer = 0.15 * np.sin(2.0 * np.pi * 110.0 * t) * (0.6 + 0.4 * np.sin(2.0 * np.pi * 0.25 * t))
    sig = pink * 0.22 + shimmer * 0.15
    fade = int(SR * 0.2)
    w = np.linspace(0.0, 1.0, fade)
    sig[:fade] = sig[:fade] * w + sig[-fade:] * (1.0 - w)
    return sig


def synth_vertical_stems() -> dict[str, np.ndarray]:
    """Render 4 synchronized 32-bar A-B-A'-C (~59 s at 130 BPM) synthwave stems."""
    bpm = 130.0
    beat_dur = 60.0 / bpm
    n_bars = 32
    total_dur = n_bars * 4 * beat_dur
    n_samples = int(SR * total_dur)

    # A - B - A' - C 32-bar arcade structure
    sec_a = [45, 45, 41, 41, 48, 48, 43, 43]  # A:  Am - F - C - G
    sec_b = [38, 38, 45, 45, 41, 41, 40, 40]  # B:  Dm - Am - F - E
    sec_a2 = [45, 45, 41, 41, 48, 48, 43, 43] # A': Am - F - C - G (embellished)
    sec_c = [48, 48, 43, 43, 41, 41, 40, 40]  # C:  C - G - F - E turnaround
    roots = sec_a + sec_b + sec_a2 + sec_c

    def midi_hz(m: float) -> float:
        return 440.0 * (2.0 ** ((m - 69.0) / 12.0))

    s_bass = np.zeros(n_samples, dtype=np.float32)
    s_arp = np.zeros(n_samples, dtype=np.float32)
    s_drums = np.zeros(n_samples, dtype=np.float32)
    s_lead = np.zeros(n_samples, dtype=np.float32)
    rng = np.random.default_rng(777)

    arp_patterns = [
        [12, 15, 19, 24],
        [12, 19, 24, 19],
        [12, 16, 19, 24],
        [12, 15, 19, 27],
    ]

    step_dur = beat_dur / 4.0
    for s in range(n_bars * 16):
        bar = s // 16
        sec = bar // 8
        root = roots[bar]
        i0 = int(s * step_dur * SR)
        i1 = min(n_samples, int((s + 1) * step_dur * SR))
        lt = np.linspace(0, (i1 - i0) / SR, i1 - i0, endpoint=False)

        b_freq = midi_hz(root - (0 if s % 2 == 0 else 12))
        b_phase = 2.0 * np.pi * b_freq * lt
        bass = (2.0 * ((b_phase / (2.0 * np.pi)) % 1.0) - 1.0) * np.exp(-lt * 10.0)
        s_bass[i0:i1] += lowpass(bass, 480.0 + sec * 60.0) * 0.55

        a_freq = midi_hz(root + arp_patterns[sec][s % 4])
        arp = np.sin(2.0 * np.pi * a_freq * lt) * 0.6 + np.sin(4.0 * np.pi * a_freq * lt) * 0.25
        s_arp[i0:i1] += arp * np.exp(-lt * 13.0) * 0.45

        if s % 2 == 1:
            s_drums[i0:i1] += rng.uniform(-1.0, 1.0, i1 - i0) * np.exp(-lt * 55.0) * 0.16

    # Smooth chord-root pad across all 32 bars
    for bar in range(n_bars):
        i0 = int(bar * 4 * beat_dur * SR)
        i1 = min(n_samples, int((bar + 1) * 4 * beat_dur * SR))
        bt = np.linspace(0, (i1 - i0) / SR, i1 - i0, endpoint=False)
        s_bass[i0:i1] += np.sin(2.0 * np.pi * midi_hz(roots[bar] + 12) * bt) * 0.12

    for b in range(n_bars * 4):
        i0 = int(b * beat_dur * SR)
        if b % 2 == 0:
            k_len = min(int(0.14 * SR), n_samples - i0)
            kt = np.linspace(0, k_len / SR, k_len, endpoint=False)
            kf = 135.0 * np.exp(-kt * 26.0) + 42.0
            s_drums[i0:i0 + k_len] += np.sin(2.0 * np.pi * np.cumsum(kf) / SR) * np.exp(-kt * 16.0) * 0.65
        else:
            s_len = min(int(0.16 * SR), n_samples - i0)
            st = np.linspace(0, s_len / SR, s_len, endpoint=False)
            s_drums[i0:i0 + s_len] += lowpass(rng.uniform(-1.0, 1.0, s_len), 3200.0) * np.exp(-st * 18.0) * 0.35

    lead_phrases = [
        [24, 27, 31, 29, 27, 24, 22, 24],
        [24, 29, 31, 34, 31, 29, 27, 24],
        [19, 24, 27, 31, 29, 27, 24, 19],
        [24, 27, 31, 36, 34, 31, 29, 24],
    ]
    for bar in range(n_bars):
        sec = bar // 8
        root = roots[bar]
        phrase = lead_phrases[sec]
        for q in range(4):
            i0 = int((bar * 4 + q) * beat_dur * SR)
            i1 = min(n_samples, int((bar * 4 + q + 0.85) * beat_dur * SR))
            lt = np.linspace(0, (i1 - i0) / SR, i1 - i0, endpoint=False)
            l_freq = midi_hz(root + phrase[((bar % 8) * 4 + q) % len(phrase)])
            lead = 0.65 * np.sin(2.0 * np.pi * l_freq * lt) + 0.35 * np.sin(2.0 * np.pi * l_freq * 1.005 * lt)
            s_lead[i0:i1] += lead * (1.0 - np.exp(-lt * 45.0)) * np.exp(-lt * 3.5) * 0.45

    # Smooth 40ms seam crossfade on all 4 stems so Bar 32 -> Bar 1 never clicks
    fade = int(SR * 0.04)
    w = np.linspace(0.0, 1.0, fade, dtype=np.float32)
    for arr in (s_bass, s_arp, s_drums, s_lead):
        arr[:fade] = arr[:fade] * w + arr[-fade:] * (1.0 - w)

    return {
        "stem_1_bass": s_bass,
        "stem_2_arp": s_arp,
        "stem_3_drums": s_drums,
        "stem_4_lead": s_lead,
    }


def synth_stinger(rising: bool = True) -> np.ndarray:
    """2-bar heroic synthwave fanfare stinger for rocket takeoff (rising) or landing."""
    notes = [440.0, 523.25, 659.25, 783.99, 880.0, 1046.5] if rising else [659.25, 587.33, 523.25, 440.0, 392.0, 440.0]
    return synth_chime(notes, 0.11)


def main() -> int:
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    sfx_cues = {
        "sfx_start": synth_chime([523.25, 659.25, 783.99, 1046.5]),
        "sfx_laser": synth_laser(),
        "sfx_pickup_item": synth_chime([659.25, 880.0, 1174.66], 0.05),
        "sfx_pickup_fuel": synth_chime([440.0, 554.37, 659.25], 0.06),
        "sfx_explode_enemy": synth_explosion(False),
        "sfx_explode_player": synth_explosion(True),
        "sfx_thruster": synth_thruster(False),
        "sfx_jetpack_hum": synth_thruster(True),
        "sfx_emp": synth_emp(),
        "stinger_launch": synth_stinger(True),
        "stinger_land": synth_stinger(False),
    }
    loop_cues = {"ambience_space": synth_space_ambience()}
    loop_cues.update(synth_vertical_stems())

    manifest = {}
    for name, samples in sfx_cues.items():
        out_path = AUDIO_DIR / f"{name}.wav"
        write_wav(out_path, samples)
        manifest[name] = {
            "path": f"res://assets/audio/{name}.wav",
            "format": "wav",
            "duration_sec": round(len(samples) / SR, 3),
            "sample_rate": SR,
        }

    oggenc = shutil.which("oggenc")
    for name, samples in loop_cues.items():
        wav_path = AUDIO_DIR / f"{name}.wav"
        write_wav(wav_path, samples)
        if oggenc:
            ogg_path = AUDIO_DIR / f"{name}.ogg"
            subprocess.run([oggenc, "-Q", "-q", "4", "-o", str(ogg_path), str(wav_path)], check=True)
            wav_path.unlink()
            manifest[name] = {
                "path": f"res://assets/audio/{name}.ogg",
                "format": "ogg",
                "duration_sec": round(len(samples) / SR, 3),
                "sample_rate": SR,
            }
        else:
            manifest[name] = {
                "path": f"res://assets/audio/{name}.wav",
                "format": "wav",
                "duration_sec": round(len(samples) / SR, 3),
                "sample_rate": SR,
            }

    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Rendered {len(manifest)} audio cues into {AUDIO_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
