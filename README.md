# tmuxy-mini

See twice as much of a pane, without making it bigger.

![Claude Code starts a NestJS server in a narrow pane on the right, and every log line wraps. Asked to turn on tmuxy mini, it redraws the same pane at half the font size: twice the columns and twice the rows in the same space.](https://github.com/flplima/tmuxy-mini/raw/98a7621788a878e7b87a1e212d3dff53ffd36439/demo.gif)

## install

With [tmuxy](https://github.com/flplima/tmuxy#install) 0.1.12 or newer:

```sh
tmuxy plugin install flplima/tmuxy-mini
```

This is a plugin for [tmuxy](https://github.com/flplima/tmuxy), a GUI for tmux.

## use

Open the pane's menu and pick **Plugins → Mini view**. Pick it again to go back.

Or from a shell (your AI agent can do it too):

```sh
tmuxy plugin mini               # this pane, on or off
tmuxy plugin mini on %5         # pane %5
tmuxy plugin mini off %5
tmuxy plugin mini status        # which panes are mini

tmuxy plugin config mini scale 0.4   # from 0.25 to 1, the default is 0.5
```

A new scale applies to the panes you turn mini after that.

## license

MIT
