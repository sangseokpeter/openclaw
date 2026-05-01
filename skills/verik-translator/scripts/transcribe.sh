#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage:
  transcribe.sh <audio-file> [--model whisper-1] [--out /path/to/out.txt] [--language ko|km|en|...] [--prompt "hint"]

Default:
  - model:    whisper-1
  - language: auto-detect (no --language flag passed to OpenAI)
  - out:      <input>.txt
EOF
  exit 2
}

if [[ "${1:-}" == "" || "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
fi

in="${1:-}"
shift || true

model="whisper-1"
out=""
language=""
prompt=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --model)    model="${2:-}"; shift 2 ;;
    --out)      out="${2:-}"; shift 2 ;;
    --language) language="${2:-}"; shift 2 ;;
    --prompt)   prompt="${2:-}"; shift 2 ;;
    *)
      echo "Unknown arg: $1" >&2; usage ;;
  esac
done

if [[ ! -f "$in" ]]; then
  echo "File not found: $in" >&2
  exit 1
fi

if [[ -z "${OPENAI_API_KEY:-}" ]]; then
  echo "Missing OPENAI_API_KEY" >&2
  exit 1
fi

if [[ -z "$out" ]]; then
  out="${in%.*}.txt"
fi

mkdir -p "$(dirname "$out")"

api_base="${OPENAI_BASE_URL:-https://api.openai.com/v1}"
api_base="${api_base%/}"

curl -sS "${api_base}/audio/transcriptions" \
  -H "Authorization: Bearer $OPENAI_API_KEY" \
  -H "Accept: application/json" \
  -F "file=@${in}" \
  -F "model=${model}" \
  -F "response_format=text" \
  ${language:+-F "language=${language}"} \
  ${prompt:+-F "prompt=${prompt}"} \
  >"$out"

echo "$out"
