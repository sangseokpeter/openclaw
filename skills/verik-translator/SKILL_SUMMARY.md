# verik-translator — 작업 요약

브랜치: `feature/verik-translator-skill` (커밋만, push 하지 않음)

## 1. 무엇을 만들었나

OpenClaw skill `verik-translator` — 한국어 ↔ 크메르어 ↔ 영어 양방향
**자연스러운 회화체** 번역기. Telegram에서 한국어 사용자(예: 사용자 본인)와
한국어 학습 중인 캄보디아 학생(예: Khun Liza)이 일상 대화를 주고받을 때
사용한다.

핵심 동작:

- **자동 언어 감지** + 자동 타겟 선택
  - Khmer/English 입력 → Korean
  - Korean 입력 → Khmer
  - `--target ko|km|en`으로 강제 가능
- **회화체 강제 prompt**: 한국어는 반말 또는 부드러운 `-요`체(격식체 금지),
  크메르어는 daily-chat 어투(literary/court Khmer 금지)
- **Provider fallback**: Anthropic Claude (`claude-sonnet-4-6` 기본) →
  실패 시 Gemini (`gemini-2.5-flash`)로 자동 전환
- **음성 입력 (STT)**: OpenAI Whisper API (`whisper-1`), 자동 언어 감지
- **음성 출력 (TTS)**: OpenAI TTS API (`tts-1`, mp3)
- **End-to-end pipeline** 스크립트: 오디오 → 전사 → 번역 → 음성 + 텍스트
- 모든 스크립트는 stdin이 아닌 인자/파일 경로 입력. exit code로 성공/실패
  구분 → Telegram 봇 핸들러에서 retry/error reply 처리 가능.

스크립트는 OpenClaw 봇/플러그인이 호출하는 CLI 단위로 만들었다 — Telegram
봇 핸들러 코드 자체는 포함하지 않는다. 봇이 voice 메시지를 받아 `getFile`로
다운로드한 다음 `translate-voice.sh`를 실행하고, 결과 텍스트는 `sendMessage`,
mp3는 `sendVoice`로 보내는 패턴.

## 2. 변경/추가된 파일

추가 (모두 신규):

```
skills/verik-translator/SKILL.md
skills/verik-translator/SKILL_SUMMARY.md         (본 문서)
skills/verik-translator/scripts/translate.sh     (executable, 100755)
skills/verik-translator/scripts/transcribe.sh    (executable, 100755)
skills/verik-translator/scripts/tts.sh           (executable, 100755)
skills/verik-translator/scripts/translate-voice.sh  (executable, 100755)
```

수정/삭제: 없음. 기존 skill 파일은 건드리지 않음.

`SKILL.md` manifest 패턴은 `skills/openai-whisper-api/SKILL.md`와 동일한
스타일을 따름 (`requires.bins`, `requires.env`, `primaryEnv`, `install`).

## 3. 테스트 방법

### 3a. 신택스 검사 (이미 수행함)

```bash
bash -n skills/verik-translator/scripts/*.sh
```

### 3b. 텍스트 번역 (Claude → Gemini fallback 포함)

```bash
# 정상 경로 (Claude)
ANTHROPIC_API_KEY=sk-... \
  skills/verik-translator/scripts/translate.sh "오빠 내일 수업 몇 시예요?"
# → 크메르어 출력 (반말/캐주얼)

ANTHROPIC_API_KEY=sk-... \
  skills/verik-translator/scripts/translate.sh "ខ្ញុំ​ឃ្លាន​ហើយ"
# → 한국어 출력 ("나 배고파" 정도)

ANTHROPIC_API_KEY=sk-... \
  skills/verik-translator/scripts/translate.sh "see you tomorrow" --target ko
# → "내일 봐" / "내일 봐요" 등

# Gemini fallback 검증 (Claude 키를 의도적으로 지우거나 잘못된 값 입력)
ANTHROPIC_API_KEY=invalid GEMINI_API_KEY=... \
  skills/verik-translator/scripts/translate.sh "hello"
# → stderr에 "Claude failed; falling back to Gemini" 후 stdout에 결과

# Provider 강제
GEMINI_API_KEY=... \
  skills/verik-translator/scripts/translate.sh "hello" --provider gemini
```

### 3c. 음성 STT / TTS

```bash
# Whisper STT (Telegram .ogg, .mp3, .m4a, .wav 등 지원)
OPENAI_API_KEY=sk-... \
  skills/verik-translator/scripts/transcribe.sh ./sample.ogg --out /tmp/t.txt

# OpenAI TTS
OPENAI_API_KEY=sk-... \
  skills/verik-translator/scripts/tts.sh "안녕하세요" --out /tmp/hi.mp3 --voice nova
```

### 3d. End-to-end 음성 파이프라인

```bash
ANTHROPIC_API_KEY=... OPENAI_API_KEY=... \
  skills/verik-translator/scripts/translate-voice.sh ./voice.ogg --out-dir /tmp/verik
# stdout 3줄:
#   /tmp/verik/voice.transcript.txt
#   /tmp/verik/voice.translated.txt
#   /tmp/verik/voice.translated.mp3
```

### 3e. Telegram 봇 통합 smoke test (수동)

