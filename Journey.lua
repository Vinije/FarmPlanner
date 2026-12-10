local ADDON, FP = ...

-- A journey: the way to a place as a list of steps (use the hearthstone, fly from A to B, take the boat, ride
-- to the farm area, ...). One step is current at a time: its waypoint is set, and when the player reaches the
-- end of the step (or presses Next) the journey moves on. After the last step a farming session starts for
-- drop and gather areas. The windows only read this module's state and call its functions.
local J = {}
FP.Journey = J

local ARRIVE_RX, ARRIVE_RY = 0.025, 0.04   -- how close counts as "arrived" for a travel step (map units)
local TICK = 1.5                           -- seconds between arrival checks

-- Steps whose waypoint is where they start (the flight master, the dock), not where they end.
local DEPART = { fly = true, boat = true, zeppelin = true, tram = true }

local HINTS = {
  ride = "Follow the waypoint.",
  walk = "Follow the waypoint.",
  fly = "Talk to the flight master at the waypoint and pick the destination.",
  boat = "Board the boat at the dock marked by the waypoint.",
  zeppelin = "Board the zeppelin at the tower marked by the waypoint.",
  tram = "Take the tram at the marked entrance.",
  hearth = "Use your hearthstone.",
  teleport = "Cast the teleport spell.",
  arrive = "You will be told when you arrive.",
}

-- How the journey is shown and followed; every one of these is a setting (UI\Settings.lua, "Journey").
local DEFAULTS = {
  enabled = true,      -- show the journey on screen
  view = 1,            -- 1 = one step at a time, 2 = all steps as a list
  x = 0, top = 120,    -- position: pixels right of the screen centre, pixels below the top edge
  scale = 1, alpha = 1,
  lock = false,        -- lock the position (no dragging)
  waypoint = true,     -- set the map waypoint (and the TomTom arrow) for each step
  autoAdvance = true,  -- move on when the player arrives
  hint = true,         -- show a line of help for the step
  preview = true,      -- show the next step
}

function J.Settings()
  return FP.DB.Section("journeyHud", DEFAULTS)
end

local journey, ticker
local listeners = {}

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99FarmPlanner:|r " .. msg)
end

local function changed()
  for _, fn in ipairs(listeners) do fn() end
end

