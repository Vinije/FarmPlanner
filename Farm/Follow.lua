local _, FP = ...

-- Follows the active farm list plan: when the current stop is finished (all required items are in bags,
-- or the player leaves the stop's vendor), the next stop is planned from the player's current position
-- and navigation starts automatically.
local Follow = {}
FP.Follow = Follow

local currentStop -- { area = stop area table, listId = id of the active farm list }

local function printChat(message)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
end

function Follow.Active()
  return currentStop ~= nil
end

-- Called when navigation starts to a stop in the farm list plan.
function Follow.Start(area)
  currentStop = { area = area, listId = FP.Plan.ActiveList().id }
end

function Follow.Stop()
  currentStop = nil
end

local function isStopComplete(area)
  local stopItems = area.stopItems or {}
  local hasTrackedItem = false

  for _, item in ipairs(stopItems) do
    if item.id and item.id > 0 and item.kind ~= "kill" then
      hasTrackedItem = true
      local targetCount = FP.Plan.NeedTarget(item.id)
      if targetCount and FP.Plan.OwnedCount(item.id) < targetCount then
        return false
      end
    end
  end

  -- Only auto-advance on bag updates when the stop actually had item quotas to finish.
  return hasTrackedItem
end

local function showPlanInWindow(planResult, activeArea)
  local UI = FP.UI
  if not (UI and UI.frame and UI.state) then return end

  local state = UI.state
  state.item = {
    id = 0,
    name = string.format("%s (%d items)", planResult.listName or "Farm list", #planResult.needs),
  }
  state.result = planResult
  state.areaIdx = 1
  state.navigating = { area = activeArea }

  UI.SetItemText(state.item.name)
  UI.RenderDetails()
  UI.PushToMap()
end

local function planNextStop(visitedVendorId)
  local UI = FP.UI
  local state = UI and UI.state
  local filter = (state and state.filter) or FP.DB.Get().filter or {}
  local planResult = FP.Planner.FindShoppingAreas(nil, filter)
  local nextStop = planResult.stops and planResult.stops[1]

  if not nextStop then
    printChat("farm list complete, nothing is missing any more.")
    if UI and UI.frame then
      UI.state.navigating = nil
      UI.state.result = planResult
      UI.RenderDetails()
    end
    return
  end

  if visitedVendorId and nextStop.area.kind == "vendor" and nextStop.area.vendor.id == visitedVendorId then
    printChat("you left " .. nextStop.area.vendor.name .. " but still miss items from there (stock or gold?). Press Farm List to plan again.")
    return
  end

  local firstItem = nextStop.items[1]
  printChat("next stop: " .. nextStop.area.label)
  FP.Nav.Start(nextStop.area, { id = firstItem.id, name = firstItem.name })
  currentStop = { area = nextStop.area, listId = FP.Plan.ActiveList().id }
  showPlanInWindow(planResult, nextStop.area)
end

-- Ends the current stop and asynchronously plans the next one.
function Follow.Advance(visitedVendorId)
  currentStop = nil
  if FP.Session.State() then
    FP.Session.Stop(false, true)
  end
  FP.Jobs.Run(function()
    planNextStop(visitedVendorId)
  end, "Planning the next stop...")
end

-- Called when bags change or a vendor window closes.
function Follow.Check(merchantClosed)
  if not currentStop then return end

  local area = currentStop.area
  if FP.Plan.ActiveList().id ~= currentStop.listId then
    currentStop = nil
    return
  end

  if isStopComplete(area) then
    Follow.Advance()
  elseif merchantClosed and area.kind == "vendor" and FP.Session.HasArrived(area) then
    Follow.Advance(area.vendor.id)
  end
end
