# LLM serving — staging (MLX) & prod (vLLM)

Serve a HuggingFace model behind an **identical OpenAI-compatible contract** across
all environments, fronted by a **LiteLLM** gateway (virtual keys + auth) and with
**Arize Phoenix** observability.

```
Client (OpenAI SDK)
   │  Authorization: Bearer <virtual-key>
   ▼
LiteLLM  :4000  ── OpenAI API, virtual keys (Postgres)
   │                         └─(OTLP traces)─► Phoenix :6006 ─► Postgres (DB "phoenix")
   ▼  BACKEND_URL
 ┌──────────────────────────┬───────────────────────────────┐
 │ STAGING (Mac, native)     │ PROD (Linux + NVIDIA, Docker)  │
 │ mlx_lm.server :8080       │ vLLM OpenAI server :8000       │
 │ Metal GPU                 │ GPU via nvidia-container-toolkit│
 └──────────────────────────┴───────────────────────────────┘
```

The client **always** calls `http://<host>:4000/v1` using the value of
`SERVED_MODEL_NAME` as the `model`. What sits behind it (MLX or vLLM) is
transparent: only `BACKEND_URL` changes.

---

## Prerequisites

**Common:** Docker + Docker Compose.

**Staging (Mac):** Apple Silicon, **Python 3.12** (recent `mlx-lm` releases don't support 3.9), Docker Desktop running.
> MLX runs **natively** on the Mac to use the Metal GPU: a Docker container on Mac
> does **not** have GPU access, so the model is not containerized in staging.

**Prod (Linux):** NVIDIA GPU + **NVIDIA driver** + **nvidia-container-toolkit**.
```bash
# Toolkit installation (Ubuntu/Debian)
sudo apt-get install -y nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
make check-gpu        # verify driver + toolkit + GPU access from the container
```
The toolkit acts as a bridge: it mounts the `/dev/nvidia*` devices and the driver
libraries into the container when you use `--gpus`/`deploy.devices`. Without it,
vLLM can't see the GPU.

---

## Quickstart

```bash
make env          # create .env from .env.example  →  CUSTOMIZE keys/secrets
```
Set at least: `MODEL_ID`, `LITELLM_MASTER_KEY`, `POSTGRES_PASSWORD`,
`DATABASE_URL`/`PHOENIX_SQL_DATABASE_URL` (same password), and `HF_TOKEN` if the
model is gated.

### Staging (Mac + MLX)
```bash
make setup-mac    # one-time: venv + mlx-lm
make download     # (recommended) pre-download the weights with a progress bar
make staging      # start EVERYTHING: containers (LiteLLM+Postgres+Phoenix) + native MLX (foreground)
make smoke-test   # in ANOTHER terminal: end-to-end check
```
> **When is the model downloaded?** `mlx_lm.server` downloads the weights **at startup**,
> before opening the port: while it downloads, calls return "Connection error". With
> `make download` you do it beforehand (it shows the %), so `make mlx` then starts right away.
> In staging the weights go into the host's HF cache (`~/.cache/huggingface`).
> `make staging` occupies the terminal with MLX logs (foreground). `Ctrl+C` stops
> MLX; the containers keep running and are stopped with `make staging-down`.
> Want the containers without MLX (to launch it separately)? Use `make staging-services`.

### Prod (Linux + NVIDIA + vLLM)
```bash
make check-gpu     # verify GPU prerequisites
make download-prod # (recommended) pre-download the weights into the hf-cache volume, with %
make prod          # start vLLM (GPU) + LiteLLM + Postgres + Phoenix
make smoke-test    # end-to-end check (wait for the model to load)
```

---

## Virtual keys (LiteLLM)

The `LITELLM_MASTER_KEY` is for administration only. For clients, create virtual keys:
```bash
curl http://localhost:4000/key/generate \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H "Content-Type: application/json" \
  -d '{"models": ["<SERVED_MODEL_NAME>"], "max_budget": 10}'
# -> use the returned "key" as the clients' Bearer token
```

## Observability (Phoenix)

UI at <http://localhost:6006> (`make traces`). The traces for every request
(prompt, output, latency, tokens, tool calls) arrive automatically from LiteLLM
via the `arize_phoenix` callback, persisted to Postgres (DB `phoenix`).

---

## Useful commands
```bash
make help         # list targets
make logs S=vllm  # logs of a single service
make ps           # container status
make config       # validate the resolved compose config (prod)
make clean        # STOP + remove the volumes (Postgres + model cache!)
```

## Tuning / troubleshooting (prod)
Everything via `.env`:
- **Multi-GPU:** `GPU_COUNT=N` and `TENSOR_PARALLEL_SIZE=N`.
- **OOM / VRAM:** lower `MAX_MODEL_LEN` and/or `GPU_MEMORY_UTILIZATION`.
- **Quantized model:** `QUANTIZATION=awq|gptq|fp8`.
- **Gated model** (e.g. Llama): set `HF_TOKEN`.
- **GPU not seen by the container:** re-run `make check-gpu`.
- **Slow startup:** the first load downloads the weights (cached in the `hf-cache`
  volume); subsequent restarts are fast.

## Structure
```
.env.example            # all variables documented
Makefile                # staging/prod orchestration
compose.yaml            # BASE: postgres + phoenix + litellm
compose.prod.yaml       # prod override: vLLM with GPU
litellm/config.yaml     # gateway: model_list + Phoenix callback
scripts/
  download-model.sh     # pre-download weights with progress (Mac/host)
  mlx-serve.sh          # start native MLX (Mac)
  check-gpu.sh          # verify GPU prerequisites (prod)
  smoke-test.sh         # end-to-end test via LiteLLM
  postgres-init/        # create dedicated users+DBs (litellm, phoenix) on first start
```
