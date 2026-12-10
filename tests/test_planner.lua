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

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
