#!/bin/zsh
# Snapshots of each state (start page, sample transcript) and Settings tab in light and dark.
# Usage: tools/snap.sh            all states
#        APP_SNAPSHOT_PAGES=S-4-transcript,settings tools/snap.sh
# Into /tmp/Transcribe-shots, emptied first, or SNAP_DIR.
# The windows stand behind the desktop and the app never comes to the front: nothing shows, your keys stay yours.
set -u
source ${0:A:h:h}/app.env
bundle=${TRANSCRIBE_APP:-$HOME/Applications/$name.app}
app=$bundle/Contents/MacOS/$name
# A run clears saved window state and starts a second copy: never under the owner's open app.
if pgrep -qf "^$app\$"; then echo "$name is open. Quit it, or set TRANSCRIBE_APP to the run's copy."; exit 1; fi
shots=${SNAP_DIR:-/tmp/Transcribe-shots}
# The folder is emptied, so it can only be one of ours.
[[ $shots == /tmp/Transcribe-* ]] || { echo "SNAP_DIR must start with /tmp/Transcribe-"; exit 1; }
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert, or open no window at all: newer
# macOS keeps that state elsewhere, so the app is also told to ignore it.
rm -rf ~/Library/Saved\ Application\ State/$(plutil -extract CFBundleIdentifier raw $bundle/Contents/Info.plist).savedState
rm -rf "${shots:?}"
# Notes go to a folder of the run's own, never the owner's vault.
mkdir -p "$shots/Notes"
# Made-up terms, never the owner's vocabulary (client names). SNAP_VOCABULARY replaces them, one term per line.
sample=$'Lärkberga\nNordlykt\nGranplattformen'
# The switch at its default (off) for this run only, whatever the owner last chose. The recording state shows computer audio.
# The sample microphone (Microphone.inputs in snapshot mode), never the owner's device name; none is opened.
APP_SNAPSHOT=$shots $app -vocabulary "${SNAP_VOCABULARY-$sample}" \
  -notesFolder "$shots/Notes" -notesEnabled YES -notesAnonymizedOnly NO -computerAudio NO -microphone sample -language sv -whisperModel kb-whisper-large \
  -ApplePersistenceIgnoreState YES "$@"
