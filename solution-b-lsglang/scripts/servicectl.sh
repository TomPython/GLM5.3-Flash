#!/usr/bin/env bash
set -euo pipefail

solution_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="${GLM53B_ENV_FILE:-${solution_dir}/.env}"
compose_file="${solution_dir}/compose.yaml"
project="glm53-solution-b"

if [[ ! -f "${env_file}" ]]; then
  echo "error: copy ${solution_dir}/.env.example to ${env_file} and review it" >&2
  exit 66
fi

set -a
# shellcheck disable=SC1090
source "${env_file}"
set +a

: "${GLM53B_IMAGE:?set GLM53B_IMAGE}"
: "${GLM53B_MODEL_DIR:?set GLM53B_MODEL_DIR}"
: "${GLM53B_TEMPLATE_FILE:?set GLM53B_TEMPLATE_FILE}"
: "${GLM53B_CACHE_ROOT:?set GLM53B_CACHE_ROOT}"
: "${GLM53B_AGENT_PORT:=30000}"
: "${GLM53B_CHAT_PORT:=30001}"
: "${GLM53B_READINESS_SECONDS:=1200}"
: "${GLM53B_THERMAL_READINESS_CONFIRMED:=no}"
: "${GLM53B_RUNTIME_PYTHON:=/root/miniconda3/bin/python}"

compose() {
  docker compose --project-name "${project}" --env-file "${env_file}" -f "${compose_file}" "$@"
}

profile_values() {
  case "${1}" in
    agent) service="agent-api"; container="glm53-solution-b-agent"; port="${GLM53B_AGENT_PORT}"; smoke="smoke_agent.py" ;;
    chat) service="chat-api"; container="glm53-solution-b-chat"; port="${GLM53B_CHAT_PORT}"; smoke="smoke_chat.py" ;;
    *) echo "error: profile must be agent or chat" >&2; exit 64 ;;
  esac
}

health_probe() {
  python3 - "${port}" <<'PY'
import sys
import urllib.request

with urllib.request.urlopen(f"http://127.0.0.1:{int(sys.argv[1])}/health", timeout=15) as response:
    raise SystemExit(0 if response.status == 200 else 1)
PY
}

thermal_gate() {
  if [[ "${GLM53B_THERMAL_READINESS_CONFIRMED}" != "yes" ]]; then
    echo "error: inspect DIMM/CPU/VRM cooling, then set GLM53B_THERMAL_READINESS_CONFIRMED=yes" >&2
    return 67
  fi
  echo "thermal_readiness=confirmed_by_operator"
}

verify_common() {
  "${solution_dir}/scripts/preflight.sh"
  python3 "${solution_dir}/scripts/verify_assets.py" \
    "${GLM53B_MODEL_DIR}" "${GLM53B_TEMPLATE_FILE}"
  for cache in tilelang torch flashinfer sglang hf; do
    mkdir -p -- "${GLM53B_CACHE_ROOT}/${cache}"
    [[ -w "${GLM53B_CACHE_ROOT}/${cache}" ]] || {
      echo "error: cache is not writable: ${GLM53B_CACHE_ROOT}/${cache}" >&2
      return 71
    }
  done
  actual_image="$(docker image inspect "${GLM53B_IMAGE}" --format '{{.Id}}' 2>/dev/null || true)"
  if [[ -z "${actual_image}" ]]; then
    echo "error: image not found; run $0 build" >&2
    return 70
  fi
  docker run --rm --entrypoint "${GLM53B_RUNTIME_PYTHON}" "${GLM53B_IMAGE}" -c \
    'import importlib.metadata as m; print("lsglang="+m.version("lsglang")); print("lk_moe="+m.version("lk_moe")); assert m.version("lsglang") == "1.4.15"'
  compose config --quiet
  echo "verify=passed image_id=${actual_image}"
}

