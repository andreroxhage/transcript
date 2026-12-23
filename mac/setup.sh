#!/bin/zsh
# Installs what Transcript needs, builds the app, and runs one end-to-end test.
set -euo pipefail
here=${0:A:h}
source "$here/app.env"
"$here/tools/install-requirements.sh"
# cmake builds the whisper-cli that goes inside the app (tools/build-whisper.sh).
HOMEBREW_NO_INSTALL_UPGRADE=1 brew install cmake
"$here/build.sh" --install

# The first run also downloads the speaker models (23 MB). After that everything works offline.
"$here/tools/make-test-audio.sh"
"${TRANSCRIBE_APP:-$HOME/Applications/$name.app}/Contents/MacOS/$name" --transcribe /tmp/Transcribe-test/veckomote.m4a --language sv --summarize
