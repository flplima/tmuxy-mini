# tmuxy-mini

Draw a pane at a smaller font. A 30x40 slot shows a 60x80 terminal, and it follows the slot when you resize it.

## install

```sh
tmuxy plugin install flplima/tmuxy-mini   # needs tmuxy 0.1.12 or newer
```

## use

The pane menu has **Mini view**: it turns the pane mini, or back.

```sh
tmuxy plugin mini on %5       # make %5 mini
tmuxy plugin mini off %5      # back to full size
tmuxy plugin mini toggle      # this pane
tmuxy plugin mini status      # what is mini
tmuxy plugin mini sync        # follow sizes, clean up (hooks do this for you)
```

Panes are `%N` ids; the default is the pane you run it in.

```sh
tmuxy plugin config mini scale 0.5   # 0.25 to 1; 0.5 shows twice the columns and rows
```

A new scale applies to the panes you turn mini from then on.

## how it works

1. A stand-in pane that prints nothing takes the pane's slot. It keeps the slot; the real pane moves to a hidden window (`@tmuxy-window-type hidden`).
2. The hidden window is sized to the slot divided by the scale, so the program lays out for 60x80.
3. The stand-in is tagged `@tmuxy-pane-mirror %5`: tmuxy draws %5's screen scaled into the stand-in's box and sends your keys to %5. The pane keeps its id.
4. While a mini exists, hooks (array index 7300, yours stay) run `mini sync` on layout and size changes. It resizes the hidden windows and cleans up a stand-in whose pane is gone, or a window whose stand-in is gone. The last `off` removes the hooks.
5. Every change to tmux goes through `tmux run-shell`, never a raw client, which can crash a tmux with tmuxy attached.

## good to know

- Closing the stand-in closes the real pane's hidden window, and the program in it.
- The action runs in a 1-cell popup that closes at once: tmuxy has no action without a surface.
- Without tmuxy's mirror support (0.1.12), the slot stays blank.

## development

```sh
tmuxy plugin install --path .   # a live link: edits apply at once
./test/run                      # a private tmux server on a throwaway socket
```

## license

MIT
