#!/usr/bin/env python3
"""Validate all JSON files in data/ against schemas/."""
import json
import sys
from pathlib import Path
import jsonschema

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "data"
SCHEMA_DIR = ROOT / "schemas"

SCHEMA_MAP = {
    "jetpac_constants.json": "jetpac_constants.schema.json",
}

def main() -> int:
    errors = 0
    for json_path in sorted(DATA_DIR.glob("*.json")):
        with json_path.open("r", encoding="utf-8") as f:
            data = json.load(f)
        schema_name = SCHEMA_MAP.get(json_path.name)
        if schema_name:
            schema_path = SCHEMA_DIR / schema_name
            with schema_path.open("r", encoding="utf-8") as sf:
                schema = json.load(sf)
            jsonschema.validate(instance=data, schema=schema)
            print(f"Schema OK: data/{json_path.name} -> schemas/{schema_name}")
        else:
            print(f"JSON OK: data/{json_path.name}")

    att_path = ROOT / "attributions.json"
    with att_path.open("r", encoding="utf-8") as f:
        att = json.load(f)
    assert len(att.get("attributions", [])) >= 5, "attributions.json must list core attributions"
    print(f"Attributions OK: {len(att['attributions'])} entries")
    return errors

if __name__ == "__main__":
    sys.exit(main())
