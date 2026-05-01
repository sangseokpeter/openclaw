#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage:
  translate-voice.sh <audio-file> [--out-dir <dir>] [--target ko|km|en] [--voice alloy|nova|shimmer|echo|fable|onyx] [--provider auto|claude|gemini]

End-to-end pipeline:
  audio -> Whisper STT -> Claude/Gemini translate -> OpenAI TTS

Outputs (in --out-dir, defaults to the audio file's directory):
  <basename>.transcript.txt   (original transcript)
  <basename>.translated.txt   (translated text)
  <basename>.translated.mp3   (translated voice)
EOF
  exit 2
}

if [[ "${1:-}" == "" || "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
fi

in="${1:-}"
shift || true

out_dir=""
target=""
voice="alloy"
provider="auto"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out-dir)  out_dir="${2:-}"; shift 2 ;;
    --target)   target="${2:-}"; shift 2 ;;
    --voice)    voice="${2:-}"; shift 2 ;;
    --provider) provider="${2:-}"; shift 2 ;;
    *)
      echo "Unknown arg: $1" >&2; usage ;;
  esac
done

if [[ ! -f "$in" ]]; then
  echo "File not found: $in" >&2
  exit 1
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
base_name="$(basename "${in%.*}")"
if [[ -z "$out_dir" ]]; then
  out_dir="$(dirname "$in")"
fi
mkdir -p "$out_dir"

transcript_path="$out_dir/$base_name.transcript.txt"
translated_txt_path="$out_dir/$base_name.translated.txt"
translated_mp3_path="$out_dir/$base_name.translated.mp3"

echo "[1/3] Transcribing $in ..." >&2
"$script_dir/transcribe.sh" "$in" --out "$transcript_path" >/dev/null
transcript="$(cat "$transcript_path")"

if [[ -z "$transcript" ]]; then
  echo "Whisper returned empty transcript" >&2
  exit 1
fi

echo "[2/3] Translating ..." >&2
translate_args=("$transcript" --provider "$provider")
if [[ -n "$target" ]]; then
  translate_args+=(--target "$target")
fi
translated="$("$script_dir/translate.sh" "${translate_args[@]}")"
printf '%s\n' "$translated" >"$translated_txt_path"

echo "[3/3] Synthesizing voice ..." >&2
"$script_dir/tts.sh" "$translated" --out "$translated_mp3_path" --voice "$voice" >/dev/null

cat <<EOF
$transcript_path
$translated_txt_path
$translated_mp3_path
EOF
