-- claude-popover: turns Ghostty's quick terminal (Option+Space) into a
-- movable, resizable Claude Code popover.
--
--   * Drag the "..." handle at the top center, or Ctrl+Cmd+drag anywhere, to move it.
--   * Drag its border to resize it (an outline follows the mouse; the window
--     is resized once, on release).
--   * It reopens wherever you left it, at the size you left it.
--   * Reopening after IDLE_SECONDS hidden, while Claude isn't working, moves it
--     back to the bottom center and starts a fresh conversation (/clear).
--   * Cmd+N, when the popover runs Claude Code, sends the current conversation
--     to the background (/bg) and starts a new one. Background sessions: `claude agents`.
-- Claude's state comes from the claude-popover-state.sh hooks.
--
-- Why this lives in Hammerspoon: Ghostty recomputes the popover's origin on
-- every show and re-centers it on every resize, and the panel has no title bar.

local IDLE_SECONDS = 10 * 60
local HOME_BOTTOM = 40        -- px between the popover and the screen bottom at home
local EDGE = 6                -- px either side of the border that starts a resize
local MIN_W, MIN_H = 320, 200
local HANDLE_W, HANDLE_H = 80, 14 -- Ghostty's "..." grab handle (SurfaceGrabHandle: 80x12)

local QT_ID = "com.mitchellh.ghostty.quickTerminal" -- identifier Ghostty sets for AX tools
local GHOSTTY = "com.mitchellh.ghostty"
local SAVE_KEY = "claudePopover.topLeft"
local CACHE = os.getenv("HOME") .. "/.cache/claude-popover"
local STATE_FILE = CACHE .. "/state" -- new | idle | busy, absent = no Claude running
local NEW_FLAG = CACHE .. "/new"     -- tells the .zshrc loop to start a fresh claude

hs.window.animationDuration = 0

-- Module state. Keep the returned table in a global so watchers aren't GC'd.
local P = { el = nil, frame = nil, visible = false, hiddenAt = nil }

local function axFrame(el)
  local p, s = el:attributeValue("AXPosition"), el:attributeValue("AXSize")
  return { x = p.x, y = p.y, w = s.w, h = s.h }
end

local function onSomeScreen(x, y)
  local p = hs.geometry.point(x, y)
  for _, screen in ipairs(hs.screen.allScreens()) do
    if p:inside(screen:fullFrame()) then return true end
  end
  return false
end

local function save(f)
  P.frame = f
  hs.settings.set(SAVE_KEY, { x = f.x, y = f.y })
end

-- Move first, then resize, then move again. macOS grows a window from its
-- top-left corner and shrinks it to fit on screen, so resizing before moving
-- can clip a window that grows upward. Ghostty re-centers inside the size
-- change, and the second move undoes that before the next screen refresh.
local function apply(f)
  save(f) -- first, so the AXWindowResized fallback sees nothing to fix
  P.el:setAttributeValue("AXPosition", { x = f.x, y = f.y })
  P.el:setAttributeValue("AXSize", { w = f.w, h = f.h })
  P.el:setAttributeValue("AXPosition", { x = f.x, y = f.y })
end

local function claudeState()
  local fh = io.open(STATE_FILE, "r")
  if not fh then return nil end
  local s = fh:read("*l")
  fh:close()
  return s
end

local function popoverFocused()
  local focused = hs.window.focusedWindow()
  return P.el ~= nil and focused ~= nil and focused:id() == P.el:asHSWindow():id()
end

-- Type a command into the popover: clear the current input line first so an
-- unsent draft doesn't get prefixed to it.
local function typeLine(text)
  hs.eventtap.keyStroke({ "ctrl" }, "u", 10000)
  hs.eventtap.keyStrokes(text)
  hs.eventtap.keyStroke({}, "return", 10000)
end

-- Bottom center of the popover's screen, keeping its current size.
local function goHome()
  local s = P.el:asHSWindow():screen():frame()
  local f = P.frame
  save({ x = s.x + math.floor((s.w - f.w) / 2), y = s.y + s.h - f.h - HOME_BOTTOM, w = f.w, h = f.h })
  P.el:setAttributeValue("AXPosition", { x = P.frame.x, y = P.frame.y })
end

-- After a long break: if Claude isn't working, go home and start a fresh chat.
local function afterBreak()
  local state = claudeState()
  if state == "busy" then return end
  goHome()
  if state ~= "idle" then return end -- "new" is already fresh; nil = no Claude
  hs.timer.doAfter(0.3, function()  -- Ghostty focuses the popover a moment after showing it
    if popoverFocused() then typeLine("/clear") end
  end)
end

