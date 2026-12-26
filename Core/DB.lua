local _, FP = ...

-- Single gateway to the SavedVariables table (FarmPlannerDB).
-- Handles initialization, default sub-tables, and schema migrations.
local DB = {}
FP.DB = DB

-- Increment and add a matching entry in MIGRATIONS whenever the saved schema changes.
local SCHEMA_VERSION = 5

local DEFAULT_TABLES = {
  "sessions",
  "favorites",
  "recent",
  "filter",
  "taxi",
  "route",
  "travel",
  "npc",
  "farmLists",
}

local MIGRATIONS = {
  [1] = function()
    -- Version 1 is the initial versioned layout.
  end,
  [2] = function(db)
    db.needs = nil
  end,
  [3] = function(db)
    db.journeyHud, db.journeyMode = nil, nil
    if type(db.route) == "table" then
      db.route.pathMinimap, db.route.pathWorld = nil, nil
    end
    if type(db.nav) == "table" then
      db.nav.guidance, db.nav.plan, db.nav.rideTimes = nil, nil, nil
    end
  end,
  [4] = function(db)
    if type(db.shoppingList) ~= "table" then
      db.shoppingList = {}
    end
  end,
  [5] = function(db)
    if type(db.farmLists) ~= "table" then
      db.farmLists = {}
    end
    if type(db.shoppingList) == "table" and next(db.shoppingList) then
      db.farmLists[#db.farmLists + 1] = {
        id = 1,
        name = "Farm list",
        items = db.shoppingList,
      }
      db.activeList = 1
    end
    db.shoppingList = nil
  end,
}

local isMigrated = false

local function runMigrations(db)
  local fromVersion = db.dbVersion or 0
  for version = fromVersion + 1, SCHEMA_VERSION do
    if MIGRATIONS[version] then
      MIGRATIONS[version](db)
    end
  end
  db.dbVersion = SCHEMA_VERSION
end

-- Returns the initialized FarmPlannerDB table.
function DB.Get()
  local db = _G.FarmPlannerDB
  if type(db) ~= "table" then
    db = {}
    _G.FarmPlannerDB = db
  end

  if not isMigrated or db.dbVersion ~= SCHEMA_VERSION then
    for _, tableName in ipairs(DEFAULT_TABLES) do
      if type(db[tableName]) ~= "table" then
        db[tableName] = {}
      end
    end
    runMigrations(db)
    isMigrated = true
  end

  return db
end

-- Returns a named sub-table, populating any nil keys from defaults.
function DB.Section(sectionName, defaults)
  local db = DB.Get()
  if type(db[sectionName]) ~= "table" then
    db[sectionName] = {}
  end

  local section = db[sectionName]
  for key, defaultValue in pairs(defaults) do
    if section[key] == nil then
      section[key] = defaultValue
    end
  end
  return section
end

-- Clears the migration cache (used in tests when swapping FarmPlannerDB).
function DB.Reset()
  isMigrated = false
end
