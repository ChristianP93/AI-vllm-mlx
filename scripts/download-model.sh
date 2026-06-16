#!/usr/bin/env bash
# Pre-download the model weights into the HOST's HuggingFace cache, showing
# progress (a bar with a percentage for each file).
#
# Staging/Mac: the host cache (~/.cache/huggingface) is the one used by
# mlx_lm.server, so after the download `make mlx` starts right away (no wait).
#
# Usage:  ./scripts/download-model.sh [MODEL_ID]
#         (without an argument it uses MLX_MODEL, then MODEL_ID from .env)
set -euo pipefail

cd "$(dirname "$0")/.."
if [[ -f .env ]]; then set -a; source .env; set +a; fi

MODEL="${1:-${MLX_MODEL:-${MODEL_ID:?MODEL_ID/MLX_MODEL not set}}}"
VENV="${VENV:-.venv}"
PY="${VENV}/bin/python"
[[ -x "$PY" ]] || PY="python3"

if ! "$PY" -c "import huggingface_hub" 2>/dev/null; then
  echo "ERROR: huggingface_hub not available. Run first:  make setup-mac" >&2
  exit 1
fi

echo ">> Downloading '${MODEL}' into the host's HF cache (~/.cache/huggingface)"
# HF_HUB_DISABLE_XET=1: use the classic HTTP download instead of the Xet backend.
# Xet tends to stall on large models and writes to a separate cache that is
# hard to measure; with HTTP the bytes go straight into the repo blobs,
# monotonically -> precise and reliable percentage.
HF_HUB_DISABLE_XET=1 HF_TOKEN="${HF_TOKEN:-}" "$PY" -u - "$MODEL" <<'PY'
import os, sys, threading
from huggingface_hub import snapshot_download, HfApi
from huggingface_hub.constants import HF_HUB_CACHE

model = sys.argv[1]
token = os.environ.get("HF_TOKEN") or None

total = 0
try:
    info = HfApi().model_info(model, token=token, files_metadata=True)
    total = sum((f.size or 0) for f in info.siblings)
    print(f"Repo: {len(info.siblings)} files | total ~ {total/1e9:.2f} GB", flush=True)
except Exception as e:
    print(f"(metadata not available: {e})", flush=True)

# With classic HTTP the bytes (including in-progress .incomplete files) go into
# the repo blobs: measuring that folder gives a monotonic, reliable percentage.
blobs_dir = os.path.join(HF_HUB_CACHE, "models--" + model.replace("/", "--"), "blobs")

def on_disk(_=None):
    s = 0
    for root, _, files in os.walk(blobs_dir):
        for f in files:
            fp = os.path.join(root, f)
            try:
                if not os.path.islink(fp):
                    s += os.path.getsize(fp)
            except OSError:
                pass
    return s

result = {}
done = threading.Event()
def worker():
    try:
        result["path"] = snapshot_download(repo_id=model, token=token)
    except Exception as e:
        result["error"] = e
    finally:
        done.set()

threading.Thread(target=worker, daemon=True).start()

W = 40
while not done.wait(2.0):
    cur = on_disk()
    if total > 0:
        pct = min(cur / total * 100, 100.0)
        bar = "#" * int(W * pct / 100) + "-" * (W - int(W * pct / 100))
        print(f"\r[{bar}] {pct:5.1f}%  {cur/1e9:6.2f}/{total/1e9:.2f} GB", end="", flush=True)
    else:
        print(f"\r  scaricati {cur/1e9:.2f} GB", end="", flush=True)

if "error" in result:
    print(f"\nERROR: {result['error']}", file=sys.stderr)
    sys.exit(1)

if total > 0:
    print(f"\r[{'#'*W}] 100.0%  {total/1e9:.2f}/{total/1e9:.2f} GB", flush=True)
else:
    print(flush=True)
print(f"OK: weights available at {result.get('path')}", flush=True)
PY