-- The display registers here to redraw when the journey (or a journey setting) changes.
function J.OnChange(fn) listeners[#listeners + 1] = fn end

function J.Hint(step) return HINTS[step.kind] or "" end

local function stopTicker()
  if ticker then ticker:Cancel(); ticker = nil end
end

local function point(node)
  return { mapId = node.m, x = node.x, y = node.y, name = node.name }
end

-- Steps of a Travel route. The last ride to the destination itself is left out: the final step covers it.
local function routeSteps(route)
  local steps = {}
  for i, st in ipairs(route.steps) do
    local lastRideToGoal = i == #route.steps and st.kind == "ride" and st.to.kind == "dest"
    if not lastRideToGoal then
      local s = { kind = st.kind, text = st.text, secs = st.secs, to = point(st.to) }
      if DEPART[st.kind] then
        s.at = point(st.from)
      elseif st.kind ~= "hearth" and st.kind ~= "teleport" then
        s.at = s.to
      end
      steps[#steps + 1] = s
    end
  end
  return steps
end

local function zoneName(mapId)
  return FP.Data.ZoneName(mapId) or "the area"
end

-- The last step: be at the farm area / vendor / destination.
local function finalStep(area, item, dest)
  local to, text
  if area then
    to = { mapId = area.mapId, x = area.tx or area.x, y = area.ty or area.y, rx = area.rx, ry = area.ry, name = zoneName(area.mapId) }
    if area.kind == "vendor" then
      text = string.format("Buy %s from %s", item and item.name or "the item", area.vendor and area.vendor.name or "the vendor")
    elseif area.kind == "gather" then
      text = string.format("Gather %s in %s", item and item.name or "the item", to.name)
    else
      text = string.format("Farm %s in %s%s", item and item.name or "here", to.name,
        area.perHour and string.format(" (about %.0f/h)", area.perHour) or "")
    end
  else
    to = { mapId = dest.m, x = dest.x, y = dest.y, name = dest.name }
    text = "Arrive at " .. (dest.name or "the destination")
  end
  return { kind = "arrive", text = text, to = to, at = to, final = true }
end

-- ---------------------------------------------------------------------------
-- Moving through the steps
-- ---------------------------------------------------------------------------
local function goTo(i)
  if not journey then return end
  i = math.max(1, math.min(i, #journey.steps))
  journey.index = i
  local step = journey.steps[i]
  chat(string.format("step %d/%d: %s", i, #journey.steps, step.text))
  if step.at and J.Settings().waypoint then
    local method = FP.Map.Navigate({ mapId = step.at.mapId, tx = step.at.x, ty = step.at.y }, step.text)
    if not method then chat("no waypoint could be set; open the map to find the place.") end
  else
    FP.Map.ClearWaypoint()
    chat(J.Hint(step))
  end
  changed()
end

local function finish()
  if not journey or journey.done then return end
  journey.done = true
  stopTicker()
  FP.Map.ClearWaypoint()
  local area, item = journey.area, journey.item
  if area and item and area.kind ~= "vendor" then
    FP.Session.StartNow(area, item.id, item.name)
    chat("you have arrived. The farming session for " .. item.name .. " has started.")
  elseif area and area.kind == "vendor" then
    chat("you have arrived. Buy " .. (item and item.name or "the item") .. " from " .. (area.vendor and area.vendor.name or "the vendor") .. ".")
  else
    chat("you have arrived.")
  end
  changed()
end

-- True when the player is at the end of the step.
function J.Arrived(step)
  return FP.Session.HasArrived({
    mapId = step.to.mapId, x = step.to.x, y = step.to.y,
    rx = step.to.rx or ARRIVE_RX, ry = step.to.ry or ARRIVE_RY,
  })
end

-- One arrival check (also called by the timer).
function J.Tick()
  if not journey or journey.done or not J.Settings().autoAdvance then return end
  local step = journey.steps[journey.index]
  if step and J.Arrived(step) then
    if journey.index >= #journey.steps then finish() else goTo(journey.index + 1) end
  end
end

local function begin(j)
  J.Stop(true)
  journey = j
  j.index, j.done = 0, false
  if _G.C_Timer and _G.C_Timer.NewTicker then ticker = _G.C_Timer.NewTicker(TICK, J.Tick) end
  if j.note then chat(j.note) end
  goTo(1)
end

-- ---------------------------------------------------------------------------
-- Starting and stopping
-- ---------------------------------------------------------------------------
-- A journey to a farm area or a vendor (area from the planner) for an item { id, name }.
function J.StartFor(area, item)
  local dest = { name = item and item.name or "destination", m = area.mapId, x = area.tx or area.x, y = area.ty or area.y }
  local res, why = FP.Travel.Plan(dest)
  local steps = res and routeSteps(res.best) or {}
  steps[#steps + 1] = finalStep(area, item)
  local title
  if area.kind == "vendor" then
    title = string.format("Buy %s from %s", item and item.name or "the item", area.vendor and area.vendor.name or "the vendor")
  else
    title = string.format("Farm %s in %s", item and item.name or "here", zoneName(area.mapId))
  end
  begin({
    title = title, steps = steps, item = item, area = area, secs = res and res.best.total or nil,
    note = (not res) and ("no travel route (" .. tostring(why) .. "): heading straight there.") or nil,
  })
end

-- A journey to a place without an item: dest = { name, m, x, y }, res = the result of Travel.Plan(dest).
function J.StartTravel(dest, res)
  local steps = res and routeSteps(res.best) or {}
  steps[#steps + 1] = finalStep(nil, nil, dest)
  begin({ title = "Travel to " .. (dest.name or "the destination"), steps = steps, secs = res and res.best.total or nil })
end

-- Plans the route to dest and starts it; returns false and a reason when there is no way.
function J.StartRoute(dest)
  local res, why = FP.Travel.Plan(dest)
  if not res then return false, why end
  J.StartTravel(dest, res)
  return true
end

function J.Stop(silent)
  stopTicker()
  local had = journey ~= nil
  journey = nil
  if had then
    FP.Map.ClearWaypoint()
    if not silent then chat("journey stopped.") end
    changed()
  end
end

function J.Next()
  if not journey or journey.done then
    chat("no journey is running. Pick an item and press Navigate in the window.")
    return false
  end
  if journey.index >= #journey.steps then finish() else goTo(journey.index + 1) end
  return true
end

function J.Prev()
  if journey and not journey.done and journey.index > 1 then goTo(journey.index - 1) end
end

-- Makes step i the current one (and sets its waypoint again).
function J.GoTo(i)
  if journey and not journey.done then goTo(i) end
end

-- Skips the rest of the travel and starts the farming session now (also works without a journey, see the UI).
function J.StartSessionNow()
  if not (journey and journey.area and journey.item and journey.area.kind ~= "vendor") then return false end
  finish()
  return true
end

-- ---------------------------------------------------------------------------
-- State for the windows
-- ---------------------------------------------------------------------------
function J.Get() return journey end
function J.Active() return journey ~= nil and not journey.done end

-- "step" (one step at a time) or "list" (all steps).
function J.Mode()
  return J.Settings().view == 2 and "list" or "step"
end

function J.SetMode(mode)
  J.Settings().view = mode == "list" and 2 or 1
  changed()
end

function J.PrintSteps()
  if not journey then chat("no journey is running.") return end
  chat(journey.title .. ":")
  for i, s in ipairs(journey.steps) do
    chat(string.format("  %s %d. %s", i == journey.index and ">" or " ", i, s.text))
  end
end
