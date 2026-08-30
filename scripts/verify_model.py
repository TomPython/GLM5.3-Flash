#!/usr/bin/env python3
"""Perform a fast structural check of the pinned GLM-5.3-Flash snapshot."""

from __future__ import annotations

import argparse
import json
import pathlib


EXPECTED_SHARDS = 62
EXPECTED_WEIGHT_BYTES = 328_337_455_672


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("model_dir", type=pathlib.Path)
    args = parser.parse_args()
    model_dir = args.model_dir.resolve()

    if not model_dir.is_dir():
        raise SystemExit(f"model directory does not exist: {model_dir}")

    config_path = model_dir / "config.json"
    index_path = model_dir / "model.safetensors.index.json"
    if not config_path.is_file() or not index_path.is_file():
        raise SystemExit("config.json or model.safetensors.index.json is missing")

    config = json.loads(config_path.read_text(encoding="utf-8"))
    if config.get("model_type") != "glm5_next":
        raise SystemExit(f"unexpected model_type: {config.get('model_type')!r}")

    shards = sorted(model_dir.glob("model-*-of-00062.safetensors"))
    weight_bytes = sum(path.stat().st_size for path in shards)
    if len(shards) != EXPECTED_SHARDS:
        raise SystemExit(f"expected {EXPECTED_SHARDS} shards, found {len(shards)}")
    if weight_bytes != EXPECTED_WEIGHT_BYTES:
        raise SystemExit(
            f"expected {EXPECTED_WEIGHT_BYTES} weight bytes, found {weight_bytes}"
        )

    print(f"model_type={config['model_type']}")
    print(f"shards={len(shards)}")
    print(f"weight_bytes={weight_bytes}")
    print("model_structure=passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
