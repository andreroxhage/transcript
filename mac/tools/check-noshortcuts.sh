#!/bin/zsh
# check.sh without the shortcuts step, which takes the screen: for runs while someone uses the Mac.
exec ${0:A:h}/check.sh --no-shortcuts "$@"