prestart_gate() {
  local selected_running other_running other_container
  selected_running="$(docker inspect "${container}" --format '{{.State.Running}}' 2>/dev/null || true)"
  if [[ "${container}" == "glm53-solution-b-agent" ]]; then
    other_container="glm53-solution-b-chat"
  else
    other_container="glm53-solution-b-agent"
  fi
  other_running="$(docker inspect "${other_container}" --format '{{.State.Running}}' 2>/dev/null || true)"
  if [[ "${other_running}" == "true" ]]; then
    echo "error: the other solution B profile is already running: ${other_container}" >&2
    return 74
  fi
  if [[ "${selected_running}" == "true" ]]; then
    echo "service_already_running=${container}"
    return 0
  fi
  if ss -H -ltn "sport = :${port}" | grep -q .; then
    echo "error: loopback port is already in use: ${port}" >&2
    return 75
  fi
  if nvidia-smi --query-compute-apps=pid --format=csv,noheader | grep -Eq '[0-9]'; then
    echo "error: a GPU compute process already exists; refusing to interfere" >&2
    nvidia-smi >&2
    return 76
  fi
}

wait_ready() {
  local deadline
  deadline=$((SECONDS + GLM53B_READINESS_SECONDS))
  while (( SECONDS < deadline )); do
    if health_probe >/dev/null 2>&1; then
      echo "ready=passed url=http://127.0.0.1:${port}"
      return 0
    fi
    if [[ "$(docker inspect "${container}" --format '{{.State.Running}}' 2>/dev/null || true)" != "true" ]]; then
      echo "error: service exited before readiness" >&2
      compose logs --tail=200 "${service}" >&2 || true
      return 77
    fi
    sleep 10
  done
  echo "error: readiness timeout after ${GLM53B_READINESS_SECONDS}s; container left for inspection" >&2
  compose logs --tail=200 "${service}" >&2 || true
  return 78
}

health_three() {
  local index
  for index in 1 2 3; do
    health_probe
    echo "health_${index}=HTTP_200"
    [[ "${index}" == "3" ]] || sleep 2
  done
}

poststop_gate() {
  local deadline running
  deadline=$((SECONDS + 120))
  while (( SECONDS < deadline )); do
    running="$(docker inspect "${container}" --format '{{.State.Running}}' 2>/dev/null || true)"
    if [[ "${running}" != "true" ]] && ! ss -H -ltn "sport = :${port}" | grep -q .; then
      echo "stop_gate=passed container=${container} port=${port}"
      nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu,power.draw,temperature.gpu --format=csv
      return 0
    fi
    sleep 2
  done
  echo "error: container or port remains active" >&2
  return 79
}

if [[ "${1:-}" == "build" ]]; then
  "${solution_dir}/scripts/preflight.sh"
  docker build --pull=false --tag "${GLM53B_IMAGE}" --file "${solution_dir}/Dockerfile" "${solution_dir}"
  docker image inspect "${GLM53B_IMAGE}" --format 'image_id={{.Id}}'
  exit 0
fi

if [[ "${1:-}" == "verify" ]]; then
  verify_common
  exit 0
fi

profile="${1:-}"
action="${2:-status}"
profile_values "${profile}"

case "${action}" in
  start)
    thermal_gate
    verify_common
    prestart_gate
    compose up -d --no-build "${service}"
    wait_ready
    health_three
    python3 "${solution_dir}/scripts/${smoke}" --port "${port}"
    ;;
  stop)
    compose stop --timeout 120 "${service}"
    poststop_gate
    ;;
  status)
    compose ps
    health_probe 2>/dev/null || true
    nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu,power.draw,temperature.gpu --format=csv
    ;;
  health)
    health_three
    ;;
  smoke)
    python3 "${solution_dir}/scripts/${smoke}" --port "${port}"
    ;;
  logs)
    compose logs --tail="${3:-200}" "${service}"
    ;;
  *)
    echo "usage: $0 build | verify | {agent|chat} {start|stop|status|health|smoke|logs [N]}" >&2
    exit 64
    ;;
esac
