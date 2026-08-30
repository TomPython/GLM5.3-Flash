#!/usr/bin/env bash
set -euo pipefail

model_path="${MODEL_PATH:-}"
python_bin="${PYTHON_BIN:-python}"
host="${HOST:-127.0.0.1}"
port="${PORT:-30000}"
context_length="${CONTEXT_LENGTH:-8192}"
max_total_tokens="${MAX_TOTAL_TOKENS:-8192}"
cpu_infer="${CPU_INFER:-60}"
threadpool_count="${THREADPOOL_COUNT:-2}"

if [[ -z "${model_path}" || ! -d "${model_path}" ]]; then
  echo "error: MODEL_PATH must point to the downloaded GLM-5.3-Flash directory" >&2
  exit 1
fi

if ! command -v "${python_bin}" >/dev/null 2>&1; then
  echo "error: ${python_bin} was not found; activate the project venv first" >&2
  exit 1
fi

export CUDA_DEVICE_ORDER="${CUDA_DEVICE_ORDER:-PCI_BUS_ID}"
export CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-0,1}"
export HF_HUB_DISABLE_TELEMETRY="${HF_HUB_DISABLE_TELEMETRY:-1}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-1}"
export PYTHONUNBUFFERED=1

echo "model_path=${model_path}"
echo "cuda_visible_devices=${CUDA_VISIBLE_DEVICES}"
echo "endpoint=http://${host}:${port}"
echo "cpu_infer_per_tp_rank=${cpu_infer}"

exec "${python_bin}" -m sglang.launch_server \
  --model-path "${model_path}" \
  --kt-weight-path "${model_path}" \
  --served-model-name GLM-5.3-Flash \
  --host "${host}" \
  --port "${port}" \
  --tp-size 2 \
  --context-length "${context_length}" \
  --max-running-requests 1 \
  --max-total-tokens "${max_total_tokens}" \
  --mem-fraction-static 0.60 \
  --chunked-prefill-size 2048 \
  --kt-method FP8 \
  --kt-cpuinfer "${cpu_infer}" \
  --kt-threadpool-count "${threadpool_count}" \
  --kt-num-gpu-experts 0 \
  --kt-gpu-prefill-token-threshold 2048 \
  --cuda-graph-bs 1 2 4 \
  --disable-shared-experts-fusion
