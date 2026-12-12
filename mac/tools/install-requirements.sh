#!/bin/zsh
# Installs what Transcript needs to run: Homebrew tools, the models and the Ollama service.
# Safe to run again: it skips models that are already there.
# Downloads about 13 GB: KB-Whisper large (3.1 GB), Whisper large-v3-turbo (1.6 GB), gemma4:12b (8 GB).
# The zip (make-zip.sh) ships this file as "Install Requirements.command".
set -euo pipefail
# make-zip.sh writes app.env into the shipped copy, which has no repo around it.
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

fetch() {  # url file
  [[ -f "$2" ]] && return
  echo "downloading ${2:t}"
  curl -fL --progress-bar -o "$2.part" "$1"
  mv "$2.part" "$2"
}
fetch https://huggingface.co/KBLab/kb-whisper-large/resolve/main/ggml-model.bin "$support/Models/kb-whisper-large.bin"
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin "$support/Models/whisper-large-v3-turbo.bin"
fetch https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin "$support/silero-vad.bin"

# Ollama runs as a login service so summaries work without a terminal open.
brew services start ollama
until curl -sf http://127.0.0.1:11434/api/version > /dev/null; do sleep 1; done
ollama pull "$(defaults read "$bundle_id" ollamaModel 2>/dev/null || echo gemma4:12b)"
echo "$name is ready."
