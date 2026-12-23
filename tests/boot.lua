-- Loads API stubs, the fake test world, and the full addon (in .toc order) into global FP.
-- Expected global from run.py: ROOT (repository root path).
dofile(ROOT .. "/tests/stubs.lua")
dofile(ROOT .. "/tests/fixtures.lua")
dofile(ROOT .. "/tests/lib.lua")

FarmPlannerDB = {}
FP = {}

for line in io.lines(ROOT .. "/FarmPlanner.toc") do
  line = line:gsub("\r", "")
  if line:match("%.lua$") and not line:match("^#") then
    local chunk = assert(loadfile(ROOT .. "/" .. line:gsub("\\", "/")))
    chunk("FarmPlanner", FP)
  end
end

-- Tests run against the fake world in fixtures.lua instead of shipped dungeon data.
FP.DungeonData = {}

-- Drains all queued background jobs synchronously.
function RUN_JOBS()
  local guard = 0
  while FP.Jobs.Count() > 0 and guard < 1000 do
    FP.Jobs.Step()
    guard = guard + 1
  end
end
