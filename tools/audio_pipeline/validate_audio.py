#!/usr/bin/env python3
"""Validate all rendered audio files against data/audio_manifest.json."""
import json
import sys
import wave
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent.parent
MANIFEST_PATH = ROOT / "data" / "audio_manifest.json"
AUDIO_DIR = ROOT / "assets" / "audio"


def main() -> int:
    if not MANIFEST_PATH.exists():
        print(f"ERROR: Missing {MANIFEST_PATH}", file=sys.stderr)
        return 1
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    assert len(manifest) >= 14, f"Expected >= 14 audio cues, found {len(manifest)}"

    for name, meta in manifest.items():
        wav_path = AUDIO_DIR / f"{name}.wav"
        assert wav_path.exists(), f"Missing audio file: {wav_path}"
        with wave.open(str(wav_path), "rb") as wf:
            assert wf.getframerate() == meta["sample_rate"]
            frames = wf.readframes(wf.getnframes())
            pcm = np.frombuffer(frames, dtype=np.int16).astype(np.float32) / 32768.0
            rms = float(np.sqrt(np.mean(pcm ** 2)))
            assert rms > 0.001, f"Audio cue {name} appears silent (rms={rms:.5f})"

    print(f"Audio validation OK: {len(manifest)} cues verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
