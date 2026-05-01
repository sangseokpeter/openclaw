---
name: verik-translator
description: Conversational Korean ↔ Khmer ↔ English translator with voice (Whisper STT + OpenAI TTS) for Telegram chats.
metadata:
  {
    "openclaw":
      {
        "emoji": "🌏",
        "requires":
          {
            "bins": ["curl", "jq"],
            "env": ["ANTHROPIC_API_KEY"],
          },
        "primaryEnv": "ANTHROPIC_API_KEY",
        "install":
          [
            {
              "id": "brew-curl",
              "kind": "brew",
              "formula": "curl",
              "bins": ["curl"],
              "label": "Install curl (brew)",
            },
            {
              "id": "brew-jq",
              "kind": "brew",
              "formula": "jq",
              "bins": ["jq"],
              "label": "Install jq (brew)",
            },
          ],
      },
  }
---

# verik-translator

Two-way conversational translator for Korean (ko), Khmer (km), and English (en).
Built for Telegram chats between Korean speakers and Cambodian students learning
Korean (e.g. Khun Liza). Auto-detects the source language and produces natural,
spoken-register output (NOT formal/written register).

## Translation rules baked into the prompt

- Always **conversational/informal** register. No 격식체. Khmer should sound like
  daily chat, not court Khmer; Korean should be 반말/친근한 어투 unless the source
  text is clearly polite, in which case use 친한 사이 존댓말 (`-요`).
- Auto-detect the source language. Map detected → target:
  - Khmer / English source → Korean target
  - Korean source → Khmer target
  - To override, pass `--target ko|km|en`.
- Preserve emoji, names, numbers, slang as-is when they have no good equivalent.
- Output is **just the translation**. No preamble, no quotes, no transliteration
  unless `--with-romanization` is passed.

## Provider order

1. **Anthropic Claude** (`claude-sonnet-4-6` by default) — primary.
2. **Gemini** (`gemini-2.5-flash`) — fallback when Claude returns non-2xx or the
   API key is missing. Override with `--model` / `--provider`.

## Quick start

```bash
# Text translation (auto-detect → opposite-side language)
{baseDir}/scripts/translate.sh "오빠 내일 수업 몇 시예요?"
{baseDir}/scripts/translate.sh "ខ្ញុំ​ឃ្លាន​ហើយ"
{baseDir}/scripts/translate.sh "see you tomorrow" --target ko

# Force a provider / model
{baseDir}/scripts/translate.sh "안녕" --provider gemini
{baseDir}/scripts/translate.sh "안녕" --model claude-opus-4-7

# Voice in (Telegram .ogg) → translated text + voice out
{baseDir}/scripts/translate-voice.sh /path/to/voice.ogg --out-dir /tmp/verik
# Produces:
#   /tmp/verik/voice.transcript.txt    (original transcript)
#   /tmp/verik/voice.translated.txt    (translated text — send as Telegram text)
#   /tmp/verik/voice.translated.mp3    (translated voice — send as Telegram voice)
```

## Individual building blocks

```bash
# 1) STT only (Whisper, auto language detection)
{baseDir}/scripts/transcribe.sh /path/to/voice.ogg --out /tmp/transcript.txt

# 2) TTS only (OpenAI tts-1, default voice "alloy")
{baseDir}/scripts/tts.sh "안녕하세요" --out /tmp/hello.mp3 --voice nova
```

## Telegram bot wiring (suggested)

This skill ships CLI scripts only — wire them into your bot handler however you
like. Suggested flow for a Telegram bot:

1. On `voice` / `audio` update → download via `getFile` to `/tmp/incoming.ogg`.
2. Run `translate-voice.sh /tmp/incoming.ogg --out-dir /tmp/verik`.
3. Send `voice.translated.txt` contents back as a text message.
4. Send `voice.translated.mp3` back as a voice message
   (`sendVoice` with `voice=@/tmp/verik/voice.translated.mp3`).
5. On plain text update → call `translate.sh "<text>"` and reply with stdout.

`TELEGRAM_BOT_TOKEN` is consumed by the bot, not by these scripts.

## Environment

| Variable            | Required for               | Notes                                                                |
| ------------------- | -------------------------- | -------------------------------------------------------------------- |
| `ANTHROPIC_API_KEY` | Primary translation        | Defaults to `claude-sonnet-4-6`. Set in OpenClaw config or `~/.profile`. |
| `GEMINI_API_KEY`    | Fallback translation       | Used automatically if Claude fails or its key is missing.            |
| `OPENAI_API_KEY`    | Whisper STT + OpenAI TTS   | Both `transcribe.sh` and `tts.sh` need this.                         |
| `OPENAI_BASE_URL`   | Optional                   | Override OpenAI base (proxies, gateways).                            |
| `ANTHROPIC_BASE_URL`| Optional                   | Override Anthropic base.                                             |
| `GEMINI_BASE_URL`   | Optional                   | Override Gemini base.                                                |

## Safety / scope

- This skill only calls public APIs (Anthropic, Google, OpenAI). It does not
  touch the Telegram bot token; that stays with your bot runtime.
- All scripts read the audio path you pass in — they do not download from
  Telegram themselves. Download in your bot, then hand the file over.
- Scripts exit non-zero on API failure so the calling bot can retry or report.
