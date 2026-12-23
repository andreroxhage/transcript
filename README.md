# Transcript

Offline transcription for Mac.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/transcript-dark.png">
  <img alt="Transcript showing a Swedish meeting: the library on the left, the summary and the transcript in the middle, the two speakers and their talk share on the right." src="screenshots/transcript-light.png">
</picture>

Transcript records a meeting or opens an audio file and turns it into text on your Mac. It finds who spoke when, lets you name the
speakers and can write a short summary. Every transcript is a Markdown file in a library you can search.

It is made for conversations you can't send to a cloud service: client meetings, research interviews, anything confidential.

- **Record** from a microphone, or from a microphone and the computer's sound together, for calls.
- **Open** an audio file you already have.
- **Transcribe** with Whisper. Swedish uses KB-Whisper from the National Library of Sweden; other languages use OpenAI's Whisper.
- **Speakers** are found and split for you. Name them once and the whole transcript follows.
- **Summarize** with a local model through Ollama, if you want summaries.
- **Anonymize** a copy before you share it. People become labels such as "Person A", and so do the companies and places you pick.
  Emails, phone numbers and personal ID numbers are taken out. Finding the names needs Ollama too.

## Privacy

Your audio and transcripts stay on your Mac unless you let an online AI app read them. Transcript goes online only to download
its models from Hugging Face the first time it needs them: the speech model you pick, a voice detector and the speaker models. Those downloads send nothing about you or your audio.
Summaries go to Ollama, which runs on your Mac too. If you download a summary model from the first launch, Ollama fetches it
from its own library.

If you connect an AI app, it reads only the projects you allow. An online AI app sends what it reads to its model; a local one,
such as LM Studio, keeps it on your Mac.

## What you need

- A Mac with Apple silicon (M1 or later).
- macOS 26 or later.
- About 4 GB of free disk space for the models (1.6 to 3.1 GB, depending on the speech model).
- For summaries only: [Ollama](https://ollama.com). The first launch can download a summary model for you.

## Install

1. Download the latest `Transcript-<version>.zip` from [Releases](../../releases).
2. Open the zip and drag **Transcript.app** into your **Applications** folder.
3. Open Transcript. The first time, macOS says it can't check the app for malicious software: click **Done**.
4. Open **System Settings › Privacy & Security**. Scroll down to **Security**, find the line about Transcript, and click
   **Open Anyway**.
5. In the dialog that follows, click **Open Anyway** again and enter your password.

You do this once. Transcript is signed but not notarized by Apple, which is why macOS asks.

The first time it starts, Transcript walks you through a few steps and downloads the speech model you pick. To see what it does
before you record anything, choose **Try a Sample**.

## Use it with an AI app

An AI app that speaks MCP can search and read your transcripts. Transcript runs as its local MCP server, on your Mac. Choose
**Transcript › Connect App…**. It lists the AI apps on your Mac that Transcript connects with one click. Then pick what each
project lets AI apps read: Off, Anonymized or All.

| App | How to connect |
|---|---|
| ChatGPT, Claude Code, Claude Desktop, Cline, Devin Desktop (Windsurf), Grok Build (Cursor), LM Studio, VS Code (Copilot) | Connect |
| Any other app that runs a local MCP server, such as Zed, Goose or Raycast | Copy Setup, and paste it into the app's MCP settings |

Connect changes only Transcript's own entry in the app's settings file and keeps a backup of the file. An app that only reaches
servers on the internet can't connect: Transcript doesn't put your transcripts online.

## Build it yourself

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Transcript is made by André Roxhage and Ludwig Cederberg.

It stands on [whisper.cpp](https://github.com/ggml-org/whisper.cpp), [KB-Whisper](https://huggingface.co/KBLab/kb-whisper-large),
[FluidAudio](https://github.com/FluidInference/FluidAudio), [pyannote](https://github.com/pyannote/pyannote-audio) and
[Silero VAD](https://github.com/snakers4/silero-vad). Their licenses are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

MIT. See [LICENSE](LICENSE).
