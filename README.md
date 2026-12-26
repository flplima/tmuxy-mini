# tmuxy-mini

See twice as much of a pane, without making it bigger.

![Claude Code starts a NestJS server in a narrow pane on the right, and every log line wraps. Asked to turn on tmuxy mini, it redraws the same pane at half the font size: twice the columns and twice the rows in the same space.](https://github.com/flplima/tmuxy-mini/raw/98a7621788a878e7b87a1e212d3dff53ffd36439/demo.gif)

This is a plugin for [tmuxy](https://github.com/flplima/tmuxy), a GUI for tmux. New here? [Try tmuxy in your browser](https://tmuxy.sh), nothing to install.

## why?

Logs in a narrow pane wrap until you can't read them. tmuxy-mini draws that pane in a smaller font, so a 25x24 pane shows 50x48. The other panes stay as they are.

## install

With [tmuxy](https://github.com/flplima/tmuxy#install) 0.1.12 or newer:

```sh
tmuxy plugin install flplima/tmuxy-mini
```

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

## how it works

The real pane moves to a hidden window, sized to the slot divided by the scale. A stand-in pane takes its place, and tmuxy draws the real one there and sends it your keys. The program keeps running, and the pane keeps its id.

Closing a mini pane closes the program in it, like any other pane.

## development

```sh
tmuxy plugin install --path .   # a live link: your edits apply at once
./test/run                      # runs on a private tmux server, not yours
```

## license

MIT
