#!/bin/sh
# Flip ~/.config/herdr/config.toml between config-full.toml and
# config-passthrough.toml, then hot-reload the running herdr server.
# Uses relative symlink targets (siblings in the same dir) so config.toml
# never bakes in a machine-specific absolute path.
set -e
dir="$HOME/.config/herdr"
cfg="$dir/config.toml"
full="config-full.toml"
pass="config-passthrough.toml"

if [ "$(readlink "$cfg")" = "$pass" ]; then
  target="$full"
else
  target="$pass"
fi

ln -sfn "$target" "$cfg"
herdr server reload-config
