# Transcript

Transcript ("Offline transcription for Mac"; once named Transcribe) is a native macOS app (SwiftUI, Swift package) that records or opens audio,
transcribes it offline (KB-Whisper for Swedish), finds and names the speakers, writes a short
summary with a local model, and keeps every transcript as Markdown in a library. Mac only. MIT licensed; contributor steps in `CONTRIBUTING.md`.

## Layout

- Code names keep the old name: `TranscribeKit`, the `Transcribe` target, `/tmp/Transcribe-*` test folders. `mac/app.env` holds the app's name and bundle id.
- `core/` `TranscribeKit`, the app's logic (Swift package, no UI). The Mac app imports it.
- `mac/` the Mac app: Swift package that depends on `../core`, `build.sh`, `setup.sh`, `tools/`. Run its commands from the repo root as `mac/...`; every script finds its paths from its own location.
- `docs/` is not in git: the maintainer keeps plans and designs there. A clone works without it; `check.sh` skips the board step.

## Architecture (Mac)

- `mac/Sources/Transcribe/` the app (main actor by default).
  - `App.swift` entry point (app or CLI), window, menus. `CLI.swift` the same pipeline headless.
  - `Engine.swift` the pipeline: audio to 16 kHz samples, `whisper-cli` (Homebrew whisper.cpp, Metal) for words, FluidAudio's offline diarizer for speakers, both in parallel; Ollama over HTTP for the summary.
  - `Models.swift` `AppModel`: the library (recordings and `.md` transcripts in one folder), the open recording, playback. Every transcript change is saved as Markdown and read back with `Transcript.parse`.
  - `Microphone.swift` records a chosen input (AVCaptureSession) to mono CAF. `ComputerAudio.swift` records it with the computer's audio (Core Audio process tap and the microphone in one aggregate device) to stereo CAF: left microphone, right computer. `MicrophoneTest.swift` level meter and the Test Microphone popover.
  - `ContentView.swift` all main views. `UI/Frame.swift` the window: hidden title bar, our own 230 pt sidebar, the 80 pt key row. `Snapshot.swift` screenshot mode. `Boards.swift` the proof sheets of the boards. `UI/` the Instrument's tokens (`Instrument.swift`) and kinds (`Keys`, `Kinds`, `Menus`, `Drawings`), and Manuscript Soft's (`Paper.swift`, `Grid.swift`) for screens not yet rebuilt.
## Architecture (core)

- `core/Sources/TranscribeKit/` logic with no SwiftUI: whisper JSON, words to speaker turns, names, talk share, Markdown out and back in, the summary prompt. Tests in `core/Tests/TranscribeKitTests/`.
- Data on this Mac (the Mac app), never in the repo: `~/Library/Application Support/Transcript/` holds `Models/*.bin`, `silero-vad.bin` and `Recordings/` (the library: `.caf` audio and `.md` transcripts). FluidAudio caches its models in `~/Library/Application Support/FluidAudio/`.
- The rename: at its first launch the app copies `~/Library/Application Support/Transcribe/` and the settings of `com.andreroxhage.transcribe` to the new name's, checks every file's size, then switches (`DataMove.swift`). The old folder and settings are never changed. Only the installed app opened as an app moves: the test copy (`….run`), headless runs (`--…`) and snapshot mode use the new folder once it has content, else the old one. Test the move only with `--migrate-selftest`, which works on temporary folders.

## Development

- Set up a new Mac: `mac/setup.sh` (Homebrew tools, about 13 GB of models, Ollama service, build, one test).
- Build a test copy: `TRANSCRIBE_APP=~/Library/Developer/Transcript/run/Transcript.app mac/build.sh`. Fix every warning it prints.
- Replace the installed app, only when its owner asks: `mac/build.sh --install` (add `--open` to restart the app). Without `TRANSCRIBE_APP` or `--install` the script stops and builds nothing.
- `TRANSCRIBE_APP` makes every `mac/` script build and test that copy (own bundle id), so the installed app you use is not replaced. AI runs always set it and never pass `--install` on their own.
- Headless runs:
  - `~/Applications/Transcript.app/Contents/MacOS/Transcript --transcribe <file> --language sv [--speakers 2] [--summarize] [--out x.md]`
  - Anonymize, both steps, with a temporary library and notes folder and no local model: `Transcript --anonymize-selftest`.
  - Microphone: `open -n -W --stdout /tmp/mic.txt -a Transcript --args --record 5 --out /tmp/mic.caf; cat /tmp/mic.txt`. Through `open`, macOS uses the app's own microphone permission; run directly from a terminal, it uses the terminal's.

