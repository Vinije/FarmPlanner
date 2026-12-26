-- Travel planner: routes with hearthstone, teleports, boats, flight paths, and the island rule.
dofile(ROOT .. "/tests/boot.lua")
local Travel = FP.Travel

print("travel")

local function planRouteTo(name)
  local destination = Travel.Search(name, 1)[1]
  ok(destination, "destination '" .. name .. "' exists")
  local result = Travel.Plan(destination)
  ok(result, "a route to '" .. name .. "' exists")
  return result
end

local function stepKinds(route)
  local kinds = {}
  for _, step in ipairs(route.steps) do kinds[#kinds + 1] = step.kind end
  return table.concat(kinds, ",")
end

test("search finds towns, dungeons and zones", function()
  eq(Travel.Search("Darnassus", 1)[1].name, "Darnassus")
  contains(Travel.Search("deadmines", 1)[1].name, "Deadmines")
  contains(Travel.Search("drowned", 1)[1].name, "Drowned City")
  ok(#Travel.Search("zzzz-not-a-place", 5) == 0)
end)

test("a known teleport beats the long way", function()
  FP.DB.Get().travel = {}
  FP.DB.Get().shortcuts = nil
  local result = planRouteTo("Darnassus")
  eq(result.best.steps[1].kind, "teleport", "starts with the Darnassus teleport")
  ok(result.best.total < 60, "a teleport is quick")
end)

test("switching the teleports off falls back to boats and flights", function()
  Travel.SetShortcut("tp_darnassus", false)
  Travel.SetShortcut("tp_ironforge", false)
  local result = planRouteTo("Darnassus")
  ok(not stepKinds(result.best):find("teleport"), "no teleport step: " .. stepKinds(result.best))
  Travel.SetShortcut("tp_darnassus", nil)
  Travel.SetShortcut("tp_ironforge", nil)
end)

test("a hearthstone bound next to the destination is used", function()
  FP.DB.Get().travel.hearthAt = "Auberdine"
  local result = planRouteTo("Auberdine")
  eq(result.best.steps[1].kind, "hearth")
  FP.DB.Get().travel.hearthAt = nil
end)

test("you cannot ride off Teldrassil: Darnassus to Auberdine is never a ride", function()
  local result = planRouteTo("Auberdine")
  for _, step in ipairs(result.best.steps) do
    ok(not (step.kind == "ride" and step.from.name == "Darnassus" and step.to.name == "Auberdine"), "ride off the island: " .. step.text)
  end
end)

test("alternatives are offered and never faster than the best", function()
  local result = planRouteTo("Refuge Pointe")
  for _, alt in ipairs(result.alternatives) do
    ok(alt.route.total >= result.best.total - 1, alt.label .. " is not faster than the best route")
  end
end)

local _, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
