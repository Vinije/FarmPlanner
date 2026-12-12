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
  eq(hud.step:GetText(), j.steps[1].text)
  contains(hud.counter:GetText(), "1 /")
  ok(hud.step:IsShown() and not hud.rows[1]:IsShown(), "step view shows one big step, no list")
  J.SetMode("list")
  ok(not hud.step:IsShown() and hud.rows[1]:IsShown(), "list view shows the rows")
  contains(hud.rows[1].text:GetText(), j.steps[1].text)
  J.SetMode("step")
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
local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
