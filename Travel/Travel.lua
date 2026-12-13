local ADDON, FP = ...

-- Travel planner: the fastest way to a place by combining riding, flight points, boats, zeppelins, the tram
-- and your hearthstone. Nodes and links come from TravelData.lua plus the flight points you opened in game;
-- the shortest path is found with Dijkstra's algorithm over estimated seconds.
local T = {}
FP.Travel = T

-- Your speed on the ground, detected every time it is asked for: on foot (7 yd/s) or the speed of the mount you are on.
-- A fast ride is 14 yd/s; when the game cannot say how fast the mount is, a slow mount (11 yd/s) is assumed.
function T.CurrentSpeed()
  if not (IsMounted and IsMounted()) then return 7 end
  local _, run = GetUnitSpeed("player")
  if type(run) == "number" and run > 7.5 then return run end
  return 11
end

local TAXI_SPEED, TAXI_OVERHEAD = 32, 25   -- yards per second on a flight path, plus take-off and landing
local HEARTH_ITEM, HEARTH_CAST = 6948, 15
local MAX_HEARTH_WAIT = 900                 -- a hearthstone on a longer cooldown is not offered
local FALLBACK_YARDS = 1800                 -- rough size of a zone map, only used when the client cannot say
local ISLANDS = { ["teldrassil"] = "teldrassil", ["darnassus"] = "teldrassil" }

local function db()
  return FP.DB.Section("travel", { hearth = true, links = true })
end
T.Settings = db

local function taxiStore()
  return FP.DB.Get().taxi
end

local function side()
  return FP.Compat.Faction()
end

local function trim(s) return (s or ""):match("^%s*(.-)%s*$") end

-- ---------------------------------------------------------------------------
-- Learning flight points: opening a flight master's map records every discovered point exactly
-- ---------------------------------------------------------------------------
local function learnTaxi()
  if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID) then return end
  local ok, m = pcall(GetTaxiMapID)
  if not ok or not m then return end
  local ok2, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, m)
  if not ok2 or type(nodes) ~= "table" then return end
  local unreachable = _G.Enum and _G.Enum.FlightPathState and _G.Enum.FlightPathState.Unreachable
  local store = taxiStore()
  for _, n in ipairs(nodes) do
    if n.name and n.position and n.state ~= unreachable then
      local x, y = n.position:GetXY()
      store[m .. ":" .. tostring(n.nodeID or n.name)] = { name = n.name, m = m, x = x, y = y }
    end
  end
end

local watcher = CreateFrame and CreateFrame("Frame")
if watcher then
  watcher:RegisterEvent("TAXIMAP_OPENED")
  watcher:SetScript("OnEvent", function() pcall(learnTaxi) end)
end

-- ---------------------------------------------------------------------------
-- Graph
-- ---------------------------------------------------------------------------
local graph, graphKey

local function worldOf(node)
  local V = FP.Vendors
  local cont, wx, wy = V.WorldPos(node.m, node.x, node.y)
  node.cont, node.wx, node.wy = cont, wx, wy
end

local function learnedCount()
  local n = 0
  for _ in pairs(taxiStore()) do n = n + 1 end
  return n
end

