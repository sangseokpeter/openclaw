#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage:
  translate.sh "<text>" [--target ko|km|en] [--provider auto|claude|gemini] [--model <id>] [--with-romanization]

Auto-detects source language. Default target:
  source = km|en  -> target = ko
  source = ko     -> target = km
EOF
  exit 2
}

if [[ "${1:-}" == "" || "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
fi

text="${1:-}"
shift || true

target=""
provider="auto"
model=""
with_romanization="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      target="${2:-}"; shift 2 ;;
    --provider)
      provider="${2:-}"; shift 2 ;;
    --model)
      model="${2:-}"; shift 2 ;;
    --with-romanization)
      with_romanization="true"; shift 1 ;;
    *)
      echo "Unknown arg: $1" >&2; usage ;;
  esac
done

if [[ -z "$text" ]]; then
  echo "Empty text" >&2
  exit 1
fi

build_system_prompt() {
  local tgt_hint="$1"
  local rom="$2"
  cat <<EOF
You are a real-time chat translator between Korean speakers and Cambodian
students who are learning Korean. The two of them are texting each other on
Telegram in everyday situations (school, food, weather, plans, feelings).

Languages in scope: Korean (ko), Khmer (km), English (en).

Translation rules — follow ALL of them:

1. Detect the source language from the text. Map it to a target as follows
   unless the user has overridden the target:
   - Khmer source  -> Korean target
   - English source -> Korean target
   - Korean source  -> Khmer target
   ${tgt_hint}

2. ALWAYS output in a natural, conversational/spoken register.
   - Korean: 친근한 반말 또는 부드러운 -요 체. NEVER 격식체 (-합니다 / -습니다).
     If the source is clearly polite, use 친한 사이 존댓말 (-요).
   - Khmer: daily-chat Khmer, not literary or court Khmer. Use casual particles
     ($ហ្នឹង / ហើយ / ទេ$) where natural. Address the other person as a friend
     ($បង / អូន / មិត្ត$) when needed; do not invent honorifics.
   - English: casual texting English, contractions OK, no formal letter style.

3. Preserve emoji, names, numbers, brand names, and slang verbatim if they
   have no good equivalent.

4. Output ONLY the translated text. No preamble, no quotes, no language tags,
   no explanation. ${rom}

5. If the input is already in the target language, repeat it as-is.

6. If the input is mixed-language, translate the dominant non-target portions
   and keep target-language portions as-is.
EOF
}

target_hint=""
case "$target" in
  ko|km|en)
    target_hint="The user has explicitly forced the target language to: $target. Use that as the target." ;;
  "")
    target_hint="" ;;
  *)
    echo "Invalid --target: $target (must be ko|km|en)" >&2
    exit 2 ;;
esac

rom_hint=""
if [[ "$with_romanization" == "true" ]]; then
  rom_hint="After the translation, add ONE blank line, then a romanization of the translation in parentheses."
fi

system_prompt="$(build_system_prompt "$target_hint" "$rom_hint")"

call_claude() {
  local m="${model:-claude-sonnet-4-6}"
  local base="${ANTHROPIC_BASE_URL:-https://api.anthropic.com}"
  base="${base%/}"

  if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
    return 2
  fi

  local payload
  payload="$(jq -nc \
    --arg model "$m" \
    --arg sys "$system_prompt" \
    --arg user "$text" \
    '{
      model: $model,
      max_tokens: 1024,
      system: $sys,
      messages: [ { role: "user", content: $user } ]
    }')"

  local resp http_code body
  resp="$(curl -sS -w "\n%{http_code}" "${base}/v1/messages" \
    -H "x-api-key: $ANTHROPIC_API_KEY" \
    -H "anthropic-version: 2023-06-01" \
    -H "content-type: application/json" \
    --data "$payload")" || return 1

  http_code="$(printf '%s\n' "$resp" | tail -n 1)"
  body="$(printf '%s\n' "$resp" | sed '$d')"

  if [[ "$http_code" != "200" ]]; then
    echo "Claude API error ($http_code): $body" >&2
    return 1
  fi

  printf '%s' "$body" | jq -r '.content[0].text // empty'
}

call_gemini() {
  local m="${model:-gemini-2.5-flash}"
  local base="${GEMINI_BASE_URL:-https://generativelanguage.googleapis.com}"
  base="${base%/}"

  if [[ -z "${GEMINI_API_KEY:-}" ]]; then
    return 2
  fi

  local payload
  payload="$(jq -nc \
    --arg sys "$system_prompt" \
    --arg user "$text" \
    '{
      systemInstruction: { parts: [ { text: $sys } ] },
      contents: [ { role: "user", parts: [ { text: $user } ] } ],
      generationConfig: { temperature: 0.3, maxOutputTokens: 1024 }
    }')"

  local resp http_code body
  resp="$(curl -sS -w "\n%{http_code}" \
    "${base}/v1beta/models/${m}:generateContent?key=${GEMINI_API_KEY}" \
    -H "content-type: application/json" \
    --data "$payload")" || return 1

  http_code="$(printf '%s\n' "$resp" | tail -n 1)"
  body="$(printf '%s\n' "$resp" | sed '$d')"

  if [[ "$http_code" != "200" ]]; then
    echo "Gemini API error ($http_code): $body" >&2
    return 1
  fi

  printf '%s' "$body" | jq -r '.candidates[0].content.parts[0].text // empty'
}

result=""
case "$provider" in
  claude)
    result="$(call_claude)" || { echo "Claude failed; not falling back (--provider claude)" >&2; exit 1; } ;;
  gemini)
    result="$(call_gemini)" || { echo "Gemini failed; not falling back (--provider gemini)" >&2; exit 1; } ;;
  auto|"")
    if result="$(call_claude)"; then
      :
    else
      claude_status=$?
      if [[ "$claude_status" == "2" ]]; then
        echo "ANTHROPIC_API_KEY missing; falling back to Gemini" >&2
      else
        echo "Claude failed; falling back to Gemini" >&2
      fi
      if ! result="$(call_gemini)"; then
        echo "Both Claude and Gemini failed" >&2
        exit 1
      fi
    fi
    ;;
  *)
    echo "Invalid --provider: $provider" >&2
    exit 2 ;;
esac

if [[ -z "$result" ]]; then
  echo "Empty translation result" >&2
  exit 1
fi

printf '%s\n' "$result"
