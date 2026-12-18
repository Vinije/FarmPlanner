-- Planner: finding and ranking farming areas, warnings, and measured rates.
dofile(ROOT .. "/tests/boot.lua")
local Planner, Data = FP.Planner, FP.Data

print("planner")

test("the data layer decodes zones, spawns and drops", function()
  local zones = {}
  for _, z in ipairs(Data.GetZones()) do zones[z.id] = true end
  ok(zones[ZONE["Arathi Highlands"]], "zone list has Arathi Highlands")
  local spawns = Data.GetSpawns(ZONE["Arathi Highlands"])
  ok(spawns[900001] and #spawns[900001] >= 20, "Hammerfall Peon has its spawn points")
  ok(Data.NpcDrops(900001, 4306), "Hammerfall Peon drops Silk Cloth")
  ok(not Data.NpcDrops(900004, 4306), "Defias Bandit does not")
end)

test("a skinned item carries the skinning chance, not the normal drop chance", function()
  local found
  for _, s in ipairs(FP.Gather.Sources(2482, 8170)) do
    if s.npc == 249224 then found = s end
  end
  ok(found and found.kind == "skin", "Child of Tortolla skins Rugged Leather")
  ok(found and math.abs(found.w - 0.457) < 0.001, "with its 45.7% skinning chance")
end)

test("areas are found, shaped as a route, and ranked by items per hour", function()
  local r = Planner.Find(ZONE["Arathi Highlands"], 4306)
  ok(#r.areas >= 1, "at least one area")
  local a = r.areas[1]
  ok(a.perHour > 0, "has an items-per-hour estimate")
  ok(a.spawns >= 20, "the dense cluster is chosen")
  ok(a.route and #a.route >= 2, "has a walking route")
  for i = 2, #r.areas do
    ok(r.areas[i - 1].perHour >= r.areas[i].perHour, "sorted by items per hour")
  end
end)

test("a zone search labels each button with its rate", function()
  local r = Planner.FindInZone(ZONE["Hillsbrad Foothills"], 4306)
  ok(#r.areas >= 1)
  contains(r.areas[1].btn, "/h")
  eq(r.areas[1].kind, "drop")
end)

test("a world search covers every zone that has the item", function()
  local res = Planner.FindAnywhere(4306)
  local zones = {}
  for _, a in ipairs(res.areas) do
    if a.kind == "drop" then zones[a.mapId] = true end
  end
  ok(zones[ZONE["Arathi Highlands"]] and zones[ZONE["Hillsbrad Foothills"]], "both silk zones are listed")
  ok(not zones[ZONE["Westfall"]], "Westfall has no silk")
end)

test("the async world search finishes through the job queue and reports progress", function()
  local got
  Planner.FindAnywhereAsync(4306, nil, {}, function(res) got = res end)
  ok(got and got.pending, "vendors show first, flagged as pending")
  ok(FP.Jobs.Count() > 0, "a job is running")
  contains(FP.Jobs.Label(), "Searching")
  RUN_JOBS()
  ok(got and not got.pending, "the final result arrives")
  eq(FP.Jobs.Count(), 0)
end)

test("danger warnings mention mobs far above the player", function()
  local a = Planner.Find(ZONE["Arathi Highlands"], 4306).areas[1]
  ok(#Planner.Danger(a, 20) >= 1, "level 20 player in a level 33 area")
  eq(#Planner.Danger(a, 40), 0, "no warning for a level 40 player")
end)

test("measured rates use only sessions of five minutes or more", function()
  FP.DB.Get().sessions = {
    { itemId = 4306, mapId = ZONE["Arathi Highlands"], secs = 3600, target = 30 },
    { itemId = 4306, mapId = ZONE["Arathi Highlands"], secs = 60, target = 500 },
  }
  local perHour, n = Planner.Measured(4306, ZONE["Arathi Highlands"])
  near(perHour, 30, 0.01)
  eq(n, 1)
  eq(Planner.Measured(4306, ZONE["Westfall"]), nil)
end)

test("export lists recorded kills and drops, and shipped evidence adds to the player's own", function()
  local saved = { _G.LootTooltipRetailNpcKills, _G.LootTooltipRetailNpcItemKills, _G.LootTooltipRetailObservedLoot, FP.Evidence }
  _G.LootTooltipRetailNpcKills = { [100] = 20, [50] = 3 }
  _G.LootTooltipRetailNpcItemKills = { [100] = { [4306] = 5, [9] = 99 } }
  _G.LootTooltipRetailObservedLoot = { [50] = { [7] = 1 } }
  local text, mobs, drops = FP.Export.Build()
  eq(text, "FPX1;50:3:7.1;100:20:9.20,4306.5")
  eq(mobs, 2)
  eq(drops, 3)
  FP.Evidence = { [100] = "30|4306.10" }
  local p, hits, kills = Data.GetRate(100, 4306)
  eq(hits, 15)
  eq(kills, 50)
  ok(Data.NpcDrops(100, 4306), "shipped evidence counts as a drop")
  _G.LootTooltipRetailNpcKills, _G.LootTooltipRetailNpcItemKills, _G.LootTooltipRetailObservedLoot, FP.Evidence = unpack(saved, 1, 4)
end)
test("vendor stock is recorded: confirmed first, sold-out ranked last, nobody hidden", function()
  local V = FP.Vendors
  local sellers = V.Sellers(2449)
  ok(#sellers >= 3, "earthroot has database vendors")
  local a, b = sellers[1].id, sellers[2].id
  FP.DB.Get().vendorStock = nil
  eq(V.Status(a, 2449), nil)
  V.RecordStock(a, { 1 })
  eq(V.Status(a, 2449), "out")
  eq(#V.Sellers(2449), #sellers, "a vendor without it is kept, not hidden")
  V.RecordStock(b, { { 2449, 1 } })
  local status, count = V.Status(b, 2449)
  eq(status, "confirmed")
  eq(count, 1)
  V.RecordStock(b, { 3 })   -- the limited item sold out
  local _, _, wasLimited = V.Status(b, 2449)
  ok(wasLimited, "remembered as limited stock")
  V.RecordStock(b, { { 2449, 1 } })
  local rows = V.Nearest(2449)
  eq(rows[1].npc.id, b, "the confirmed vendor is first")
  eq(rows[#rows].npc.id, a, "the vendor seen without it is last")
  FP.DB.Get().vendorStock = nil
end)

test("standalone static spawns work when LootInsight is not installed", function()
  local savedUI, savedSpawns, savedSpawnData, savedDropData, savedNames =
    _G.LootTooltipRetailUI, _G.LootTooltipRetailSpawns, FP.SpawnData, FP.DropData, FP.ItemNames

  _G.LootTooltipRetailUI = nil
  _G.LootTooltipRetailSpawns = nil
  FP.SpawnData = { [888001] = "Static Test Wolf|" .. ZONE["Westfall"] .. ":H0H0HAH0HKH0H0HAHAHAHKHA" }
  FP.DropData = { items = { [999888] = "888001~2500" }, world = {} }
  FP.ItemNames = { [999888] = "1Static Test Pelt" }
  local savedLevels = FP.MobLevels
  FP.MobLevels = { [888001] = "10|0" }
  Data.ResetCache()

  ok(Data.IsAvailable(), "Data is available without LootInsight")
  local spawns = Data.GetSpawns(ZONE["Westfall"])
  ok(spawns[888001] and #spawns[888001] == 6, "static spawns decoded")
  near(spawns[888001][1].x, 0.5, 0.002)
  near(spawns[888001][1].y, 0.5, 0.002)
  eq(Data.GetNpcName(888001), "Static Test Wolf")
  ok(Data.NpcDrops(888001, 999888), "static drop list linked")

  local res = Planner.Find(ZONE["Westfall"], 999888)
  ok(#res.areas >= 1, "planner finds a drop area from static data alone")

  _G.LootTooltipRetailUI, _G.LootTooltipRetailSpawns, FP.SpawnData, FP.DropData, FP.ItemNames =
    savedUI, savedSpawns, savedSpawnData, savedDropData, savedNames
  FP.MobLevels = savedLevels
  Data.ResetCache()
end)

test("bundled auction prices and recipes feed price, craft cost and the shopping list", function()
  local savedMarket, savedRecipes, savedList = FP.MarketData, FP.RecipeData, FP.DB and FP.DB.shoppingList
  FP.MarketData = { eu = { p = { [9001] = 500, [9002] = 100, [9003] = 5 } } }
  FP.RecipeData = { [9003] = "111|Alchemy|Test Potion|1|10|2|9001:2,9002:1" }

  local p, src = FP.Plan.Price(9001)
  eq(p, 500)
  ok(src:find("auction house snapshot", 1, true), "labelled as the bundled snapshot")

  local cost, recipe = FP.Plan.CraftCost(9003)
  eq(cost, 550)  -- (2 * 500 + 100) copper for 2 potions = 550 each
  eq(recipe.profession, "Alchemy")

  FP.Plan.ClearNeeds()
  local _, crafts = FP.Plan.AddRecipeNeeds(9003, 5)
  eq(crafts, 3)
  eq(FP.Plan.NeedTarget(9001), 6)
  eq(FP.Plan.NeedTarget(9002), 3)
  ok(FP.Plan.AddRecipeNeeds(424242, 1) == nil, "an item nothing crafts adds nothing")

  FP.Plan.ClearNeeds()
  FP.MarketData, FP.RecipeData = savedMarket, savedRecipes
end)

test("farm lists: create, name, favourite, search, switch and delete", function()
  local Plan = FP.Plan
  local a = Plan.NewList("Alchemy mats")
  local b = Plan.NewList("Alchemy mats")
  eq(b.name, "Alchemy mats 2", "a repeated name is numbered")
  Plan.SetActive(a.id)
  Plan.AddNeed(4306, 5)
  eq(Plan.NeedTarget(4306), 5)
  Plan.SetActive(b.id)
  eq(Plan.NeedTarget(4306), nil, "each list keeps its own items")

  Plan.RenameList(b.id, "Tailoring")
  eq(Plan.GetList(b.id).name, "Tailoring")
  eq(Plan.SearchLists("tailor")[1].id, b.id, "found by name")
  eq(Plan.SearchLists("silk")[1].id, a.id, "found by an item in it")

  eq(Plan.ToggleListFavorite(b.id), true)
  eq(Plan.SearchLists("")[1].id, b.id, "favourites come first")

  Plan.SetActive(a.id)
  Plan.RemoveNeed(4306)
  eq(Plan.ListSize(a), 0, "an item is removed from the list")

  Plan.DeleteList(a.id)
  eq(Plan.GetList(a.id), nil)
  ok(Plan.ActiveList() ~= nil, "a list is active again after the active one was deleted")
  FP.DB.Get().farmLists, FP.DB.Get().activeList = {}, nil
end)

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
