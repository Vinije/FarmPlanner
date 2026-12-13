local ADDON, FP = ...

-- Navigation provider: the one place that decides who plans walks and routes. "Shortest Path Forever" answers from real
-- terrain data through its public API; "Built-in" is this addon's own straight-line planner. The rest of the addon asks
-- Nav and checks Nav.Precise() before spending effort on drawing real paths (a straight line needs none).
--
--   N.Provider()                              "spf" or "builtin" (Mode: Automatic uses spf when it is installed)
--   N.WalkPath(owner, from, to, cb)           walk between two { map, x, y } points: cb({ waypoints, yards })
--   N.EstimateWalks(owner, from, targets, cb) walking yards to each target: cb({ yards or false, ... })
--   N.PlanRoute(owner, from, to, cb)          the whole way (flights, boats, portals...): cb({ seconds, legs })
--   N.Navigate(owner, map, x, y, title)       hand guidance over to the provider; false when it has none of its own
--   N.Cancel(owner)
-- from may be "player". Calls return a cancel function, or nil and a reason, like Shortest Path Forever's API.
local N = {}
FP.Nav = N

N.MODES = { "Automatic", "Shortest Path Forever", "Built-in" }

function N.Settings()
  -- guidance: hand Navigate over to it;  plan: show its route in the Travel tab;  rideTimes: terrain-aware ride times
  return FP.DB.Section("nav", { mode = 1, guidance = true, plan = true, rideTimes = true })
end

-- The Shortest Path Forever API table when it is installed (whatever the mode), else nil.
function N.Installed()
  local spf = _G.ShortestPathForever
  local api = spf and spf.API
  if type(api) == "table" and (api.version == 1 or api.version == 2) then return api end
  return nil
end

function N.Provider()
  local mode = N.Settings().mode
  if mode ~= 3 and N.Installed() then return "spf" end
  return "builtin"
end

-- True when real terrain paths are available: the callers draw and refine only then.
function N.Precise()
  return N.Provider() == "spf"
end

-- The Shortest Path Forever API when it is the provider, else nil.
function N.SpfApi()
  return N.Precise() and N.Installed() or nil
end

local function position(place)
  if place == "player" then
    local m, x, y = FP.Vendors.PlayerPosition()
    if not m then return nil end
    return { map = m, x = x, y = y }
  end
  return place
end

local function yards(a, b)
  return FP.Vendors.Distance(a.map, a.x, a.y, b.map, b.x, b.y)
end

local function noop() end

function N.WalkPath(owner, from, to, cb)
  local api = N.SpfApi()
  if api and type(api.WalkPath) == "function" then return api.WalkPath(owner, from, to, cb) end
  local a = position(from)
  if not (a and to) then return nil, "invalid" end
  cb({ waypoints = { a, to }, yards = yards(a, to) or 0 })
  return noop
end

function N.EstimateWalks(owner, from, targets, cb)
  local api = N.SpfApi()
  if api and type(api.EstimateWalks) == "function" then return api.EstimateWalks(owner, from, targets, cb) end
  local a = position(from)
  if not a then return nil, "invalid" end
  local costs = {}
  for i, t in ipairs(targets) do costs[i] = a.map == t.map and yards(a, t) or false end
  cb(costs)
  return noop
end

function N.PlanRoute(owner, from, to, cb)
  local api = N.SpfApi()
  if api and type(api.PlanRoute) == "function" then return api.PlanRoute(owner, from, to, cb) end
  if not (FP.Travel and from == "player") then return nil, "invalid" end
  local res = FP.Travel.Plan({ name = "destination", m = to.map, x = to.x, y = to.y })
  if not res then cb(nil, "unreachable") return noop end
  local legs = {}
  for i, st in ipairs(res.best.steps) do legs[i] = { mode = st.kind, text = st.text, seconds = st.secs } end
  cb({ seconds = res.best.total, legs = legs })
  return noop
end

function N.Navigate(owner, map, x, y, title)
  local api = N.SpfApi()
  if api and type(api.Navigate) == "function" then return api.Navigate(owner, map, x, y, title) end
  return false
end

function N.Cancel(owner)
  local api = N.SpfApi()
  if api and type(api.Cancel) == "function" then return api.Cancel(owner) end
  return false
end