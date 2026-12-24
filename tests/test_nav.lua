-- Navigation: providers, arrival sessions, walk loops, and pit-stop detection.
dofile(ROOT .. "/tests/boot.lua")
local Nav, Planner = FP.Nav, FP.Planner

print("nav")

local silkCloth = { id = 4306, name = "Silk Cloth" }

local function getFarmArea()
  return Planner.Find(ZONE["Arathi Highlands"], 4306).areas[1]
end

local function resetState()
  Nav.Cancel()
  FP.Session.Stop(true)
  FP.DB.Get().nav = nil
  _G.ShortestPathForever, _G.TomTom = nil, nil
  PLAYER.map, PLAYER.x, PLAYER.y = ZONE["Stormwind City"], 0.66, 0.62
end

local function makeSpfStub(navigateFn)
  return {
    API = {
      version = 2,
      minor = 18,
      Navigate = navigateFn,
      Cancel = function() return true end,
      WalkPath = function(_, fromPoint, toPoint, callback)
        callback({ waypoints = { fromPoint, toPoint }, yards = 7 })
        return function() end
      end,
    },
  }
end

test("the provider follows the setting and what is installed", function()
  resetState()
  eq(Nav.Provider(), "pin")
  _G.TomTom = { AddWaypoint = function() return {} end }
  eq(Nav.Provider(), "tomtom")
  _G.ShortestPathForever = makeSpfStub(function() return true end)
  eq(Nav.Provider(), "spf", "Automatic prefers Shortest Path Forever")
  ok(Nav.Precise())

  local navSettings = FP.DB.Section("nav", {})
  navSettings.mode = 3
  eq(Nav.Provider(), "tomtom", "TomTom can be forced")
  navSettings.mode = 4
  eq(Nav.Provider(), "pin", "the map pin can be forced")
  ok(not Nav.Precise())
  navSettings.mode = 2
  eq(Nav.Provider(), "spf")
  resetState()
end)

test("Go hands the destination to Shortest Path Forever, and falls back when it refuses", function()
  resetState()
  local received
  _G.ShortestPathForever = makeSpfStub(function(owner, mapId, _, _, title)
    received = { owner = owner, map = mapId, title = title }
    return true
  end)
  local area = getFarmArea()
  eq(Nav.Go(area, "Farm Silk"), "Shortest Path Forever")
  eq(received.owner, "FarmPlanner")
  eq(received.map, ZONE["Arathi Highlands"])

  _G.ShortestPathForever = makeSpfStub(function() return false end)
  ok(Nav.Go(area, "Farm Silk") ~= "Shortest Path Forever", "refused: another way is used")
  resetState()
end)

test("cancelling takes a route back even when the first cancel is refused", function()
  resetState()
  local isOwned = false
  local callLog = {}
  _G.ShortestPathForever = {
    API = {
      version = 2,
      minor = 18,
      Navigate = function() isOwned = true; callLog[#callLog + 1] = "nav"; return true end,
      Cancel = function()
        callLog[#callLog + 1] = "cancel"
        if isOwned then isOwned = false; return true end
        return false
      end,
    },
  }
  Nav.Go(getFarmArea(), "x")
  isOwned = false
  callLog = {}
  Nav.Cancel()
  eq(table.concat(callLog, ","), "cancel,nav,cancel", "it takes the route over and cancels it")
  resetState()
end)

test("navigating to a point of the world map opens the session window with the way, and ends on arrival", function()
  resetState()
  FP.Session.ShowHUD(true)
  Nav.StartPoint(ZONE["Arathi Highlands"], 0.5, 0.5)
  ok(Nav.target and Nav.target.free, "a free destination is remembered")
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.title:GetText(), "Navigating")
  contains(FarmPlannerHUD.text:GetText(), "Arathi Highlands")
  contains(FarmPlannerHUD.text:GetText(), "not walkable paths")
  PLAYER.map, PLAYER.x, PLAYER.y = ZONE["Arathi Highlands"], 0.5, 0.5
  FP.Session.RefreshHUD()
  eq(Nav.target, nil, "arriving ends the navigation")
  resetState()
end)

test("a map pin the player places is navigated to when the setting is on, but the addon's own pin is not", function()
  resetState()
  local navSettings = FP.DB.Section("nav", {})
  local savedMap = _G.C_Map
  local pin = { uiMapID = ZONE["Arathi Highlands"], position = { x = 0.4, y = 0.6 } }
  _G.C_Map = setmetatable({
    GetUserWaypoint = function() return pin end,
    ClearUserWaypoint = function() end,
  }, { __index = savedMap })

  navSettings.autoPin = false
  Nav.OnUserWaypoint()
  eq(Nav.target, nil, "off: nothing happens")

  navSettings.autoPin = true
  Nav.OnUserWaypoint()
  ok(Nav.target and Nav.target.free and Nav.target.area.tx == 0.4, "on: the pin becomes the destination")

  Nav.Cancel()
  _G.C_Map = savedMap
  navSettings.autoPin = false
  resetState()
end)

test("while heading to a farm area the session window shows the way there", function()
  resetState()
  FP.Session.ShowHUD(true)
  Nav.Start(getFarmArea(), silkCloth)
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "Farm Silk Cloth")
  contains(FarmPlannerHUD.text:GetText(), "The timer starts when you arrive")
  contains(FarmPlannerHUD.text:GetText(), "Fastest")
  FP.Session.Stop(true)
  resetState()
end)

