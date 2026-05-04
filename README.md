# ghostty add-ons

A small collection of opt-in [Ghostty](https://ghostty.org) features, managed by
a single interactive installer. Each feature lives between sentinel markers in
your Ghostty config so you can toggle any of them on/off independently and they
stay safely isolated from your hand-edited config.

![theme picker demo](ghostty-pick-theme.gif)

## Features

| ID | Default trigger | What it does |
|---|---|---|
| `theme-picker` | `Cmd+Shift+T` (or "Pick Theme..." in the command palette) | fzf TUI with full-pane live preview - palette swatches, bg/fg, sample text. Updates the active light or dark slot only and auto-reloads Ghostty via AppleScript |
| `hotkey-show-hide` | `Alt+Space` | Global show/hide toggle (like the iTerm hotkey - no quake dropdown) |
| `hotkey-transparency` | `Cmd+U` | Toggle background opacity |

The theme-picker is the headline feature. The two hotkeys are bundled because
they're the small set of bindings most people end up adding by hand anyway -
the installer just makes them toggleable with one keystroke.

## Requirements

- macOS (the picker uses `osascript` for auto-reload - needs Accessibility permission for Ghostty)
- [Ghostty](https://ghostty.org) 1.2+ (`command-palette-entry` config key)
- [`fzf`](https://github.com/junegunn/fzf) on `PATH` (theme-picker only)

## Quickstart

```sh
git clone https://github.com/damsleth/ghostty.git
cd ghostty
./install.sh
```

You can clone it anywhere - the installer figures out its own location and
copies the scripts into `~/.config/ghostty/ghostty-set-theme/` regardless.
Once installed, the source clone is no longer needed at runtime (you only
need to keep it if you want to reinstall or pull updates).

The installer is an interactive checkbox UI:

```
Ghostty Add-ons  (/path/to/clone)
↑/↓ navigate  ·  space toggle  ·  enter apply  ·  q quit

▸ ◯  Theme Picker
      fzf TUI w/ live preview - Cmd+Shift+T or via command palette
  ◯  Global Show/Hide Hotkey
      Alt+Space toggles ghostty visibility (like iTerm hotkey)
  ◯  Transparency Toggle
      Cmd+U toggles background opacity (like iTerm cmd+u)
```

Reload Ghostty (`Cmd+Shift+,`) afterwards.

### Non-interactive

```sh
./install.sh --list                          # show install state
./install.sh --install   theme-picker        # install one feature
./install.sh --uninstall hotkey-transparency # uninstall one feature
./install.sh --install-all
./install.sh --uninstall-all
```

Re-running `--install` is fully idempotent: it refreshes the managed block,
absorbs any pre-existing matching unmanaged keybind from your config, and
re-copies the latest scripts.

## Theme picker usage

Once installed:

| Trigger | What happens |
|---|---|
| `Cmd+Shift+T` | Types the picker's full path into the active shell + Enter |
| `Cmd+Shift+P` -> "Pick Theme..." | Same thing via Ghostty's command palette |
| `ghostty-pick-theme` (manual) | Run the picker from any shell |
| `ghostty-set-theme "<name>"` | Set theme directly without picker (auto-detects slot from current macOS appearance) |
| `ghostty-set-theme --dark "<name>"` | Force the dark slot |
| `ghostty-set-theme --light "<name>"` | Force the light slot |

The picker reads themes from:
- `~/.config/ghostty/themes/` (your custom themes)
- `/Applications/Ghostty.app/Contents/Resources/ghostty/themes/` (built-ins, ~465 themes)

## How it works

Ghostty has no shell-exec keybind action, so the picker hotkey uses the `text:`
action to type the picker's full path into the focused shell, followed by
`\x0d` (carriage return - what the docs use for hex escapes; ghostty decodes
this to a real CR byte at runtime, which the shell interprets as Enter).

The picker runs `fzf` against `ghostty +list-themes --plain`. On select, it
sed-rewrites the `theme =` line in your Ghostty config (preserving the other
slot), then fires `Cmd+Shift+,` at Ghostty via AppleScript so the new theme
applies without restarting.

## Caveats

- The theme-picker hotkey won't work while the focused pane is in vim/less or any other full-screen TUI - the keystrokes go to that program instead of a shell prompt
- If your shell has half-typed input, the picker invocation will be appended to it (press Ctrl+C first if needed)
- Auto-reload requires Accessibility permission for Ghostty (System Settings -> Privacy & Security -> Accessibility -> Ghostty). Without it the reload is silently skipped and you'll need `Cmd+Shift+,` manually
- `gawk` is not required - the preview's hex parser is plain awk, compatible with macOS BSD awk
- On install of a hotkey feature, the installer absorbs any matching unmanaged keybind from your config to avoid duplication. The leading comment above such a line (if any) is left in place - cosmetic only, safe to remove by hand

## Uninstall

```sh
./install.sh --uninstall-all
```

Removes:
- `~/.config/ghostty/ghostty-set-theme/` (the picker scripts)
- All `# >>> ghostty-installer:* >>>` ... `# <<< ghostty-installer:* <<<` blocks from your Ghostty config

Anything outside those markers is left untouched. You can also delete the
blocks by hand and the installer will recognise the feature as uninstalled
on next run.

## License

MIT
