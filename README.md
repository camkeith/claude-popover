# claude-popover

Option+Space opens a floating Claude Code popover on macOS, on whatever Space you are on. You can drag it anywhere, resize it from any edge, and it reopens where you left it.

It is built from [Ghostty](https://ghostty.org)'s quick terminal, a little [Hammerspoon](https://www.hammerspoon.org) and two Claude Code hooks.

## What it does

- **Option+Space** shows and hides the popover. Clicking elsewhere does not hide it.
- **Follows you across Spaces**, including full-screen apps.
- **Ctrl+Cmd+drag** anywhere on the popover to move it.
- **Drag any edge or corner** to resize it. An outline follows the mouse and the window resizes once when you let go, staying anchored where it is.
- **Remembers its place**: it reopens at the same spot and size.
- **Starts Claude Code** automatically when the popover's shell starts.
- **Fresh start after a break**: if the popover was hidden for more than 10 minutes and Claude isn't working, reopening it moves the popover back to the bottom center of the screen and runs `/clear`. Within 10 minutes you are back in the same conversation and spot. A Claude that is still working is never interrupted. Old conversations stay available through `/resume`.
- **Cmd+N** in the popover sends the current conversation to the background with Claude Code's `/bg` (it keeps running; see `claude agents`, reopen with `claude attach`) and starts a new one.

## Requirements

- macOS (tested on macOS 26 with Ghostty 1.4, Hammerspoon 1.1, Claude Code 2.1)
- zsh as your shell
- [Ghostty](https://ghostty.org): `brew install --cask ghostty`
- [Hammerspoon](https://www.hammerspoon.org): `brew install --cask hammerspoon`
- [Claude Code](https://code.claude.com) on your `PATH` as `claude`

## Install

```sh
git clone https://github.com/camkeith/claude-popover.git
cd claude-popover
./install.sh
```

Then:

1. In **System Settings → Privacy & Security → Accessibility**, allow **Hammerspoon** and **Ghostty**. Ghostty needs it for the global Option+Space shortcut.
2. Reload Hammerspoon from its menu bar icon (**Reload Config**).
3. Quit Ghostty completely (Cmd+Q) and reopen it.

`install.sh` can be re-run safely. It symlinks files from the repo, so keep the clone where it is (or re-run the script after moving it). It changes these files:

| File | Change |
| --- | --- |
| Your Ghostty config (`config.ghostty` or `config`) | Adds `config-file = ?claude-popover.ghostty` and symlinks the snippet next to it |
| `~/.hammerspoon/init.lua` | Adds `claudePopover = require("claude-popover")` and symlinks the module |
| `~/.claude/settings.json` | Adds hooks on `SessionStart`, `UserPromptSubmit`, `Stop`, `StopFailure` and `SessionEnd` (backup saved as `settings.json.bak-claude-popover`) |
| `~/.zshrc` | Adds a block that runs `claude` in the popover shell only, and starts a new one after Cmd+N (re-running the installer replaces the block) |

## Customize

- **Shortcut, starting size, Space behavior**: `ghostty/claude-popover.ghostty`
- **Idle timeout, home position margin, resize border width, minimum size**: the constants at the top of `hammerspoon/claude-popover.lua`
- **Transparency** applies to all Ghostty windows, so it is not set here. For example, add this to your main Ghostty config:

  ```
  background-opacity = 0.45
  background-blur = macos-glass-clear
  ```

## How it works

Ghostty's quick terminal already floats, follows you across Spaces and keeps its session between toggles. But it recalculates its position every time it opens, re-centers itself on every resize, and has no title bar to drag. `hammerspoon/claude-popover.lua` fills those gaps:

- It watches Ghostty's accessibility events. When the quick terminal appears (Ghostty marks it with the identifier `com.mitchellh.ghostty.quickTerminal`), the script moves it to the saved spot within about a millisecond, before you would notice.
- It intercepts mouse-downs on the popover's border and does the resize itself. Ghostty's own resize handler would re-center the window on every step. On release it moves, resizes, then moves again: macOS shrinks a window that would grow off screen from its top-left corner, so moving first keeps upward resizes intact.
- The Claude Code hooks write `new`, `busy` or `idle` to `~/.cache/claude-popover/state`, only for the Claude the popover's shell started: the hook checks that its Claude's parent is the shell whose pid the `.zshrc` block recorded. (Sessions sent away with `/bg` inherit the same environment and terminal, but run under Claude's background supervisor, so they can't overwrite the state.) Hammerspoon types `/clear` only when the state is `idle`, and `/bg` only when there is a conversation to send away.
- Cmd+N leaves a flag file and types `/bg`. `/bg` exits the foreground `claude`; the `.zshrc` loop sees the flag and starts a new one.
- The snippet sets `resize-overlay = never`: Ghostty's "cols x rows" label in the middle of the window looked like a flash on every resize. This applies to all Ghostty windows.

## Known limits

- **Square corners**: Ghostty draws the quick terminal without rounded corners, and nothing outside Ghostty can change that.
- **Brief redraw on resize**: when you release a resize, Ghostty needs a frame or two to redraw at the new size. The outline stays up for that moment to cover it.
- **Option+Space while you are in another app** hides the popover instead of focusing it, because clicking away no longer hides it.
- **Unsent drafts**: before `/clear` the script presses Ctrl+U to drop an unsent draft. Ctrl+U only deletes the current line, so most of a multi-line draft would be sent along with `/clear`.

## Uninstall

1. Remove the `config-file = ?claude-popover.ghostty` line from your Ghostty config.
2. Remove the `require("claude-popover")` line from `~/.hammerspoon/init.lua`.
3. Remove the `claude-popover-state.sh` hooks from `~/.claude/settings.json`.
4. Remove the `>>> claude-popover >>>` block from `~/.zshrc`.
5. Delete the symlinks: `claude-popover.ghostty` next to your Ghostty config, `~/.hammerspoon/claude-popover.lua` and `~/.claude/hooks/claude-popover-state.sh`.

## License

MIT
