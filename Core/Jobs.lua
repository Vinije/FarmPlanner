local _, FP = ...

-- Cooperative coroutine scheduler: yields heavy background work every few milliseconds
-- so opening the UI or warming data caches never freezes the game client.
local Jobs = {}
FP.Jobs = Jobs

local FRAME_BUDGET_MS = 4
local jobQueue = {}
local sliceStartMs = 0
local isRunningJob = false

local function getClockMs()
  if debugprofilestop then
    return debugprofilestop()
  end
  return os.clock() * 1000
end

-- Call inside long loops. Safe to call outside a job (no-op when synchronous).
function Jobs.Yield()
  if isRunningJob and (getClockMs() - sliceStartMs) > FRAME_BUDGET_MS then
    coroutine.yield()
  end
end

function Jobs.Run(fn, label)
  local job = {
    thread = coroutine.create(fn),
    cancelled = false,
    label = label,
  }
  jobQueue[#jobQueue + 1] = job
  return job
end

function Jobs.Count()
  local activeCount = 0
  for _, job in ipairs(jobQueue) do
    if not job.cancelled then
      activeCount = activeCount + 1
    end
  end
  return activeCount
end

function Jobs.Label()
  for _, job in ipairs(jobQueue) do
    if not job.cancelled and job.label then
      return job.label
    end
  end
  return nil
end

function Jobs.Cancel(job)
  if job then
    job.cancelled = true
  end
end

local function processQueue()
  local index = 1
  while index <= #jobQueue do
    local job = jobQueue[index]
    local isDone = job.cancelled

    if not isDone then
      sliceStartMs = getClockMs()
      isRunningJob = true
      local ok, err = coroutine.resume(job.thread)
      isRunningJob = false

      if not ok then
        isDone = true
        if geterrorhandler then
          geterrorhandler()(err)
        else
          print(err)
        end
      elseif coroutine.status(job.thread) == "dead" then
        isDone = true
      end
    end

    if isDone then
      table.remove(jobQueue, index)
    else
      index = index + 1
    end
  end
end

Jobs.Step = processQueue

local driverFrame = CreateFrame and CreateFrame("Frame")
if driverFrame then
  driverFrame:SetScript("OnUpdate", function()
    if #jobQueue > 0 then
      processQueue()
    end
  end)
end
