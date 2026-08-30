#!/usr/bin/env bash
set -euo pipefail

minimum_available_gib="${MINIMUM_AVAILABLE_GIB:-350}"
allow_low_ram="${ALLOW_LOW_RAM:-0}"
failures=0

if [[ "$(uname -s)" != "Linux" || "$(uname -m)" != "x86_64" ]]; then
  echo "error: this guide currently targets Linux x86_64" >&2
  failures=$((failures + 1))
else
  echo "platform=linux-x86_64"
fi

if ! command -v nvidia-smi >/dev/null 2>&1; then
  echo "error: nvidia-smi was not found" >&2
  failures=$((failures + 1))
else
  echo "gpu_inventory_begin"
  if ! nvidia-smi --query-gpu=index,name,compute_cap,memory.total --format=csv,noheader; then
    nvidia-smi --query-gpu=index,name,memory.total --format=csv,noheader
    echo "warning: compute capability query is unavailable; verify that the GPUs are SM89" >&2
  fi
  echo "gpu_inventory_end"
  gpu_count="$(nvidia-smi -L | wc -l)"
  echo "gpu_count=${gpu_count}"
  if (( gpu_count < 2 )); then
    echo "error: the validated launch script requires two visible GPUs" >&2
    failures=$((failures + 1))
  fi
fi

available_kib="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
available_gib=$((available_kib / 1024 / 1024))
echo "memory_available_gib=${available_gib}"
if (( available_gib < minimum_available_gib )); then
  if [[ "${allow_low_ram}" == "1" ]]; then
    echo "warning: available RAM is below ${minimum_available_gib} GiB; continuing by request" >&2
  else
    echo "error: at least ${minimum_available_gib} GiB available RAM is recommended" >&2
    echo "set ALLOW_LOW_RAM=1 only if you understand the OOM risk" >&2
    failures=$((failures + 1))
  fi
fi

cpu_flags="$(awk -F: '/^flags/ {print $2; exit}' /proc/cpuinfo)"
if grep -qw avx512f <<<"${cpu_flags}"; then
  echo "cpu_vector_path=avx512"
elif grep -qw avx2 <<<"${cpu_flags}"; then
  echo "cpu_vector_path=avx2"
else
  echo "error: neither AVX-512 nor AVX2 was detected" >&2
  failures=$((failures + 1))
fi

if command -v numactl >/dev/null 2>&1; then
  numactl --hardware
else
  echo "warning: numactl is not installed; NUMA topology was not printed" >&2
fi

if (( failures != 0 )); then
  echo "preflight=failed failures=${failures}" >&2
  exit 1
fi

echo "preflight=passed"
