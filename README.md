# claude-popover

Option+Space opens a floating Claude Code popover on macOS, on whatever Space you are on. You can drag it anywhere, resize it from any edge, and it reopens where you left it.

It is built from [Ghostty](https://ghostty.org)'s quick terminal, a little [Hammerspoon](https://www.hammerspoon.org) and two Claude Code hooks.

## What it does

- **Option+Space** shows and hides the popover. Clicking elsewhere does not hide it.
- **Works even when Ghostty isn't running**: Option+Space launches Ghostty in the background without a normal window and opens the popover. Opening Ghostty yourself still opens a normal window.
- **Follows you across Spaces**, including full-screen apps.
- **Drag the "..." handle** at the top center of the popover, or **Ctrl+Cmd+drag** anywhere on it, to move it.
- **Drag any edge or corner** to resize it. An outline follows the mouse and the window resizes once when you let go, staying anchored where it is.
- **Remembers its place**: it reopens at the same spot and size. The first popover after Ghostty starts is a new session, so it opens at the bottom center instead.
- **First open asks what to run.** Pick an agent that is already installed (Claude Code, any agent in `~/.claude/agents`, and other agent CLIs on your `PATH`), type a custom command, or start with a shell and no command. That choice is reused every time the popover opens. Delete `~/.cache/claude-popover/startup-command` to be asked again.
- **Home after a break**: if the popover was hidden for more than 10 minutes and Claude isn't working, reopening it moves the popover back to the bottom center of the screen. The conversation is kept. Within 10 minutes it reopens in the same spot.
- **Cmd+N** in the popover sends the current conversation to the background with Claude Code's `/bg` (it keeps running; see `claude agents`, reopen with `claude attach`) and starts a new one. In a chat with no messages yet it just says "Already a new chat" (`/bg` would open the agents list instead).

## Requirements

- macOS (tested on macOS 26 with Ghostty 1.4, Hammerspoon 1.1, Claude Code 2.1)
- zsh as your shell
- [Ghostty](https://ghostty.org): `brew install --cask ghostty`
- [Hammerspoon](https://www.hammerspoon.org): `brew install --cask hammerspoon`
- An agent on your `PATH` if you want the popover to start one. [Claude Code](https://code.claude.com) (`claude`) is optional; Cmd+N's new-chat behavior is for Claude Code.

## Install

With Homebrew:

```sh
brew install camkeith/claude-popover/claude-popover
claude-popover install
```

Homebrew 7 may ask you to trust the third-party tap first. If it refuses with "untrusted tap", run `brew trust camkeith/claude-popover` and try again. To remove it later, run `claude-popover uninstall` before `brew uninstall claude-popover`; otherwise your config edits are left behind. Update with `brew update && brew upgrade claude-popover`.

Or from a clone:

```sh
git clone https://github.com/camkeith/claude-popover.git
cd claude-popover
./install.sh
```

Then:

1. In **System Settings → Privacy & Security → Accessibility**, allow **Hammerspoon**. (Ghostty doesn't need it: Hammerspoon handles Option+Space.)
2. Reload Hammerspoon from its menu bar icon (**Reload Config**).
3. Quit Ghostty completely (Cmd+Q) and reopen it.

`install.sh` can be re-run safely. It symlinks files from the repo, so keep the clone where it is (or re-run the script after moving it). It changes these files:

| File | Change |
| --- | --- |
| Your Ghostty config (`config.ghostty` or `config`) | Adds `config-file = ?claude-popover.ghostty` and symlinks the snippet next to it |
| `~/.hammerspoon/init.lua` | Adds `claudePopover = require("claude-popover")` and symlinks the module |
| `~/.claude/settings.json` | Adds hooks on `SessionStart`, `UserPromptSubmit`, `Stop`, `StopFailure` and `SessionEnd` (backup saved as `settings.json.bak-claude-popover`) |
| `~/.zshrc` | Adds a block that, the first time the popover opens, asks what to run, then starts that command (re-running the installer replaces the block) |

## Customize

- **Starting size, Space behavior**: `ghostty/claude-popover.ghostty`
- **Shortcut**: the Option+Space check in `P.shortcutTap` in `hammerspoon/claude-popover.lua`
- **What the popover runs**: delete `~/.cache/claude-popover/startup-command` and open the popover again
- **Idle timeout, home position margin, resize border width, minimum size**: the constants at the top of `hammerspoon/claude-popover.lua`
- **Transparency** applies to all Ghostty windows, so it is not set here. The popover starts opaque and Cmd+U switches it to the transparent look. Set the transparent look in your main Ghostty config, for example:

  ```
  background-opacity = 0.25
  background-blur = macos-glass-clear
  ```

## How it works

Ghostty's quick terminal already floats, follows you across Spaces and keeps its session between toggles. But it recalculates its position every time it opens, re-centers itself on every resize, and has no title bar to drag. `hammerspoon/claude-popover.lua` fills those gaps:

- It watches Ghostty's accessibility events. When the quick terminal appears (Ghostty marks it with the identifier `com.mitchellh.ghostty.quickTerminal`), the script moves it to the saved spot within about a millisecond, before you would notice.
- It intercepts mouse-downs on the popover's border and does the resize itself. Ghostty's own resize handler would re-center the window on every step. On release it moves, resizes, then moves again: macOS shrinks a window that would grow off screen from its top-left corner, so moving first keeps upward resizes intact.
- The Claude Code hooks write `new`, `busy` or `idle` to `~/.cache/claude-popover/state`, only for the Claude the popover's shell started: the hook checks that its Claude's parent is the shell whose pid the `.zshrc` block recorded. If that pid is from a Ghostty that has already quit, the hook adopts the live quick-terminal shell instead. (Sessions sent away with `/bg` inherit the same environment and terminal, but run under Claude's background supervisor, so they can't overwrite the state.) Hammerspoon types `/bg` only when there is a conversation to send away.
- Hammerspoon handles Option+Space and clicks Ghostty's **View → Quick Terminal** menu item through the accessibility API (about a millisecond), then gives the popover focus. A Ghostty `global:` keybind would need Accessibility for Ghostty, and macOS silently stops honoring that grant whenever Ghostty's code signature changes, as it does on every rebuild of the patched app.
- When Ghostty isn't running, Hammerspoon runs `open -g -b com.mitchellh.ghostty --args --initial-window=false` (command-line flags override the config for that launch only) and opens the popover once Ghostty is up. `open` passes its environment on to the app, so Hammerspoon gives Ghostty only what a normally opened app has (`HOME`, `USER`, `SHELL`, `TMPDIR`, `LANG`, `SSH_AUTH_SOCK` and a basic `PATH`; the login shell builds the rest). If Hammerspoon was itself started from a terminal or an agent, its `NO_COLOR`, `CLAUDECODE`, `SHLVL` and the like would otherwise turn off colors in the popover or keep its shell from starting Claude.
- The first popover shell runs `claude/claude-popover-startup.sh`, which asks what to run and saves the answer. Later shells run that command. An empty choice leaves you at the shell.
- Cmd+N, for a Claude Code command, leaves a flag file and types `/bg` when the popover is in a conversation. `/bg` exits the foreground `claude`; the `.zshrc` loop sees the flag and starts the same command again. On a chat with no messages yet it shows "Already a new chat" instead, because `/bg` would open the agents list and stay there. If the saved shell pid is stale, Hammerspoon asks the hook script for the live quick-terminal shell before it decides.
- The snippet sets `resize-overlay = never`: Ghostty's "cols x rows" label in the middle of the window looked like a flash on every resize. This applies to all Ghostty windows.

## Known limits

- **Square corners** unless you use the optional patched Ghostty below. Ghostty draws the quick terminal without a title bar, so macOS gives it square corners, and nothing outside Ghostty can change that.
- **Center flash on reopen and resize** (official Ghostty only): Ghostty puts the popover at the screen center every time it opens and after every resize. Hammerspoon moves it back within about a millisecond, but you may sometimes see one frame at the center. The optional patched Ghostty below removes this.
- **Brief redraw on resize**: when you release a resize, Ghostty needs a frame or two to redraw at the new size. The outline stays up for that moment to cover it.
- **Option+Space while you are in another app** hides the popover instead of focusing it, because clicking away no longer hides it.
- **Unsent drafts**: before `/bg` the script presses Ctrl+U to drop an unsent draft. Ctrl+U only deletes the current line, so most of a multi-line draft would be sent along with `/bg`.

## Optional: rounded corners (patched Ghostty)

`ghostty-patch/quick-terminal.patch` is a small change to Ghostty's quick terminal. It rounds the corners (12px, continuous curve) in both transparent and opaque mode, reopens the popover where it was last closed, and stops Ghostty from re-centering it after a resize. The last two remove the brief center flash on reopen and on resize. It requires building Ghostty yourself:

```sh
sh ghostty-patch/build.sh     # needs Xcode; ~5 minutes and ~3 GB in ~/.cache/claude-popover
sh ghostty-patch/install.sh   # then quit Ghostty (Cmd+Q); it reopens patched
```

- `build.sh` builds the same version as your installed Ghostty, with the exact Zig version that release asks for (downloaded from ziglang.org and checksum-verified, no global install).
- `install.sh` waits for Ghostty to quit, backs up the official app to `~/.cache/claude-popover/Ghostty-original.app`, and installs the patched one. `sh ghostty-patch/install.sh --restore` puts the official app back.
- Add `auto-update = off` to your Ghostty config, or Ghostty's updater may replace the patched build with the official one. To upgrade Ghostty later, install the official release and re-run both scripts.
- The patched app is signed ad hoc, so any permissions you gave Ghostty (Screen Recording, for example) must be given again after each install. Option+Space keeps working, because Hammerspoon handles it.
- Tested with `background-blur = macos-glass-clear`, which is drawn inside the rounded shape. A numeric `background-blur` is applied by macOS to the whole window rectangle, so it may still show in the corners (untested).

## Uninstall

Run `sh uninstall.sh` (it removes everything below and leaves your other settings alone), or do it by hand:

1. Remove the `config-file = ?claude-popover.ghostty` line from your Ghostty config.
2. Remove the `require("claude-popover")` line from `~/.hammerspoon/init.lua`.
3. Remove the `claude-popover-state.sh` hooks from `~/.claude/settings.json`.
4. Remove the `>>> claude-popover >>>` block from `~/.zshrc`.
5. Delete the symlinks: `claude-popover.ghostty` next to your Ghostty config, `~/.hammerspoon/claude-popover.lua` and `~/.claude/hooks/claude-popover-state.sh`.

## License

MIT
