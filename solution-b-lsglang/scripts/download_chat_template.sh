#!/usr/bin/env bash
set -euo pipefail

revision="b4734de4facf877f85769a911abafc5283eab3d9"
expected_sha="172dc74a35e1752df75ecfb2b2cf9326d2852bb1379868ebeec9571654489679"
template_url="https://huggingface.co/zai-org/GLM-5.2/resolve/${revision}/chat_template.jinja"
destination="${GLM53B_TEMPLATE_FILE:-}"

if [[ -z "${destination}" && -f "$(dirname "${BASH_SOURCE[0]}")/../.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$(dirname "${BASH_SOURCE[0]}")/../.env"
  set +a
  destination="${GLM53B_TEMPLATE_FILE:-}"
fi

if [[ -z "${destination}" ]]; then
  echo "error: set GLM53B_TEMPLATE_FILE or configure it in solution-b-lsglang/.env" >&2
  exit 64
fi

command -v curl >/dev/null
command -v sha256sum >/dev/null
mkdir -p -- "$(dirname -- "${destination}")"
temporary="$(mktemp "${destination}.tmp.XXXXXX")"
trap 'rm -f -- "${temporary}"' EXIT

curl --fail --location --retry 3 --output "${temporary}" "${template_url}"
printf '%s  %s\n' "${expected_sha}" "${temporary}" | sha256sum --check --status
mv -- "${temporary}" "${destination}"
trap - EXIT

echo "template_revision=${revision}"
echo "template_sha256=${expected_sha}"
echo "template_file=${destination}"
