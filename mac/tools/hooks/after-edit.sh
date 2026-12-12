#!/bin/zsh
# PostToolUse hook: after an edit to app UI code, run the 4 pt grid lint. Exit 2 shows Claude what to fix.
file=$(jq -r '.tool_input.file_path // empty')
[[ $file == */Sources/Transcribe/*.swift ]] || exit 0
out=$("${0:A:h:h}"/grid-lint.sh 2>&1) && exit 0
print -r -- "$out" >&2
exit 2
