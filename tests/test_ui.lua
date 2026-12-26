-- Main farm window: opening, searching, filtering, sessions, crafting hooks, and mode tabs.
dofile(ROOT .. "/tests/boot.lua")
local UI = FP.UI

print("ui")

local function findZoneRecord(name)
  for _, zone in ipairs(UI.search.zones) do
    if zone.id == ZONE[name] then return zone end
  end
  return nil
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
  UI.frame.itemSearch._scripts.OnTextChanged(UI.frame.itemSearch, false)
  ok(not UI.search.itemOpen, "a programmatic change leaves the drop-down closed")
  TYPE_INTO(UI.frame.itemSearch, "silk")
  ok(UI.search.itemOpen and UI.frame.dropdown:IsShown(), "typing opens it")
  UI.HideDropdown()
  ok(not UI.frame.dropdown:IsShown())
end)

test("the item kind is a drop-down: picking one saves it and lists those items", function()
  local dropdown = UI.frame.catDropdown
  ok(not dropdown.popup:IsShown(), "closed at first")
  dropdown.button:Click()
  ok(dropdown.popup:IsShown(), "the button opens the list")
  dropdown.rows[2]:Click()
  eq(UI.state.catIdx, 2)
  eq(FP.DB.Get().catIdx, 2)
  ok(not dropdown.popup:IsShown(), "picking closes the list")
  ok(UI.frame.dropdown:IsShown(), "the item list shows that kind of items without typing")
  eq(dropdown.button:GetText(), FP.Data.CATEGORIES[2].text)
  dropdown.rows[1]:Click()
  eq(UI.state.catIdx, 1)
  UI.HideDropdown()
end)

