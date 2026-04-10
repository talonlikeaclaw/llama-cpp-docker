#!/usr/bin/env bats

setup() {
    TMPDIR="$(mktemp -d)"
    export CONFIG_FILE="$TMPDIR/config.ini"
    cat > "$CONFIG_FILE" <<'INIEOF'
[defaults]
port = 8080
ctx_size = 4096
n_gpu_layers = 35
host = 0.0.0.0

[my-model]
filename = my-model.gguf
ctx_size = 8192

[full-model]
filename = full.gguf
ctx_size = 16384
n_gpu_layers = 20
port = 9090
INIEOF
    source "$BATS_TEST_DIRNAME/../llama.sh" --source-only
}

teardown() {
    rm -rf "$TMPDIR"
}

@test "get_config reads port from defaults" {
    run get_config "defaults" "port"
    [ "$status" -eq 0 ]
    [ "$output" = "8080" ]
}

@test "get_config reads filename from profile" {
    run get_config "my-model" "filename"
    [ "$status" -eq 0 ]
    [ "$output" = "my-model.gguf" ]
}

@test "get_config returns empty string for missing key" {
    run get_config "my-model" "port"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "get_setting returns profile value when present" {
    run get_setting "ctx_size" "my-model"
    [ "$status" -eq 0 ]
    [ "$output" = "8192" ]
}

@test "get_setting falls back to defaults when profile key missing" {
    run get_setting "port" "my-model"
    [ "$status" -eq 0 ]
    [ "$output" = "8080" ]
}

@test "get_setting uses profile override over defaults" {
    run get_setting "port" "full-model"
    [ "$status" -eq 0 ]
    [ "$output" = "9090" ]
}

@test "get_setting returns default n_gpu_layers when not in profile" {
    run get_setting "n_gpu_layers" "my-model"
    [ "$status" -eq 0 ]
    [ "$output" = "35" ]
}
