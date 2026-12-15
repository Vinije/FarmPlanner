local ADDON, FP = ...

-- Follows the farm list plan: when the stop you are on is finished (everything for it is in your bags, or you
-- left its vendor), the next stop is planned from where you are and navigation to it starts by itself.
local F = {}
FP.Follow = F

local current   -- { area = the stop being worked on, listId = the farm list it belongs to }

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. msg)
end

function F.Active()
  return current ~= nil
end

-- Called when you start navigating to a stop of the plan.
function F.Start(area)
  current = { area = area, listId = FP.Plan.ActiveList().id }
end

function F.Stop()
  current = nil
end

local function stopDone(area)
  for _, it in ipairs(area.stopItems or {}) do
    local goal = FP.Plan.NeedTarget(it.id)
    if goal and FP.Plan.OwnedCount(it.id) < goal then return false end
  end
  return true
end

local function showInWindow(res, area)
  local UI = FP.UI
  if not (UI and UI.frame and UI.state) then return end
  local st = UI.state
  st.item = { id = 0, name = string.format("%s (%d items)", res.listName or "Farm list", #res.needs) }
  st.result, st.areaIdx = res, 1
  st.navigating = { area = area }
  UI.SetItemText(st.item.name)
  UI.RenderDetails()
  UI.PushToMap()
end

local function plan(visitedVendor)
  local UI = FP.UI
  local st = UI and UI.state
  local res = FP.Planner.FindShoppingAreas(nil, (st and st.filter) or FP.DB.Get().filter or {})
  local nxt = res.stops and res.stops[1]
  if not nxt then
    chat("farm list complete, nothing is missing any more.")
    if UI and UI.frame then
      UI.state.navigating = nil
      UI.state.result = res
      UI.RenderDetails()
    end
    return
  end
  if visitedVendor and nxt.area.kind == "vendor" and nxt.area.vendor.id == visitedVendor then
    chat("you left " .. nxt.area.vendor.name .. " but still miss items from there (stock or gold?). Press Farm List to plan again.")
    return
  end
  local it = nxt.items[1]
  chat("next stop: " .. nxt.area.label)
  FP.Nav.Start(nxt.area, { id = it.id, name = it.name })
  current = { area = nxt.area, listId = FP.Plan.ActiveList().id }
  showInWindow(res, nxt.area)
end

-- Ends the current stop and starts the next one.
function F.Advance(visitedVendor)
  current = nil
  if FP.Session.State() then FP.Session.Stop(false, true) end
  FP.Jobs.Run(function() plan(visitedVendor) end, "Planning the next stop...")
end

-- Called when the bags change or a vendor window closes.
function F.Check(merchantClosed)
  if not current then return end
  local area = current.area
  if FP.Plan.ActiveList().id ~= current.listId then
    current = nil
    return
  end
  if stopDone(area) then
    F.Advance()
  elseif merchantClosed and area.kind == "vendor" and FP.Session.HasArrived(area) then
    F.Advance(area.vendor.id)
  end
end
