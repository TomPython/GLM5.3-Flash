#!/usr/bin/env bash
set -euo pipefail

minimum_available_gib="${MINIMUM_AVAILABLE_GIB:-350}"
failures=0

for command_name in docker nvidia-smi python3 curl sha256sum ss; do
  if ! command -v "${command_name}" >/dev/null 2>&1; then
    echo "error: missing command: ${command_name}" >&2
    failures=$((failures + 1))
  fi
done

if command -v docker >/dev/null 2>&1; then
  docker compose version || failures=$((failures + 1))
fi

if command -v nvidia-smi >/dev/null 2>&1; then
  echo "gpu_inventory_begin"
  nvidia-smi --query-gpu=index,name,compute_cap,memory.total --format=csv,noheader || \
    nvidia-smi --query-gpu=index,name,memory.total --format=csv,noheader
  echo "gpu_inventory_end"
  gpu_count="$(nvidia-smi -L | wc -l)"
  if (( gpu_count < 2 )); then
    echo "error: the validated profile requires two visible GPUs" >&2
    failures=$((failures + 1))
  fi
fi

available_kib="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
available_gib=$((available_kib / 1024 / 1024))
echo "memory_available_gib=${available_gib}"
if (( available_gib < minimum_available_gib )); then
  echo "error: at least ${minimum_available_gib} GiB available RAM is recommended" >&2
  failures=$((failures + 1))
fi

if (( failures != 0 )); then
  echo "preflight=failed failures=${failures}" >&2
  exit 1
fi

echo "preflight=passed"
