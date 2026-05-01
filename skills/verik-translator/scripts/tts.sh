#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage:
  tts.sh "<text>" [--out /path/to/out.mp3] [--voice alloy|nova|shimmer|echo|fable|onyx] [--model tts-1|tts-1-hd] [--format mp3|opus|aac|flac]

Default:
  - model:  tts-1
  - voice:  alloy
  - format: mp3
  - out:    ./tts.mp3 (or .<format>)

Notes:
  - OpenAI TTS does not yet have first-class Khmer support; Khmer text is read
    by an English-leaning voice and may sound off. Korean is supported well.
EOF
  exit 2
}

if [[ "${1:-}" == "" || "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
fi

text="${1:-}"
shift || true

model="tts-1"
voice="alloy"
fmt="mp3"
out=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)    out="${2:-}"; shift 2 ;;
    --voice)  voice="${2:-}"; shift 2 ;;
    --model)  model="${2:-}"; shift 2 ;;
    --format) fmt="${2:-}"; shift 2 ;;
    *)
      echo "Unknown arg: $1" >&2; usage ;;
  esac
done

if [[ -z "$text" ]]; then
  echo "Empty text" >&2
  exit 1
fi

if [[ -z "${OPENAI_API_KEY:-}" ]]; then
  echo "Missing OPENAI_API_KEY" >&2
  exit 1
fi

if [[ -z "$out" ]]; then
  out="./tts.${fmt}"
fi

mkdir -p "$(dirname "$out")"

api_base="${OPENAI_BASE_URL:-https://api.openai.com/v1}"
api_base="${api_base%/}"

payload="$(jq -nc \
  --arg model "$model" \
  --arg voice "$voice" \
  --arg input "$text" \
  --arg fmt "$fmt" \
  '{ model: $model, voice: $voice, input: $input, response_format: $fmt }')"

http_code="$(curl -sS -o "$out" -w "%{http_code}" "${api_base}/audio/speech" \
  -H "Authorization: Bearer $OPENAI_API_KEY" \
  -H "Content-Type: application/json" \
  --data "$payload")"

if [[ "$http_code" != "200" ]]; then
  body="$(cat "$out" 2>/dev/null || true)"
  rm -f "$out"
  echo "OpenAI TTS error ($http_code): $body" >&2
  exit 1
fi

echo "$out"
