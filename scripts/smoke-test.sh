#!/usr/bin/env bash
# Smoke test: send a chat completion through LiteLLM to the active backend.
# Uses the master key by default (for a real test, create a virtual key first).
set -euo pipefail

cd "$(dirname "$0")/.."
if [[ -f .env ]]; then
  set -a; source .env; set +a
fi

LITELLM_PORT="${LITELLM_PORT:-4000}"
# You can pass a virtual key as the 1st argument; otherwise the master key is used.
KEY="${1:-${LITELLM_MASTER_KEY:?LITELLM_MASTER_KEY not set}}"
URL="http://localhost:${LITELLM_PORT}/v1/chat/completions"

MODEL="${SERVED_MODEL_NAME:?SERVED_MODEL_NAME not set}"
echo ">> POST ${URL}  (model: ${MODEL})"
curl -sS "${URL}" \
  -H "Authorization: Bearer ${KEY}" \
  -H "Content-Type: application/json" \
  -d "{
    \"model\": \"${MODEL}\",
    \"messages\": [{\"role\": \"user\", \"content\": \"Reply only: ok\"}],
    \"max_tokens\": 16
  }" | python3 -m json.tool
