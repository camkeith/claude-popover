# Releasing the Homebrew formula

Users install from a tap, `camkeith/homebrew-claude-popover`. There is no
account or registry: the tap is a public GitHub repo with `Formula/claude-popover.rb`.
`claude-popover.rb` here is the source copy; keep the tap's copy identical.

To release `vX.Y.Z`:

1. Push your commits, then `git tag vX.Y.Z && git push origin vX.Y.Z`.
2. Hash the tarball GitHub serves for the tag:
   `curl -sL https://github.com/camkeith/claude-popover/archive/refs/tags/vX.Y.Z.tar.gz | shasum -a 256`
3. Put the new `url` and `sha256` in `claude-popover.rb`, commit and push it.
4. Copy it to the tap's `Formula/claude-popover.rb` (`brew --repo camkeith/claude-popover`
   is a local clone), then commit and push the tap.
5. Check it: `brew audit --strict --online camkeith/claude-popover/claude-popover`.
   Homebrew 7 needs the tap trusted first: `brew trust camkeith/claude-popover`.

Formulae can't use `depends_on cask:`, so Ghostty and Hammerspoon are
documented in the caveats, and `install.sh` checks for both.
