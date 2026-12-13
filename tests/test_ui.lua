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

test("choosing an item outside the picked zone switches to Anywhere", function()
  UI.SelectZone(zoneRecord("Westfall"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })   -- no silk in Westfall
  eq(UI.state.zone.id, 0)
  RUN_JOBS()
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

test("the Travel and Settings tabs open", function()
  UI.ShowTravel()
  ok(UI.frame.travel:IsShown() and not UI.frame.settings:IsShown())
  UI.ShowSettings()
  ok(UI.frame.settings:IsShown() and not UI.frame.travel:IsShown())
  UI.frame.selectTab("farm")
  ok(not UI.frame.settings:IsShown())
end)

test("the Travel tab opens on the area selected on the Farm tab", function()
  UI.frame.selectTab("farm")
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.ShowTravel()
  local tr = UI.frame.travel
  ok(tr.dest, "a destination is set")
  eq(tr.destSource, "farm")
  contains(tr.dest.name, "Silk Cloth")
  ok(tr.dest.rx and tr.dest.ax, "the farm area is known, so the map can show it")
  eq(tr.mapZone, ZONE["Arathi Highlands"], "the map shows the area's zone")
  UI.frame.selectTab("farm")
end)

test("with nothing selected the Travel tab says so, and still shows the zone's map", function()
  UI.frame.selectTab("farm")
  UI.SelectZone(zoneRecord("Hillsbrad Foothills"))   -- a zone but no item: nothing to navigate to
  UI.ShowTravel()
  local tr = UI.frame.travel
  eq(tr.dest, nil, "the old farm destination is dropped")
  contains(tr.text:GetText(), "Nothing is selected")
  eq(tr.mapZone, ZONE["Hillsbrad Foothills"], "the zone chosen on the Farm tab is shown without a pin")
  UI.frame.selectTab("farm")
end)

test("a place chosen in the Travel tab always becomes the destination and the map follows it", function()
  UI.ShowTravel()
  local tr = UI.frame.travel
  TYPE_INTO(tr.searchBox, "Darnassus")
  tr.matchButtons[1]:Click()
  eq(tr.dest.name, "Darnassus")
  eq(tr.destSource, "search")
  TYPE_INTO(tr.searchBox, "Gadgetzan")
  tr.matchButtons[1]:Click()
  eq(tr.dest.name, "Gadgetzan", "the destination changed")
  eq(tr.mapZone, tr.dest.m, "and the map shows its zone")
  UI.frame.selectTab("farm")
  UI.ShowTravel()
  eq(tr.dest.name, "Gadgetzan", "the player's own choice is kept when the Farm selection did not change")
  UI.frame.selectTab("farm")
end)
test("reopening the window restores the last zone and item", function()
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.frame:Hide()
  UI.frame:Show()
  eq(UI.state.item and UI.state.item.id, 4306)
  ok(not UI.frame.dropdown:IsShown(), "no drop-down on reopen")
end)

test("Navigate starts a journey shown on screen", function()
  FP.Journey.Stop(true)
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.StartJourney()
  ok(FP.Journey.Active(), "a journey is running")
  ok(FarmPlannerJourney and FarmPlannerJourney:IsShown(), "the journey panel is showing")
  contains(FarmPlannerJourney.title:GetText(), "Farm Silk Cloth")
  ok(FarmPlannerJourney.rows[1].text:GetText() ~= "", "the first step is shown")
  ok(UI.frame.travel:IsShown(), "Navigate opens the Travel tab")
  eq(UI.frame.travel.destSource, "farm")
  FP.Journey.Stop(true)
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

test("slash commands run: help, favourites, route, journey", function()
  SlashCmdList.FARMPLANNER("help")
  SlashCmdList.FARMPLANNER("fav 4306")
  ok(FP.Plan.IsFavorite(4306), "item added to favourites")
  SlashCmdList.FARMPLANNER("route Darnassus")
  ok(FP.Journey.Active(), "/farm route starts a journey")
  SlashCmdList.FARMPLANNER("next")
  SlashCmdList.FARMPLANNER("stopjourney")
  eq(FP.Journey.Get(), nil)
end)

test("a destination in the Travel tab starts its journey by itself, and stopping it keeps it stopped", function()
  FP.Journey.Stop(true)
  UI.frame.selectTab("farm")
  UI.frame.travel.stoppedKey = nil
  UI.SelectZone(zoneRecord("Arathi Highlands"))
  UI.SelectItem({ id = 4306, name = "Silk Cloth" })
  UI.ShowTravel()
  ok(FP.Journey.Active(), "the journey started without pressing anything")
  ok(UI.frame.travel.stopBtn:IsShown(), "the stop button shows while it runs")
  UI.StopJourney()
  ok(not FP.Journey.Active(), "stopped")
  UI.ShowTravel()
  ok(not FP.Journey.Active(), "the same place is not started again")
  UI.frame.travel.stoppedKey = nil
  UI.frame.selectTab("farm")
end)
local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end
