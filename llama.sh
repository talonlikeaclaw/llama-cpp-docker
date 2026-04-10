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
# Commands
# ---------------------------------------------------------------------------

cmd_start() {
    load_env
    export_settings
    detect_image
    mkdir -p "$LLAMA_MODELS_DIR"
    echo "Starting llama-server"
    echo "  Model:      $LLAMA_MODEL ($LLAMA_MODEL_FILE)"
    echo "  Image:      $LLAMA_IMAGE"
    echo "  Port:       $LLAMA_PORT"
    echo "  GPU layers: $LLAMA_N_GPU_LAYERS"
    echo "  Models dir: $LLAMA_MODELS_DIR"
    compose_cmd up -d
    echo ""
    echo "Server running at http://localhost:$LLAMA_PORT"
}

cmd_stop() {
    docker compose --project-name llama down
}

cmd_status() {
    if [ -f "$ENV_FILE" ]; then
        set -a
        # shellcheck source=/dev/null
        source "$ENV_FILE" 2>/dev/null || true
        set +a
    fi
    echo "Active model: ${LLAMA_MODEL:-not set}"
    echo ""
    docker compose --project-name llama ps 2>/dev/null || echo "No container running"
}

cmd_logs() {
    docker compose --project-name llama logs -f
}

cmd_pull() {
    detect_image
    echo "Pulling $LLAMA_IMAGE..."
    docker pull "$LLAMA_IMAGE"
}

cmd_select() {
    # Collect all section names except [defaults]
    local profiles=()
    while IFS= read -r line; do
        profiles+=("$line")
    done < <(grep -E '^\[' "$CONFIG_FILE" | grep -v '^\[defaults\]' | sed 's/^\[//;s/\]$//')

    if [ ${#profiles[@]} -eq 0 ]; then
        echo "No model profiles found in config.ini" >&2
        exit 1
    fi

    echo "Available models:"
    local i=1
    for profile in "${profiles[@]}"; do
        echo "  $i) $profile"
        ((i++))
    done

    local choice
    read -r -p "Select model [1-${#profiles[@]}]: " choice

    if ! [[ "$choice" =~ ^[0-9]+$ ]] || [ "$choice" -lt 1 ] || [ "$choice" -gt ${#profiles[@]} ]; then
        echo "Invalid selection" >&2
        exit 1
    fi

    local selected="${profiles[$((choice - 1))]}"

    # Preserve LLAMA_MODELS_DIR line if already set in .env
    local models_dir_line=""
    if [ -f "$ENV_FILE" ]; then
        models_dir_line=$(grep '^LLAMA_MODELS_DIR=' "$ENV_FILE" 2>/dev/null || true)
    fi

    {
        echo "LLAMA_MODEL=$selected"
        if [ -n "$models_dir_line" ]; then
            echo "$models_dir_line"
        fi
    } > "$ENV_FILE"

    echo "Selected: $selected (saved to .env)"
}

# ---------------------------------------------------------------------------
# Allow sourcing for tests without executing main
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--source-only" ]]; then
    return 0 2>/dev/null || exit 0
fi

usage() {
    cat <<EOF
Usage: $(basename "$0") <command>

Commands:
  start   Start the llama server with the active model
  stop    Stop the llama server
  status  Show server status and active model
  logs    Follow server logs
  select  Interactively select the active model
  pull    Pull the Docker image for this platform
EOF
}

case "${1:-}" in
    start)  cmd_start ;;
    stop)   cmd_stop ;;
    status) cmd_status ;;
    logs)   cmd_logs ;;
    select) cmd_select ;;
    pull)   cmd_pull ;;
    *)      usage; exit 1 ;;
esac
