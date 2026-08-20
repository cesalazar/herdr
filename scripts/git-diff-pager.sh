#!/bin/sh
# Show `git diff` through the best available pager: delta, then
# diff-so-fancy, falling back to plain less. Forces paging and overrides
# $LESS's -F (quit-if-one-screen) so short diffs stay on screen instead of
# page-and-instantly-closing the pane.
#
# Usage: git-diff-pager.sh [git-diff-args...]   e.g. --cached
set -e
label="git diff"

if [ -n "$HERDR_PANE_ID" ]; then
  case " $* " in
  *" --cached "*) label="$label (staged)" ;;
  *) ;;
  esac
  herdr pane rename "$HERDR_PANE_ID" "$label" >/dev/null
fi

if command -v delta >/dev/null 2>&1; then
  export GIT_PAGER="delta --paging=always"
elif command -v diff-so-fancy >/dev/null 2>&1; then
  export GIT_PAGER="diff-so-fancy | less"
else
  export GIT_PAGER="less"
fi

export LESS="$LESS -+F"

git diff "$@"
