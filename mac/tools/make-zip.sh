#!/bin/zsh
# Builds Transcript and packs it into dist/Transcript-<version>.zip to share: a Transcript folder
# with the app and "Read Me.txt". The app holds whisper-cli and downloads its own models (S47).
# shortcut: signed with Apple Development, not notarized, so other Macs need Open Anyway once; get a Developer ID to remove that.
set -euo pipefail
source "${0:A:h:h}/app.env"
# What is shared is the installed app, never a test copy, and an AI run must not replace the installed app.
[[ -z "${TRANSCRIBE_APP:-}" ]] || { echo "make-zip.sh packs ~/Applications/$name.app: unset TRANSCRIBE_APP first"; exit 1; }
here=${0:A:h:h}
"$here/build.sh"
app="$HOME/Applications/$name.app"
version=$(defaults read "$app/Contents/Info.plist" CFBundleShortVersionString)

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
folder="$stage/$name"
mkdir "$folder"
ditto "$app" "$folder/$name.app"
# The app holds whisper.cpp and FluidAudio, whose licenses ask for their texts to go with it.
cp "$here/../LICENSE" "$here/../THIRD_PARTY_NOTICES.md" "$folder/"
cat > "$folder/Read Me.txt" <<'EOF'
Transcript needs a Mac with Apple Silicon and macOS 26 or later.

1. Drag Transcript.app into your Applications folder.
2. Open it. macOS blocks it the first time: open System Settings > Privacy & Security
   and click Open Anyway.
3. Transcript downloads its speech model (1.6 to 3.1 GB) the first time. To try it,
   choose File > Try a Sample.

Summaries are optional. They need Ollama (ollama.com), which runs on this Mac too.
EOF

mkdir -p "$here/dist"
zip="$here/dist/$name-$version.zip"
rm -f "$zip"
# ditto keeps the app's signature and the script's execute bit, which plain zip can lose.
ditto -c -k --keepParent "$folder" "$zip"
echo "made $zip"
