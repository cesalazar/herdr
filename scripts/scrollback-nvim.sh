#!/bin/sh
# JTTS (reads "jey tee tee es") — Jump To Targets.
# Open the active pane's whole scrollback, colours kept, in nvim, with the
# collapsed sidebar hidden so rows keep their width; a Claude pane's session
# opens in a second tab, focused when called with `session`. Lands the
# cursor on the nearest configured turn anchor (see MARKERS below).
set -eu

# --- Turn anchors -----------------------------------------------------------
# Space-separated list of line-start markers to land on when the viewer opens
# (e.g. conversation-turn anchors). Override in a user config, by default at
# ~/.config/herdr/scrollback-nvim.conf (sourced shell snippet), e.g.:
#   MARKERS='>>> <<<'
# or point elsewhere:
#   SCROLLBACK_NVIM_CONF=~/dotfiles/scrollback-nvim.conf
# Markers are used verbatim as vim-regex fragments: no whitespace inside a
# marker, and escape regex metacharacters yourself.
USER_CONF="${SCROLLBACK_NVIM_CONF:-$HOME/.config/herdr/scrollback-nvim.conf}"
# shellcheck source=/dev/null
[ -f "$USER_CONF" ] && . "$USER_CONF"
: "${MARKERS:=>>> <<<}"

# Build the vim regex: ^\s( m1 \| m2 \| ... )
SEARCH_PATTERN='^\s\('
first=1
for marker in $MARKERS; do
  [ "$first" -eq 1 ] || SEARCH_PATTERN="$SEARCH_PATTERN\\|"
  SEARCH_PATTERN="$SEARCH_PATTERN$marker"
  first=0
done
SEARCH_PATTERN="$SEARCH_PATTERN\)"
export SEARCH_PATTERN MARKERS

scripts=$(dirname "$0")
config=$(readlink -f "$HOME/.config/herdr/config.toml")
compact='sidebar_collapsed_mode = "compact"'
# The marker lets a later run restore a sidebar a killed run left hidden
hidden='sidebar_collapsed_mode = "hidden" # scrollback-nvim'

SCROLLBACK_FILE=$(mktemp --suffix=.ansi)
SCROLLBACK_SESSION_FILE=$(mktemp --suffix=.ansi)
SCROLLBACK_ANCHOR=$(mktemp --suffix=.json)
SCROLLBACK_RESULT=$(mktemp)
SCROLLBACK_FOCUS=${1:-plain}
export SCROLLBACK_FILE SCROLLBACK_SESSION_FILE SCROLLBACK_ANCHOR
export SCROLLBACK_RESULT SCROLLBACK_FOCUS

restore_sidebar() {
  if grep -qxF "$hidden" "$config"; then
    sed -i "s/^$hidden\$/$compact/" "$config"
    herdr server reload-config >/dev/null
  fi
}

cleanup() {
  rm -f "$SCROLLBACK_FILE" "$SCROLLBACK_SESSION_FILE" \
    "$SCROLLBACK_ANCHOR" "$SCROLLBACK_RESULT"
  restore_sidebar
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

restore_sidebar

# The session tab reads a Claude pane's JSONL transcript, or an omp pane's
# session file; an empty file leaves it out for other panes
if ! python3 -I "$scripts/scrollback-session.py" "$HERDR_ACTIVE_PANE_ID" \
  >"$SCROLLBACK_SESSION_FILE"; then
  if ! python3 -I "$scripts/scrollback-session-omp.py" "$HERDR_ACTIVE_PANE_ID" \
    >"$SCROLLBACK_SESSION_FILE"; then
    : >"$SCROLLBACK_SESSION_FILE"
  fi
fi
python3 -I "$scripts/scrollback-dump.py" "$HERDR_ACTIVE_PANE_ID" \
  | tr -d '\r' >"$SCROLLBACK_FILE"

if grep -qxF "$compact" "$config"; then
  sed -i "s/^$compact\$/$hidden/" "$config"
  herdr server reload-config >/dev/null
  sleep 0.2
fi

# Set @/ (the N/n needle) explicitly; the viewer lands on a turn anchor
# itself. The second deferred pin runs after startup has fully settled so a
# late shada read (shared ~/.local/state/nvim/shada/main.shada restores the
# last @/ of any nvim instance) can't resurrect a stale needle.
nvim -c "luafile $scripts/scrollback-view.lua" \
  -c "lua local p = vim.env.SEARCH_PATTERN or '' if p ~= '' then vim.fn.setreg('/', p); vim.v.searchforward = 0; vim.defer_fn(function() vim.fn.setreg('/', p); vim.v.searchforward = 0 end, 600) end"

# Only the scrollback tab's :w writes a line to scroll the pane to
if [ -s "$SCROLLBACK_RESULT" ]; then
  python3 -I "$scripts/scrollback-dump.py" "$HERDR_ACTIVE_PANE_ID" \
    --scroll-to-line "$(cat "$SCROLLBACK_RESULT")"
fi
