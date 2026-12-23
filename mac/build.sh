#!/bin/zsh
# Builds Transcript into $TRANSCRIBE_APP: a test copy with its own bundle id, so its settings and saved window state are
# not the owner's. With --install and no TRANSCRIBE_APP, into ~/Applications/Transcript.app, replacing the app there.
# Build products live in ~/Library/Developer/Transcript, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: TRANSCRIBE_APP=<path>/Transcript.app ./build.sh    release build of a test copy
#        ./build.sh --install           release build, replaces the installed app
#        ./build.sh --install --open    the same, then quits the running app and opens the new one
#        --debug with any of them       debug build
set -euo pipefail
here=${0:A:h}
source "$here/app.env"
# The Swift package's executable: a code name, which stays when the app's name changes.
product=Transcribe
# TRANSCRIBE_BUILD: another build folder, so two worktrees building at once do not wait on each other.
scratch="${TRANSCRIBE_BUILD:-$HOME/Library/Developer/$name/build}"
installed="$HOME/Applications/$name.app"
app="${TRANSCRIBE_APP:-$installed}"
[[ "$app" == /*/$name.app ]] || { echo "TRANSCRIBE_APP must be a full path that ends in /$name.app"; exit 1; }
# --open quits the running app, which can be the owner's, recording.
[[ "$app" == "$installed" || " $* " != *" --open "* ]] || { echo "--open is for $installed only"; exit 1; }
# The installed app is one somebody uses: replaced only when asked for, never because TRANSCRIBE_APP was forgotten.
if [[ -z "${TRANSCRIBE_APP:-}" && " $* " != *" --install "* ]]; then
  echo "Nothing was built: this would replace the app you use, $installed."
  echo "To build a test copy instead: TRANSCRIBE_APP=~/Library/Developer/$name/run/$name.app mac/build.sh"
  echo "To replace the app you use: add --install"
  exit 1
fi
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Sign with your Apple Development certificate when you have one (Xcode >
# Settings > Accounts). Otherwise sign ad hoc, which is fine for your own Mac.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

build_log=$(mktemp)
build_ok=1
swift build -c "$config" --package-path "$here" --scratch-path "$scratch" > "$build_log" 2>&1 || build_ok=0
grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
rm -f "$build_log"
[[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }
bin="$scratch/$config/$product"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" "$here/../core/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error" | head -20
  exit 1
fi

mkdir -p "${app:h}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" -e "s/__NAME__/$name/g" -e "s/__BUNDLE_ID__/$bundle_id/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
[[ "$app" == "$installed" ]] || plutil -replace CFBundleIdentifier -string "$bundle_id.run" "$app/Contents/Info.plist"
# The icon and the accent color: Icon/ -> Resources/Assets.car + AppIcon.icns, rebuilt when Icon/ changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
  # The icon's layers, for onboarding's welcome, which draws it per mode.
  mkdir -p "$app/Contents/Resources/IconLayers"
  cp -X "$here"/Icon/AppIcon.icon/Assets/*.svg "$app/Contents/Resources/IconLayers/"
fi
# whisper-cli inside the app, so a Mac without Homebrew transcribes. Signed first, with the hardened runtime, then sealed in the app.
mkdir -p "$app/Contents/Helpers"
whisper=$("$here/tools/build-whisper.sh") || { echo "build failed: whisper-cli"; exit 1; }
cp "$whisper" "$app/Contents/Helpers/whisper-cli"
xattr -cr "$app"
codesign --force --options runtime --sign "$identity" "$app/Contents/Helpers/whisper-cli" 2>&1 | grep -v "replacing existing signature" || true
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