local function onShown(el)
  P.el, P.visible = el, true
  P.frame = axFrame(el)
  P.observer:addWatcher(el, "AXUIElementDestroyed") -- fires when Ghostty hides it

  -- The first popover after Ghostty starts is a new session: put it at home.
  if P.freshLaunch then
    P.freshLaunch = false
    return goHome()
  end
  local saved = hs.settings.get(SAVE_KEY)
  if saved and onSomeScreen(saved.x, saved.y) then
    el:setAttributeValue("AXPosition", { x = saved.x, y = saved.y })
    P.frame = axFrame(el)
  end

  local hiddenFor = P.hiddenAt and (hs.timer.secondsSinceEpoch() - P.hiddenAt)
  if hiddenFor and hiddenFor > IDLE_SECONDS then afterBreak() end
end

-- Cmd+N: send the current chat to the background and start a new one.
local HOOK = os.getenv("HOME") .. "/.claude/hooks/claude-popover-state.sh"

local function shquote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function shellAlive(pid)
  -- Success is true. Failure is nil, not false (same as os.execute).
  local _, ok = hs.execute("/bin/kill -0 " .. pid)
  return ok == true
end

-- pgrep run by Hammerspoon exits 1 and sees no processes. ps does.
local function hasChild(pid)
  local out = hs.execute("/bin/ps -ax -o ppid=")
  if not out then return false end
  for ppid in out:gmatch("%d+") do
    if ppid == pid then return true end
  end
  return false
end

-- Pid of the popover's shell. The .zshrc block writes it, but that file still
-- names the previous shell after Ghostty restarts. A stale pid made Cmd+N
-- think the chat was a shell prompt and type "claude" into the live session.
local function popoverShell()
  local fh = io.open(CACHE .. "/shell-pid")
  local pid = fh and fh:read("*l")
  if fh then fh:close() end
  if pid and pid:match("^%d+$") and shellAlive(pid) then return pid end
  local out, ok = hs.execute(shquote(HOOK) .. " shell")
  pid = ok and out and out:match("(%d+)")
  if not pid or not shellAlive(pid) then return nil end
  fh = io.open(CACHE .. "/shell-pid", "w")
  if fh then fh:write(pid, "\n"); fh:close() end
  return pid
end

-- Any child counts. claude's process is named after its version (e.g. "2.1.337"),
-- so a name match on "claude" never finds it, and pgrep cannot be used here.
local function claudeRunning()
  local pid = popoverShell()
  if not pid then return false end
  return hasChild(pid)
end

-- nil: not chosen yet (older installs always started claude).
-- "": a bare shell. Anything else is the command the shell runs.
local function startupCommand()
  local fh = io.open(CACHE .. "/startup-command")
  if not fh then return nil end
  local s = fh:read("*a") or ""
  fh:close()
  return (s:gsub("%s+$", ""))
end

local function choosing()
  local fh = io.open(CACHE .. "/choosing")
  if not fh then return false end
  fh:close()
  return true
end

local function newChat()
  -- The first-run menu is the shell itself. Typing into it would answer it.
  if choosing() then return end
  local cmd = startupCommand()
  if cmd == nil then cmd = "claude" end
  if cmd == "" then
    hs.alert.show("This popover doesn't start a command", 1)
    return
  end
  local isClaude = cmd:match("^claude$") or cmd:match("^claude%s")
  if not claudeRunning() then
    typeLine(cmd) -- at the shell prompt
  elseif not isClaude then
    hs.alert.show("Cmd+N starts a new Claude Code chat", 1)
  elseif claudeState() == "new" then
    -- /bg on an empty chat opens the agents list instead of exiting claude.
    hs.alert.show("Already a new chat", 1)
  else
    -- /bg moves the chat to a background session and exits this claude; the
    -- .zshrc loop sees the flag and starts the same command again.
    local fh = io.open(NEW_FLAG, "w")
    if fh then fh:close() end
    typeLine("/bg")
    -- If /bg didn't exit claude, drop the flag so a later /exit really exits.
    hs.timer.doAfter(15, function() os.remove(NEW_FLAG) end)
  end
end

local function onHidden()
  P.visible, P.hiddenAt = false, hs.timer.secondsSinceEpoch()
end

-- Fallback for a resize we didn't intercept (e.g. a native border drag that
-- started outside EDGE): keep the edges opposite the dragged one in place.
local function onResized(el)
  local old, new = P.frame, axFrame(el)
  if not old or (new.w == old.w and new.h == old.h) then return end
  local m = hs.mouse.absolutePosition()
  local x = (m.x < old.x + old.w / 2) and (old.x + old.w - new.w) or old.x
  local y = (m.y < old.y + old.h / 2) and (old.y + old.h - new.h) or old.y
  el:setAttributeValue("AXPosition", { x = x, y = y })
  save({ x = x, y = y, w = new.w, h = new.h })
