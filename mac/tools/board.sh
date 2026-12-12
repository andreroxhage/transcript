#!/bin/zsh
# Is the app 1:1 with a board (docs/design/instrument/SPEC.md "1:1")? Draws the board, takes the snapshot of the same name and
# size, compares text by text (board.py) and the pictures (compare.swift), light and dark. Prints PASS, or FAIL and every difference.
# Board, app and difference side by side: /tmp/Transcribe-design/diff/<board>-<mode>.png.
#   tools/board.sh                 the checker itself, the tokens, and every board in built.txt
#   tools/board.sh <board>…        these boards (docs/design/instrument/tool.sh list)
#   tools/board.sh --selftest      only: a copy with one thing changed must fail, an equal one must pass
#   AREA="72 144 1296 300;…" tools/board.sh <board>    only what is in these rectangles (x y w h, points)
#   AT=35 STEP='+active:.key.l' tools/board.sh <board>  35 ms after a step of tool.sh (the app's state must know the step)
#   tools/board.sh --tokens        only: prints every token, type style and move, and the contrast of every pair (tokens.py)
# mac/build.sh first. A difference that stays needs a row in SPEC.md "Allowed differences", and in allowed.txt if it is a picture's.
set -u
root=${0:A:h:h:h}; tools=$root/mac/tools; design=$root/docs/design/instrument; out=/tmp/Transcribe-design
$design/tool.sh list > /dev/null || exit 1
typeset -A size
$design/tool.sh list | while read -r name w h; do size[$name]=${w}x$h; done
[[ $out/compare -nt $design/compare.swift ]] || swiftc -O $design/compare.swift -o $out/compare || exit 1
mkdir -p $out/diff $out/rects
modes=(light dark) fail=0

