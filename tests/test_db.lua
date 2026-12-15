-- Saved variables: defaults and migrations.
dofile(ROOT .. "/tests/boot.lua")
local DB = FP.DB

print("db")

test("a fresh profile gets every table and the current version", function()
  _G.FarmPlannerDB = nil
  DB.Reset()
  local d = DB.Get()
  eq(d.dbVersion, 5)
  for _, name in ipairs({ "sessions", "favorites", "recent", "filter", "taxi", "route", "travel", "npc", "farmLists" }) do
    eq(type(d[name]), "table", name)
  end
end)

test("existing data is kept", function()
  _G.FarmPlannerDB = { sessions = { { itemId = 1 } }, lastItem = 42 }
  DB.Reset()
  local d = DB.Get()
  eq(#d.sessions, 1)
  eq(d.lastItem, 42)
  eq(d.dbVersion, 5)
end)

test("a section gets defaults only for missing keys", function()
  _G.FarmPlannerDB = { route = { dots = false } }
  DB.Reset()
  local s = DB.Section("route", { dots = true, width = 2 })
  eq(s.dots, false, "an existing value wins over the default")
  eq(s.width, 2, "a missing value takes the default")
end)

test("old data from before versioning is upgraded in place", function()
  _G.FarmPlannerDB = { sessions = {} }   -- no dbVersion: what every profile looked like before DB.lua
  DB.Reset()
  eq(DB.Get().dbVersion, 5)
end)

test("the removed shopping list is deleted from old profiles", function()
  _G.FarmPlannerDB = { dbVersion = 1, needs = { 4306 } }
  DB.Reset()
  eq(DB.Get().needs, nil)
  eq(DB.Get().dbVersion, 5)
end)

test("the single shopping list becomes a named farm list", function()
  _G.FarmPlannerDB = { dbVersion = 4, shoppingList = { [4306] = 20 } }
  DB.Reset()
  local d = DB.Get()
  eq(d.shoppingList, nil)
  eq(#d.farmLists, 1)
  eq(d.farmLists[1].items[4306], 20)
  eq(d.activeList, d.farmLists[1].id)
end)

test("distances show in yards or meters as chosen", function()
  FP.Units.SetMetric(false)
  eq(FP.Units.Distance(320), "320 yd")
  FP.Units.SetMetric(true)
  eq(FP.Units.Distance(320), "293 m")
  eq(FP.Units.Distance(2000), "1.8 km")
  FP.Units.SetMetric(false)
end)

test("the removed journey panel data is deleted from old profiles", function()
  _G.FarmPlannerDB = { dbVersion = 2, taxi = { a = 1 }, travel = { speed = 2 }, journeyHud = { x = 1 }, journeyMode = "step",
    route = { pathMinimap = true, dots = true }, nav = { guidance = true, mode = 2 } }
  DB.Reset()
  local d = DB.Get()
  eq(d.journeyHud, nil); eq(d.journeyMode, nil)
  eq(d.taxi.a, 1, "learned flight points are kept")
  eq(d.travel.speed, 2, "travel settings are kept")
  eq(d.route.pathMinimap, nil)
  eq(d.route.dots, true, "other route settings are kept")
  eq(d.nav.guidance, nil)
  eq(d.nav.mode, 2)
end)

test("shopping list stores item targets and overlaps multi-item zones", function()
  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 20)
  FP.Plan.AddNeed(2592, 10)
  eq(FP.Plan.NeedTarget(4306), 20)
  eq(FP.Plan.NeedTarget(2592), 10)
  local res = FP.Planner.FindShoppingAreas()
  ok(#res.areas >= 1, "finds overlapping areas for shopping list")
  eq(res.areas[1].matchCount, 2, "Arathi Highlands overlaps Silk and Wool Cloth")
  FP.Plan.ClearNeeds()
end)

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end