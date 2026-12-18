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

test("with the Skinning kind picked, only skinning areas are shown", function()
  local skin
  for i, c in ipairs(FP.Data.CATEGORIES) do if c.key == "skin" then skin = i end end
  UI.state.catIdx = skin
  UI.SelectZone({ id = 2482, name = "Zone" })
  UI.SelectItem({ id = 8170, name = "Rugged Leather" })
  local r = UI.state.result
  ok(#r.areas > 0, "skinning areas found")
  for _, a in ipairs(r.areas) do eq(a.kind, "gather") end
  ok(FP.Mobs.Eligible(r.areas[1]), "a skinning area shows mob cards")
  ok(UI.frame.mobPanel.cards[1].npc.id > 0, "the card has a creature id to load its model")
  contains(UI.frame.mobPanel.cards[1].rate:GetText(), "skinning")
  UI.state.catIdx = 1
end)

test("picking a zone and an item shows areas, details and a summary", function()
  UI.SelectZone(zoneRecord("Arathi Highlands"))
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
  contains(UI.frame.areaButtons[1].travel:GetText(), "Travel:")
  ok(not UI.frame.details:GetText():find("Fastest way there", 1, true), "the estimate is on the card, not in the details")
  ok(not UI.frame.stopNav:IsShown())
  UI.StartNavigation()
  local text = UI.frame.details:GetText()
  contains(text, "Navigating")
  contains(text, "Suggested way there")
  contains(text, "not walkable paths")
  ok(UI.frame.stopNav:IsShown(), "the red cross is shown")
  UI.StopNavigation()
  ok(not UI.frame.stopNav:IsShown())
  contains(UI.frame.areaButtons[1].travel:GetText(), "Travel:")
  eq(FP.Session.State(), nil, "the pending session was cancelled with it")
  -- with Shortest Path Forever guiding, no built-in steps
  _G.ShortestPathForever = { API = { version = 2, minor = 18, Navigate = function() return true end, Cancel = function() return true end } }
  UI.RenderDetails()
  ok(not UI.frame.areaButtons[1].travel:GetText():find("Travel:", 1, true))
  UI.StartNavigation()
  contains(UI.frame.details:GetText(), "Shortest Path Forever is guiding you")
  -- arriving ends the navigation view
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
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  local panel = UI.frame.mobPanel
  ok(panel:IsShown(), "the mob cards are shown for a drop area")
  ok(panel.cards[1].npc ~= nil, "the first card has a mob")
  ok(not UI.frame.details:GetText():find("Suggestion", 1, true), "the suggestion text is gone")
  UI.StartNavigation()
  ok(not panel:IsShown(), "no cards while navigating")
  UI.StopNavigation()
  local res = Planner.DiscoverXP(30, nil, {}, nil)
  local seenOther
  for _, a in ipairs(res.areas) do
    local band = Planner.AreaBand(a, 30)
    if band ~= "green" then seenOther = true elseif seenOther then ok(false, "a green area after a non-green one") end
  end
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
  contains(CHAT[#CHAT], "Farm list goal reached: Silk Cloth (20/20)")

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

  local before = #FP.Plan.Lists()
  _G.GetTradeSkillInfo = function() return "Bolt of Silk" end
  ts._fpNewListBtn:Click()
  eq(#FP.Plan.Lists(), before + 1, "New list button creates a list")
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
  local res = UI.state.result
  local bought
  for _, s in ipairs(res.stops) do
    if s.vendor then bought = s end
    for _, it in ipairs(s.items) do ok(it.id ~= 2449 or s.vendor, "an item with a vendor is bought, not farmed") end
  end
  ok(bought or res.areas[1].buy, "the vendor became a stop or joined a farming stop")
  contains(UI.frame.details:GetText(), "Plan")
  FP.Plan.ClearNeeds()
end)

test("the mode drop-down switches between items, farm lists and the best gold / xp rankings", function()
  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 5)
  local f = UI.frame
  UI.ShowLists()
  RUN_JOBS()
  eq(UI.state.mode, "lists")
  contains(f.itemHeader:GetText(), "Farm list")

  local entries = UI.ListEntries("")
  ok(entries[1].newList and entries[2].list, "New list first, then the existing lists")
  UI.PickList(entries[1])
  ok(UI.state.editing and f.listEditor:IsShown(), "a new list opens in the editor")
  f.listEditor.name:SetText("Bags")
  f.listEditor.add:SetText("Wool Cloth")
  f.listEditor.count:SetText("3")
  UI.EditList(false)
  ok(not UI.state.editing and not f.listEditor:IsShown(), "the check mark shows the details again")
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
  local f = UI.frame
  eq(UI.state.zone.id, 0, "the zone is cleared")
  local found = FP.Data.SearchNpcs("Mathrengyl", 10)
  ok(#found >= 1 and found[1].id == 4217, "a trainer is found by name")
  UI.SelectNpc(found[1])
  local a = UI.state.result.areas[1]
  ok(a and a.kind == "npc" and a.mapId == 1457, "the NPC is placed on its map")
  contains(f.details:GetText(), "Trainer")
  ok(not f.startButton:IsEnabled(), "no farming session for an NPC")
  ok(f.mobPanel:IsShown() and f.mobPanel.npcCard.npc.id == 4217, "the NPC gets a model card")
  ok(not f.mobPanel.cards[1]:IsShown(), "and the drop cards are hidden")
  UI.SetMode("items")
  UI.SetMode("npcs")
  eq(UI.state.item.npc, 4217, "switching back keeps the NPC")
  ok(UI.state.result.areas[1].npc.id == 4217)
  UI.SetMode("items")
end)

test("finishing a stop of the farm list plan plans the next one and navigates", function()
  local savedCount = _G.GetItemCount
  FP.Plan.ClearNeeds()
  FP.Plan.AddNeed(4306, 15)
  FP.Plan.AddNeed(2449, 5)
  UI.ShowShoppingList()
  RUN_JOBS()
  local stops = UI.state.result.stops
  ok(#stops >= 2, "a farming stop and a vendor stop")
  local first = UI.state.result.areas[1]
  UI.SelectArea(1)
  UI.StartNavigation()
  ok(FP.Follow.Active(), "following the plan")

  local done = {}
  for _, it in ipairs(first.stopItems) do done[it.id] = true end
  _G.GetItemCount = function(id) return done[id] and 99 or 0 end
  FP.Follow.Check()
  RUN_JOBS()
  ok(FP.Follow.Active(), "the next stop is being followed")
  local nextArea = UI.state.result.areas[1]
  ok(not done[nextArea.stopItems[1].id], "the next stop is for items still missing")
  eq(UI.state.navigating.area, nextArea)

  _G.GetItemCount = function() return 99 end
  FP.Follow.Check()
  RUN_JOBS()
  ok(not FP.Follow.Active(), "nothing left: the plan ends")
  _G.GetItemCount = savedCount
  FP.Plan.ClearNeeds()
end)

test("the session history deletes a session with its trash button", function()
  local saved = FP.DB.Get().sessions
  FP.DB.Get().sessions = { { itemName = "A", secs = 60, at = 1 }, { itemName = "B", secs = 60, at = 2 } }
  FP.History.Toggle()
  local rows = FP.History.IsShown() and true
  ok(rows, "history opens")
  local frame = _G.FarmPlannerHistoryFrame
  eq(#FP.DB.Get().sessions, 2)
  frame.rows[1].delete:GetScript("OnClick")(frame.rows[1].delete)
  eq(#FP.DB.Get().sessions, 1)
  eq(FP.DB.Get().sessions[1].itemName, "A", "the newest row (B) was the one removed")
  ok(not frame.rows[2]:IsShown(), "the list shrinks")
  FP.History.Toggle()
  FP.DB.Get().sessions = saved
end)

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end