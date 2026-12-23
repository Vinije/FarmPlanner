-- Saved variables: defaults, migrations, units, and multi-item farm list overlap.
dofile(ROOT .. "/tests/boot.lua")
local DB = FP.DB

print("db")

test("a fresh profile gets every table and the current version", function()
  _G.FarmPlannerDB = nil
  DB.Reset()
  local db = DB.Get()
  eq(db.dbVersion, 5)
  local expectedTables = { "sessions", "favorites", "recent", "filter", "taxi", "route", "travel", "npc", "farmLists" }
  for _, tableName in ipairs(expectedTables) do
    eq(type(db[tableName]), "table", tableName)
  end
end)

test("existing data is kept", function()
  _G.FarmPlannerDB = { sessions = { { itemId = 1 } }, lastItem = 42 }
  DB.Reset()
  local db = DB.Get()
  eq(#db.sessions, 1)
  eq(db.lastItem, 42)
  eq(db.dbVersion, 5)
end)

test("a section gets defaults only for missing keys", function()
  _G.FarmPlannerDB = { route = { dots = false } }
  DB.Reset()
  local section = DB.Section("route", { dots = true, width = 2 })
  eq(section.dots, false, "an existing value wins over the default")
  eq(section.width, 2, "a missing value takes the default")
end)

test("old data from before versioning is upgraded in place", function()
  _G.FarmPlannerDB = { sessions = {} }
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
  local db = DB.Get()
  eq(db.shoppingList, nil)
  eq(#db.farmLists, 1)
  eq(db.farmLists[1].items[4306], 20)
  eq(db.activeList, db.farmLists[1].id)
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
  _G.FarmPlannerDB = {
    dbVersion = 2,
    taxi = { a = 1 },
    travel = { speed = 2 },
    journeyHud = { x = 1 },
    journeyMode = "step",
    route = { pathMinimap = true, dots = true },
    nav = { guidance = true, mode = 2 },
  }
  DB.Reset()
  local db = DB.Get()
  eq(db.journeyHud, nil)
  eq(db.journeyMode, nil)
  eq(db.taxi.a, 1, "learned flight points are kept")
  eq(db.travel.speed, 2, "travel settings are kept")
  eq(db.route.pathMinimap, nil)
  eq(db.route.dots, true, "other route settings are kept")
  eq(db.nav.guidance, nil)
  eq(db.nav.mode, 2)
end)

test("shopping list stores item targets and overlaps multi-item zones", function()
  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 20)
  FP.Plan.AddNeed(2592, 10)
  eq(FP.Plan.NeedTarget(4306), 20)
  eq(FP.Plan.NeedTarget(2592), 10)
  local result = FP.Planner.FindShoppingAreas()
  ok(#result.areas >= 1, "finds overlapping areas for shopping list")
  eq(result.areas[1].matchCount, 2, "Arathi Highlands overlaps Silk and Wool Cloth")
  FP.Plan.ClearNeeds()
end)

local _, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
