#!/bin/zsh
# Makes a short Swedish meeting with two voices (Alva, sv_SE, and Nora, nb_NO, pitched down to sound like another person) for an end-to-end test,
# and next to it an English one (Samantha, en_US, and Daniel, en_GB). The lines below are each meeting's script, for word error rates.
# Usage: tools/make-test-audio.sh [out.m4a]     default /tmp/Transcribe-test/veckomote.m4a, and meeting-en.m4a in the same folder
set -euo pipefail
out=${1:-/tmp/Transcribe-test/veckomote.m4a}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "${out:h}"
lines=(
  "Alva|Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och lanseringen i mars."
  "Nora-low|Tack Alva. Jag kan börja med budgeten. Den är nästan klar, men vi saknar siffrorna från marknadsavdelningen."
  "Alva|Okej. När tror du att du kan skicka den till styrelsen?"
  "Nora-low|Senast på fredag, om jag får siffrorna i morgon."
  "Alva|Bra, då bestämmer vi det. Jag ringer marknadsavdelningen i eftermiddag."
  "Nora-low|Perfekt. Om lanseringen: vi behöver flytta den två veckor, eftersom leverantören är sen."
  "Alva|Det låter rimligt. Jag uppdaterar planen och skickar den till alla innan måndag."
)
english=(
  "Samantha|Good morning everyone, and welcome to the weekly meeting. We have three topics today: hiring, the website and the office move."
  "Daniel|Thanks Samantha. Let me start with hiring. We interviewed four people last week, and two of them were very strong."
  "Samantha|That sounds great. When can we make them an offer?"
  "Daniel|I would like to talk to the team first. Probably by Thursday afternoon."
  "Samantha|Fine. Next is the website. The new design is ready, but the texts are still missing."
  "Daniel|I can write the texts for the start page. The other pages will need help from marketing."
  "Samantha|Good, I will ask them today. Last topic: the office move."
  "Daniel|The movers are booked for the end of the month. Everyone should pack their desks the day before."
  "Samantha|Should we also order new chairs for the meeting room?"
  "Daniel|Yes, but let us wait until we see the new room. It might be smaller than we think."
  "Samantha|That makes sense. Does anyone have anything else?"
  "Daniel|No, I think that is all. Thank you, and have a good week."
)
# meeting <out.m4a> <voice|text>...
meeting() {
  local file=$1 list=$work/list.txt voice text
  shift
  rm -f "$list"
  for i in {1..$#}; do
    voice=${@[$i]%%|*}
    text=${@[$i]#*|}
    say -v "${voice%-low}" -o "$work/$i.aiff" "$text"
    pitch=""; [[ $voice == *-low ]] && pitch="asetrate=22050*0.8,aresample=22050,atempo=1.25,"
    ffmpeg -loglevel error -y -i "$work/$i.aiff" -af "${pitch}apad=pad_dur=0.7" -ar 16000 -ac 1 "$work/$i.wav"
    echo "file '$work/$i.wav'" >> "$list"
  done
  ffmpeg -loglevel error -y -f concat -safe 0 -i "$list" -c:a aac -b:a 96k "$file"
  echo "wrote $file"
}
meeting "$out" "${lines[@]}"
meeting "${out:h}/meeting-en.m4a" "${english[@]}"
