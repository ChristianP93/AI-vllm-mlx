#!/usr/bin/env bash
# Start NATIVE mlx_lm.server on Mac (Apple Silicon) using the Metal GPU.
# LiteLLM (in Docker) reaches it via host.docker.internal:${MLX_PORT}.
set -euo pipefail

cd "$(dirname "$0")/.."

# Load .env if present.
if [[ -f .env ]]; then
  set -a; source .env; set +a
fi

MLX_MODEL="${MLX_MODEL:-${MODEL_ID:?MODEL_ID or MLX_MODEL not set}}"
MLX_PORT="${MLX_PORT:-8080}"
VENV="${VENV:-.venv}"

# Use the venv if it exists (created by `make setup-mac`).
if [[ -x "${VENV}/bin/python" ]]; then
  PY="${VENV}/bin/python"
else
  PY="python3"
fi

if ! "${PY}" -c "import mlx_lm" 2>/dev/null; then
  echo "ERROR: mlx-lm not installed. Run first:  make setup-mac" >&2
  exit 1
fi

echo ">> MLX serve  model=${MLX_MODEL}  port=${MLX_PORT}"
echo ">> Binds to 0.0.0.0 to be reachable from the LiteLLM container."
# Bind to 0.0.0.0 so host.docker.internal (from the container) reaches here.
exec "${PY}" -m mlx_lm server \
  --model "${MLX_MODEL}" \
  --host 0.0.0.0 \
  --port "${MLX_PORT}"
