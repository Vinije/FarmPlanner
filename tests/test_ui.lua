-- The farm window: opening, searching, picking a zone and item, filters, sessions and the other tabs.
dofile(ROOT .. "/tests/boot.lua")
local UI = FP.UI

print("ui")

local function zoneRecord(name)
  for _, z in ipairs(UI.search.zones) do
    if z.id == ZONE[name] then return z end
  end
end

test("the window builds and opens with nothing selected and no drop-down open", function()
  UI.Toggle()
  ok(UI.frame and UI.frame:IsShown())
  eq(UI.state.item, nil)
  ok(not UI.frame.dropdown:IsShown(), "item drop-down is closed")
  ok(not UI.frame.zoneDrop:IsShown(), "zone drop-down is closed")
  contains(UI.frame.summary:GetText(), "Search an item")
end)

test("typing in the item box opens the drop-down, setting the text from code does not", function()
  UI.HideDropdown()
  UI.SetItemText("Silk Cloth")
  UI.frame.itemSearch._scripts.OnTextChanged(UI.frame.itemSearch, false)   -- how the game reports SetText
  ok(not UI.search.itemOpen, "a programmatic change leaves the drop-down closed")
  TYPE_INTO(UI.frame.itemSearch, "silk")
  ok(UI.search.itemOpen and UI.frame.dropdown:IsShown(), "typing opens it")
  UI.HideDropdown()
  ok(not UI.frame.dropdown:IsShown())
end)

test("the item kind is a drop-down: picking one saves it and lists those items", function()
  local dd = UI.frame.catDropdown
  ok(not dd.popup:IsShown(), "closed at first")
  dd.button:Click()
  ok(dd.popup:IsShown(), "the button opens the list")
  dd.rows[2]:Click()
  eq(UI.state.catIdx, 2)
  eq(FP.DB.Get().catIdx, 2)
  ok(not dd.popup:IsShown(), "picking closes the list")
  ok(UI.frame.dropdown:IsShown(), "the item list shows that kind of items without typing")
  eq(dd.button:GetText(), FP.Data.CATEGORIES[2].text)
  dd.rows[1]:Click()
  eq(UI.state.catIdx, 1)
  UI.HideDropdown()
end)

