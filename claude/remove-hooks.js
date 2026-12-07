// Removes claude-popover's state hooks from a Claude Code settings.json and
// leaves every other hook and setting alone. Safe to re-run.
// Usage: osascript -l JavaScript remove-hooks.js ~/.claude/settings.json
ObjC.import("Foundation");

function run(argv) {
  const path = argv[0];
  if (!$.NSFileManager.defaultManager.fileExistsAtPath(path)) return;
  const text = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null).js;
  if (!text.trim()) return;
  const settings = JSON.parse(text);
  if (!settings.hooks) return;

  for (const event of Object.keys(settings.hooks)) {
    const groups = settings.hooks[event]
      .map((g) => ({ ...g, hooks: (g.hooks || []).filter((h) => !(h.command || "").includes("claude-popover-state.sh")) }))
      .filter((g) => g.hooks.length > 0);
    if (groups.length) settings.hooks[event] = groups;
    else delete settings.hooks[event];
  }
  if (!Object.keys(settings.hooks).length) delete settings.hooks;

  $(JSON.stringify(settings, null, 2) + "\n").writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
}
