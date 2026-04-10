# llama-cpp-docker

Run a local [llama.cpp](https://github.com/ggml-org/llama.cpp) inference server in Docker with NVIDIA GPU support. Switch between models using a config file and a simple wrapper script.

## Prerequisites

- **Docker** with the Compose v2 plugin (`docker compose version` should work)
- **NVIDIA GPU** with drivers installed
- **nvidia-container-toolkit** for GPU passthrough into Docker:

```bash
sudo pacman -S nvidia-container-toolkit
sudo systemctl restart docker
```

> If you don't have an NVIDIA GPU, the script falls back to CPU-only automatically.

## Setup

**1. Clone this repo and enter the directory:**

```bash
git clone https://github.com/talonlikeaclaw/llama-cpp-docker.git
cd llama-cpp-docker
```

**2. Create your `.env` file from the example:**

```bash
cp .env.example .env
```

**3. Create the models directory:**

```bash
mkdir -p ~/.llama/models
```

**4. Download a model** in GGUF format and place it in `~/.llama/models/`. You can find models on [Hugging Face](https://huggingface.co/models?library=gguf). For example:

```
~/.llama/models/mistral-7b-instruct-v0.2.Q4_K_M.gguf
```

**5. Pull the Docker image:**

```bash
./llama.sh pull
```

This auto-detects whether you have an NVIDIA GPU and pulls the CUDA or CPU image accordingly.

## Usage

**Select a model:**

```bash
./llama.sh select
```

```
Available models:
  1) mistral-7b
  2) llama3-8b
  3) deepseek-r1-14b

Select model [1-3]: 1
Selected: mistral-7b (saved to .env)
```

**Start the server:**

```bash
./llama.sh start
```

The server runs in the background and listens on `http://localhost:8080` with an OpenAI-compatible API.

**Check status:**

```bash
./llama.sh status
```

**Follow logs:**

```bash
./llama.sh logs
```

**Stop the server:**

```bash
./llama.sh stop
```

## Adding a New Model

Add a new section to `config.ini`:

```ini
[my-new-model]
filename = my-new-model.Q4_K_M.gguf
ctx_size = 8192
n_gpu_layers = 35
```

Place the `.gguf` file in `~/.llama/models/`, then run `./llama.sh select` to pick it.

Only `filename` is required — any missing settings fall back to the `[defaults]` section.

## config.ini Reference

```ini
[defaults]
port = 8080          # server port
ctx_size = 4096      # context window size (tokens)
n_gpu_layers = 35    # number of layers to offload to GPU (0 = CPU only)
host = 0.0.0.0       # bind address

[my-model]
filename = my-model.Q4_K_M.gguf   # required: filename in ~/.llama/models/
ctx_size = 8192                    # overrides [defaults]
n_gpu_layers = 40                  # overrides [defaults]
port = 9090                        # overrides [defaults]
```

Any key present in a model's section overrides the same key from `[defaults]`.

## .env Reference

```bash
# Which model profile to use (must match a [section] in config.ini)
LLAMA_MODEL=mistral-7b

# Override the models directory (default: ~/.llama/models)
# LLAMA_MODELS_DIR=/mnt/nas/models
```

`.env` is gitignored — it holds your local settings and is never committed.

## API

The server exposes an OpenAI-compatible API on `http://localhost:8080`. You can point tools like [Open WebUI](https://github.com/open-webui/open-webui), [Continue.dev](https://continue.dev), or any OpenAI SDK at it:

```bash
curl http://localhost:8080/v1/models
```

```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "local",
    "messages": [{"role": "user", "content": "Hello!"}]
  }'
```

## GPU Tuning

`n_gpu_layers` controls how many model layers are offloaded to the GPU. More layers = faster inference but more VRAM used. Set it to a high number (e.g. `99`) to offload everything, or `0` to run fully on CPU.

A rough starting point by VRAM:

| VRAM  | Suggested `n_gpu_layers` for 7B Q4 |
| ----- | ---------------------------------- |
| 6 GB  | 20–28                              |
| 8 GB  | 32–35                              |
| 12 GB | 40+ (all layers)                   |
| 24 GB | 99 (all layers, any 7–13B model)   |

## Commands

| Command             | Description                                     |
| ------------------- | ----------------------------------------------- |
| `./llama.sh select` | Interactively choose the active model           |
| `./llama.sh start`  | Start the server in the background              |
| `./llama.sh stop`   | Stop the server                                 |
| `./llama.sh status` | Show active model and container state           |
| `./llama.sh logs`   | Follow server logs (Ctrl+C to exit)             |
| `./llama.sh pull`   | Pull the correct Docker image for your hardware |
