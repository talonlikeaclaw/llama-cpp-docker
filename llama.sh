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
# Allow sourcing for tests without executing main
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--source-only" ]]; then
    return 0 2>/dev/null || exit 0
fi
