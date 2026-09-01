#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${repo_root}"

python scripts/check_public_tree.py
python -m py_compile scripts/*.py solution-b-lsglang/scripts/*.py
bash -n scripts/*.sh solution-b-lsglang/scripts/*.sh

if command -v docker >/dev/null 2>&1; then
  docker compose \
    --env-file solution-b-lsglang/.env.example \
    --file solution-b-lsglang/compose.yaml \
    config --quiet
else
  echo "warning: docker was not found; solution B Compose validation skipped" >&2
fi

echo "repository_checks=passed"
