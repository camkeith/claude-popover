// Adds claude-popover's state hooks to a Claude Code settings.json.
// Safe to re-run: events that already call claude-popover-state.sh are skipped.
// Usage: osascript -l JavaScript add-hooks.js ~/.claude/settings.json
ObjC.import("Foundation");

function run(argv) {
  const path = argv[0];
  let settings = {};
  if ($.NSFileManager.defaultManager.fileExistsAtPath(path)) {
    const text = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null).js;
    if (text.trim()) settings = JSON.parse(text);
  }

  const script = '"$HOME/.claude/hooks/claude-popover-state.sh"';
  const events = {
    SessionStart: "start",
    UserPromptSubmit: "busy",
    Stop: "idle",
    StopFailure: "idle",
    SessionEnd: "end",
  };

  settings.hooks = settings.hooks || {};
  for (const [event, state] of Object.entries(events)) {
    const groups = (settings.hooks[event] = settings.hooks[event] || []);
    const installed = groups.some((g) =>
      (g.hooks || []).some((h) => (h.command || "").includes("claude-popover-state.sh"))
    );
    if (!installed) groups.push({ hooks: [{ type: "command", command: `${script} ${state}` }] });
  }

  $(JSON.stringify(settings, null, 2) + "\n").writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
}