draw() { # board… → its pictures and measures. EXTRA_CSS and TAG as in tool.sh.
  local board mode n=0
  for board; do for mode in $modes; do
    rm -f "$out/shots/$board${TAG:-}-$mode.png" "$out/json/$board${TAG:-}-$mode-measure.json"
    if [[ -n ${AT:-} ]]; then
      mv "$($design/tool.sh frame $board "$STEP" $AT $mode)" "$out/shots/$board${TAG:-}-$mode.png" &
      mv "$($design/tool.sh frame $board "$STEP" $AT $mode measure)" "$out/json/$board${TAG:-}-$mode-measure.json" &
    else
      $design/tool.sh shot $board $mode > /dev/null &
      $design/tool.sh measure $board $mode > /dev/null &
    fi
    (( ++n % 4 )) || wait
  done; done
  wait
}
# A sheet of kinds (H-…, P-…) has its own window and no size in its name. A screen has the board's name and window size.
state() { print -r -- ${1#[HP]-}; }
group() { [[ $1 == [HP]-* ]] && echo sheets || echo ${size[$1]}; }
snap() { # board… → one run of the app for each window size
  local board key; local -A pages
  for board; do pages[$(group $board)]+=$(state $board),; done
  for key in ${(k)pages}; do
    local run=(SNAP_DIR=$out-app-$key APP_SNAPSHOT_PAGES=${pages[$key]})
    [[ $key == sheets ]] || run+=(APP_SNAPSHOT_SIZE=$key)
    [[ -z ${AT:-} ]] || run+=(APP_SNAPSHOT_AT=$AT APP_SNAPSHOT_STEP=$STEP)
    # The boards set type without the system's font smoothing (SPEC.md "From CSS to SwiftUI").
    env $run $tools/snap.sh -AppleFontSmoothing 0 | grep -vE '^SNAPSHOT (/tmp.*png|done.*)$'
  done
}
problems() { # board mode
  local board=$1 mode=$2 key=$(group $1) at=$1${TAG:-}-$2
  local app=$out-app-$key/$(state $1)${${key/sheets/}:+-$key}${AT:+-${AT}ms}-$2
  [[ -e $app.png ]] || { echo "no snapshot: the app has no state \"$(state $board)\""; return; }
  AREA=${area[$board]:-${AREA:-}} python3 -I $tools/board.py $out/json/$at-measure.json $app-layout.json $design/allowed.txt $board $mode $out/rects/$at.txt 2>&1
  $out/compare $out/shots/$at.png $app.png $out/diff/$at.png $out/rects/$at.txt
}
selftest() { # P-proof drawn already. Each change to the board must give the difference named.
  local name css want mode found
  while IFS='|' read -r name css want; do
    export EXTRA_CSS=$css TAG=-$name
    draw P-proof
    for mode in $modes; do
      found=$(problems P-proof $mode)
      [[ $found == *$~want* ]] && echo "PASS selftest $name $mode: found" || { echo "FAIL selftest $name $mode: expected $want, found ${found:-nothing}"; fail=1; }
    done
    unset EXTRA_CSS TAG
  done <<'T'
text-moved-2|.word{transform:translateX(2px)}|text "Record call audio: On"*: x is
text-moved-down-2|.word{transform:translateY(2px)}|text "Record call audio: On"*: y is
text-color-8|.ins.light{--ink2:#67574D}.ins.dark{--ink2:#C0AE9F}|text "What you press*: color is
text-weight|.word{font-weight:600!important}|text "Record call audio: On"*weight is
text-rounded|.word{font-family:ui-rounded!important}|text "Record call audio: On"*design is
text-missing|.faint{display:none}|text "Share"*: not on the board
fill-color-8|.ins.light{--lamp:#CA452D}.ins.dark{--lamp:#EC8A6E}|picture: x 360 y 104
fill-moved-2|.fill{transform:translateX(2px)}|picture: x 360 y 104
rim-missing|.rim>.cap::after{display:none}|picture: x 480 y 176
line-missing|.line1{display:none}|picture: x 24 y 384
T
}

tokens() { # tokens.py's options… The app's tokens are in the folder of the sheets.
  local board n=0
  for board in ${(k)size}; do # every board's type; only what is older than its tools
    local file=$out/json/$board-light-measure.json
    [[ $file -nt $design/boards.tar.xz && $file -nt $design/page.js && $file -nt $out/draw && $file -nt $design/tool.sh ]] && continue
    $design/tool.sh measure $board > /dev/null &
    (( ++n % 8 )) || wait
  done
  local step
  for step in ${(f)"$(python3 -I $tools/tokens.py --presses)"}; do # what Chrome plays when a key is pressed
    local file=$out/json/$(print -rn -- "H-foundation-$step-0-light" | sed -E 's/[^A-Za-z0-9-]+/_/g')-motion.json
    [[ $file -nt $design/boards.tar.xz && $file -nt $design/page.js && $file -nt $design/tool.sh ]] && continue
    $design/tool.sh motion H-foundation $step > /dev/null &
  done
  wait
  python3 -I $tools/tokens.py $out-app-sheets/tokens.json $out/boards $out/json $@ || fail=1
}

boards=($@) test=0
[[ $# == 0 || ${1:-} == --(selftest|tokens) ]] && test=1 boards=(P-proof)
# A line of built.txt may end with its AREA, where the rest of the board is a later sprint's: "S-7-row-states 0 0 230 760".
typeset -A area
if [[ $# == 0 ]]; then
  while read -r name rest; do [[ $name == (\#*|P-proof|) ]] && continue; boards+=($name); [[ -z $rest ]] || area[$name]=$rest; done < $design/built.txt
fi
for board in $boards; do [[ -n ${size[$board]:-} ]] || { echo "no board $board: $design/tool.sh list"; exit 2; }; done
draw $boards
snap $boards
[[ ${1:-} == --tokens ]] && { tokens --all; exit $fail; }
for board in $boards; do for mode in $modes; do
  found=$(problems $board $mode)
  if [[ -z $found ]]; then echo "PASS $board $mode"; else echo "FAIL $board $mode   $out/diff/$board-$mode.png"; print -r -- $found | sed 's/^/  /'; fail=1; fi
done; done
(( test )) && { selftest; tokens --selftest; tokens; }
exit $fail
