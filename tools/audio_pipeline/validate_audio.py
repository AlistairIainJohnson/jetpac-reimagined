#!/usr/bin/env python3
"""Validate all rendered audio files (.wav and .ogg) against data/audio_manifest.json."""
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
    assert len(manifest) >= 16, f"Expected >= 16 audio cues, found {len(manifest)}"

    for name, meta in manifest.items():
        fmt = meta.get("format", "wav")
        audio_path = AUDIO_DIR / f"{name}.{fmt}"
        assert audio_path.exists(), f"Missing audio file: {audio_path}"
        if fmt == "wav":
            with wave.open(str(audio_path), "rb") as wf:
                assert wf.getframerate() == meta["sample_rate"]
                frames = wf.readframes(wf.getnframes())
                pcm = np.frombuffer(frames, dtype=np.int16).astype(np.float32) / 32768.0
                rms = float(np.sqrt(np.mean(pcm ** 2)))
                assert rms > 0.001, f"Audio cue {name} appears silent (rms={rms:.5f})"
        else:
            assert audio_path.stat().st_size > 4096, f"Ogg audio cue {name} too small"

    print(f"Audio validation OK: {len(manifest)} cues verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
