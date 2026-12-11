#!/usr/bin/env python3
"""Unit tests for offline data, sprite, normal-map, and audio pipelines."""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class TestJetpacPipelines(unittest.TestCase):
    def test_data_files_and_scoring_parity(self) -> None:
        consts = json.loads((ROOT / "data" / "jetpac_constants.json").read_text(encoding="utf-8"))
        waves = json.loads((ROOT / "data" / "alien_waves.json").read_text(encoding="utf-8"))
        tiers = json.loads((ROOT / "data" / "rocket_tiers.json").read_text(encoding="utf-8"))

        self.assertEqual(consts["logical_screen"]["width"], 256)
        self.assertEqual(consts["logical_screen"]["height"], 192)
        self.assertEqual(consts["timing"]["tick_hz"], 50)
        self.assertEqual(len(waves["waves"]), 8)
        self.assertEqual(len(tiers["tiers"]), 4)

        expected_pts = [25, 80, 40, 55, 50, 60, 25, 50]
        self.assertEqual([w["points"] for w in waves["waves"]], expected_pts)

    def test_sprites_and_normal_maps_exist(self) -> None:
        manifest = json.loads((ROOT / "assets" / "asset_manifest.json").read_text(encoding="utf-8"))
        sprites = manifest["sprites"]
        self.assertGreaterEqual(len(sprites), 34)
        for name in sprites:
            self.assertTrue((ROOT / "assets" / "sprites" / f"{name}.png").exists(), f"Missing {name}.png")
        for req_norm in ("jetman_walk_r1_n.png", "rocket_u1_top_n.png", "platform_ground_n.png"):
            self.assertTrue((ROOT / "assets" / "sprites" / req_norm).exists(), f"Missing {req_norm}")

    def test_audio_stems_and_stingers_exist(self) -> None:
        manifest = json.loads((ROOT / "data" / "audio_manifest.json").read_text(encoding="utf-8"))
        for req in ("stem_1_bass", "stem_2_arp", "stem_3_drums", "stem_4_lead", "stinger_launch", "stinger_land"):
            self.assertIn(req, manifest)
            fmt = manifest[req].get("format", "wav")
            self.assertTrue((ROOT / "assets" / "audio" / f"{req}.{fmt}").exists())

    def test_attributions_and_font(self) -> None:
        att = json.loads((ROOT / "attributions.json").read_text(encoding="utf-8"))
        self.assertGreaterEqual(len(att["attributions"]), 7)
        self.assertTrue((ROOT / "assets" / "fonts" / "AnonymousPro-Bold.ttf").exists())


if __name__ == "__main__":
    unittest.main()
