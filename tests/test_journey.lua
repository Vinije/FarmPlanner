-- Journey: the step-by-step way to a farm area or vendor, arrival detection and the session that starts on arrival.
dofile(ROOT .. "/tests/boot.lua")
local J, Planner = FP.Journey, FP.Planner

print("journey")

local silk = { id = 4306, name = "Silk Cloth" }

local function farmArea()
  return Planner.Find(ZONE["Arathi Highlands"], 4306).areas[1]
end

-- puts the player at the end of a step
local function standAt(step)
  PLAYER.map, PLAYER.x, PLAYER.y = step.to.mapId, step.to.x, step.to.y
end

local function reset()
  J.Stop(true)
  FP.DB.Get().journeyHud = nil   -- default journey settings
  FP.Session.Stop(true)
  PLAYER.map, PLAYER.x, PLAYER.y = ZONE["Stormwind City"], 0.66, 0.62
end

test("a farm journey is travel steps followed by a farm step", function()
  reset()
  local area = farmArea()
  J.StartFor(area, silk)
  local j = J.Get()
  ok(j and #j.steps >= 2, "travel steps plus the final step")
  eq(j.index, 1, "starts on the first step")
  local last = j.steps[#j.steps]
  eq(last.kind, "arrive")
  contains(last.text, "Farm Silk Cloth in Arathi Highlands")
  ok(last.final)
  ok(J.Active())
end)

test("Next and Previous move between steps", function()
  local j = J.Get()
  J.Next()
  eq(j.index, 2)
  J.Prev()
  eq(j.index, 1)
  J.GoTo(2)
  eq(j.index, 2)
end)

test("a step finishes by itself when the player arrives at its end", function()
  reset()
  J.StartFor(farmArea(), silk)
  local j = J.Get()
  J.Tick()
  eq(j.index, 1, "not there yet")
  standAt(j.steps[1])
  J.Tick()
  eq(j.index, 2, "arrival moved the journey on")
end)

test("arriving at the last step starts the farming session", function()
  reset()
  J.StartFor(farmArea(), silk)
  local j = J.Get()
  local guard = 0
  while not j.done and guard < 30 do
    standAt(j.steps[j.index])
    J.Tick()
    guard = guard + 1
  end
  ok(j.done, "the journey finished")
  ok(not J.Active())
  eq(FP.Session.State(), "running", "a session started")
  eq(FP.Session.Snapshot().itemName, "Silk Cloth")
end)

test("the session can be started manually, skipping the travel", function()
  reset()
  J.StartFor(farmArea(), silk)
  ok(J.StartSessionNow())
  ok(J.Get().done)
  eq(FP.Session.State(), "running")
end)

test("a vendor journey ends with the purchase and starts no session", function()
  reset()
  local vendor = { kind = "vendor", mapId = ZONE["Westfall"], x = 0.5, y = 0.5, tx = 0.5, ty = 0.5, rx = 0.015, ry = 0.022,
    vendor = { name = "Test Vendor" } }
  J.StartFor(vendor, { id = 1, name = "Thing" })
  local j = J.Get()
  eq(j.steps[#j.steps].text, "Buy Thing from Test Vendor")
  local guard = 0
  while not j.done and guard < 30 do
    standAt(j.steps[j.index])
    J.Tick()
    guard = guard + 1
  end
  ok(j.done)
  eq(FP.Session.State(), nil, "no farming session for a vendor")
  ok(not J.StartSessionNow(), "no manual session for a vendor either")
end)

test("a plain route becomes a journey that ends at the destination", function()
  reset()
  local dest = FP.Travel.Search("Darnassus", 1)[1]
  ok(J.StartRoute(dest))
  local j = J.Get()
  eq(j.steps[1].kind, "teleport", "uses the known Darnassus teleport")
  contains(j.steps[#j.steps].text, "Arrive at Darnassus")
  eq(FP.Session.State(), nil)
end)

test("without a route the journey still goes straight to the place", function()
  reset()
  PLAYER.map = nil   -- the game cannot say where the player is
  J.StartFor(farmArea(), silk)
  local j = J.Get()
  eq(#j.steps, 1, "only the final step")
  PLAYER.map = ZONE["Stormwind City"]
end)

test("stopping clears the journey; the view mode is remembered", function()
  reset()
  J.StartFor(farmArea(), silk)
  J.Stop()
  eq(J.Get(), nil)
  J.SetMode("step")
  eq(J.Mode(), "step")
  J.SetMode("list")
  eq(J.Mode(), "list")
end)

local H = FP.JourneyHud

test("the on-screen journey shows the current step, and the list view shows all of them", function()
  reset()
  J.StartFor(farmArea(), silk)
  local hud = FarmPlannerJourney
  ok(hud and hud:IsShown(), "the panel is showing")
  local j = J.Get()
  eq(J.Mode(), "list", "the tracker-style list is the default view")
  contains(hud.counter:GetText(), "1 /")
  ok(not hud.step:IsShown() and hud.rows[1]:IsShown(), "list view shows the rows")
  local plain = hud.rows[1].text:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  eq(plain, j.steps[1].text)
  contains(hud.header:GetText(), "Journey")
  J.SetMode("step")
  eq(hud.step:GetText(), j.steps[1].text)
  ok(hud.step:IsShown() and not hud.rows[1]:IsShown(), "step view shows one big step, no list")
  J.SetMode("list")
end)

test("switching the display off hides it but the journey still runs", function()
  reset()
  J.Settings().enabled = false
  J.StartFor(farmArea(), silk)
  ok(J.Active(), "the journey runs")
  ok(not FarmPlannerJourney or not FarmPlannerJourney:IsShown(), "nothing on screen")
  J.Settings().enabled = true
  H.Refresh()
  ok(FarmPlannerJourney:IsShown(), "back on")
end)

test("position settings become the anchor, taking the scale into account", function()
  reset()
  local st = J.Settings()
  st.x, st.top, st.scale = 100, 200, 2
  local x, y = H.Anchor()
  eq(x, 50)
  eq(y, -100)
  H.ResetPosition()
  eq(st.x, 0); eq(st.top, 120); eq(st.scale, 1)
end)

test("distance and direction to the waypoint", function()
  reset()
  PLAYER.map, PLAYER.x, PLAYER.y = ZONE["Arathi Highlands"], 0.5, 0.5
  local step = { at = { mapId = ZONE["Arathi Highlands"], x = 0.5, y = 0.3 } }
  contains(H.Direction(step), " N", "straight up the map is north")
  step.at.x, step.at.y = 0.8, 0.5
  contains(H.Direction(step), " E")
  step.at.mapId = ZONE["Westfall"]
  eq(H.Direction(step), "in another zone")
  eq(H.Direction({}), "", "a step without a waypoint has no direction")
end)

test("with the waypoint setting off, no map waypoint is set", function()
  reset()
  local calls, original = 0, FP.Map.Navigate
  FP.Map.Navigate = function() calls = calls + 1 return "test" end
  J.Settings().waypoint = false
  J.StartFor(farmArea(), silk)
  eq(calls, 0)
  J.Settings().waypoint = true
  J.StartFor(farmArea(), silk)
  ok(calls >= 1, "the waypoint is set when the setting is on")
  FP.Map.Navigate = original
end)

test("with automatic advance off, arriving does not move the journey on", function()
  reset()
  J.Settings().autoAdvance = false
  J.StartFor(farmArea(), silk)
  local j = J.Get()
  standAt(j.steps[1])
  J.Tick()
  eq(j.index, 1)
  J.Next()
  eq(j.index, 2, "the Next button still works")
end)

test("a walking path from Shortest Path Forever is kept for drawing", function()
  local P = FP.Paths
  _G.ShortestPathForever = nil
  eq(P.API(), nil)
  eq(P.RequestTo({ mapId = 1, x = 0.5, y = 0.5 }), false)
  local asked
  _G.ShortestPathForever = { API = { version = 2, minor = 18, WalkPath = function(owner, from, to, cb)
    asked = { owner = owner, from = from, to = to }
    cb({ waypoints = { { map = 1, x = 0.1, y = 0.1 }, { map = 1, x = 0.2, y = 0.15 }, { map = 1, x = 0.5, y = 0.5 } }, yards = 100 })
    return function() end
  end } }
  ok(P.API() ~= nil)
  ok(P.RequestTo({ mapId = 1, x = 0.5, y = 0.5 }))
  eq(asked.from, "player")
  eq(asked.to.map, 1)
  local path = P.Get()
  ok(path and #path.pts == 3 and path.map == 1, "the bends are stored")
  P.Clear()
  eq(P.Get(), nil)
  _G.ShortestPathForever = nil
end)
test("the /farm path report runs with and without Shortest Path Forever", function()
  _G.ShortestPathForever = nil
  local lines = FP.Paths.Status()
  ok(#lines >= 4, "report lines")
  contains(lines[1], "NOT found")
  SlashCmdList["FARMPLANNER"]("path")
end)
test("the real walking distance replaces the straight line for the current step", function()
  local step = { at = { mapId = 1, x = 0.5, y = 0.5 } }
  eq(FP.Paths.YardsTo(step), nil)
  _G.ShortestPathForever = { API = { version = 2, minor = 18, WalkPath = function(o, f, to, cb)
    cb({ waypoints = { { map = 1, x = 0.1, y = 0.1 }, { map = 1, x = 0.5, y = 0.5 } }, yards = 250 })
    return function() end
  end } }
  FP.Paths.RequestTo(step.at, step)
  eq(FP.Paths.YardsTo(step), 250)
  eq(FP.Paths.YardsTo({ at = step.at }), nil, "another step has no path distance")
  FP.Paths.Clear()
  _G.ShortestPathForever = nil
end)
test("a path to another map is built from the walking stretches of the planned route", function()
  local pm = FP.Vendors.PlayerPosition() or 1
  _G.ShortestPathForever = { API = { version = 2, minor = 18, PlanRoute = function(owner, from, to, cb)
    cb({ seconds = 300, legs = {
      { mode = "walk", waypoints = { { map = pm, x = 0.1, y = 0.1 }, { map = pm, x = 0.2, y = 0.2 } } },
      { mode = "boat" },
      { mode = "walk", waypoints = { { map = 77, x = 0.3, y = 0.3 }, { map = 77, x = 0.4, y = 0.4 }, { map = 77, x = 0.5, y = 0.4 } } },
    } })
    return function() end
  end } }
  FP.Paths.Clear()
  ok(FP.Paths.RequestTo({ mapId = 77, x = 0.5, y = 0.4 }))
  local path = FP.Paths.Get()
  ok(path and #path.lines == 2, "one line per walking stretch")
  eq(path.lines[1].map, pm)
  eq(path.lines[2].map, 77)
  eq(#path.lines[2].pts, 3)
  FP.Paths.Clear()
  _G.ShortestPathForever = nil
end)
test("with Shortest Path Forever installed, navigating hands the way over and keeps only the arrival here", function()
  local called, cancelled
  _G.ShortestPathForever = { API = { version = 2, minor = 18,
    Navigate = function(owner, map, x, y, title) called = { owner = owner, map = map, x = x, y = y, title = title } return true end,
    Cancel = function(owner) cancelled = owner return true end } }
  local area = { kind = "drop", mapId = ZONE["Westfall"], x = 0.5, y = 0.5, tx = 0.5, ty = 0.5, rx = 0.05, ry = 0.05 }
  J.StartFor(area, { id = 1, name = "Thing" })
  local j = J.Get()
  ok(j.handed, "marked as handed over")
  eq(#j.steps, 1)
  eq(called.owner, "FarmPlanner")
  eq(called.map, ZONE["Westfall"])
  ok(not (FarmPlannerJourney and FarmPlannerJourney:IsShown()), "the own panel stays hidden")
  J.Stop(true)
  eq(cancelled, "FarmPlanner")
  -- switched off, the addon guides itself
  FP.DB.Section("nav", {}).mode = 3
  J.StartFor(area, { id = 1, name = "Thing" })
  ok(not J.Get().handed)
  J.Stop(true)
  FP.DB.Section("nav", {}).mode = 1
  _G.ShortestPathForever = nil
end)
test("a farm loop is reordered by real walking cost and walked along the paths", function()
  FP.DB.Section("route", {}).walkLoops = true
  local function d(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end
  _G.ShortestPathForever = { API = { version = 2, minor = 18,
    EstimateWalks = function(owner, from, targets, cb)
      local costs = {}
      for k, t in ipairs(targets) do costs[k] = d(from, t) end
      cb(costs)
      return function() end
    end,
    WalkPath = function(owner, from, to, cb)
      cb({ waypoints = { from, { map = from.map, x = (from.x + to.x) / 2, y = (from.y + to.y) / 2 + 0.01 }, to }, yards = 1 })
      return function() end
    end } }
  local area = { kind = "drop", mapId = 1, route = { { x = 0.1, y = 0.1 }, { x = 0.9, y = 0.1 }, { x = 0.2, y = 0.1 }, { x = 0.5, y = 0.5 } } }
  local done = false
  FP.Paths.RefineLoop(area, function() done = true end)
  ok(done and area.walk, "the loop was refined")
  eq(area.route[1].x, 0.1)
  eq(area.route[2].x, 0.2, "the nearest stop now comes second")
  ok(#area.walk > #area.route, "bends were added")
  eq(area.walk[1].x, 0.1)
  -- a refined loop is left alone, and the setting can switch it off
  local again = { kind = "drop", mapId = 1, route = { { x = 0.1, y = 0.1 }, { x = 0.9, y = 0.1 }, { x = 0.2, y = 0.1 } } }
  FP.DB.Section("route", {}).walkLoops = false
  FP.Paths.RefineLoop(again, function() error("should not run") end)
  FP.DB.Section("route", {}).walkLoops = true
  _G.ShortestPathForever = nil
end)
test("the navigation provider follows the mode and falls back to the built-in planner", function()
  local N = FP.Nav
  local nav = FP.DB.Section("nav", {})
  _G.ShortestPathForever = nil
  nav.mode = 1
  eq(N.Provider(), "builtin")
  ok(not N.Precise())
  _G.ShortestPathForever = { API = { version = 2, minor = 18, WalkPath = function(o, f, t, cb) cb({ waypoints = { f, t }, yards = 7 }) return function() end end } }
  eq(N.Provider(), "spf", "automatic uses it when installed")
  nav.mode = 3
  eq(N.Provider(), "builtin", "built-in can be forced")
  local got
  local c = N.WalkPath("t", { map = 1, x = 0.1, y = 0.1 }, { map = 1, x = 0.2, y = 0.2 }, function(path) got = path end)
  ok(c and got and #got.waypoints == 2, "the built-in walk is a straight line")
  eq(N.Navigate("t", 1, 0.5, 0.5, "x"), false, "the built-in planner has no guidance of its own")
  nav.mode = 2
  eq(N.Provider(), "spf")
  nav.mode = 1
  _G.ShortestPathForever = nil
end)
test("place names in a step are coloured", function()
  local H = FP.JourneyHud
  eq(H.Colorize("Fly from A to B"), "Fly from |cffffd100A|r to |cffffd100B|r")
  eq(H.Colorize("Ride to Stormwind, Elwynn"), "Ride to |cffffd100Stormwind, Elwynn|r")
  eq(H.Colorize("Use your hearthstone"), "Use your hearthstone")
end)
test("the last ride is merged into the final step, and icons follow how you travel", function()
  local H = FP.JourneyHud
  local T = FP.Travel
  _G.IsMounted = function() return false end
  eq(T.CurrentSpeed(), 7, "on foot")
  eq(H.StepIcon({ kind = "ride" }), H.StepIcon({ kind = "walk" }), "on foot shows the walk icon")
  _G.IsMounted = function() return true end
  _G.GetUnitSpeed = function() return 14, 14, 14, 4.7 end
  eq(T.CurrentSpeed(), 14, "the speed of the mount you are on")
  ok(H.StepIcon({ kind = "ride" }) ~= H.StepIcon({ kind = "walk" }), "mounted shows the ride icon")
  ok(H.StepIcon({ kind = "ride" }) ~= H.StepIcon({ kind = "fly" }), "a flight path has its own flight master icon")
  _G.GetUnitSpeed = function() return 7, 7, 7, 4.7 end
  eq(T.CurrentSpeed(), 11, "mounted but the speed is not readable")
  -- the planned ride times follow a change of speed
  reset()
  _G.IsMounted = function() return false end
  J.StartFor(farmArea(), silk)
  local j = J.Get()
  local ride
  for _, st in ipairs(j.steps) do if st.kind == "ride" or st.move == "ride" then ride = st end end
  if ride then
    local before = ride.secs
    _G.IsMounted = function() return true end
    _G.GetUnitSpeed = function() return 14, 14, 14, 4.7 end
    J.Tick()
    ok(ride.secs < before, "a mount makes the ride faster")
  end
  J.Stop(true)
  _G.IsMounted, _G.GetUnitSpeed = nil, nil
  eq(H.StepIcon({ kind = "arrive", move = "ride" }), H.StepIcon({ kind = "ride" }), "the final step shows how its stretch is travelled")
  reset()
  J.StartFor(farmArea(), silk)
  local steps = J.Get().steps
  local last = steps[#steps]
  eq(last.kind, "arrive")
  for i = 1, #steps - 1 do ok(steps[i].kind ~= "arrive") end
  if last.move then ok(last.secs and last.secs > 0, "the final step carries the time of the last ride") end
  J.Stop(true)
end)
local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
