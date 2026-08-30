#!/usr/bin/env bash
set -euo pipefail

repo_id="${MODEL_REPO:-zai-org/GLM-5.3-Flash}"
revision="${MODEL_REVISION:-04c4e9e95c5da8862dced7e5056455116f83a7e0}"
model_dir="${MODEL_DIR:-}"
python_bin="${PYTHON_BIN:-python}"
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [[ -z "${model_dir}" ]]; then
  echo "error: set MODEL_DIR to the destination directory" >&2
  echo "example: MODEL_DIR=/path/to/GLM-5.3-Flash $0" >&2
  exit 1
fi

if ! command -v hf >/dev/null 2>&1; then
  echo "error: the 'hf' CLI was not found; activate the venv created by scripts/install.sh" >&2
  exit 1
fi

mkdir -p -- "${model_dir}"
echo "repo=${repo_id}"
echo "revision=${revision}"
echo "destination=${model_dir}"

hf download "${repo_id}" \
  --revision "${revision}" \
  --local-dir "${model_dir}"

"${python_bin}" "${script_dir}/verify_model.py" "${model_dir}"
echo "model download complete"
