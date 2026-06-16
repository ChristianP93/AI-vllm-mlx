#!/usr/bin/env bash
# Verify the GPU prerequisites on the PROD host:
#   1) NVIDIA driver (nvidia-smi)
#   2) Docker
#   3) nvidia-container-toolkit (container that sees the GPU)
set -euo pipefail

ok=0; fail=0
pass() { echo "  ✅ $1"; ok=$((ok+1)); }
ko()   { echo "  ❌ $1"; fail=$((fail+1)); }

echo "== 1. NVIDIA driver =="
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
  nvidia-smi --query-gpu=index,name,memory.total --format=csv,noheader | sed 's/^/     /'
  pass "nvidia-smi works"
else
  ko "nvidia-smi missing or not working — install the NVIDIA driver"
fi

echo "== 2. Docker =="
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  pass "docker available"
else
  ko "docker missing or daemon not running"
fi

echo "== 3. nvidia-container-toolkit =="
if docker info 2>/dev/null | grep -qi 'Runtimes:.*nvidia' || [[ -f /etc/docker/daemon.json ]] && grep -qi nvidia /etc/docker/daemon.json 2>/dev/null; then
  pass "nvidia runtime registered in Docker"
else
  echo "  ⚠️  nvidia runtime not detected in the Docker config (trying the container test anyway)"
fi

echo "== 4. Test: container with --gpus all sees the GPU =="
if docker run --rm --gpus all nvidia/cuda:12.4.1-base-ubuntu22.04 nvidia-smi >/dev/null 2>&1; then
  pass "the container sees the GPU (toolkit OK)"
else
  ko "the container does NOT see the GPU — install/configure nvidia-container-toolkit:
       sudo apt-get install -y nvidia-container-toolkit
       sudo nvidia-ctk runtime configure --runtime=docker
       sudo systemctl restart docker"
fi

echo
echo "Result: ${ok} OK, ${fail} problems."
[[ ${fail} -eq 0 ]] || exit 1
