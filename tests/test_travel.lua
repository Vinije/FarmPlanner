-- Travel planner: routes with hearthstone, teleports, boats, flight paths, and the island rule.
dofile(ROOT .. "/tests/boot.lua")
local T = FP.Travel

print("travel")

local function plan(name)
  local dest = T.Search(name, 1)[1]
  ok(dest, "destination '" .. name .. "' exists")
  local res = T.Plan(dest)
  ok(res, "a route to '" .. name .. "' exists")
  return res
end

local function kinds(route)
  local out = {}
  for _, s in ipairs(route.steps) do out[#out + 1] = s.kind end
  return table.concat(out, ",")
end

test("search finds towns, dungeons and zones", function()
  eq(T.Search("Darnassus", 1)[1].name, "Darnassus")
  contains(T.Search("deadmines", 1)[1].name, "Deadmines")
  contains(T.Search("drowned", 1)[1].name, "Drowned City")
  ok(#T.Search("zzzz-not-a-place", 5) == 0)
end)

test("a known teleport beats the long way", function()
  FP.DB.Get().travel = {}
  FP.DB.Get().shortcuts = nil
  local res = plan("Darnassus")
  eq(res.best.steps[1].kind, "teleport", "starts with the Darnassus teleport")
  ok(res.best.total < 60, "a teleport is quick")
end)

test("switching the teleports off falls back to boats and flights", function()
  T.SetShortcut("tp_darnassus", false)
  T.SetShortcut("tp_ironforge", false)
  local res = plan("Darnassus")
  ok(not kinds(res.best):find("teleport"), "no teleport step: " .. kinds(res.best))
  T.SetShortcut("tp_darnassus", nil)
  T.SetShortcut("tp_ironforge", nil)
end)

test("a hearthstone bound next to the destination is used", function()
  FP.DB.Get().travel.hearthAt = "Auberdine"
  local res = plan("Auberdine")
  eq(res.best.steps[1].kind, "hearth")
  FP.DB.Get().travel.hearthAt = nil
end)

test("you cannot ride off Teldrassil: Darnassus to Auberdine is never a ride", function()
  local res = plan("Auberdine")
  for _, s in ipairs(res.best.steps) do
    ok(not (s.kind == "ride" and s.from.name == "Darnassus" and s.to.name == "Auberdine"), "ride off the island: " .. s.text)
  end
end)

test("alternatives are offered and never faster than the best", function()
  local res = plan("Refuge Pointe")
  for _, alt in ipairs(res.alternatives) do
    ok(alt.route.total >= res.best.total - 1, alt.label .. " is not faster than the best route")
  end
end)

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
