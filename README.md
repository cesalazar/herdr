# herdr config

Personal [herdr](https://herdr.dev) config. `config.toml` is a symlink to
either `config-full.toml` or `config-passthrough.toml` — see
[Passthrough mode](#passthrough-mode) below.

## Custom commands

| Key                     | What it does                                                                                 |
| ----------------------- | -------------------------------------------------------------------------------------------- |
| `alt+g`                 | `lazygit`, in a popup                                                                        |
| `alt+d` / `alt+shift+d` | Staged / working `git diff`, through `git-diff-pager.sh`, in a temporary pane                |
| `alt+u`                 | Grabs URLs from the focused pane's scrollback, picks one with `fzf`, opens it in the browser |
| `alt+p`                 | Toggles [passthrough mode](#passthrough-mode)                                                |

`alt+d`/`alt+shift+d` run [`git-diff-pager.sh`](git-diff-pager.sh) (`--cached`
for staged), which picks the first available pager — `delta`, then
`diff-so-fancy`, then plain `less` — and overrides `$LESS`'s `-F`
(quit-if-one-screen) for the invocation, otherwise short diffs would
page-and-instantly-close instead of staying open.

## Passthrough mode

I run tmux nested inside herdr panes and want herdr to get completely out of
the way for that pane on demand — same keys, same behavior as bare tmux.

herdr's prefix (`ctrl+b` by default, same as tmux's) can't actually be
_disabled_, only reassigned to a different chord — everything else already
passes straight through to the pane unless it's prefix-gated or explicitly bound
to a direct chord. So "passthrough" here means: strip out every custom keybind
and move the prefix off `ctrl+b`, so `ctrl+b` and everything else reaches the
nested tmux exactly as if herdr weren't there.

- `config-full.toml` — the real config, everything above.
- `config-passthrough.toml` — only the `alt+p` toggle bind, plus
  `prefix = "alt+q"` (parked off `ctrl+b`; never meant to be pressed).
- `toggle-passthrough.sh` — flips the `config.toml` symlink between the two
  and hot-reloads the server. Uses relative symlink targets on purpose, so
  `config.toml` never bakes a machine-specific absolute path into git.

`alt+p` is bound identically in both files so it works from either state.

## Keybind philosophy

Not every binding is listed here. Tab/view switching follows my usual
cross-tool convention (tmux, Firefox, herdr, etc.): `alt+j`/`alt+k` and
`alt+i`/`alt+o` move between tabs and views. Everything else lives in
`config-full.toml` itself, which is the source of truth.
