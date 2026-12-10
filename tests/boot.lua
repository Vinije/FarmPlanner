-- Loads the stubs, the fake world and the whole addon (in .toc order) into the global FP.
-- Globals from run.py: ROOT (repository folder).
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

-- runs every queued background job to the end
function RUN_JOBS()
  local guard = 0
  while FP.Jobs.Count() > 0 and guard < 1000 do
    FP.Jobs.Step()
    guard = guard + 1
  end
end