test("with the Skinning kind picked, only skinning areas are shown", function()
  local skinIdx
  for i, cat in ipairs(FP.Data.CATEGORIES) do
    if cat.key == "skin" then skinIdx = i end
  end
  UI.state.catIdx = skinIdx
  UI.SelectZone({ id = 2482, name = "Zone" })
  UI.SelectItem({ id = 8170, name = "Rugged Leather" })
  local result = UI.state.result
  ok(#result.areas > 0, "skinning areas found")
  for _, area in ipairs(result.areas) do eq(area.kind, "gather") end
  ok(FP.Mobs.Eligible(result.areas[1]), "a skinning area shows mob cards")
  ok(UI.frame.mobPanel.cards[1].npc.id > 0, "the card has a creature id to load its model")
  contains(UI.frame.mobPanel.cards[1].rate:GetText(), "skinning")
  UI.state.catIdx = 1
end)

test("picking a zone and an item shows areas, details and a summary", function()
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(#UI.state.result.areas > 0, "areas found")
  contains(UI.frame.mobPanel.stats.yield:GetText(), "/ hour")
  contains(UI.frame.summary:GetText(), "Silk Cloth")
  ok(UI.frame.mapButton:IsEnabled(), "Show on map is enabled")
  contains(UI.frame.areaButtons[1].travel:GetText(), "Travel:")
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
  UI.SelectZone(findZoneRecord("Westfall"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  eq(UI.state.zone.id, ZONE["Westfall"], "the zone stays")
  RUN_JOBS()
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  eq(UI.state.zone.id, ZONE["Arathi Highlands"])
end)

test("changing a filter recomputes without errors and is saved", function()
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.state.filter.noElite = true
  UI.FiltersChanged()
  eq(FP.DB.Get().filter.noElite, true)
  UI.state.filter.noElite = nil
  UI.FiltersChanged()
end)

test("a saved session opens in the main view with its own area first", function()
  local session = {
    at = 1700000000, secs = 600, xp = 10, money = 5, itemValue = 5, target = 3,
    itemId = 4306, itemName = "Silk Cloth", mapId = ZONE["Arathi Highlands"],
    area = FP.Session.PackArea({
      mapId = ZONE["Arathi Highlands"], x = 0.7, y = 0.3, rx = 0.05, ry = 0.05,
      tx = 0.7, ty = 0.3, kind = "drop",
      route = { { x = 0.6, y = 0.3 }, { x = 0.7, y = 0.35 } },
    }),
  }
  UI.ShowSession(session)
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
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.frame:Hide()
  UI.frame:Show()
  eq(UI.state.item and UI.state.item.id, 4306)
  ok(not UI.frame.dropdown:IsShown(), "no drop-down on reopen")
end)

test("Navigate hands the area to the navigation addon and the session starts on arrival", function()
  FP.Session.Stop(true)
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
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
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(UI.frame.startButton:IsEnabled(), "the button is enabled for a farm area")
  UI.StartSessionHere()
  eq(FP.Session.State(), "running")
  UI.RenderDetails()
  ok(UI.SessionRunning(), "a running session is reported")
  UI.frame.startButton:GetScript("OnClick")(UI.frame.startButton)
  eq(FP.Session.State(), nil)
  ok(not UI.SessionRunning(), "the button stops the session")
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
  local searchBox = UI.frame.itemSearch
  ok(searchBox:IsShown(), "visible on the farm tab")
  UI.frame.selectTab("settings")
  ok(not searchBox:IsShown(), "hidden on the Settings page")
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  ok(not UI.frame.areaButtons[1]:IsShown(), "a redraw of the farm results does not show them over the Settings page")
  UI.frame.selectTab("farm")
  ok(searchBox:IsShown(), "back on the farm tab")
  ok(UI.frame.areaButtons[1]:IsShown(), "the results are back, redrawn")
end)

test("the details show a short way line, the full steps while navigating, and the red cross goes back", function()
  _G.ShortestPathForever = nil
  FP.Session.Stop(true)
  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  contains(UI.frame.areaButtons[1].travel:GetText(), "Travel:")
  ok(not UI.frame.details:GetText():find("Fastest way there", 1, true), "the estimate is on the card, not in the details")
  ok(not UI.frame.stopNav:IsShown())

  UI.StartNavigation()
  local navText = UI.frame.details:GetText()
  contains(navText, "Navigating")
  contains(navText, "Suggested way there")
  contains(navText, "not walkable paths")
  ok(UI.frame.stopNav:IsShown(), "the red cross is shown")

  UI.StopNavigation()
  ok(not UI.frame.stopNav:IsShown())
  contains(UI.frame.areaButtons[1].travel:GetText(), "Travel:")
  eq(FP.Session.State(), nil, "the pending session was cancelled with it")

  _G.ShortestPathForever = {
    API = {
      version = 2,
      minor = 18,
      Navigate = function() return true end,
      Cancel = function() return true end,
    },
  }
  UI.RenderDetails()
  ok(not UI.frame.areaButtons[1].travel:GetText():find("Travel:", 1, true))
  UI.StartNavigation()
  contains(UI.frame.details:GetText(), "Shortest Path Forever is guiding you")
  FP.Session.Start()
  ok(not UI.frame.stopNav:IsShown(), "the navigation view ends when the session starts")
  FP.Session.Stop(true)
  _G.ShortestPathForever = nil
  UI.RenderDetails()
end)

test("the mob cards show 3D previews with a level colour bar, and the rankings prefer green areas", function()
  local Planner = FP.Planner
  eq(Planner.LevelBand(7, 10), "green")
  eq(Planner.LevelBand(8, 10), "yellow")
  eq(Planner.LevelBand(10, 10), "yellow")
  eq(Planner.LevelBand(11, 10), "orange")
  eq(Planner.LevelBand(13, 10), "orange")
  eq(Planner.LevelBand(14, 10), "red")
  eq(Planner.LevelBand(nil, 10), nil)

  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  local mobPanel = UI.frame.mobPanel
  ok(mobPanel:IsShown(), "the mob cards are shown for a drop area")
  ok(mobPanel.cards[1].npc ~= nil, "the first card has a mob")
  ok(not UI.frame.details:GetText():find("Suggestion", 1, true), "the suggestion text is gone")

  UI.StartNavigation()
  ok(not mobPanel:IsShown(), "no cards while navigating")
  UI.StopNavigation()

  local xpResult = Planner.DiscoverXP(30, nil, {}, nil)
  local seenNonGreen = false
  for _, area in ipairs(xpResult.areas) do
    local band = Planner.AreaBand(area, 30)
    if band ~= "green" then
      seenNonGreen = true
    elseif seenNonGreen then
      ok(false, "a green area after a non-green one")
    end
  end
end)

test("shopping list slash commands update HUD quota and announce when goal is reached", function()
  FP.Plan.ClearNeeds()
  FP.Session.Stop(true)
  local savedGetItemCount = _G.GetItemCount
  local ownedCount = 18
  _G.GetItemCount = function(id) return id == 4306 and ownedCount or 0 end

  SlashCmdList.FARMPLANNER("need 20 Silk Cloth")
  eq(FP.Plan.NeedTarget(4306), 20)
  SlashCmdList.FARMPLANNER("list")

  UI.SelectZone(findZoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.StartSessionHere()
  FP.Session.ShowHUD(true)
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "18 / 20", "HUD shows owned/target quota")

  ownedCount = 20
  FP.Session.OnLoot("You receive loot: |cffffffff|Hitem:4306::::::::34:::::|h[Silk Cloth]|h|rx2.")
  contains(CHAT[#CHAT], "Farm list goal reached: Silk Cloth (20/20)")

  FP.Session.Stop(true)
  FP.Plan.ClearNeeds()
  _G.GetItemCount = savedGetItemCount
end)

test("crafting frame Farm Mats button adds missing reagents to shopping list", function()
  FP.Plan.ClearNeeds()
  local tradeSkillFrame = CreateFrame("Frame", "TradeSkillFrame", UIParent)
  _G.GetTradeSkillSelectionIndex = function() return 1 end
  _G.GetTradeSkillNumReagents = function() return 2 end
  _G.GetTradeSkillReagentInfo = function(_, index)
    if index == 1 then return "Silk Cloth", nil, 10, 4 end
    return "Wool Cloth", nil, 2, 5
  end
  _G.GetTradeSkillReagentItemLink = function(_, index)
    return index == 1 and "|Hitem:4306|h[Silk Cloth]|h" or "|Hitem:2592|h[Wool Cloth]|h"
  end

  FIRE_EVENT("PLAYER_LOGIN")
  FIRE_EVENT("TRADE_SKILL_SHOW")
  ok(tradeSkillFrame._fpFarmBtn ~= nil, "Farm Mats button attached to TradeSkillFrame")

  tradeSkillFrame._fpFarmBtn:Click()
  eq(FP.Plan.NeedTarget(4306), 6, "missing reagent added with exact shortfall")
  eq(FP.Plan.NeedTarget(2592), nil, "reagent already owned in sufficient count is skipped")

  local listCountBefore = #FP.Plan.Lists()
  _G.GetTradeSkillInfo = function() return "Bolt of Silk" end
  tradeSkillFrame._fpNewListBtn:Click()
  eq(#FP.Plan.Lists(), listCountBefore + 1, "New list button creates a list")
  eq(FP.Plan.ActiveList().name, "Craft Bolt of Silk", "new list is named after the recipe and active")
  eq(FP.Plan.NeedTarget(4306), 6, "new list holds the missing reagents")

  _G.TradeSkillFrame = nil
  FP.Plan.ClearNeeds()
end)

test("discovery mode finds Best Gold/Hour and Best XP/Hour circuits and Shopping List UI populates", function()
  UI.ShowDiscovery("gold")
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "DiscoverGold returns ranked zones")
  contains(UI.frame.mobPanel.stats.yield:GetText(), "/ hour")

  UI.ShowDiscovery("xp")
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "DiscoverXP returns ranked zones")
  contains(UI.frame.mobPanel.stats.yield:GetText(), "XP / hour")

  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 15)
  FP.Plan.AddNeed(2592, 10)
  UI.ShowShoppingList()
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "ShowShoppingList populates overlapping areas")
  eq(UI.state.result.areas[1].matchCount, 2)
  contains(UI.frame.details:GetText(), "Farm list:")
  contains(UI.frame.details:GetText(), "Stop 1 of")
  contains(UI.frame.summary:GetText(), "stop")

  FP.Plan.AddNeed(2449, 5)
  UI.ShowShoppingList()
  RUN_JOBS()
  local result = UI.state.result
  local vendorStop
  for _, stop in ipairs(result.stops) do
    if stop.vendor then vendorStop = stop end
    for _, item in ipairs(stop.items) do
      ok(item.id ~= 2449 or stop.vendor, "an item with a vendor is bought, not farmed")
    end
  end
  ok(vendorStop or result.areas[1].buy, "the vendor became a stop or joined a farming stop")
  contains(UI.frame.details:GetText(), "Plan")
  FP.Plan.ClearNeeds()
end)

test("the mode drop-down switches between items, farm lists and the best gold / xp rankings", function()
  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 5)
  local frame = UI.frame
  UI.ShowLists()
  RUN_JOBS()
  eq(UI.state.mode, "lists")
  contains(frame.itemHeader:GetText(), "TODO list")

  local entries = UI.ListEntries("")
  ok(entries[1].newList and entries[2].list, "New list first, then the existing lists")
  UI.PickList(entries[1])
  ok(UI.state.editing and frame.listEditor:IsShown(), "a new list opens in the editor")

  frame.listEditor.name:SetText("Bags")
  frame.listEditor.add:SetText("Wool Cloth")
  frame.listEditor.count:SetText("3")
  UI.EditList(false)
  ok(not UI.state.editing and not frame.listEditor:IsShown(), "the check mark shows the details again")
  eq(FP.Plan.ActiveList().name, "Bags")
  eq(FP.Plan.NeedTarget(2592), 3)
  eq(UI.state.item.name, "Bags")
  eq(#UI.ListEntries("bags"), 2, "search finds the list by name")
  eq(#UI.ListEntries("wool"), 2, "search finds the list by an item in it")

  UI.SelectList(entries[2].id)
  RUN_JOBS()
  ok(UI.state.result and UI.state.result.shopping, "selecting a list plans it")
  UI.EditList(true)
  FP.Lists.Refresh()
  UI.DeleteList(entries[2].id)
  ok(not UI.state.editing, "deleting a list leaves the editor")

  UI.SetMode("gold")
  RUN_JOBS()
  ok(UI.state.result and #UI.state.result.areas >= 1, "gold ranking")
  UI.SelectZone(UI.search.zones[2])
  RUN_JOBS()
  ok(UI.state.result ~= nil, "a zone narrows the ranking")
  UI.SetMode("items")
  eq(UI.state.mode, "items")
  UI.SetMode("lists")

  FP.DB.Get().farmLists, FP.DB.Get().activeList = {}, nil
end)

test("the NPCs mode searches vendors, trainers and quest givers and shows only what matters", function()
  UI.SetMode("npcs")
  local frame = UI.frame
  eq(UI.state.zone.id, 0, "the zone is cleared")
  local matches = FP.Data.SearchNpcs("Mathrengyl", 10)
  ok(#matches >= 1 and matches[1].id == 4217, "a trainer is found by name")

  UI.SelectNpc(matches[1])
  local area = UI.state.result.areas[1]
  ok(area and area.kind == "npc" and area.mapId == 1457, "the NPC is placed on its map")
  contains(frame.details:GetText(), "Trainer")
  ok(not frame.startButton:IsEnabled(), "no farming session for an NPC")
  ok(frame.mobPanel:IsShown() and frame.mobPanel.npcCard.npc.id == 4217, "the NPC gets a model card")
  ok(not frame.mobPanel.cards[1]:IsShown(), "and the drop cards are hidden")

  UI.SetMode("items")
  UI.SetMode("npcs")
  eq(UI.state.item.npc, 4217, "switching back keeps the NPC")
  ok(UI.state.result.areas[1].npc.id == 4217)
  UI.SetMode("items")
end)

test("finishing a stop of the farm list plan plans the next one and navigates", function()
  local savedGetItemCount = _G.GetItemCount
  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 15)
  FP.Plan.AddNeed(2449, 5)
  UI.ShowShoppingList()
  RUN_JOBS()

  ok(#UI.state.result.stops >= 2, "a farming stop and a vendor stop")
  local firstStopArea = UI.state.result.areas[1]
  UI.SelectArea(1)
  UI.StartNavigation()
  ok(FP.Follow.Active(), "following the plan")

  local completedIds = {}
  for _, item in ipairs(firstStopArea.stopItems) do completedIds[item.id] = true end
  _G.GetItemCount = function(id) return completedIds[id] and 99 or 0 end
  FP.Follow.Check()
  RUN_JOBS()
  ok(FP.Follow.Active(), "the next stop is being followed")

  local nextArea = UI.state.result.areas[1]
  ok(not completedIds[nextArea.stopItems[1].id], "the next stop is for items still missing")
  eq(UI.state.navigating.area, nextArea)

  _G.GetItemCount = function() return 99 end
  FP.Follow.Check()
  RUN_JOBS()
  ok(not FP.Follow.Active(), "nothing left: the plan ends")

  _G.GetItemCount = savedGetItemCount
  FP.Plan.ClearNeeds()
end)

test("the session history deletes a session with its trash button", function()
  local savedSessions = FP.DB.Get().sessions
  FP.DB.Get().sessions = { { itemName = "A", secs = 60, at = 1 }, { itemName = "B", secs = 60, at = 2 } }
  FP.History.Toggle()
  ok(FP.History.IsShown(), "history opens")

  local historyFrame = _G.FarmPlannerHistoryFrame
  eq(#FP.DB.Get().sessions, 2)
  historyFrame.rows[1].delete:GetScript("OnClick")(historyFrame.rows[1].delete)
  eq(#FP.DB.Get().sessions, 1)
  eq(FP.DB.Get().sessions[1].itemName, "A", "the newest row (B) was the one removed")
  ok(not historyFrame.rows[2]:IsShown(), "the list shrinks")

  FP.History.Toggle()
  FP.DB.Get().sessions = savedSessions
end)


test("Shift-clicked recipe link creates a TODO list with its reagents", function()
  local savedRecipes = FP.RecipeData
  FP.RecipeData = { [9003] = "111|Alchemy|Test Potion|1|10|2|9001:2,9002:1" }
  FP.Plan.ClearNeeds()

  local list = FP.Plan.FromLink("|cffffffff|Hspell:111|h[Test Potion]|h|r")
  ok(list ~= nil, "FromLink creates a list for a recipe spell link")
  eq(list.name, "Test Potion", "list is named after the recipe")
  eq(FP.Plan.NeedTarget(9001), 2, "reagent 9001 added")
  eq(FP.Plan.NeedTarget(9002), 1, "reagent 9002 added")

  FP.RecipeData = savedRecipes
  FP.DB.Get().farmLists, FP.DB.Get().activeList = {}, nil
end)

test("Shift-clicked quest link creates a TODO list and tracks objectives in session", function()
  local savedCQuestLog = _G.C_QuestLog
  _G.C_QuestLog = {
    GetQuestObjectives = function(questId)
      if questId == 999 then
        return {
          { text = "Young Wolf slain: 2/8", type = "monster", numFulfilled = 2, numRequired = 8, finished = false },
          { text = "Silk Cloth: 0/4", type = "item", numFulfilled = 0, numRequired = 4, finished = false },
        }
      end
      return {}
    end,
  }

  local list = FP.Plan.FromLink("|cffffff00|Hquest:999:12|h[Wolf Trouble]|h|r")
  ok(list ~= nil, "FromLink creates a list for a quest link")
  eq(list.name, "Wolf Trouble", "list is named after the quest")
  eq(#list.objectives, 1, "monster objective stored on list")
  eq(list.objectives[1].cur, 2)
  eq(list.objectives[1].req, 8)
  eq(FP.Plan.NeedTarget(4306) ~= nil, true, "item objective added as farm need")

  _G.C_QuestLog = savedCQuestLog
  FP.DB.Get().farmLists, FP.DB.Get().activeList = {}, nil
end)

test("idle preview overlay and always-on dim zone map backdrop are initialized", function()
  ok(UI.frame.previewIdleBg ~= nil, "idle world map frame exists")
  ok(UI.frame.previewIdleText ~= nil, "idle helper text exists")
  eq(FP.RouteView.Settings().backdrop, true, "dim zone map backdrop is always enabled")
end)

local _, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
