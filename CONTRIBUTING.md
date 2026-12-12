# Contributing

Thanks for helping. This page covers building Transcript, running the tests and opening a pull request.

## What you need

- A Mac with Apple silicon and macOS 26 or later.
- Xcode 26 or later (Swift 6.2).
- [Homebrew](https://brew.sh).
- About 25 GB of free disk space: the setup downloads every speech model the tests use and a summary model.

## Set up

In your clone:

```bash
git config core.hooksPath .githooks
mac/setup.sh
```

`mac/setup.sh` installs the Homebrew tools (whisper.cpp, ffmpeg, cmake, Ollama), downloads the speech models and a summary model, builds the app into
`~/Applications/Transcript.app` and transcribes one test file. The hook stops a direct push to `main`.

## Build

```bash
mac/build.sh
```

`mac/build.sh --open` restarts the app after the build. To keep an installed copy you use every day, build a separate test copy with its
own bundle id:

```bash
TRANSCRIBE_APP=~/Library/Developer/Transcript/run/Transcript.app mac/build.sh
```

Every `mac/` script uses that copy when `TRANSCRIBE_APP` is set. Fix every warning the build prints.

## Where things are

- `core/`: `TranscribeKit`, the logic with no UI (the transcript format, speaker turns, vocabulary, anonymization). Logic goes here,
  with a test first.
- `mac/`: the Mac app (SwiftUI), its build scripts and `mac/tools/`.

[CLAUDE.md](CLAUDE.md) describes the architecture and the pitfalls in more detail.

## Test

- Unit tests: `swift test --package-path core`
- Everything a pull request must pass: `mac/tools/check.sh`. It runs the unit tests, the build, end-to-end transcriptions of generated
  Swedish and English audio, and the screenshot checks. `mac/tools/check.sh --quick` runs only the unit tests, the build and the grid lint.
- After a UI change: `mac/tools/snap.sh`, then look at the light and dark screenshots in `/tmp/Transcribe-shots/`.

Test with audio from `mac/tools/make-test-audio.sh`. **Never put a real recording or transcript in a test, an issue or a pull
request.** People use Transcript for confidential conversations.

## Open a pull request

1. Make a branch from `main`.
2. Keep the change small and about one thing.
3. Run `mac/tools/check.sh` and fix what fails.
4. Open a pull request. Say what someone can do now that they couldn't before, and how you tested it.

CI builds the app, runs the unit tests and scans for secrets on every pull request.

## No network calls

Transcript works offline. Don't add a network call. The only ones allowed are the model downloads from Hugging Face and the summary
request to Ollama on the same Mac.

## License

By contributing, you agree that your contribution is licensed under the [MIT License](LICENSE).
