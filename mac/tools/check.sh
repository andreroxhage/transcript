#!/bin/zsh
# The full suite a sprint must pass before its PR. Prints PASS or FAIL per step; exit 1 if any failed.
# Needs the models from ./setup.sh. Takes under a minute; the snapshot step shows no window and leaves your keys alone, the shortcuts
# step brings the app to the front for about ten seconds: don't type then.
#   tools/check.sh            everything
#   tools/check.sh --quick    unit tests, build and grid lint only
#   tools/check.sh --no-shortcuts   everything but the shortcuts step, which takes the screen: while someone uses the Mac
set -u
source ${0:A:h:h}/app.env
# Builds and tests a test copy, so a run without TRANSCRIBE_APP does not touch the installed app.
export TRANSCRIBE_APP=${TRANSCRIBE_APP:-$HOME/Library/Developer/$name/run/$name.app}
app=$TRANSCRIBE_APP/Contents/MacOS/$name
cd ${0:A:h:h}
log=$(mktemp)
trap 'rm -f $log' EXIT
fail=0
step() {
  local name=$1; shift
  if "$@" > $log 2>&1; then echo "PASS $name"; else echo "FAIL $name"; tail -20 $log; fail=1; fi
}
# The real models on the generated two-voice Swedish meeting: two speakers taking turns, the words right.
end_to_end() {
  local md
  md=$($app --transcribe /tmp/Transcribe-test/veckomote.m4a --language sv --vocabulary "" 2>&1) || { print -r -- $md; return 1; }
  print -r -- $md | grep -q '^- Speakers: Speaker 1, Speaker 2$' &&
    print -r -- $md | grep -q 'budgeten' &&
    (( $(print -r -- $md | grep -c '^\*\*') >= 6 )) || { print -r -- $md; return 1; }
}
# #167: an empty context changes nothing, to the byte, and writes no context line.
empty_context() {
  local without with
  without=$($app --transcribe /tmp/Transcribe-test/veckomote.m4a --language sv --vocabulary "" 2>/dev/null) || return 1
  with=$($app --transcribe /tmp/Transcribe-test/veckomote.m4a --language sv --vocabulary "" --context "" 2>/dev/null) || return 1
  [[ $without == $with ]] && ! print -r -- $with | grep -q '^- Context:' || { diff <(print -r -- $without) <(print -r -- $with); return 1; }
}
# A context with names never said, in the same room noise: nothing but the context line.
no_context_in_noise() {
  local wav=/tmp/Transcribe-test/room-noise.wav md
  md=$($app --transcribe $wav --language sv --vocabulary "" --context "Möte med Ylva Brännström och Tor Åkesson från Kvistra om Molnbryggan" 2>&1) || { print -r -- $md; return 1; }
  ! print -r -- $md | grep -v '^- Context:' | grep -iE 'ylva|brännström|åkesson|kvistra|molnbryggan|möte med' || { print -r -- $md; return 1; }
}
# Whisper can echo its prompt into silence (S2-D5). Pink noise at -56 dBFS: a quiet room, above the app's silence check.
no_vocabulary_in_noise() {
  local wav=/tmp/Transcribe-test/room-noise.wav md
  ffmpeg -loglevel error -y -f lavfi -i "anoisesrc=a=0.002:c=pink" -t 20 -ar 16000 -ac 1 $wav || return 1
  md=$($app --transcribe $wav --language sv --vocabulary "Lärkberga, Nordlykt, Granplattformen" 2>&1) || { print -r -- $md; return 1; }
  ! print -r -- $md | grep -iE 'lärkberga|nordlykt|granplattformen' || { print -r -- $md; return 1; }
}
# English, and Auto-Detect on either meeting, come out in the spoken language, even with Swedish-only KB-Whisper chosen (S40).
in_language() {  # file, language, words that must all be there, words that must not
  local md
  md=$($app --transcribe $1 --language $2 --model kb-whisper-large --vocabulary "" 2>&1) || { print -r -- $md; return 1; }
  for w in ${(s:|:)3}; do print -r -- $md | grep -qi $w || { print -r -- "missing '$w' in:" $md; return 1; }; done
  ! print -r -- $md | grep -qiE $4 || { print -r -- "wrong language ($4) in:" $md; return 1; }
}
other_languages() {
  local en=/tmp/Transcribe-test/meeting-en.m4a sv=/tmp/Transcribe-test/veckomote.m4a no_sv=' och |välkomm| vi ' no_en=' the | and '
  in_language $en en 'hiring|website|interviewed' $no_sv &&
    in_language $en auto 'hiring|website|interviewed|Language: English' $no_sv &&
    in_language $sv auto 'budgeten|lanseringen|Language: Swedish' $no_en
}
# A recording with computer audio (S5-D2): room noise on the left (microphone), the meeting on the right. Both channels must count.
stereo_computer_audio() {
  local caf=/tmp/Transcribe-test/computer-audio.caf md
  ffmpeg -loglevel error -y -i /tmp/Transcribe-test/veckomote.m4a -f lavfi -i "anoisesrc=a=0.002:c=pink" \
    -filter_complex "[1:a][0:a]amerge=inputs=2[a]" -map "[a]" -shortest -ar 48000 -c:a pcm_s16le $caf || return 1
  md=$($app --transcribe $caf --language sv --vocabulary "" 2>&1) || { print -r -- $md; return 1; }
  print -r -- $md | grep -q '^- Speakers: Speaker 1, Speaker 2$' &&
    print -r -- $md | grep -q 'budgeten' || { print -r -- $md; return 1; }
}
# Speakers, no headphones (S5-D4): the microphone hears the call too, 60 ms later and 24 dB lower. No sentence twice.
stereo_echo_once() {
  local caf=/tmp/Transcribe-test/computer-audio-echo.caf md
  ffmpeg -loglevel error -y -i /tmp/Transcribe-test/veckomote.m4a -f lavfi -i "anoisesrc=a=0.002:c=pink" -filter_complex \
    "[0:a]aresample=48000,asplit[a][b];[a]adelay=60,volume=-24dB[echo];[echo][1:a]amix=inputs=2:normalize=0:duration=first[left];[left][b]amerge=inputs=2[out]" \
    -map "[out]" -ar 48000 -c:a pcm_s16le $caf || return 1
  md=$($app --transcribe $caf --language sv --vocabulary "" 2>&1) || { print -r -- $md; return 1; }
  # The test meeting says "budgeten" twice.
  (( $(print -r -- $md | grep -oi 'budgeten' | wc -l) == 2 )) || { print -r -- $md; return 1; }
}
# Anonymize (S24): Cancel at the check writes nothing, Save writes a clean copy and a clean note. A temporary library, no local model.
anonymize() {
  local out
  out=$($app --anonymize-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'isolated: ' 'cancel: no file' 'another transcript open: refused' 'failed write: an error' 'save: the copy and its note' \
    'save: the mapping in the original only' 'save: no name, recording or mapping in Notes/' 'save: no name, recording or mapping in Recordings/' \
    'again with a name as a label: ' 'no notes folder: ' 'notes off: ' 'the second with the same label, Person A: refused' \
    'failed write that cannot be taken back: '; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# Summarize (#62): a summary lands in the transcript it started from after another one was opened. No local model.
summarize() {
  local out
  out=$($app --summarize-selftest 2>&1) || { print -r -- $out; return 1; }
  print -r -- $out | grep -q '^the open transcript: on the page and on disk$' || { print -r -- $out; return 1; }
}
# Learn from edits (#166) under Undo and Redo, and suggested fixes (#168) kept across a restart. Temporary library, store and settings.
fixes() {
  local out fact
  out=$($app --fixes-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'isolated: ' 'fix more undone: ' 'add to vocabulary undone: ' 'the edit undone: ' 'restart: the fixes back' \
    'restart: the transcript not rewritten' 'renamed: ' 'another transcript at the old name: ' 'edited: ' 'reviewed: '; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# The move from the old name (S50): copied, checked, switched, the old folder and settings kept, a failure keeps the old place.
# Temporary folders and settings stores, never the owner's.
migrate() {
  local out
  out=$($app --migrate-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'the test copy: ' 'this copy: ' 'a headless run: ' 'failure part way: ' 'copied: ' 'checked: ' 'switched: ' \
    'old folder kept: ' 'second run does nothing: ' 'settings: copied' 'settings: the old store kept' 'settings: a second run'; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# Projects (S56): a new title names the files, also before there is a transcript, Move to Project and a new folder move them, each transcript still finds its recording.
projects() {
  local out
  out=$($app --projects-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'isolated: ' 'renamed: ' 'moved: ' 'new folder: ' 'renamed, case only: ' 'waits: ' 'moved, name taken: ' \
    "the installed app's folder: refused, " "the installed app's folder: refused for notes" \
    'named first, the page: ' 'named first, playing goes on' 'named first, no words or the same: ' 'named first, case only: ' \
    'named first, the name taken: ' 'named first, transcribed: ' 'named first, during a run: ' 'named first, after a quit, transcribed: ' \
    'named first, during a run, to its end: ' 'named first, a file from elsewhere, transcribed: ' 'named first, the file gone: ' \
    'named first, a file from elsewhere, during a run: ' 'named first, a run that fails while the title is empty: ' \
    'named first, another summary under way: ' "named first, another file's run: " 'named first, the waiting sample: ' \
    'just stopped, still recording: ' 'just stopped, moved: ' 'just stopped, named, then moved: ' 'just stopped, the next recording: '; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# Playback of a recording with computer audio: both sides in both ears, each toward its own side; the file and mono files as they are.
playback() {
  local out fact
  out=$($app --playback-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'stereo: a mix' 'stereo: the left side heard in the right ear too' 'stereo: the file unchanged' 'mono: played as it is'; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# Agents (#178, #180, #181): `--mcp` on temporary projects lists, reads and searches only what agents may read, says a missing folder, never a path.
agents() {
  local out fact
  out=$($app --mcp-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'isolated: ' 'one reply per request' 'tools: list_transcripts' 'anonymized only: ' 'full access: ' 'access off: not there' \
    'access off: not found by name' 'missing folder: ' 'no folder path' 'unknown method: ' 'ping: ' \
    'read: turn 1' 'read: an original under anonymized only' 'search: ' \
    "a test copy's Connect: " "a test copy's Disconnect: " "a test copy's Connect and Disconnect: " "this copy's AI app settings: "; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# Cancel (S28): a run cancelled in each of its three phases, and while Auto-Detect listens, leaves no whisper, no transcript, the audio as it was and the file ready.
cancel_run() {
  local out
  out=$($app --cancel-selftest /tmp/Transcribe-test/veckomote.m4a 2>&1) || { print -r -- $out; return 1; }
  print -r -- $out | grep -q '^transcribing: the file ready, no error$' &&
    print -r -- $out | grep -q '^detecting the language: the file ready, no error$' || { print -r -- $out; return 1; }
}
# Naming a speaker (S39, #105): every key under 16 ms on a three-hour meeting, the name in the saved file. A folder of its own for
# each run, removed after: the layout and boards steps read SNAP_DIR, and parallel runs never share it (snap.sh wants the
# /tmp/Transcribe- prefix). One rerun when only the timing failed: a busy Mac can miss a frame.
naming_speed() {
  local out i dir result=1
  dir=$(mktemp -d /tmp/Transcribe-naming.XXXXXX) || return 1
  for i in 1 2; do
    out=$(APP_SNAPSHOT_SPEED=naming APP_SNAPSHOT_PAGES=S-4-long-meeting SNAP_DIR=$dir tools/snap.sh 2>&1)
    print -r -- $out | grep '^SPEED'
    print -r -- $out | grep -q '^SPEED naming ok$' && { result=0; break; }
    print -r -- $out | grep -q 'saved: yes; leaving the field saved: yes$' || break
  done
  rm -rf $dir
  return $result
}

tests=${TRANSCRIBE_BUILD:+$TRANSCRIBE_BUILD-tests}
step "unit tests" swift test --package-path ../core --scratch-path ${tests:-$HOME/Library/Developer/$name/test-build}
step "build" ./build.sh
step "grid lint" tools/grid-lint.sh
if [[ " $* " != *" --quick "* ]]; then
  step "test audio" tools/make-test-audio.sh
  step "end to end" end_to_end
  step "stereo computer audio" stereo_computer_audio
  step "no echo doubling" stereo_echo_once
  step "no vocabulary in noise" no_vocabulary_in_noise
  step "empty context" empty_context
  step "no context words in noise" no_context_in_noise
  step "other languages" other_languages
  step "anonymize" anonymize
  step "summarize" summarize
  step "fixes" fixes
  step "cancel" cancel_run
  # As on a Mac without Ollama: the sample is the first transcript a new user makes.
  step "sample" env TRANSCRIBE_NO_OLLAMA=1 $app --sample-selftest
  step "migrate" migrate
  step "projects" projects
  step "agents" agents
  step "playback" playback
  step "snapshots" tools/snap.sh
  step "layout" swift tools/check-layout.swift ${SNAP_DIR:-/tmp/Transcribe-shots}/*-layout.json
  step "naming speed" naming_speed
  if [[ " $* " == *" --no-shortcuts "* ]]; then echo "SKIP  shortcuts (--no-shortcuts)"
  else step "shortcuts" env TRANSCRIBE_APP=${app:h:h:h} swift tools/walk.swift shortcuts; fi
  # The checker finds what it must, and every board in docs/design/instrument/built.txt is still 1:1, light and dark.
  # docs/ is on the owner's Mac only.
  if [[ -d ../docs/design/instrument ]]; then step "boards" tools/board.sh; else echo "SKIP  boards (docs/ is not here)"; fi
fi
(( fail )) && echo "check FAILED" || echo "check PASSED"
exit $fail
