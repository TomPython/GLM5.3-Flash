#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${repo_root}"

python scripts/check_public_tree.py
python -m py_compile scripts/*.py
bash -n scripts/*.sh

echo "repository_checks=passed"