test("picking a zone and an item shows areas, details and a summary", function()
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(#UI.state.result.areas > 0, "areas found")
  contains(UI.frame.details:GetText(), "Estimated yield")
  contains(UI.frame.summary:GetText(), "Silk Cloth")
  ok(UI.frame.mapButton:IsEnabled(), "Show on map is enabled")
  contains(UI.frame.areaButtons[1].sub:GetText(), "/h")
end)

test("selecting another result moves the selection", function()
  if #UI.state.result.areas >= 2 then
    UI.SelectArea(2)
    eq(UI.state.areaIdx, 2)
  end
  UI.SelectArea(1)
  eq(UI.state.areaIdx, 1)
end)

test("a world search shows the spinner label and then the results", function()
  UI.SelectZone(UI.ANYWHERE)
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(FP.Jobs.Count() > 0, "a background job runs")
  ok(FP.Jobs.Label(), "the job has a label for the spinner")
  RUN_JOBS()
  ok(#UI.state.result.areas >= 2, "drops from more than one zone")
end)

test("choosing an item never changes the picked zone, even if the item is not found there", function()
  UI.SelectZone(zoneRecord("Westfall"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })   -- no silk in Westfall
  eq(UI.state.zone.id, ZONE["Westfall"], "the zone stays")
  RUN_JOBS()
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  eq(UI.state.zone.id, ZONE["Arathi Highlands"])
end)

test("changing a filter recomputes without errors and is saved", function()
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.state.filter.noElite = true
  UI.FiltersChanged()
  eq(FP.DB.Get().filter.noElite, true)
  UI.state.filter.noElite = nil
  UI.FiltersChanged()
end)

test("a saved session opens in the main view with its own area first", function()
  local s = { at = 1700000000, secs = 600, xp = 10, money = 5, itemValue = 5, target = 3, itemId = 4306, itemName = "Silk Cloth",
    mapId = ZONE["Arathi Highlands"],
    area = FP.Session.PackArea({ mapId = ZONE["Arathi Highlands"], x = 0.7, y = 0.3, rx = 0.05, ry = 0.05, tx = 0.7, ty = 0.3,
      kind = "drop", route = { { x = 0.6, y = 0.3 }, { x = 0.7, y = 0.35 } } }) }
  UI.ShowSession(s)
  eq(UI.state.result.areas[1].kind, "session")
  contains(UI.frame.details:GetText(), "Saved session")
end)

test("the Settings page opens and closes", function()
  UI.ShowSettings()
  ok(UI.frame.settings:IsShown())
  UI.frame.selectTab("farm")
  ok(not UI.frame.settings:IsShown())
end)

test("reopening the window restores the last zone and item", function()
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.frame:Hide()
  UI.frame:Show()
  eq(UI.state.item and UI.state.item.id, 4306)
  ok(not UI.frame.dropdown:IsShown(), "no drop-down on reopen")
end)

test("Navigate hands the area to the navigation addon and the session starts on arrival", function()
  FP.Session.Stop(true)
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.StartNavigation()
  ok(FP.Nav.target and FP.Nav.target.item.id == 4306, "the destination is remembered")
  eq(FP.Session.State(), "pending", "the session waits for the arrival")
  FP.Session.Stop(true)
  FP.Nav.Cancel()
end)

test("Start session counts from now without a journey", function()
  FP.Session.Stop(true)
  UI.frame.selectTab("farm")
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(UI.frame.startButton:IsEnabled(), "the button is enabled for a farm area")
  UI.StartSessionHere()
  eq(FP.Session.State(), "running")
  FP.Session.Stop(true)
end)

test("slash commands run: help, favourites, nav", function()
  SlashCmdList.FARMPLANNER("help")
  SlashCmdList.FARMPLANNER("fav 4306")
  ok(FP.Plan.IsFavorite(4306), "item added to favourites")
  SlashCmdList.FARMPLANNER("nav")
end)

test("the farm widgets are hidden while another tab is open and come back as they were", function()
  UI.frame.selectTab("farm")
  local box = UI.frame.itemSearch
  ok(box:IsShown(), "visible on the farm tab")
  UI.frame.selectTab("settings")
  ok(not box:IsShown(), "hidden on the Settings page")
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(not UI.frame.areaButtons[1]:IsShown(), "a redraw of the farm results does not show them over the Settings page")
  UI.frame.selectTab("farm")
  ok(box:IsShown(), "back on the farm tab")
  ok(UI.frame.areaButtons[1]:IsShown(), "the results are back, redrawn")
end)

test("the details show a short way line, the full steps while navigating, and the red cross goes back", function()
  _G.ShortestPathForever = nil
  FP.Session.Stop(true)
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  contains(UI.frame.details:GetText(), "Fastest way there")
  ok(not UI.frame.details:GetText():find("not walkable paths", 1, true), "the steps are not in the normal details")
  ok(not UI.frame.stopNav:IsShown())
  UI.StartNavigation()
  local text = UI.frame.details:GetText()
  contains(text, "Navigating")
  contains(text, "Suggested way there")
  contains(text, "not walkable paths")
  ok(UI.frame.stopNav:IsShown(), "the red cross is shown")
  UI.StopNavigation()
  ok(not UI.frame.stopNav:IsShown())
  contains(UI.frame.details:GetText(), "Fastest way there")
  eq(FP.Session.State(), nil, "the pending session was cancelled with it")
  -- with Shortest Path Forever guiding, no built-in steps
  _G.ShortestPathForever = { API = { version = 2, minor = 18, Navigate = function() return true end, Cancel = function() return true end } }
  UI.RenderDetails()
  ok(not UI.frame.details:GetText():find("Fastest way there", 1, true))
  UI.StartNavigation()
  contains(UI.frame.details:GetText(), "Shortest Path Forever is guiding you")
  -- arriving ends the navigation view
  FP.Session.Start()
  ok(not UI.frame.stopNav:IsShown(), "the navigation view ends when the session starts")
  FP.Session.Stop(true)
  _G.ShortestPathForever = nil
  UI.RenderDetails()
end)

test("shopping list slash commands update HUD quota and announce when goal is reached", function()
  FP.Plan.ClearNeeds()
  FP.Session.Stop(true)
  local savedCount = _G.GetItemCount
  local owned = 18
  _G.GetItemCount = function(id) return id == 4306 and owned or 0 end

  SlashCmdList.FARMPLANNER("need 20 Silk Cloth")
  eq(FP.Plan.NeedTarget(4306), 20)
  SlashCmdList.FARMPLANNER("list")

  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.StartSessionHere()
  FP.Session.ShowHUD(true)
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "18 / 20", "HUD shows owned/target quota")

  -- Looting the final 2 Silk Cloth reaches 20/20 and announces completion
  owned = 20
  FP.Session.OnLoot("You receive loot: |cffffffff|Hitem:4306::::::::34:::::|h[Silk Cloth]|h|rx2.")
  contains(CHAT[#CHAT], "Shopping list goal reached: Silk Cloth (20/20)")

  FP.Session.Stop(true)
  FP.Plan.ClearNeeds()
  _G.GetItemCount = savedCount
end)

test("crafting frame Farm Mats button adds missing reagents to shopping list", function()
  FP.Plan.ClearNeeds()
  local ts = CreateFrame("Frame", "TradeSkillFrame", UIParent)
  _G.GetTradeSkillSelectionIndex = function() return 1 end
  _G.GetTradeSkillNumReagents = function() return 2 end
  _G.GetTradeSkillReagentInfo = function(_, i)
    -- Reagent 1: need 10 Silk Cloth (4306), have 4 -> missing 6
    -- Reagent 2: need 2 Wool Cloth (2592), have 5 -> missing 0
    if i == 1 then return "Silk Cloth", nil, 10, 4 end
    return "Wool Cloth", nil, 2, 5
  end
  _G.GetTradeSkillReagentItemLink = function(_, i)
    return i == 1 and "|Hitem:4306|h[Silk Cloth]|h" or "|Hitem:2592|h[Wool Cloth]|h"
  end

  FIRE_EVENT("PLAYER_LOGIN")
  FIRE_EVENT("TRADE_SKILL_SHOW")
  ok(ts._fpFarmBtn ~= nil, "Farm Mats button attached to TradeSkillFrame")

  ts._fpFarmBtn:Click()
  eq(FP.Plan.NeedTarget(4306), 6, "missing reagent added with exact shortfall")
  eq(FP.Plan.NeedTarget(2592), nil, "reagent already owned in sufficient count is skipped")

  _G.TradeSkillFrame = nil
  FP.Plan.ClearNeeds()
end)

test("discovery mode finds Best Gold/Hour and Best XP/Hour circuits and Shopping List UI populates", function()
  UI.ShowDiscovery("gold")
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "DiscoverGold returns ranked zones")
  contains(UI.frame.details:GetText(), "Estimated gold:")

  UI.ShowDiscovery("xp")
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "DiscoverXP returns ranked zones")
  contains(UI.frame.details:GetText(), "Estimated XP:")

  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 15)
  FP.Plan.AddNeed(2592, 10)
  UI.ShowShoppingList()
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "ShowShoppingList populates overlapping areas")
  eq(UI.state.result.areas[1].matchCount, 2)
  FP.Plan.ClearNeeds()
end)

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end