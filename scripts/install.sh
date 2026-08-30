#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
python_bin="${PYTHON_BIN:-python3.11}"
venv_dir="${VENV_DIR:-${repo_root}/.venv}"
kt_version="${KT_VERSION:-0.7.0.post3}"

if ! command -v "${python_bin}" >/dev/null 2>&1; then
  echo "error: ${python_bin} was not found; set PYTHON_BIN to a Python 3.11+ executable" >&2
  exit 1
fi

"${python_bin}" - <<'PY'
import sys

if sys.version_info < (3, 11):
    raise SystemExit(f"Python 3.11+ is required, got {sys.version.split()[0]}")
print(f"python={sys.version.split()[0]}")
PY

"${python_bin}" -m venv "${venv_dir}"
"${venv_dir}/bin/python" -m pip install --upgrade pip setuptools wheel
"${venv_dir}/bin/python" -m pip install \
  "ktransformers[sglang]==${kt_version}" \
  "huggingface_hub[cli]>=0.34,<2"
"${venv_dir}/bin/python" -m pip check

"${venv_dir}/bin/python" - <<'PY'
from importlib.metadata import version

for package in ("ktransformers", "kt-kernel", "sglang-kt", "torch", "triton"):
    try:
        print(f"{package}={version(package)}")
    except Exception as exc:
        print(f"{package}=unavailable ({exc})")
PY

echo "installed venv=${venv_dir}"