end

local function watchGhostty(app)
  if P.observer then P.observer:stop() end
  P.observer, P.el, P.visible, P.hiddenAt, P.startedOpaque = nil, nil, false, nil, false
  if not app then return end
  local obs = hs.axuielement.observer.new(app:pid())
  obs:callback(function(_, el, notif)
    if notif == "AXUIElementDestroyed" then return onHidden() end
    if el:attributeValue("AXIdentifier") ~= QT_ID then return end
    if notif == "AXWindowCreated" then
      onShown(el)
      -- Ghostty asks for focus when it shows the popover, but macOS only lets the
      -- app that received the key press activate, and that was Hammerspoon.
      el:asHSWindow():focus()
      -- Ghostty starts a window at background-opacity; Cmd+U (toggle_background_opacity,
      -- bound in claude-popover.ghostty) makes it opaque. Do that once per Ghostty
      -- run, so the popover starts opaque and Cmd+U switches it to transparent.
      if not P.startedOpaque then
        P.startedOpaque = true
        hs.timer.doAfter(0.3, function()
          if popoverFocused() then hs.eventtap.keyStroke({ "cmd" }, "u", 10000) end
        end)
      end
    else
      onResized(el)
    end
  end)
  local root = hs.axuielement.applicationElement(app)
  obs:addWatcher(root, "AXWindowCreated")
  obs:addWatcher(root, "AXWindowResized")
  P.observer = obs:start()

  -- The popover may already be open (e.g. after a Hammerspoon reload).
  for _, win in ipairs(app:allWindows()) do
    local el = hs.axuielement.windowElement(win)
    if el and el:attributeValue("AXIdentifier") == QT_ID then onShown(el) end
  end
end

-- Option+Space is handled here, not by a Ghostty `global:` keybind. Global
-- keybinds need Accessibility for Ghostty, and macOS silently stops honoring that
-- grant when Ghostty's code signature changes (every rebuild of the patched app).
-- Clicking View > Quick Terminal through the accessibility API works while
-- Ghostty is in the background and takes about a millisecond.
local QT_MENU = { "View", "Quick Terminal" }

local function togglePopover(app)
  if not app:selectMenuItem(QT_MENU) then
    hs.alert.show("claude-popover: Ghostty has no View > Quick Terminal menu item")
  end
end

-- Launch Ghostty with no normal window (only for this launch; opening Ghostty
-- yourself still opens one). `open` passes its environment on to the app, and
-- Hammerspoon's is whatever started it: restarted from a terminal or an agent,
-- it carries NO_COLOR, CLAUDECODE, SHLVL and more, which would turn off colors
-- in the popover or keep its shell from starting claude. So Ghostty gets only
-- what a normally opened app has; the login shell builds the rest.
local LAUNCH_ENV = { HOME = 1, USER = 1, LOGNAME = 1, SHELL = 1, TMPDIR = 1, LANG = 1,
  SSH_AUTH_SOCK = 1, __CF_USER_TEXT_ENCODING = 1 }

local function launchGhostty()
  local task = hs.task.new("/usr/bin/open", nil, { "-g", "-b", GHOSTTY, "--args", "--initial-window=false" })
  local env = { PATH = "/usr/bin:/bin:/usr/sbin:/sbin" }
  for k, v in pairs(task:environment()) do
    if LAUNCH_ENV[k] then env[k] = v end
  end
  task:setEnvironment(env)
  task:start()
end

-- Re-attach when Ghostty relaunches (new pid). The delay gives the new process
-- time to register with the accessibility system.
P.appWatcher = hs.application.watcher.new(function(_, event, app)
  if app:bundleID() ~= GHOSTTY then return end
  if event == hs.application.watcher.launched then
    hs.timer.doAfter(1, function()
      watchGhostty(app)
      P.freshLaunch = true
      -- Launched by Option+Space below: open the popover now.
      if P.launching then
        P.launching = false
        togglePopover(app)
      end
    end)
  elseif event == hs.application.watcher.terminated then
    watchGhostty(nil)
  end
end):start()
watchGhostty(hs.application.get(GHOSTTY))

