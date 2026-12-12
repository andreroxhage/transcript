#!/bin/zsh
# SessionStart hook: turn on the git hook that blocks pushes to main, and, on the maintainer's Mac, point Claude at the private
# workflow and the roadmap's current sprint (docs/ is not in git).
root="${CLAUDE_PROJECT_DIR:-${0:A:h:h:h:h}}"
git -C "$root" config core.hooksPath .githooks
[[ -f $root/docs/agents/workflow.md ]] && echo "Maintainer's workflow: read $root/docs/agents/workflow.md before you start a sprint."
roadmap="$root/docs/ROADMAP.md"
[[ -f $roadmap ]] || exit 0
echo "Transcript roadmap (docs/ROADMAP.md), current state:"
awk '/^## Next session starts here/{on=1} on&&/^## /&&!/Next session/{exit} on' "$roadmap"
