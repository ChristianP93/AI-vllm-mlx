# =============================================================================
#  LLM serving
#    staging = Mac + native MLX (Metal GPU) + LiteLLM/Postgres/Phoenix in Docker
#    prod    = Linux + NVIDIA + vLLM + LiteLLM/Postgres/Phoenix in Docker
# =============================================================================
SHELL := /bin/bash

# Load .env (if present) and export the variables to child commands.
ifneq (,$(wildcard ./.env))
include .env
export
endif

VENV          ?= .venv
# Python for the MLX venv: prefers 3.12/3.13 (recent mlx-lm releases don't support 3.9).
PYTHON        ?= $(shell command -v python3.12 2>/dev/null || command -v python3.13 2>/dev/null || echo python3)
MLX_PORT      ?= 8080
VLLM_PORT     ?= 8000
LITELLM_PORT  ?= 4000
PHOENIX_PORT  ?= 6006

COMPOSE_BASE := docker compose -f compose.yaml
COMPOSE_PROD := docker compose -f compose.yaml -f compose.prod.yaml

.DEFAULT_GOAL := help

# -----------------------------------------------------------------------------
.PHONY: help
help: ## Show this help
	@echo "Available targets:"
	@grep -hE '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
	  | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

.PHONY: env
env: ## Create .env from .env.example if missing
	@test -f .env || (cp .env.example .env && echo "Created .env — customize it (keys/secrets)!")

# ----------------------------- STAGING (Mac) ---------------------------------
.PHONY: setup-mac
setup-mac: ## (Mac) Create the venv (modern Python) and install the latest mlx-lm
	$(PYTHON) -m venv $(VENV)
	$(VENV)/bin/pip install --upgrade pip
	$(VENV)/bin/pip install -U mlx-lm
	@$(VENV)/bin/python --version
	@echo "OK — now: make staging  (in another terminal) make mlx"

.PHONY: download
download: ## (Mac) Pre-download the MLX model into the HF cache with progress (override: MODEL=...)
	./scripts/download-model.sh $(MODEL)

.PHONY: mlx
mlx: ## (Mac) Start native mlx_lm.server (foreground)
	./scripts/mlx-serve.sh

.PHONY: staging
staging: env ## (Mac) Start EVERYTHING: containers (Postgres+LiteLLM+Phoenix) + native MLX (foreground)
	BACKEND_MODEL=default_model BACKEND_URL=http://host.docker.internal:$(MLX_PORT) $(COMPOSE_BASE) up -d
	@echo ""
	@echo "Containers up:  LiteLLM http://localhost:$(LITELLM_PORT)   Phoenix http://localhost:$(PHOENIX_PORT)"
	@echo "Starting native MLX (foreground). Ctrl+C stops MLX; then 'make staging-down' for the containers."
	@echo ""
	@$(MAKE) --no-print-directory mlx

.PHONY: staging-services
staging-services: env ## (Mac) Start ONLY the containers (without MLX), to launch MLX separately
	BACKEND_MODEL=default_model BACKEND_URL=http://host.docker.internal:$(MLX_PORT) $(COMPOSE_BASE) up -d
	@echo "Containers up. Start the model whenever you want:  make mlx"

.PHONY: staging-down
staging-down: ## (Mac) Stop the containers (Postgres+LiteLLM+Phoenix). Does NOT stop MLX!
	$(COMPOSE_BASE) down
	@echo ""
	@echo "Containers stopped. MLX runs NATIVELY: stop it with Ctrl+C in the 'make mlx' terminal."

# ------------------------------- PROD (NVIDIA) -------------------------------
.PHONY: check-gpu
check-gpu: ## (Prod) Verify NVIDIA driver + nvidia-container-toolkit
	./scripts/check-gpu.sh

.PHONY: download-prod
download-prod: ## (Prod) Pre-download MODEL_ID into the hf-cache Docker volume, with progress
	docker run --rm -t \
	  -e HF_HUB_DISABLE_XET=1 \
	  -e HF_TOKEN="$(HF_TOKEN)" -e DL_MODEL="$(MODEL_ID)" \
	  -v llm-serving_hf-cache:/root/.cache/huggingface \
	  --entrypoint python vllm/vllm-openai:latest \
	  -c "import os; from huggingface_hub import snapshot_download; snapshot_download(os.environ['DL_MODEL'], token=os.environ.get('HF_TOKEN') or None)"

.PHONY: prod
prod: env ## (Prod) Start vLLM + LiteLLM + Postgres + Phoenix
	BACKEND_MODEL=$(SERVED_MODEL_NAME) BACKEND_URL=http://vllm:$(VLLM_PORT) $(COMPOSE_PROD) up -d
	@echo ""
	@echo "Stack up:  LiteLLM http://localhost:$(LITELLM_PORT)   Phoenix http://localhost:$(PHOENIX_PORT)"

.PHONY: prod-down
prod-down: ## (Prod) Stop the prod stack
	$(COMPOSE_PROD) down

# --------------------------------- COMMON ------------------------------------
.PHONY: smoke-test
smoke-test: ## Test: chat completion via LiteLLM (usage: make smoke-test [KEY=sk-...])
	./scripts/smoke-test.sh $(KEY)

.PHONY: traces
traces: ## Print the Phoenix UI URL
	@echo "Phoenix UI: http://localhost:$(PHOENIX_PORT)"

.PHONY: logs
logs: ## Follow the container logs (usage: make logs [S=litellm])
	$(COMPOSE_BASE) logs -f $(S)

.PHONY: ps
ps: ## Container status
	$(COMPOSE_BASE) ps

.PHONY: config
config: ## Validate and print the resolved compose config (prod)
	BACKEND_URL=http://vllm:$(VLLM_PORT) $(COMPOSE_PROD) config

.PHONY: clean
clean: ## Stop everything and REMOVE the volumes (Postgres + model cache!)
	$(COMPOSE_PROD) down -v
