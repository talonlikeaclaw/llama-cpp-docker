#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${CONFIG_FILE:-$SCRIPT_DIR/config.ini}"
ENV_FILE="$SCRIPT_DIR/.env"

# ---------------------------------------------------------------------------
# Config parser
# ---------------------------------------------------------------------------

# get_config <section> <key>
# Reads the value for <key> from [<section>] in $CONFIG_FILE.
# Returns empty string if not found.
get_config() {
    local section="$1" key="$2"
    awk -F ' *= *' -v section="$section" -v key="$key" '
        /^\[/ { current = substr($0, 2, length($0)-2) }
        current == section {
            k = $1
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
            if (k == key) {
                v = $2
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
                print v
                exit
            }
        }
    ' "$CONFIG_FILE"
}

# get_setting <key> <model>
# Returns the value for <key> from the [<model>] profile,
# falling back to [defaults] if the key is absent in the profile.
get_setting() {
    local key="$1" model="$2"
    local val
    val=$(get_config "$model" "$key")
    if [ -z "$val" ]; then
        val=$(get_config "defaults" "$key")
    fi
    echo "$val"
}

# ---------------------------------------------------------------------------
# GPU / image detection
# ---------------------------------------------------------------------------

# Sets CUDA_AVAILABLE (true/false) and LLAMA_IMAGE.
detect_image() {
    if command -v nvidia-smi &>/dev/null && nvidia-smi &>/dev/null 2>&1; then
        CUDA_AVAILABLE=true
        LLAMA_IMAGE="ghcr.io/ggml-org/llama.cpp:server-cuda"
    else
        CUDA_AVAILABLE=false
        LLAMA_IMAGE="ghcr.io/ggml-org/llama.cpp:server"
    fi
    export CUDA_AVAILABLE LLAMA_IMAGE
}

# ---------------------------------------------------------------------------
# Environment loading and settings export
# ---------------------------------------------------------------------------

# Sources .env if it exists. Exits if LLAMA_MODEL is unset after sourcing.
load_env() {
    if [ -f "$ENV_FILE" ]; then
        set -a
        # shellcheck source=/dev/null
        source "$ENV_FILE"
        set +a
    fi
    if [ -z "${LLAMA_MODEL:-}" ]; then
        echo "Error: LLAMA_MODEL is not set. Run: ./llama.sh select" >&2
        exit 1
    fi
}

# Reads the active model profile and exports all settings as env vars
# for docker compose to consume.
export_settings() {
    local model="$LLAMA_MODEL"

    LLAMA_MODEL_FILE=$(get_setting "filename" "$model")
    if [ -z "$LLAMA_MODEL_FILE" ]; then
        echo "Error: no 'filename' found for model '$model' in config.ini" >&2
        exit 1
    fi

    LLAMA_PORT=$(get_setting "port" "$model")
    LLAMA_CTX_SIZE=$(get_setting "ctx_size" "$model")
    LLAMA_N_GPU_LAYERS=$(get_setting "n_gpu_layers" "$model")
    LLAMA_HOST=$(get_setting "host" "$model")

    # Expand ~ in models directory path (docker compose does not expand it)
    LLAMA_MODELS_DIR="${LLAMA_MODELS_DIR:-$HOME/.llama/models}"
    LLAMA_MODELS_DIR="${LLAMA_MODELS_DIR/#\~/$HOME}"

    export LLAMA_MODEL_FILE LLAMA_PORT LLAMA_CTX_SIZE LLAMA_N_GPU_LAYERS \
           LLAMA_HOST LLAMA_MODELS_DIR
}

# ---------------------------------------------------------------------------
# Docker compose command builder
# ---------------------------------------------------------------------------

# Builds the base docker compose invocation, appending the CUDA overlay
# file when CUDA_AVAILABLE=true.
compose_cmd() {
    local args=("docker" "compose" "--project-name" "llama"
                "-f" "$SCRIPT_DIR/docker-compose.yml")
    if [ "${CUDA_AVAILABLE:-false}" = "true" ]; then
        args+=("-f" "$SCRIPT_DIR/docker-compose.cuda.yml")
    fi
    "${args[@]}" "$@"
}

# ---------------------------------------------------------------------------
# Allow sourcing for tests without executing main
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--source-only" ]]; then
    return 0 2>/dev/null || exit 0
fi