test("when Shortest Path Forever cannot walk the way, the windows fall back to this addon's own steps", function()
  resetState()
  local failureReason
  _G.ShortestPathForever = {
    API = {
      version = 2,
      minor = 18,
      Navigate = function() return true end,
      Cancel = function() return true end,
      JourneyState = function() return { failure = failureReason } end,
    },
  }
  FP.Session.ShowHUD(true)
  Nav.StartPoint(ZONE["Arathi Highlands"], 0.5, 0.5)
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "Follow its tracker")
  ok(not FarmPlannerHUD.text:GetText():find("Fastest", 1, true))

  failureReason = "unreachable"
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "found no walkable way")
  contains(FarmPlannerHUD.text:GetText(), "Fastest")
  Nav.Cancel()
  resetState()
end)

test("stopping the session also takes the navigation back, but starting a new one does not", function()
  resetState()
  local cancelCount = 0
  _G.ShortestPathForever = {
    API = {
      version = 2,
      minor = 18,
      Navigate = function() return true end,
      Cancel = function() cancelCount = cancelCount + 1; return true end,
    },
  }
  Nav.Start(getFarmArea(), silkCloth)
  FP.Session.Start()
  eq(FP.Session.State(), "running")

  local beforeRestart = cancelCount
  Nav.Start(getFarmArea(), silkCloth)
  ok(Nav.target, "the new navigation is not cancelled by the old session ending")
  eq(FP.Session.State(), "pending")

  FP.Session.Stop(true)
  ok(cancelCount > beforeRestart, "stopping the session cancelled the navigation")
  eq(Nav.target, nil)
  resetState()
end)

