#!/bin/zsh
# Builds the release: mac/dist/Transcript-<version>.zip, a Transcript folder with the app, "Read Me.txt", LICENSE and the
# third-party notices. Signs whisper-cli and the app with the hardened runtime and one stable certificate, zips, then checks
# the zip as a downloader gets it. Stops at the first failure.
# Not notarized (no Apple Developer Program): other Macs open it once with Open Anyway. macOS keys the microphone and
# computer-audio permission to the certificate, so the same one on every release keeps them across updates. Never ad hoc.
#
# Usage: mac/tools/release.sh                 build, sign, zip, check
#        mac/tools/release.sh --verify <zip>  check a zip only
# SIGN_IDENTITY picks the certificate; the default is your Apple Development one. TRANSCRIBE_BUILD as in build.sh.
# The installed app and the test copy are left alone: the build goes to a temporary folder.
set -euo pipefail
here=${0:A:h:h}
source "$here/app.env"
fail() { echo "release failed: $*" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)}"

# The zip as a downloader gets it: unpacked fresh, every signature checked, the helper run.
verify() {
  local zip=$1 dir="$work/verify"
  rm -rf "$dir"; mkdir "$dir"
  ditto -x -k "$zip" "$dir" || fail "cannot unpack $zip"
  local folder="$dir/$name" app="$dir/$name/$name.app"
  local helper="$app/Contents/Helpers/whisper-cli"
  [[ -d "$app" && -x "$helper" ]] || fail "$zip has no $name/$name.app with whisper-cli inside"
  for f in "Read Me.txt" LICENSE THIRD_PARTY_NOTICES.md; do [[ -f "$folder/$f" ]] || fail "$zip has no $f"; done
  local out
  out=$(codesign --verify --deep --strict --verbose=2 "$app" 2>&1) || fail "the app's signature is broken. Build it again.
$out"
  for code in "$helper" "$app"; do
    out=$(codesign -dvv "$code" 2>&1)
    [[ "$out" == *"flags="*"runtime"* ]] || fail "${code:t} is signed without the hardened runtime"
    local signer=$(grep -m1 '^Authority=' <<< "$out" | cut -d= -f2- || true)
    [[ -n "$signer" ]] || fail "${code:t} is signed ad hoc, so macOS would ask for permissions again after an update"
    [[ -z "$identity" || "$signer" == "$identity" ]] || fail "${code:t} is signed by $signer, not $identity"
  done
  [[ "$(defaults read "$app/Contents/Info.plist" CFBundleIdentifier)" == "$bundle_id" ]] || fail "the app's bundle id is not $bundle_id"
  codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q "com.apple.security.device.audio-input" \
    || fail "the app lacks the audio-input entitlement, so the hardened runtime would block the microphone"
  "$helper" --help > /dev/null 2>&1 || fail "the bundled whisper-cli does not run"
  echo "checked $zip"
}

if [[ "${1:-}" == "--verify" ]]; then
  [[ -f "${2:-}" ]] || fail "usage: release.sh --verify <zip>"
  verify "${2:A}"
  exit 0
fi

[[ -n "$identity" ]] || fail "no signing certificate. Add your Apple ID in Xcode > Settings > Accounts and create an Apple Development certificate, or set SIGN_IDENTITY."
app="$work/build/$name.app"
TRANSCRIBE_APP="$app" SIGN_IDENTITY="$identity" "$here/build.sh" || fail "the build failed"
# build.sh gives every copy but the installed one a test bundle id.
plutil -replace CFBundleIdentifier -string "$bundle_id" "$app/Contents/Info.plist"
version=$(defaults read "$app/Contents/Info.plist" CFBundleShortVersionString)
xattr -cr "$app"
codesign --force --options runtime --sign "$identity" "$app/Contents/Helpers/whisper-cli" 2> "$work/sign.log" \
  || fail "cannot sign whisper-cli: $(cat "$work/sign.log")"
codesign --force --options runtime --entitlements "$here/$name.entitlements" --sign "$identity" "$app" 2> "$work/sign.log" \
  || fail "cannot sign the app: $(cat "$work/sign.log")"

folder="$work/stage/$name"
mkdir -p "$folder"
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

# ditto keeps the app's signature, which plain zip can break. Checked before it reaches dist/, so a bad zip is never left there.
ditto -c -k --keepParent "$folder" "$work/$name.zip" || fail "cannot write the zip"
verify "$work/$name.zip"
mkdir -p "$here/dist"
zip="$here/dist/$name-$version.zip"
mv -f "$work/$name.zip" "$zip"
echo "made $zip ($(git -C "$here" rev-parse --short HEAD), signed: $identity)"
shasum -a 256 "$zip"