P.shortcutTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(ev)
  if ev:getKeyCode() ~= hs.keycodes.map.space then return false end
  local f = ev:getFlags()
  if not f.alt or f.cmd or f.ctrl or f.shift then return false end
  -- Holding the keys down: toggle once, not on every key repeat.
  if ev:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) ~= 0 then return true end
  local app = hs.application.get(GHOSTTY)
  if app then
    hs.timer.doAfter(0, function() togglePopover(app) end) -- no AX calls inside the tap
  elseif not P.launching then
    P.launching = true
    launchGhostty()
    hs.timer.doAfter(15, function() P.launching = false end) -- give up if it never launches
  end
  return true
end):start()

-- Which borders (l/r/t/b) point p grabs on frame f, or nil if none.
local function edgesAt(f, p)
  local e = {
    l = math.abs(p.x - f.x) <= EDGE, r = math.abs(p.x - (f.x + f.w)) <= EDGE,
    t = math.abs(p.y - f.y) <= EDGE, b = math.abs(p.y - (f.y + f.h)) <= EDGE,
  }
  if e.l or e.r or e.t or e.b then return e end
end

-- New frame for dragging edges e of start frame s by dx,dy, kept within
-- screen bounds b (macOS would shrink anything larger, mismatching the outline).
local function resized(s, e, dx, dy, b)
  local f = { x = s.x, y = s.y, w = s.w, h = s.h }
  if e.r then f.w = math.max(MIN_W, math.min(s.w + dx, b.x + b.w - s.x)) end
  if e.b then f.h = math.max(MIN_H, math.min(s.h + dy, b.y + b.h - s.y)) end
  if e.l then f.w = math.max(MIN_W, math.min(s.w - dx, s.x + s.w - b.x)); f.x = s.x + s.w - f.w end
  if e.t then f.h = math.max(MIN_H, math.min(s.h - dy, s.y + s.h - b.y)); f.y = s.y + s.h - f.h end
  return f
end

local function outline(f)
  local c = hs.canvas.new(f):level(hs.canvas.windowLevels.overlay)
  c[1] = {
    type = "rectangle", action = "stroke", strokeWidth = 2,
    strokeColor = { white = 1, alpha = 0.85 },
    roundedRectRadii = { xRadius = 6, yRadius = 6 },
  }
  return c:show()
end

local T = hs.eventtap.event.types
local drag = nil

P.mouseTap = hs.eventtap.new({ T.leftMouseDown, T.leftMouseDragged, T.leftMouseUp }, function(ev)
  local t = ev:getType()
  local p = hs.geometry.point(ev:location())

  if t == T.leftMouseDown then
    local f = P.visible and P.frame
    -- Cheap reject for every click that isn't on or near the popover.
    if not f or p.x < f.x - EDGE or p.x > f.x + f.w + EDGE
        or p.y < f.y - EDGE or p.y > f.y + f.h + EDGE then
      return false
    end
    local fl = ev:getFlags()
    -- Ctrl+Cmd anywhere, or a plain press on Ghostty's "..." grab handle at
    -- the top center (normally used to drag a pane), moves the popover.
    local onHandle = math.abs(p.x - (f.x + f.w / 2)) <= HANDLE_W / 2 and p.y >= f.y and p.y <= f.y + HANDLE_H
    if (fl.cmd and fl.ctrl) or onHandle then
      drag = { move = true, start = f, p0 = p }
      return true
    end
    local e = edgesAt(f, p)
    if not e then return false end
    local bounds = P.el:asHSWindow():screen():frame()
    drag = { start = f, p0 = p, edges = e, bounds = bounds, outline = outline(f) }
    return true
  end

  if not drag then return false end
  local dx, dy = p.x - drag.p0.x, p.y - drag.p0.y

  if drag.move then
    local f = { x = drag.start.x + dx, y = drag.start.y + dy, w = drag.start.w, h = drag.start.h }
    P.el:setAttributeValue("AXPosition", { x = f.x, y = f.y })
    if t == T.leftMouseUp then save(f); drag = nil end
  else
    local f = resized(drag.start, drag.edges, dx, dy, drag.bounds)
    drag.outline:frame(f)
    if t == T.leftMouseUp then
      apply(f)
      -- Keep the outline up while Ghostty redraws at the new size (a frame or two).
      local o = drag.outline
      hs.timer.doAfter(0.12, function() o:delete() end)
      drag = nil
    end
  end
  return true
end):start()

-- Cmd+N while the popover has focus (Ghostty would otherwise open a normal window).
P.keyTap = hs.eventtap.new({ T.keyDown }, function(ev)
  if ev:getKeyCode() ~= hs.keycodes.map.n or not P.visible then return false end
  local f = ev:getFlags()
  if not f.cmd or f.ctrl or f.alt or f.shift then return false end
  if not popoverFocused() then return false end
  hs.timer.doAfter(0, newChat) -- type outside the event callback
  return true
end):start()

return P
