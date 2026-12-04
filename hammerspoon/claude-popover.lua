-- claude-popover: turns Ghostty's quick terminal (Option+Space) into a
-- movable, resizable Claude Code popover.
--
--   * Ctrl+Cmd+drag anywhere on it to move it.
--   * Drag its border to resize it (an outline follows the mouse; the window
--     is resized once, on release).
--   * It reopens wherever you left it, at the size you left it.
--   * Reopening after IDLE_SECONDS hidden starts a fresh conversation (/clear),
--     but only if Claude is idle (tracked by claude-popover-state.sh hooks).
--
-- Why this lives in Hammerspoon: Ghostty recomputes the popover's origin on
-- every show and re-centers it on every resize, and the panel has no title bar.

local IDLE_SECONDS = 10 * 60
local EDGE = 6                -- px either side of the border that starts a resize
local MIN_W, MIN_H = 320, 200

local QT_ID = "com.mitchellh.ghostty.quickTerminal" -- identifier Ghostty sets for AX tools
local GHOSTTY = "com.mitchellh.ghostty"
local SAVE_KEY = "claudePopover.topLeft"
local STATE_FILE = os.getenv("HOME") .. "/.cache/claude-popover/state"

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

-- Set size then position back to back: Ghostty re-centers inside the size
-- change, and the position call undoes that before the next screen refresh.
local function apply(f)
  save(f) -- first, so the AXWindowResized fallback sees nothing to fix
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

-- Type /clear into Claude, but only when it is idle and the popover has focus.
local function freshSession()
  if claudeState() ~= "idle" then return end
  hs.timer.doAfter(0.3, function()
    local focused = hs.window.focusedWindow()
    if not (P.el and focused and focused:id() == P.el:asHSWindow():id()) then return end
    hs.eventtap.keyStroke({ "ctrl" }, "u", 10000) -- drop any unsent draft line
    hs.eventtap.keyStrokes("/clear")
    hs.eventtap.keyStroke({}, "return", 10000)
  end)
end

local function onShown(el)
  P.el, P.visible = el, true
  local saved = hs.settings.get(SAVE_KEY)
  if saved and onSomeScreen(saved.x, saved.y) then
    el:setAttributeValue("AXPosition", { x = saved.x, y = saved.y })
  end
  P.frame = axFrame(el)
  P.observer:addWatcher(el, "AXUIElementDestroyed") -- fires when Ghostty hides it

  local hiddenFor = P.hiddenAt and (hs.timer.secondsSinceEpoch() - P.hiddenAt)
  if hiddenFor and hiddenFor > IDLE_SECONDS then freshSession() end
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
  P.observer, P.el, P.visible, P.hiddenAt = nil, nil, false, nil
  if not app then return end
  local obs = hs.axuielement.observer.new(app:pid())
  obs:callback(function(_, el, notif)
    if notif == "AXUIElementDestroyed" then return onHidden() end
    if el:attributeValue("AXIdentifier") ~= QT_ID then return end
    if notif == "AXWindowCreated" then onShown(el) else onResized(el) end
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

-- Re-attach when Ghostty relaunches (new pid). The delay gives the new process
-- time to register with the accessibility system.
P.appWatcher = hs.application.watcher.new(function(_, event, app)
  if app:bundleID() ~= GHOSTTY then return end
  if event == hs.application.watcher.launched then
    hs.timer.doAfter(1, function() watchGhostty(app) end)
  elseif event == hs.application.watcher.terminated then
    watchGhostty(nil)
  end
end):start()
watchGhostty(hs.application.get(GHOSTTY))

-- Which borders (l/r/t/b) point p grabs on frame f, or nil if none.
local function edgesAt(f, p)
  local e = {
    l = math.abs(p.x - f.x) <= EDGE, r = math.abs(p.x - (f.x + f.w)) <= EDGE,
    t = math.abs(p.y - f.y) <= EDGE, b = math.abs(p.y - (f.y + f.h)) <= EDGE,
  }
  if e.l or e.r or e.t or e.b then return e end
end

local function resized(s, e, dx, dy)
  local f = { x = s.x, y = s.y, w = s.w, h = s.h }
  if e.r then f.w = math.max(MIN_W, s.w + dx) end
  if e.b then f.h = math.max(MIN_H, s.h + dy) end
  if e.l then f.w = math.max(MIN_W, s.w - dx); f.x = s.x + s.w - f.w end
  if e.t then f.h = math.max(MIN_H, s.h - dy); f.y = s.y + s.h - f.h end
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
    if fl.cmd and fl.ctrl then
      drag = { move = true, start = f, p0 = p }
      return true
    end
    local e = edgesAt(f, p)
    if not e then return false end
    drag = { start = f, p0 = p, edges = e, outline = outline(f) }
    return true
  end

  if not drag then return false end
  local dx, dy = p.x - drag.p0.x, p.y - drag.p0.y

  if drag.move then
    local f = { x = drag.start.x + dx, y = drag.start.y + dy, w = drag.start.w, h = drag.start.h }
    P.el:setAttributeValue("AXPosition", { x = f.x, y = f.y })
    if t == T.leftMouseUp then save(f); drag = nil end
  else
    local f = resized(drag.start, drag.edges, dx, dy)
    drag.outline:frame(f)
    if t == T.leftMouseUp then
      drag.outline:delete()
      apply(f)
      drag = nil
    end
  end
  return true
end):start()

return P
