# rift

the shells of a wraith workspace: one in the middle of the screen, one beside the conversation, and a normal mode over what either has printed. wraith runs the shell and draws its screen; rift decides where it is shown, which keys act on it and what happens when it ends.

rift ships with wraith and loads through Shroud. without it wraith has no shell keys or commands.

## the shells

| shell | key | where |
| --- | --- | --- |
| scratch | `alt+e` | a floating window in the middle of the screen, over the prompt too |
| side | `alt+s` | a split on the right of the conversation |

a key shows its shell and puts the keyboard in it, or hides it. hiding a shell leaves its program running: what it printed is there when it is shown again. `ctrl+\` returns to the prompt and leaves the shell on screen. `/terminal scratch` and `/terminal side` do what the keys do, and `/terminal` alone acts on the shell shown last.

while a shell has the keyboard every key goes to its program, apart from the ones above and `shift+pgup`, `shift+pgdown`, which scroll what it printed.

## normal mode

press escape twice within the key timeout. the window then shows what the shell has printed as text the cursor moves in:

| key | what it does |
| --- | --- |
| vim motions, counts, `/`, `n`, `N` | move and search |
| `v`, `V`, `y`, `Y`, `ye`, `yf<char>` | select and copy |
| `r` | reads the shell's text again |
| `ctrl+g` | shares the text, or the selection, with the assistant; the window goes back to the shell and the keys to the prompt |
| `i`, `a`, `q`, `escape` | return to the shell |

the text is a snapshot: the program keeps running and printing while you read. the first escape still reaches the program, so a program that waits on escape is not held up by the mapping.

## when a shell ends

a shell that exits is started again in the same window after a moment. one that keeps exiting within two seconds of being started is restarted three times and then left as it is, with a notice; `/terminal-restart scratch` or `/terminal-restart side` starts it again, and restarts a running one. a command staged for the shell is kept across a restart.

## staging a command

when you edit a block and save it, wraith asks for a shell to stage the command in. rift shows the scratch shell, or the shell the command was already staged in, and wraith places the command before its prompt for you to review and run.

## options

```lua
require("rift").setup({
  scratch = { key = "<A-e>", width = 0.7, height = 0.6 },
  side = { key = "<A-s>", width = 0.4 },
  unfocus = "<C-\\>",
  normal = "<Esc><Esc>",
  share = "<C-g>",
  restart = { limit = 3, delay = 150 },
  command = { "zsh", "-i" },
  directory = "~/work",
  hints = true,
})
```

| option | meaning |
| --- | --- |
| `scratch`, `side` | the key and the size of each shell: the scratch shell as fractions of the whole screen, the side shell as a fraction of the conversation; `false` leaves the shell out |
| `unfocus` | the key that returns to the prompt; `false` for none |
| `normal` | the keys that enter normal mode; `false` for none |
| `share` | the key that shares the text in normal mode; `false` for none |
| `restart` | how often a shell that exits is started again, and after how many milliseconds; `false` never restarts |
| `command`, `directory` | the program and where it starts; wraith's `shell` and `terminal.directory` settings when omitted |
| `hints` | whether a shell's frame names its keys: `true`, `false`, or `"tips"` to follow wraith's `tips` setting |

every option is optional, and `hints` is on unless you turn it off, whatever wraith's `tips` setting says. the keys and sizes default to wraith's own settings where you have set them: `keys.terminal_overlay`, `keys.terminal_split`, `keys.terminal_unfocus`, `keys.output_share`, `terminal.overlay_width`, `terminal.overlay_height` and `terminal.split_width`.

## requirements

a wraith that offers `wraith.capabilities.terminals` and `wraith.capabilities.window_ratios`.
