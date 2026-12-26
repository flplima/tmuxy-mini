# tmuxy-mini

Fit twice as much in a tmuxy pane

<img src="https://github.com/flplima/tmuxy-mini/raw/e400519e1f02a491251f1d4710e8d1a02d2e9cee/demo.gif" width="600" alt="Claude Code starts a NestJS server in a narrow pane on the right, and every log line wraps. Asked to turn on tmuxy mini, it redraws the same pane at half the font size: twice the columns and twice the rows in the same space.">

## install

```sh
tmuxy plugin install flplima/tmuxy-mini
```

> [!NOTE]
> This is a plugin for [tmuxy](https://github.com/flplima/tmuxy), a GUI for tmux.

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

## license

MIT
