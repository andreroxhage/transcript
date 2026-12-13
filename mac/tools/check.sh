#!/bin/zsh
# The full suite a sprint must pass before its PR. Prints PASS or FAIL per step; exit 1 if any failed.
# Needs the models from ./setup.sh. Takes under a minute; the snapshot step shows no window and leaves your keys alone, the shortcuts
# step brings the app to the front for about ten seconds: don't type then.
#   tools/check.sh            everything
#   tools/check.sh --quick    unit tests, build and grid lint only
set -u
source ${0:A:h:h}/app.env
app=${TRANSCRIBE_APP:-$HOME/Applications/$name.app}/Contents/MacOS/$name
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
# The move from the old name (S50): copied, checked, switched, the old folder and settings kept, a failure keeps the old place.
# Temporary folders and settings stores, never the owner's.
migrate() {
  local out
  out=$($app --migrate-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'the test copy: ' 'failure part way: ' 'copied: ' 'checked: ' 'switched: ' 'old folder kept: ' 'second run does nothing: ' \
    'settings: copied' 'settings: the old store kept' 'settings: a second run'; do
    print -r -- $out | grep -q "^$fact" || { print -r -- $out; return 1; }
  done
}
# Projects (S56): a new title names the files, Move to Project and a new folder move them, each transcript still finds its recording.
projects() {
  local out
  out=$($app --projects-selftest 2>&1) || { print -r -- $out; return 1; }
  for fact in 'isolated: ' 'renamed: ' 'moved: ' 'new folder: ' 'renamed, case only: ' 'waits: ' 'moved, name taken: '; do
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
# Naming a speaker (S39, #105): every key under 16 ms on a three-hour meeting, the name in the saved file. Its own folder: the
# layout and boards steps read /tmp/Transcribe-shots. One rerun when only the timing failed: a busy Mac can miss a frame.
naming_speed() {
  local out i
  for i in 1 2; do
    out=$(APP_SNAPSHOT_SPEED=naming APP_SNAPSHOT_PAGES=S-4-long-meeting SNAP_DIR=/tmp/Transcribe-naming tools/snap.sh 2>&1)
    print -r -- $out | grep '^SPEED'
    print -r -- $out | grep -q '^SPEED naming ok$' && return 0
    print -r -- $out | grep -q 'saved: yes; leaving the field saved: yes$' || return 1
  done
  return 1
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
  step "other languages" other_languages
  step "anonymize" anonymize
  step "summarize" summarize
  step "cancel" cancel_run
  step "sample" $app --sample-selftest
  step "migrate" migrate
  step "projects" projects
  step "snapshots" tools/snap.sh
  step "layout" swift tools/check-layout.swift /tmp/Transcribe-shots/*-layout.json
  step "naming speed" naming_speed
  step "shortcuts" env TRANSCRIBE_APP=${app:h:h:h} swift tools/walk.swift shortcuts
  # The checker finds what it must, and every board in docs/design/instrument/built.txt is still 1:1, light and dark.
  # docs/ is on the owner's Mac only.
  if [[ -d ../docs/design/instrument ]]; then step "boards" tools/board.sh; else echo "SKIP  boards (docs/ is not here)"; fi
fi
(( fail )) && echo "check FAILED" || echo "check PASSED"
exit $fail
