# Formula for the tap repo camkeith/homebrew-claude-popover (Formula/claude-popover.rb).
# Update `url` and `sha256` for each release; see packaging/homebrew/README.md.
class ClaudePopover < Formula
  desc "Ghostty quick terminal as a movable Claude Code popover (Option+Space)"
  homepage "https://github.com/camkeith/claude-popover"
  url "https://github.com/camkeith/claude-popover/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "a55a52a5fdae76b14ee8ee0c70d57001bed3c6ecc3b9c12613cdd2bb2b6e4b12"
  license "MIT"

  depends_on :macos

  def install
    libexec.install Dir["*"]
    # install.sh symlinks into the directory it runs from, so run it through
    # opt_libexec (stable across upgrades), not the versioned Cellar path.
    (bin/"claude-popover").write <<~SH
      #!/bin/sh
      case "${1:-}" in
        install)   exec sh "#{opt_libexec}/install.sh" ;;
        uninstall) exec sh "#{opt_libexec}/uninstall.sh" ;;
        *) echo "usage: claude-popover install | uninstall" ; [ "${1:-}" = help ] ;;
      esac
    SH
  end

  def caveats
    <<~EOS
      Needs the Ghostty and Hammerspoon apps:
        brew install --cask ghostty hammerspoon

      Then finish setup (edits your Ghostty config, ~/.hammerspoon/init.lua,
      ~/.claude/settings.json and ~/.zshrc):
        claude-popover install

      To remove, run this BEFORE `brew uninstall claude-popover`:
        claude-popover uninstall
    EOS
  end

  test do
    assert_match "usage", shell_output("#{bin}/claude-popover help")
  end
end
