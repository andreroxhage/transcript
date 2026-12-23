#!/bin/zsh
# Installs what Transcript needs to run: Homebrew tools, the models and the Ollama service.
# Safe to run again: it skips models that are already there.
# Downloads about 13 GB: KB-Whisper large (3.1 GB), Whisper large-v3-turbo (1.6 GB), gemma4:12b (8 GB).
# mac/setup.sh runs it on a new Mac.
set -euo pipefail
# A caller may have sourced app.env already.
[[ -n "${bundle_id:-}" ]] || source "${0:A:h:h}/app.env"
support="$HOME/Library/Application Support/$name"
# Before the app's first launch under its new name (S50) the models are in the old name's folder, and the app moves that folder
# only while the new one is empty: so add to the old one.
old="$HOME/Library/Application Support/Transcribe"
[[ -d "$support" || ! -d "$old" ]] || support=$old
mkdir -p "$support/Models"

if [[ ! -x /opt/homebrew/bin/brew ]]; then
  echo "Installing Homebrew. It asks for your Mac password."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi
eval "$(/opt/homebrew/bin/brew shellenv)"
# Install only what is missing: upgrading an outdated tool makes brew stop and ask.
HOMEBREW_NO_INSTALL_UPGRADE=1 brew install whisper.cpp ollama ffmpeg

# Each address names a fixed commit, and each file must match its SHA-256, the same as in core/Sources/TranscribeKit/WhisperModels.swift.
# No resume: curl starts the .part file over each time, so it never holds pieces of two versions.
fetch() {  # url sha256 file
  [[ -f "$3" ]] && return
  echo "downloading ${3:t}"
  curl -fL --progress-bar -o "$3.part" "$1"
  if ! echo "$2  $3.part" | shasum -a 256 -c --status; then
    rm -f "$3.part"
    echo "${3:t} is not the file $name expects, so it was deleted. Run this script again." >&2
    exit 1
  fi
  mv "$3.part" "$3"
}
fetch https://huggingface.co/KBLab/kb-whisper-large/resolve/d5d5984b4d8f7c4847a8ea203f1976285fb28300/ggml-model.bin \
  b66f2dda369a88f6c03fe37326d7cc37aa216f6f34e6fc1be686e497ba9c2f39 "$support/Models/kb-whisper-large.bin"
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin \
  1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69 "$support/Models/whisper-large-v3-turbo.bin"
fetch https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v6.2.0.bin \
  2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987 "$support/silero-vad.bin"

# Ollama runs as a login service so summaries work without a terminal open.
brew services start ollama
until curl -sf http://127.0.0.1:11434/api/version > /dev/null; do sleep 1; done
ollama pull "$(defaults read "$bundle_id" ollamaModel 2>/dev/null || echo gemma4:12b)"
echo "$name is ready."
