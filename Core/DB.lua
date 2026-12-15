local ADDON, FP = ...

-- The one place that touches the saved variable FarmPlannerDB: it creates the table, fills in defaults and runs
-- migrations when the layout of the saved data changes. Everything else calls DB.Get() (or DB.Section()).
local DB = {}
FP.DB = DB

-- Raise this and add a step to MIGRATIONS whenever saved data changes shape.
local VERSION = 5

local DEFAULT_TABLES = { "sessions", "favorites", "recent", "filter", "taxi", "route", "travel", "npc", "farmLists" }

local MIGRATIONS = {
  [1] = function(d)
    -- version 1 is the first versioned layout: nothing to convert
  end,
  [2] = function(d)
    -- the old shopping list was removed
    d.needs = nil
  end,
  [3] = function(d)
    -- the journey panel was removed
    d.journeyHud, d.journeyMode = nil, nil
    if type(d.route) == "table" then d.route.pathMinimap, d.route.pathWorld = nil, nil end
    if type(d.nav) == "table" then d.nav.guidance, d.nav.plan, d.nav.rideTimes = nil, nil, nil end
  end,
  [4] = function(d)
    -- multi-item shopping list: { [itemId] = targetCount }
    if type(d.shoppingList) ~= "table" then d.shoppingList = {} end
  end,
  [5] = function(d)
    -- the single shopping list became named farm lists: { { id =, name =, fav =, items = { [itemId] = targetCount } } }
    if type(d.farmLists) ~= "table" then d.farmLists = {} end
    if type(d.shoppingList) == "table" and next(d.shoppingList) then
      d.farmLists[#d.farmLists + 1] = { id = 1, name = "Farm list", items = d.shoppingList }
      d.activeList = 1
    end
    d.shoppingList = nil
  end,
}

local migrated = false

local function migrate(d)
  local from = d.dbVersion or 0
  for v = from + 1, VERSION do
    if MIGRATIONS[v] then MIGRATIONS[v](d) end
  end
  d.dbVersion = VERSION
end

-- The saved-variable table, ready to use.
function DB.Get()
  local d = _G.FarmPlannerDB
  if type(d) ~= "table" then
    d = {}
    _G.FarmPlannerDB = d
  end
  if not migrated or d.dbVersion ~= VERSION then
    for _, name in ipairs(DEFAULT_TABLES) do
      if type(d[name]) ~= "table" then d[name] = {} end
    end
    migrate(d)
    migrated = true
  end
  return d
end

-- A named sub-table with defaults filled in for keys that are still nil, e.g. DB.Section("route", { dots = true }).
function DB.Section(name, defaults)
  local d = DB.Get()
  if type(d[name]) ~= "table" then d[name] = {} end
  local s = d[name]
  for k, v in pairs(defaults) do
    if s[k] == nil then s[k] = v end
  end
  return s
end

-- Forget the "already migrated" flag (used when the saved variable is replaced, e.g. in tests).
function DB.Reset()
  migrated = false
end
