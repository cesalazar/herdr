#!/bin/sh
# Open the zprezto config files in vim, in a new tab named "prezto".
set -e
pane=$(herdr tab create --label prezto --focus | jq -r '.result.root_pane.pane_id')
herdr pane run "$pane" 'cd ~/.zprezto && exec vim runcoms/{p10k.zsh,zshrc} complements/*(.)'