## Testing

- Full suite (what a pull request must pass): `mac/tools/check.sh`. Unit tests, build, grid lint, end to end on generated Swedish audio, the same as a stereo computer-audio file and with a speaker echo, no vocabulary in noise, snapshots, layout, and the boards when `docs/` is there. `--quick` runs only the first three. `--no-shortcuts` skips the shortcuts step, which takes the screen: use it while someone works on the Mac.
- Unit tests only: `swift test --package-path core --scratch-path ~/Library/Developer/Transcript/test-build`. Logic goes in `TranscribeKit` with a test first.
- After every Mac UI change: `mac/tools/snap.sh`, then look at `/tmp/Transcribe-shots/<state>-light.png` and `-dark.png`. States: the boards' (`S-1-start`, `S-2-recording`, `S-3-file-ready`, `S-3-transcribing`, `S-4-transcript`, ...), anonymize, anonymize-check, anonymize-error, anonymized, library, library-search, plus Settings tabs. `APP_SNAPSHOT_SIZE=960x600` sets another window size. `mac/tools/snap.sh` runs the copy at `TRANSCRIBE_APP`, or the installed app without it: build that copy first. A new screen or sheet gets a state in `Snapshot.swift`.
- A change is done when `mac/tools/check.sh` passes and you looked at the light and dark snapshots.

## Style

- Code: the smallest complete change (ponytail). Values in the platform's own types. Comments only for the why.
- UI: the Instrument: our own keys, frame, menus and dialogs, the system's where access needs it. Screens not yet rebuilt keep Manuscript Soft. The detailed design rules load with UI files from `.claude/rules/ui-design.md`.
- Copy: plain words, short sentences; controls name their action; errors say the problem and the fix.

## Git

- Every change reaches `main` through a pull request (merge commit). `.githooks/pre-push` blocks a direct push. Claude's session start turns it on; without Claude, run `git config core.hooksPath .githooks` once per clone.
- Commit and push your branch when a change is done. Messages say what the user can now do. Never force push.

## Pitfalls

- MacBook lid closed: the built-in microphone is off in hardware and records silence (-91 dBFS). `Microphone.open` refuses it; test with another input.
- CLI mode must run a real main run loop (`RunLoop.main.run()`), not `dispatchMain()`: AVCapture waits on the main thread when it stops.
- FluidAudio throws `noSpeechDetected` on short or quiet clips. `Engine.diarize` turns that into one speaker; keep it that way.
- Turns read back from Markdown have whole-second starts, so `Turn` has no `id`. Index turns by position.
- The paper's `ScrollViewReader` aims at turns by their `Int` position: nothing else on the paper may use `Int` ids.
- Accessibility: walk the app from outside with an `AXUIElement` client (`mac/tools/walk.swift`). Inside the app SwiftUI's tree is empty. Snapshot mode only: never walk a real library.
- The library rows are our own (`LibraryCard`, S26), not a `List`. A `.id` or a `.contextMenu` on each row drops frames when scrolling 1 000 rows (measured in S26): keep one menu for the whole list.
- Save the Markdown only after a user change, never when opening a transcript: opening must not rewrite a file the user may have edited elsewhere.
- The Whisper and Silero model addresses name a fixed Hugging Face commit, and each file must match its SHA-256. To change a model, change its commit and hash in `WhisperModels.swift` and `mac/tools/install-requirements.sh` together.
- `mac/build.sh` stops with "binary is older than" after an edit that does not change compiled code (a comment). Delete `~/Library/Developer/Transcript/build/release/Transcribe` and build again.

## Privacy

- Recordings and transcripts are confidential: client meetings, research interviews. Never copy them into the repo, a test, a log, a PR, or a prompt. Test with `mac/tools/make-test-audio.sh` audio in `/tmp`.
- Never read a real library folder (`~/Library/Application Support/Transcript/Recordings/`) without its owner's OK in chat.
- Everything runs offline; add no network calls except to the local Ollama and the model downloads: the Whisper model chosen (when the user asks for it: onboarding's Download key, Try a Sample, or a pick in the model picker), the Silero VAD model and FluidAudio's speaker models (plain GETs of public files from Hugging Face, with Range and If-Range headers to resume; nothing about the user is sent).
