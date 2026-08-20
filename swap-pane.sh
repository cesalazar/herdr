#!/bin/sh
# Swap the current pane with the previous/next pane in its tab, emulating
# tmux's swap-pane -U (prefix+{) / -D (prefix+}).
#
# herdr has no order-based swap primitive (only directional or explicit-ID
# `herdr pane swap`), and pane IDs carry no ordinal/creation-order field.
# We approximate tab order via `herdr pane layout`'s pane array, which
# tracks creation order in practice but isn't a documented guarantee -
# it may drift after panes are moved around.
#
# Usage: swap-pane.sh prev|next
set -e
dir="$1"
pane_id="$HERDR_ACTIVE_PANE_ID"

panes=$(herdr pane layout --pane "$pane_id" | jq -r '.result.layout.panes[].pane_id')
count=$(printf '%s\n' "$panes" | wc -l)
idx=$(printf '%s\n' "$panes" | grep -nx "$pane_id" | cut -d: -f1)

if [ "$dir" = "prev" ]; then
  if [ "$idx" -eq 1 ]; then
    target_idx=$count
  else
    target_idx=$((idx - 1))
  fi
else
  if [ "$idx" -eq "$count" ]; then
    target_idx=1
  else
    target_idx=$((idx + 1))
  fi
fi

target=$(printf '%s\n' "$panes" | sed -n "${target_idx}p")

if [ "$target" != "$pane_id" ]; then
  herdr pane swap --source-pane "$pane_id" --target-pane "$target"
fi
