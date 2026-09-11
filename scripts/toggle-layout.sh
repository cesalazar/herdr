#!/bin/sh
# Flip a two-pane tab between a side-by-side and a stacked split.
# herdr has no layout command; `pane move` is a no-op within the same tab
# ("reason":"same_tab"), so the pane is parked in a scratch tab and moved
# back with the opposite split direction. The temp tab disappears on its own
# once it's empty. Processes survive -- the terminal is moved, not respawned.
set -e
pane="${HERDR_ACTIVE_PANE_ID:?no active pane}"
layout=$(herdr pane layout --pane "$pane")

[ "$(printf %s "$layout" | jq '.result.layout.splits | length')" = 1 ] || exit 0

tab=$(printf %s "$layout" | jq -r '.result.layout.tab_id')
other=$(printf %s "$layout" | jq -r --arg p "$pane" \
  '.result.layout.panes[] | select(.pane_id != $p) | .pane_id')
if [ "$(printf %s "$layout" | jq -r '.result.layout.splits[0].direction')" = right ]; then
  dir=down
else
  dir=right
fi

herdr pane move "$other" --new-tab --no-focus >/dev/null
herdr pane move "$other" --tab "$tab" --split "$dir" --target-pane "$pane" --no-focus >/dev/null
