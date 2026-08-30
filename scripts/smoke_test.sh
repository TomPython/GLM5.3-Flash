#!/usr/bin/env bash
set -euo pipefail

api_base="${API_BASE:-http://127.0.0.1:30000}"
model="${MODEL_NAME:-GLM-5.3-Flash}"

echo "checking ${api_base}/v1/models"
curl --fail --silent --show-error "${api_base}/v1/models"
echo

echo "sending chat completion"
curl --fail --silent --show-error \
  -H 'Content-Type: application/json' \
  -d "{\"model\":\"${model}\",\"messages\":[{\"role\":\"user\",\"content\":\"只回答：40 系混合推理已连通\"}],\"temperature\":0,\"max_tokens\":32,\"stream\":false}" \
  "${api_base}/v1/chat/completions"
echo