1. Telegram 봇이 voice 메시지 수신 → `getFile` → `/tmp/incoming.ogg` 저장
2. `translate-voice.sh /tmp/incoming.ogg --out-dir /tmp/verik` 실행
3. `sendMessage`로 `voice.translated.txt` 내용 전송
4. `sendVoice` (`voice=@/tmp/verik/voice.translated.mp3`)로 음성 전송
5. 같은 흐름을 한국어 voice → 크메르어 출력으로 한 번 더 검증

봇 핸들러 코드는 이 PR 범위에 포함하지 않았으니 (요구사항도 skill 추가만
명시), 기존 OpenClaw Telegram 채널/플러그인에 다음 PR에서 endpoint를 추가할
때 위 패턴을 그대로 호출하면 됨.

## 4. 우려사항 / 리스크

1. **OpenAI TTS의 크메르어 음성 품질**: OpenAI TTS는 공식적으로 Khmer를
   first-class로 지원하지 않는다. Korean → Khmer 결과 텍스트를 TTS로 읽힐
   때 영어 화자 편향으로 발음이 어색할 수 있음. SKILL.md 본문에 이 한계를
   명시했음. 더 자연스러운 결과가 필요하면:
   - ElevenLabs Khmer 모델 (별도 skill 또는 `--engine elevenlabs` 추가)
   - Google Cloud TTS Khmer (`km-KH`) — 별도 키 필요
   향후 후속 PR로 분기 가능. 일단은 OpenAI 단일 경로로 단순화.

2. **`claude-sonnet-4-6` 모델 ID**: AGENTS.md의 example IDs를 따랐다. 만약
   OpenClaw 내부에서 다른 별칭(`claude-haiku-4-5-20251001` 등)을 쓰고 있다면
   `--model`로 즉시 override 가능하지만, 기본 모델 변경이 필요하면
   `translate.sh`의 `call_claude` 함수 내부 한 줄만 수정하면 됨.

3. **자동 언어 감지의 false positive**: "안녕 friend" 같은 mixed input은
   Claude/Gemini가 둘 다 그럴듯하게 처리하지만 가끔 부분 번역이 안 될 수
   있음. SKILL.md prompt에 mixed input 처리 룰을 명시했지만 100% 보장은
   불가. 실제 운영 중 이상 동작 발견되면 prompt 룰 #6를 강화.

4. **Whisper 자동 감지**: Khmer는 Whisper에서 비교적 약한 언어. 만약 인식
   품질이 낮으면 `transcribe.sh ./voice.ogg --language km`로 강제 가능.
   봇 핸들러 측에서 사용자/대화별 기본 언어 힌트를 설정해 `--language` 또는
   `--prompt`로 전달하는 게 안전.

5. **API 비용**: 음성 1회당 Whisper(STT) + Claude(번역) + OpenAI TTS 3건
   호출. 학습 보조 용도로는 무시할 수준이지만, 봇이 자동으로 모든 메시지에
   답하는 구조면 누적될 수 있음. 봇 측에서 "이 채팅방에서만 활성화" 같은
   토글 권장.

6. **Windows에서 bash 스크립트**: 본 작업은 Windows에서 진행했는데, OpenClaw
   skill scripts는 macOS/Linux 환경(WSL 포함)에서 실행되는 것이 표준.
   파일 모드 비트는 `git update-index --chmod=+x`로 100755로 명시했고,
   신택스는 `bash -n`으로 검증했다. 윈도우 네이티브 실행은 비대상.

7. **Rate limit / 키 노출**: 모든 키는 환경변수 또는 OpenClaw config로만
   읽고 stdout/stderr에 echo하지 않음. error body는 stderr로만 흘려보내며,
   curl 호출에서 키를 URL에 박는 것은 Gemini 한 곳뿐(API 표준 형식)이라
   불가피. 로그 레벨 조절은 봇 핸들러 책임.

## 5. 추가로 필요한 환경변수

| 변수                 | 상태                                             | 사용처                          |
| -------------------- | ------------------------------------------------ | ------------------------------- |
| `ANTHROPIC_API_KEY`  | **이미 OpenClaw에 설정됨** (확인 요)            | `translate.sh` (primary)        |
| `GEMINI_API_KEY`     | **이미 OpenClaw에 설정됨** (확인 요)            | `translate.sh` (fallback)       |
| `OPENAI_API_KEY`     | **추가 필요할 수 있음** — 사용자 메시지 명시함 | `transcribe.sh`, `tts.sh`       |
| `TELEGRAM_BOT_TOKEN` | 이미 OpenClaw에 설정됨                          | 봇 핸들러 (이 skill에서는 안 씀) |
| `OPENAI_BASE_URL`    | 선택                                             | OpenAI 호환 프록시 사용 시       |
| `ANTHROPIC_BASE_URL` | 선택                                             | Anthropic 프록시 사용 시         |
| `GEMINI_BASE_URL`    | 선택                                             | Gemini 프록시 사용 시            |

`OPENAI_API_KEY`가 아직 없는 환경이면 OpenClaw config의 `skills.entries`
또는 `~/.profile`에 추가 필요. STT/TTS를 안 쓰고 텍스트 번역만 쓸 거라면
이 키 없이도 `translate.sh`는 동작함.

---

작업 완료. push 안 함 — 검토 후 직접 머지 부탁.