local function buildGraph()
  local mine = side()
  local zoneId, nameById = {}, {}
  for _, z in ipairs(FP.Data.GetZones()) do
    local k = z.name:lower()
    if not zoneId[k] then zoneId[k] = z.id end
    nameById[z.id] = z.name
  end

  local g = { nodes = {}, byName = {}, links = {}, nameById = nameById }
  local learnedCont = {}
  local function add(node)
    worldOf(node)
    g.nodes[#g.nodes + 1] = node
    g.byName[node.name] = node
    return node
  end

  for _, l in pairs(taxiStore()) do
    local name = l.name
    local node = add({ name = name, kind = "fp", faction = "N", m = l.m, x = l.x, y = l.y, learned = true })
    if node.cont then learnedCont[node.cont] = true end
  end

  for line in FP.TravelData.nodes:gmatch("[^\n]+") do
    local kind, faction, zone, name, x, y = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    local m = kind and zoneId[zone:lower()]
    if m and (faction == "N" or not mine or faction == mine) then
      local node = { name = name, kind = kind, faction = faction, m = m, x = tonumber(x) / 100, y = tonumber(y) / 100, zone = zone }
      worldOf(node)
      -- once you have opened flight masters on a continent, only those are trusted there
      if not (kind == "fp" and node.cont and learnedCont[node.cont]) then
        g.nodes[#g.nodes + 1] = node
        g.byName[name] = node
      end
    end
  end

  for line in FP.TravelData.links:gmatch("[^\n]+") do
    local kind, a, b, secs, faction = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    local na, nb = g.byName[a or ""], g.byName[b or ""]
    if na and nb and (faction == "N" or not mine or faction == mine) then
      secs = tonumber(secs)
      g.links[na] = g.links[na] or {}
      g.links[nb] = g.links[nb] or {}
      table.insert(g.links[na], { to = nb, secs = secs, kind = kind })
      table.insert(g.links[nb], { to = na, secs = secs, kind = kind })
    end
  end
  return g
end

local function getGraph()
  local key = (side() or "?") .. "#" .. learnedCount()
  if not graph or graphKey ~= key then
    graph, graphKey = buildGraph(), key
  end
  return graph
end

-- Distance in yards between two nodes on the same continent, or nil.
local function yards(a, b)
  if a.cont and a.cont == b.cont then
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
  end
  if not a.cont and not b.cont and a.m == b.m then
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy) * FALLBACK_YARDS
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Hearthstone
-- ---------------------------------------------------------------------------
-- The node your hearthstone takes you to: the place you picked as bound, else the real bind location.
local function findBindNode(g, bind)
  local b = bind:lower()
  local node
  for _, n in ipairs(g.nodes) do
    local nm = n.name:lower()
    if nm == b or (n.zone and n.zone:lower() == b and n.kind == "fp") or nm:find(b, 1, true) then
      node = node or n
      if nm == b then node = n break end
    end
  end
  return node
end

-- The detected bind location (text), for showing in the window.
function T.BindLocation()
  return FP.Compat.BindLocation()
end

local function hearthInfo(g)
  local bind = db().hearthAt or FP.Compat.BindLocation()
  if not bind then return nil end
  if FP.Compat.ItemCount(HEARTH_ITEM) < 1 then return nil end
  local wait = FP.Compat.ItemCooldownLeft(HEARTH_ITEM)
  if wait > MAX_HEARTH_WAIT then return nil end
  local node = findBindNode(g, bind)
  if not node then return nil end
  return { node = node, secs = HEARTH_CAST + wait, bind = bind }
end

-- ---------------------------------------------------------------------------
-- Other instant ways: teleport spells and the like (TravelData.teleports). Each is on when you know the
-- spell, unless you switched it in the window.
-- ---------------------------------------------------------------------------
-- { {key=, label=, spell=, known=, enabled=, dest=, secs=}, ... } for your faction.
function T.Teleports()
  local mine = side()
  local out = {}
  local saved = db().shortcuts or {}
  for line in FP.TravelData.teleports:gmatch("[^\n]+") do
    local spell, key, label, dest, secs, faction = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    if key and (faction == "N" or not mine or faction == mine) then
      local known = FP.Compat.SpellKnown(tonumber(spell))
      local on = saved[key]
      if on == nil then on = known end
      out[#out + 1] = { key = key, label = label, spell = tonumber(spell), known = known, enabled = on, dest = dest, secs = tonumber(secs) }
    end
  end
  return out
end

function T.SetShortcut(key, on)
  local s = db()
  s.shortcuts = s.shortcuts or {}
  s.shortcuts[key] = on
end

local function activeTeleports(g, hearth)
  local list = {}
  for _, t in ipairs(T.Teleports()) do
    if t.enabled then
      local node
      if t.dest == "@hearth" then node = hearth and hearth.node or nil else node = g.byName[t.dest] end
      if node then list[#list + 1] = { node = node, secs = t.secs, label = t.label } end
    end
  end
  return list
end

-- ---------------------------------------------------------------------------
-- Search
-- ---------------------------------------------------------------------------
local function route(g, start, goal, opts, speed, hearth, teleports)
  local all = {}
  for _, n in ipairs(g.nodes) do all[#all + 1] = n end
  all[#all + 1] = start
  all[#all + 1] = goal

  -- places you cannot ride out of (Teldrassil is an island): riding only connects nodes of the same island
  local function island(n)
    return ISLANDS[(n.zone or g.nameById[n.m] or ""):lower()]
  end

  local dist, prev, how, done = {}, {}, {}, {}
  for _, n in ipairs(all) do dist[n] = math.huge end
  dist[start] = 0

  local function relax(u, v, secs, kind, label)
    local nd = dist[u] + secs
    if nd < dist[v] then dist[v], prev[v], how[v] = nd, u, { kind = kind, label = label } end
  end

  while true do
    local u, best = nil, math.huge
    for _, n in ipairs(all) do
      if not done[n] and dist[n] < best then u, best = n, dist[n] end
    end
    if not u or u == goal then break end
    done[u] = true

    for _, v in ipairs(all) do
      if v ~= u and v ~= start and not done[v] then
        local d = yards(u, v)
        if d then
          if island(u) == island(v) then relax(u, v, d / speed, "ride") end
          if opts.fly and u.kind == "fp" and v.kind == "fp" then
            relax(u, v, TAXI_OVERHEAD + d / TAXI_SPEED, "fly")
          end
        end
      end
    end
    for _, l in ipairs(g.links[u] or {}) do
      if (opts.links or l.kind == "walk") and not done[l.to] then relax(u, l.to, l.secs, l.kind) end
    end
    if u == start and opts.hearth and hearth then
      relax(u, hearth.node, hearth.secs, "hearth", hearth.bind)
    end
    if u == start and opts.teleports then
      for _, tp in ipairs(teleports) do relax(u, tp.node, tp.secs, "teleport", tp.label) end
    end
  end

  if dist[goal] == math.huge then return nil end
  local steps, n = {}, goal
  while prev[n] do
    local h = how[n]
    table.insert(steps, 1, { kind = h.kind, label = h.label, from = prev[n], to = n, secs = dist[n] - dist[prev[n]] })
    n = prev[n]
  end
  return { total = dist[goal], steps = steps }
end

local function describe(step)
  local k = step.kind
  if k == "ride" then return "Go to " .. step.to.name end
  if k == "fly" then return string.format("Fly from %s to %s", step.from.name, step.to.name) end
  if k == "hearth" then return string.format("Use your hearthstone (bound at %s)", step.label or step.to.name) end
  if k == "walk" then return string.format("Walk from %s to %s", step.from.name, step.to.name) end
  if k == "teleport" then return string.format("Cast %s (arrive at %s)", step.label, step.to.name) end
  return string.format("Take the %s from %s to %s", k, step.from.name, step.to.name)
end

function T.FormatTime(secs)
  secs = math.floor(secs + 0.5)
  if secs < 60 then return secs .. " s" end
  return string.format("%d min %02d s", math.floor(secs / 60), secs % 60)
end

-- dest = { name =, m =, x =, y = }. Returns { best = route, alternatives = { {label=, route=}, ... } } or nil, reason.
function T.Plan(dest)
  local V = FP.Vendors
  local pm, px, py = V.PlayerPosition()
  if not pm then return nil, "your position is unknown here (instance or loading screen)" end
  local g = getGraph()
  local s = db()
  local speed = T.CurrentSpeed()
  local start = { name = "your position", kind = "start", m = pm, x = px, y = py }
  worldOf(start)
  local goal = { name = dest.name or "destination", kind = "dest", m = dest.m, x = dest.x, y = dest.y }
  worldOf(goal)
  local hearth = s.hearth and hearthInfo(g) or nil
  local teleports = activeTeleports(g, hearth or hearthInfo(g))

  local function run(o)
    local r = route(g, start, goal, o, speed, hearth, teleports)
    if r then
      -- very short rides (standing next to the next node) are not worth a step
      local kept = {}
      for _, st in ipairs(r.steps) do
        if st.kind ~= "ride" or st.secs >= 8 then
          st.text = describe(st)
          kept[#kept + 1] = st
        end
      end
      r.steps = kept
    end
    return r
  end

  local best = run({ fly = true, links = s.links, hearth = s.hearth, teleports = true })
  if not best then return nil, "no way found: the destination is on another continent with no known link" end

  local used = {}
  for _, st in ipairs(best.steps) do used[st.kind] = true end
  local alts = {}
  local function alt(label, o)
    local r = run(o)
    if r and math.abs(r.total - best.total) > 1 then alts[#alts + 1] = { label = label, route = r } end
  end
  if used.hearth then alt("Without the hearthstone", { fly = true, links = s.links, hearth = false, teleports = true }) end
  if used.teleport then alt("Without teleport spells", { fly = true, links = s.links, hearth = s.hearth, teleports = false }) end
  if used.boat or used.zeppelin or used.tram then alt("Without boats and zeppelins", { fly = true, links = false, hearth = s.hearth, teleports = true }) end
  if used.fly then alt("Without flight paths", { fly = false, links = s.links, hearth = s.hearth, teleports = true }) end
  local ride = run({ fly = false, links = false, hearth = false, teleports = false })
  if ride and (#best.steps > 1 or (best.steps[1] and best.steps[1].kind ~= "ride")) then
    alts[#alts + 1] = { label = "On the ground only", route = ride }
  end
  return { best = best, alternatives = alts, hearth = hearth ~= nil }
end

-- ---------------------------------------------------------------------------
-- Destinations
-- ---------------------------------------------------------------------------
-- Matches for a text: towns, flight points and docks first, then whole zones (their first known town, or the middle).
function T.Search(text, limit)
  local q = trim(text):lower()
  local g = getGraph()
  local out = {}
  limit = limit or 12
  local seen = {}
  if q ~= "" then
    for _, n in ipairs(g.nodes) do
      if #out >= limit then break end
      if n.name:lower():find(q, 1, true) then
        out[#out + 1] = { name = n.name, m = n.m, x = n.x, y = n.y, detail = n.zone, node = n.name }
        seen[n.name] = true
      end
    end
    for _, z in ipairs(FP.Data.GetZones()) do
      if #out >= limit then break end
      if z.name:lower():find(q, 1, true) and not seen[z.name] then
        local hub
        for _, n in ipairs(g.nodes) do
          if n.m == z.id and n.kind == "fp" then hub = n break end
        end
        out[#out + 1] = hub and { name = z.name .. " (" .. hub.name .. ")", m = hub.m, x = hub.x, y = hub.y, detail = "zone", node = hub.name }
          or { name = z.name, m = z.id, x = 0.5, y = 0.5, detail = "middle of the zone" }
      end
    end
  end
  return out
end

-- With Shortest Path Forever installed, the time of every ride between two points of one map is worked out from the
-- real walking distance (stairs, cliffs and detours included) instead of the straight line. The estimates arrive over
-- the next frames; onDone() runs when all are in (only if something changed).
function T.Refine(result, onDone)
  if not (FP.Nav.Precise() and FP.Nav.Settings().rideTimes) then return end
  local speed = T.CurrentSpeed()
  local todo, left, changed = {}, 0, false
  for i, st in ipairs(result.best.steps) do
    if st.kind == "ride" and st.from and st.to and st.from.m and st.from.m == st.to.m then todo[#todo + 1] = { i = i, st = st } end
  end
  if #todo == 0 then return end
  left = #todo
  local function finished()
    left = left - 1
    if left == 0 and changed and onDone then onDone() end
  end
  for n, job in ipairs(todo) do
    local st = job.st
    local from = { map = st.from.m, x = st.from.x, y = st.from.y }
    local to = { map = st.to.m, x = st.to.x, y = st.to.y }
    local ok, cancel = pcall(FP.Nav.EstimateWalks, "FarmPlannerRide" .. n, from, { to }, function(costs)
      local yards = costs and costs[1]
      if type(yards) == "number" and yards > 0 and not st.refined then
        local secs = yards / speed
        result.best.total = result.best.total + (secs - st.secs)
        st.secs, st.refined = secs, true
        changed = true
      end
      finished()
    end)
    if not ok or not cancel then finished() end
  end
end

-- With Shortest Path Forever installed, its own plan (real terrain, every flight point, portal and teleport you have)
-- is asked for and shown as the answer; this addon's estimate stays as a comparison. onDone() runs when it arrives.
function T.External(result, dest, onDone)
  if not (FP.Nav.Precise() and FP.Nav.Settings().plan) then return end
  local to = { map = dest.m, x = dest.x, y = dest.y }
  local function got(route)
    if not (route and type(route.legs) == "table" and #route.legs > 0 and tonumber(route.seconds)) then return end
    result.external = route
    if onDone then onDone() end
  end
  local ok, cancel, reason = pcall(FP.Nav.PlanRoute, "FarmPlannerTravel", "player", to, got)
  if ok and not cancel and reason == "floor" then
    local pm, px, py = FP.Vendors.PlayerPosition()
    if pm then pcall(FP.Nav.PlanRoute, "FarmPlannerTravel", { map = pm, x = px, y = py }, to, got) end
  end
end

function T.Lines(result)
  local lines = {}
  local best = result.best
  local ext = result.external
  if ext then
    lines[#lines + 1] = string.format("|cff40ff40Fastest: about %s|r  |cff9d9d9d(Shortest Path Forever)|r", T.FormatTime(ext.seconds))
    for i, leg in ipairs(ext.legs) do
      lines[#lines + 1] = string.format("%d. %s  |cff9d9d9d(~%s)|r", i, leg.text or leg.mode or "?", T.FormatTime(tonumber(leg.seconds) or 0))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format("|cff9d9d9dThis addon's own estimate: about %s|r", T.FormatTime(best.total))
    return lines
  end
  lines[#lines + 1] = string.format("|cff40ff40Fastest: about %s|r", T.FormatTime(best.total))
  if #best.steps == 0 then lines[#lines + 1] = "You are already there." end
  for i, st in ipairs(best.steps) do
    lines[#lines + 1] = string.format("%d. %s  |cff9d9d9d(~%s%s)|r", i, st.text, T.FormatTime(st.secs), st.refined and ", by path" or "")
  end
  if #result.alternatives > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Other options|r"
    for _, a in ipairs(result.alternatives) do
      lines[#lines + 1] = string.format("%s: about %s", a.label, T.FormatTime(a.route.total))
    end
  end
  return lines
end

-- /farm route debug: what the planner sees in this client (to find out why an option is or is not used).
function T.Debug()
  local say = FP.Plan.Say
  local g = getGraph()
  local pm, px, py = FP.Vendors.PlayerPosition()
  say(string.format("position: map %s (%.1f, %.1f); %d graph nodes; %d flight points learned", tostring(pm), (px or 0) * 100, (py or 0) * 100, #g.nodes, learnedCount()))
  local hearth = hearthInfo(g)
  say("hearthstone: bound at " .. tostring(db().hearthAt or T.BindLocation()) .. " -> " .. (hearth and ("node " .. hearth.node.name .. ", " .. T.FormatTime(hearth.secs)) or "not usable (no match, no item or long cooldown)"))
  for _, t in ipairs(T.Teleports()) do
    say(string.format("teleport %s: known=%s, on=%s", t.label, tostring(t.known), tostring(t.enabled)))
  end
  local names = { "Darnassus", "Rut'theran Village", "Auberdine" }
  for _, name in ipairs(names) do
    local n = g.byName[name]
    say(string.format("node %s: %s", name, n and ("continent " .. tostring(n.cont)) or "MISSING (zone name not found in this client)"))
  end
  local a, b = g.byName[names[1]], g.byName[names[2]]
  if a and b then
    local d = yards(a, b)
    say("Darnassus to Rut'theran Village: " .. (d and FP.Units.Distance(d) or "no distance (different continent id or unknown)"))
  end
end

-- /farm route <place>
function T.Slash(text)
  local say = FP.Plan and FP.Plan.Say or print
  if trim(text):lower() == "debug" then T.Debug() return end
  local found = T.Search(text, 1)[1]
  if not found then say("no place matches \"" .. text .. "\". Try a town, flight point or zone name.") return end
  local res, why = T.Plan(found)
  if not res then say("no route: " .. why) return end
  say("route to " .. found.name .. ":")
  for _, l in ipairs(T.Lines(res)) do say(l) end
  FP.Journey.StartTravel(found, res)
end
