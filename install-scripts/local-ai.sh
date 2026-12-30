#!/usr/bin/env bash
set -euo pipefail

LOCAL_AI_ROOT="${LOCAL_AI_ROOT:-${DOTFILES_LOCAL_AI_ROOT:-$HOME/.local/share/local-ai}}"
LLAMA_DIR="$LOCAL_AI_ROOT/src/llama.cpp"
MODEL_DIR="$LOCAL_AI_ROOT/models"
MODEL_NAME="${DOTFILES_LOCAL_AI_MODEL:-qwen2.5-coder-7b-instruct-q4_k_m.gguf}"
MODEL_NAME_ALIAS="${DOTFILES_LOCAL_AI_MODEL_NAME:-qwen2.5-coder-7b-instruct-q4_k_m}"
MODEL_PATH="$MODEL_DIR/$MODEL_NAME"
MODEL_URL="${DOTFILES_LOCAL_AI_MODEL_URL:-https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main/qwen2.5-coder-7b-instruct-q4_k_m.gguf}"
HOST="${DOTFILES_LOCAL_AI_HOST:-127.0.0.1}"
PORT="${DOTFILES_LOCAL_AI_PORT:-8080}"
THREADS="${DOTFILES_LOCAL_AI_THREADS:-12}"
CONTEXT_SIZE="${DOTFILES_LOCAL_AI_CONTEXT_SIZE:-32768}"

mkdir -p "$MODEL_DIR" "$LOCAL_AI_ROOT/bin"

if ! command -v npm >/dev/null 2>&1; then
  echo "npm is required to install the OpenCode CLI. Ensure Node/NPM is available and rerun this script."
  exit 1
fi

if ! command -v opencode >/dev/null 2>&1; then
  echo "=== Installing OpenCode CLI ==="
  npm config set allow-scripts='@opencode/cli' --location=user || true
  npm install -g --allow-scripts='@opencode/cli' @opencode/cli || npm install -g @opencode/cli
fi

if ! command -v git >/dev/null 2>&1; then
  echo "git is required. Install it first and rerun this script."
  exit 1
fi

if [[ -e "$LLAMA_DIR" && ! -d "$LLAMA_DIR/.git" ]]; then
  echo "A non-repository directory already exists at $LLAMA_DIR. Refusing to overwrite it."
  exit 1
fi

if [[ ! -d "$LLAMA_DIR/.git" ]]; then
  echo "=== Cloning llama.cpp ==="
  git clone --depth 1 https://github.com/ggml-org/llama.cpp.git "$LLAMA_DIR"
fi

LLAMA_BIN="$LLAMA_DIR/build/bin/llama-server"
if [[ ! -x "$LLAMA_BIN" ]]; then
  echo "=== Building llama.cpp ==="
  if command -v cmake >/dev/null 2>&1; then
    CMAKE_ARGS=(-DGGML_NATIVE=ON -DLLAMA_CURL=OFF)
    if command -v nvidia-smi >/dev/null 2>&1; then
      CMAKE_ARGS+=(-DGGML_CUDA=ON)
    fi
    cmake -S "$LLAMA_DIR" -B "$LLAMA_DIR/build" "${CMAKE_ARGS[@]}"
    cmake --build "$LLAMA_DIR/build" --config Release --parallel
  else
    echo "cmake is required to build llama.cpp. Install cmake and rerun this script."
    exit 1
  fi
fi

if [[ ! -s "$MODEL_PATH" ]]; then
  echo "=== Downloading local model ==="
  rm -f "$MODEL_PATH"
  curl -L --fail --retry 3 --retry-delay 2 "$MODEL_URL" -o "$MODEL_PATH"
fi

cat > "$LOCAL_AI_ROOT/start-local-llm.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
MODEL_PATH="$MODEL_PATH"
LLAMA_BIN="$LLAMA_BIN"
if [[ ! -x "$LLAMA_BIN" ]]; then
  echo "llama-server not built yet. Run: $LOCAL_AI_ROOT/src/llama.cpp/build/bin/llama-server --help"
  exit 1
fi
if [[ ! -f "$MODEL_PATH" ]]; then
  echo "Model not found at $MODEL_PATH"
  exit 1
fi
exec "\$LLAMA_BIN" \
  --model "\$MODEL_PATH" \
  --host "$HOST" \
  --port "$PORT" \
  --ctx-size "$CONTEXT_SIZE" \
  --threads "$THREADS" \
  --n-gpu-layers 999
EOF
chmod +x "$LOCAL_AI_ROOT/start-local-llm.sh"

mkdir -p "$HOME/.config/opencode"
cat > "$HOME/.config/opencode/opencode.jsonc" <<EOF
{
  "$schema": "https://opencode.ai/config.schema.json",
  // Keep local llama.cpp as the default provider so this repo stays privacy-first.
  "provider": "local-llama",
  "model": "qwen2.5-coder-7b-instruct-q4_k_m",
  "providers": {
    "local-llama": {
      "type": "openai",
      "baseURL": "http://127.0.0.1:8080/v1",
      "apiKey": "local-only",
      "models": [
        "qwen2.5-coder-7b-instruct-q4_k_m",
        "llama-3.1-8b-instruct-q4_k_m"
      ]
    },
    // Optional GitHub Copilot connection.
    // Export GITHUB_TOKEN before launching OpenCode if you want to use this provider.
    "copilot": {
      "type": "openai",
      "baseURL": "https://api.githubcopilot.com",
      "apiKey": "${GITHUB_TOKEN}",
      "models": [
        "gpt-4o",
        "o3",
        "claude-sonnet-4"
      ]
    }
  }
}
EOF

cat > "$LOCAL_AI_ROOT/README.txt" <<EOF
Local-only AI setup

- llama.cpp source: $LLAMA_DIR
- model: $MODEL_PATH
- launcher: $LOCAL_AI_ROOT/start-local-llm.sh
- API endpoint: http://$HOST:$PORT/v1

Launch locally with:
  $LOCAL_AI_ROOT/start-local-llm.sh
EOF

printf '\n=== Local AI ready ===\n'
printf 'llama.cpp: %s\n' "$LLAMA_DIR"
printf 'model: %s\n' "$MODEL_PATH"
printf 'OpenCode model alias: %s\n' "$MODEL_NAME_ALIAS"
printf 'launcher: %s\n' "$LOCAL_AI_ROOT/start-local-llm.sh"
printf 'OpenCode should point to: http://%s:%s/v1\n' "$HOST" "$PORT"
