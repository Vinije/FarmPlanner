local ADDON, FP = ...

-- Tiny cooperative scheduler: heavy searches run as coroutines that give the game back to the
-- renderer every few milliseconds, so opening the window never freezes the client.
local J = {}
FP.Jobs = J

local BUDGET_MS = 4
local queue = {}
local sliceStart = 0
local inJob = false

local function clock()
  if debugprofilestop then return debugprofilestop() end
  return os.clock() * 1000
end

-- Call inside long loops. Does nothing outside a job, so the same code also runs synchronously.
function J.Yield()
  if inJob and clock() - sliceStart > BUDGET_MS then coroutine.yield() end
end

function J.Run(fn, label)
  local job = { co = coroutine.create(fn), cancelled = false, label = label }
  queue[#queue + 1] = job
  return job
end

-- Number of running jobs and the label of the first one that has one (for a spinner in the UI).
function J.Count()
  local n = 0
  for _, job in ipairs(queue) do
    if not job.cancelled then n = n + 1 end
  end
  return n
end

function J.Label()
  for _, job in ipairs(queue) do
    if not job.cancelled and job.label then return job.label end
  end
end

function J.Cancel(job)
  if job then job.cancelled = true end
end

local function step()
  local i = 1
  while i <= #queue do
    local job = queue[i]
    local done = job.cancelled
    if not done then
      sliceStart = clock()
      inJob = true
      local ok, err = coroutine.resume(job.co)
      inJob = false
      if not ok then
        done = true
        if geterrorhandler then geterrorhandler()(err) else print(err) end
      elseif coroutine.status(job.co) == "dead" then
        done = true
      end
    end
    if done then table.remove(queue, i) else i = i + 1 end
  end
end

J.Step = step

local driver = CreateFrame and CreateFrame("Frame")
if driver then
  driver:SetScript("OnUpdate", function()
    if #queue > 0 then step() end
  end)
end
