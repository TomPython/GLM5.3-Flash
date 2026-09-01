#!/usr/bin/env python3
"""Verify the pinned model structure and external official chat template."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path


MODEL_REVISION = "04c4e9e95c5da8862dced7e5056455116f83a7e0"
EXPECTED_SHARDS = 62
EXPECTED_WEIGHT_BYTES = 328_337_455_672
TEMPLATE_SHA256 = "172dc74a35e1752df75ecfb2b2cf9326d2852bb1379868ebeec9571654489679"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("model_dir", type=Path)
    parser.add_argument("template_file", type=Path)
    args = parser.parse_args()

    config_path = args.model_dir / "config.json"
    index_path = args.model_dir / "model.safetensors.index.json"
    if not config_path.is_file() or not index_path.is_file():
        raise SystemExit("config.json or model.safetensors.index.json is missing")
    if not args.template_file.is_file():
        raise SystemExit(f"chat template is missing: {args.template_file}")

    config = json.loads(config_path.read_text(encoding="utf-8"))
    index = json.loads(index_path.read_text(encoding="utf-8"))
    shards = sorted(set((index.get("weight_map") or {}).values()))
    missing = [name for name in shards if not (args.model_dir / name).is_file()]
    weight_bytes = sum((args.model_dir / name).stat().st_size for name in shards if (args.model_dir / name).is_file())
    actual_template_sha = sha256(args.template_file)

    checks = {
        "expected_model_revision": MODEL_REVISION,
        "model_type": config.get("model_type"),
        "index_shards": len(shards),
        "missing_shards": missing,
        "weight_bytes": weight_bytes,
        "template_sha256": actual_template_sha,
    }
    errors = []
    if config.get("model_type") != "glm5_next":
        errors.append("model_type is not glm5_next")
    if len(shards) != EXPECTED_SHARDS:
        errors.append(f"expected {EXPECTED_SHARDS} indexed shards")
    if missing:
        errors.append("one or more indexed shards are missing")
    if weight_bytes != EXPECTED_WEIGHT_BYTES:
        errors.append(f"expected {EXPECTED_WEIGHT_BYTES} weight bytes")
    if actual_template_sha != TEMPLATE_SHA256:
        errors.append("chat template SHA256 mismatch")

    print(json.dumps({"checks": checks, "errors": errors, "passed": not errors}, indent=2, sort_keys=True))
    return 0 if not errors else 2


if __name__ == "__main__":
    raise SystemExit(main())