test("a different destination takes the old one back first, and a refusal is reported", function()
  resetState()
  local callLog = {}
  _G.ShortestPathForever = {
    API = {
      version = 2,
      minor = 18,
      Navigate = function(_, _, x) callLog[#callLog + 1] = "nav " .. x; return true end,
      Cancel = function() callLog[#callLog + 1] = "cancel"; return true end,
    },
  }
  local areaA = getFarmArea()
  local areaB = { mapId = areaA.mapId, tx = 0.9, ty = 0.9, x = 0.9, y = 0.9, kind = "drop" }
  Nav.Go(areaA, "one")
  Nav.Go(areaA, "one again")
  Nav.Go(areaB, "two")
  eq(table.concat(callLog, ","), "nav " .. (areaA.tx or areaA.x) .. ",nav " .. (areaA.tx or areaA.x) .. ",cancel,nav 0.9")

  _G.ShortestPathForever.API.Navigate = function() return false end
  Nav.Go(areaA, "three")
  ok(Nav.lastError, "the refusal is remembered")
  resetState()
end)

test("Start prepares a session that begins on arrival, and a vendor has none", function()
  resetState()
  Nav.Start(getFarmArea(), silkCloth)
  eq(FP.Session.State(), "pending")
  ok(Nav.target and Nav.target.item.id == 4306)
  FP.Session.Stop(true)

  Nav.Start({ kind = "vendor", mapId = ZONE["Westfall"], x = 0.5, y = 0.5, vendor = { name = "Bob", id = 1 } }, silkCloth)
  eq(FP.Session.State(), nil, "no farming session for a vendor")
  Nav.Cancel()
  eq(Nav.target, nil)
  resetState()
end)

test("a farm loop is reordered by real walking cost and walked along the paths", function()
  resetState()
  FP.DB.Section("route", {}).walkLoops = true
  local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end
  _G.ShortestPathForever = {
    API = {
      version = 2,
      minor = 18,
      EstimateWalks = function(_, fromPoint, targets, callback)
        local costs = {}
        for i, target in ipairs(targets) do costs[i] = dist(fromPoint, target) end
        callback(costs)
        return function() end
      end,
      WalkPath = function(_, fromPoint, toPoint, callback)
        callback({
          waypoints = {
            fromPoint,
            { map = fromPoint.map, x = (fromPoint.x + toPoint.x) / 2, y = (fromPoint.y + toPoint.y) / 2 + 0.01 },
            toPoint,
          },
          yards = 1,
        })
        return function() end
      end,
    },
  }
  local area = {
    kind = "drop",
    mapId = 1,
    route = { { x = 0.1, y = 0.1 }, { x = 0.9, y = 0.1 }, { x = 0.2, y = 0.1 }, { x = 0.5, y = 0.5 } },
  }
  local done = false
  FP.WalkLoops.Refine(area, function() done = true end)
  ok(done and area.walk, "the loop was refined")
  eq(area.route[1].x, 0.1)
  eq(area.route[2].x, 0.2, "the nearest stop now comes second")
  ok(#area.walk > #area.route, "bends were added")
  eq(area.walk[1].x, 0.1)

  local disabledArea = { kind = "drop", mapId = 1, route = { { x = 0.1, y = 0.1 }, { x = 0.9, y = 0.1 }, { x = 0.2, y = 0.1 } } }
  FP.DB.Section("route", {}).walkLoops = false
  FP.WalkLoops.Refine(disabledArea, function() error("should not run") end)
  FP.DB.Section("route", {}).walkLoops = true
  resetState()
end)

test("pit-stop triggers on full bags, pauses session to visit nearest vendor, and resumes on return", function()
  resetState()
  local Session = FP.Session
  local savedBags, savedDur = _G.GetContainerNumFreeSlots, _G.GetInventoryItemDurability
  local savedVendors = FP.VendorData

  local area = getFarmArea()
  PLAYER.map, PLAYER.x, PLAYER.y = area.mapId, area.x, area.y
  FP.VendorData = {
    items = {},
    names = {},
    npcs = { [777001] = "Field Repair Bot|a|" .. area.mapId .. ":H0H0" },
  }
  _G.GetContainerNumFreeSlots = function(bag) return bag == 0 and 1 or 0, 0 end
  _G.GetInventoryItemDurability = function() return 100, 100 end

  Session.ShowHUD(true)
  Session.StartNow(area, 4306, "Silk Cloth")
  eq(Session.State(), "running")
  contains(FarmPlannerHUD.pitstop:GetText(), "Pit Stop:")
  ok(FarmPlannerHUD.pitstop:IsShown(), "pit-stop button is shown on HUD")

  FarmPlannerHUD.pitstop:Click()
  eq(Session.State(), "paused", "session pauses while travelling to vendor")
  contains(FarmPlannerHUD.pitstop:GetText(), "Return to Farm Loop")

  Session.OnMerchantClosed()
  FarmPlannerHUD.pitstop:Click()
  contains(FarmPlannerHUD.pitstop:GetText(), "Heading back to farm")

  ADVANCE(1.0)
  eq(Session.State(), "running", "session auto-resumes upon returning to the farm area")
  ok(not FarmPlannerHUD.pitstop:IsShown(), "pit-stop button hides once back at farm")

  Session.Stop(true)
  FP.VendorData = savedVendors
  _G.GetContainerNumFreeSlots, _G.GetInventoryItemDurability = savedBags, savedDur
  resetState()
end)


test("auto-start session triggers within 70 yards for non-vendor stops and respects the setting", function()
  resetState()
  local Session = FP.Session
  local area = getFarmArea()
  local tx, ty = area.tx or area.x, area.ty or area.y

  -- Default ON: auto-starts when within 70 yards
  FP.DB.Get().autoStartSession = nil
  PLAYER.map, PLAYER.x, PLAYER.y = area.mapId, tx + 0.02, ty -- ~30 yd away (scaled 1.5 * 1000)
  ok(Session.HasArrived(area, 70), "within 70 yards counts as arrived")

  Session.Prepare(area, 4306, "Silk Cloth")
  eq(Session.State(), "pending")
  ADVANCE(1.0)
  eq(Session.State(), "running", "auto-starts within 70 yards when setting is default ON")
  Session.Stop(true)

  -- Setting OFF: does not auto-start on arrival
  FP.DB.Get().autoStartSession = false
  Session.Prepare(area, 4306, "Silk Cloth")
  eq(Session.State(), "pending")
  ADVANCE(1.0)
  eq(Session.State(), "pending", "stays pending when autoStartSession is disabled")
  Session.Stop(true)

  -- Vendor stop: never auto-starts even when setting is ON
  FP.DB.Get().autoStartSession = true
  local vendorArea = { kind = "vendor", mapId = area.mapId, x = tx, y = ty, tx = tx, ty = ty, rx = 0.015, ry = 0.022 }
  Session.Prepare(vendorArea, 4306, "Silk Cloth")
  ADVANCE(1.0)
  eq(Session.State(), "pending", "vendor stop does not auto-start farming session")
  Session.Stop(true)

  resetState()
end)

test("session HUD displays quest kill and completion objectives", function()
  resetState()
  local Session = FP.Session
  local area = getFarmArea()
  Session.ShowHUD(true)
  Session.StartNow(area, 0, "Defias Cleanup")
  Session.SetObjectives({
    { text = "Defias Bandit slain", kind = "monster", cur = 3, req = 10, finished = false },
    { text = "Speak with Marshal Dughan", kind = "event", cur = 1, req = 1, finished = true },
  })
  local hudText = FarmPlannerHUD.text:GetText()
  contains(hudText, "Objectives:", "HUD shows Objectives section")
  contains(hudText, "Defias Bandit slain (3/10)", "HUD shows kill progress")
  contains(hudText, "Speak with Marshal Dughan", "HUD shows event objective")
  contains(hudText, "done", "HUD marks finished objective as done")
  Session.Stop(true)
  resetState()
end)

local _, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
