#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${repo_root}"

python scripts/check_public_tree.py
python -m py_compile scripts/*.py solution-b-lsglang/scripts/*.py
bash -n scripts/*.sh solution-b-lsglang/scripts/*.sh

docker compose \
  --env-file solution-b-lsglang/.env.example \
  --file solution-b-lsglang/compose.yaml \
  config --quiet

echo "repository_checks=passed"
