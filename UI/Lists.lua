local _, FP = ...

-- Farm list editor panel overlaid on the details area while editing (pencil/checkmark button).
local Lists = {}
FP.Lists = Lists

local Layout, Widgets = FP.Layout, FP.Widgets
local editorPanel
local editedListId, selectedItemId, pendingItem
local confirmDelete = false

local function grey(text)
  return "|cff9d9d9d" .. text .. "|r"
end

local function printChat(message)
  if FP.UI and FP.UI.Chat then FP.UI.Chat(message) end
end

local function renderItemRow(row, data)
  local need = data.need
  local _, quality, icon = FP.Data.GetItemInfo(need.id)
  row.icon:SetTexture(icon or 134400)
  row.text:SetText(string.format("%s  %d/%d%s", need.name, need.owned, need.target, need.remaining == 0 and "  |cff40ff40done|r" or ""))
  row.text:SetTextColor(FP.Data.ItemColor(quality or need.quality))
end

local function createHintedEditBox(parent, x, y, width, placeholder)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width - 10, 20)
  box:SetPoint("TOPLEFT", x + 6, y)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")
  local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText(placeholder)
  box:SetScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

local function getTrimmedText(box)
  return (box:GetText() or ""):match("^%s*(.-)%s*$")
end

function Lists.Refresh()
  if not editorPanel then return end
  local list = editedListId and FP.Plan.GetList(editedListId)
  if not list then return end

  local entries = {}
  for _, need in ipairs(FP.Plan.Needs(false, list)) do
    entries[#entries + 1] = { id = need.id, need = need }
  end

  local stillExists = false
  for _, entry in ipairs(entries) do
    if entry.id == selectedItemId then stillExists = true break end
  end
  if not stillExists then selectedItemId = nil end

  editorPanel.items.selected = selectedItemId
  editorPanel.items:SetData(entries)
  editorPanel.itemsTitle:SetText(string.format("Items %s", grey(string.format("(%d)", #entries))))
  editorPanel.empty:SetShown(#entries == 0)
  editorPanel.fav:SetText(list.fav and "Unfavourite" or "Favourite")
  editorPanel.delete:SetText(confirmDelete and "Sure? Click again" or "Delete list")
  editorPanel.removeItem:SetEnabled(selectedItemId ~= nil)
end

function Lists.Open(listId)
  if not editorPanel then return end
  editedListId, selectedItemId, confirmDelete = listId, nil, false
  local list = FP.Plan.GetList(listId)
  editorPanel.name:SetText(list and list.name or "")
  editorPanel.add:SetText("")
  editorPanel.count:SetText("1")
  pendingItem = nil
  editorPanel.drop:Hide()
  Lists.Refresh()
  if list and FP.Plan.ListSize(list) == 0 and editorPanel.add then
    editorPanel.add:SetFocus()
  end
end

local function addItemFromInputs()
  local qty = tonumber(editorPanel.count:GetText()) or 1
  if qty < 1 then qty = 1 end

  local item = pendingItem
  if not item then
    local text = getTrimmedText(editorPanel.add)
    if text == "" then return false end
    item = FP.Plan.FindItem(text)
    if not item then
      printChat("no item matches \"" .. text .. "\".")
      return false
    end
  end

  FP.Plan.SetActive(editedListId)
  FP.Plan.AddNeed(item.id, qty)
  pendingItem = nil
  editorPanel.add:SetText("")
  editorPanel.count:SetText("1")
  editorPanel.drop:Hide()
  Lists.Refresh()
  return true
end

function Lists.RefreshMatches(text)
  if not editorPanel then return end
  if text == "" then
    editorPanel.drop:Hide()
    return
  end

  local matches = {}
  for _, item in ipairs(FP.Data.GetAllItems()) do
    if Widgets.Matches(item.name, text) then
      matches[#matches + 1] = item
    end
  end
  editorPanel.matches:SetData(matches)
  editorPanel.dropEmpty:SetShown(#matches == 0)
  editorPanel.drop:Show()
end

function Lists.Pick(item)
  pendingItem = item
  editorPanel.add:SetText(item.name)
  editorPanel.drop:Hide()
  editorPanel.add:ClearFocus()
  editorPanel.count:SetFocus()
  editorPanel.count:HighlightText()
end

local function renameCurrentList()
  local list = editedListId and FP.Plan.GetList(editedListId)
  local newName = getTrimmedText(editorPanel.name)
  if list and newName ~= "" and newName ~= list.name then
    FP.Plan.RenameList(editedListId, newName)
  end
  if list then editorPanel.name:SetText(list.name) end
end

function Lists.Commit()
  if not (editorPanel and editedListId and FP.Plan.GetList(editedListId)) then return end
  renameCurrentList()
  addItemFromInputs()
  editorPanel.drop:Hide()
end

function Lists.Build(parentFrame)
  local panel = CreateFrame("Frame", nil, parentFrame)
  editorPanel = panel
  panel:SetSize(Layout.DETAILS_W, Layout.DETAILS_H)
  panel:SetPoint("TOPLEFT", Layout.RIGHT, Layout.DETAILS_Y)
  panel:Hide()
  parentFrame.listEditor = panel

  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("Editing TODO list")

  panel.name = createHintedEditBox(panel, 0, -22, Layout.DETAILS_W, "List name")
  panel.name:SetScript("OnEnterPressed", function(self)
    renameCurrentList()
    self:ClearFocus()
  end)

  panel.fav = Widgets.Button(panel, "Favourite", 0, -50, 96, 22, function()
    FP.Plan.ToggleListFavorite(editedListId)
    Lists.Refresh()
  end, "Favourite lists are shown first when you search for a list.")

  panel.delete = Widgets.Button(panel, "Delete list", 102, -50, 120, 22, function()
    if not confirmDelete then
      confirmDelete = true
      Lists.Refresh()
      return
    end
    confirmDelete = false
    local listId = editedListId
    editedListId = nil
    FP.UI.DeleteList(listId)
  end, "Delete this list. Click twice.")

  panel.itemsTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  panel.itemsTitle:SetPoint("TOPLEFT", 0, -84)

  panel.items = Widgets.List(panel, 0, -100, Layout.DETAILS_W, 208, true, function(data)
    selectedItemId = data.id
    Lists.Refresh()
  end)
  panel.items.render = renderItemRow

  panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  panel.empty:SetPoint("TOP", panel.items.scroll, "TOP", 0, -20)
  panel.empty:SetText("This list is empty.")

  panel.removeItem = Widgets.Button(panel, "Remove item", 0, -314, 110, 22, function()
    if selectedItemId then
      FP.Plan.SetActive(editedListId)
      FP.Plan.RemoveNeed(selectedItemId)
    end
    Lists.Refresh()
  end, "Take the selected item off the list.")

  panel.add = Widgets.SearchBox(panel, 0, -346, 190, function(text)
    pendingItem = nil
    Lists.RefreshMatches(text)
  end)
  panel.add:HookScript("OnEditFocusLost", function()
    FP.Compat.After(0.3, function()
      if panel.drop and not panel.drop:IsMouseOver() and not panel.add:HasFocus() then
        panel.drop:Hide()
      end
    end)
  end)
  panel.add:HookScript("OnEscapePressed", function() panel.drop:Hide() end)
  panel.add:SetScript("OnEnterPressed", function(self)
    if panel.drop:IsShown() and panel.matches.data[1] then
      Lists.Pick(panel.matches.data[1])
    else
      addItemFromInputs()
    end
    self:ClearFocus()
  end)

  panel.count = createHintedEditBox(panel, 192, -346, 50, "Qty")
  panel.count:SetNumeric(true)
  panel.count:SetMaxLetters(5)
  panel.count:SetText("1")
  panel.count:SetScript("OnEnterPressed", function() addItemFromInputs() end)
  Widgets.Tip(panel.count, "How many of the item you need.")
  Widgets.Button(panel, "Add", 244, -344, 56, 22, addItemFromInputs, "Add the item with this count to the list. Search for the item first and pick it from the drop-down.")

  panel.drop = Widgets.Popup(panel, Layout.DETAILS_W, 230, 0, -112)
  panel.matches = Widgets.List(panel.drop, 4, -4, Layout.DETAILS_W, 222, true, Lists.Pick)
  panel.matches.render = function(row, data)
    local _, quality, icon = FP.Data.GetItemInfo(data.id)
    row.icon:SetTexture(icon or 134400)
    row.text:SetText(data.name)
    row.text:SetTextColor(FP.Data.ItemColor(quality or data.quality))
  end

  panel.dropEmpty = panel.drop:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  panel.dropEmpty:SetPoint("TOP", 0, -12)
  panel.dropEmpty:SetText("No item matches.")

  local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", 0, -376)
  hint:SetWidth(Layout.DETAILS_W - 8)
  hint:SetJustifyH("LEFT")
  hint:SetText("Search an item, or Shift-click a quest (from the Quest Log, not the Questie Tracker), recipe, or item link. Press the check mark at the top when done.")
end


-- Helper to import a quest, spell/enchant, or item link into the open TODO list editor.
local function importLinkIntoEditor(link)
  if not (editorPanel and editorPanel:IsShown() and type(link) == "string") then return false end
  if link:find("|Hquest:") or link:find("|Hspell:") or link:find("|Henchant:") then
    if FP.Plan and FP.Plan.FromLink then
      local list = FP.Plan.FromLink(link, editedListId)
      if list then
        Lists.Open(list.id)
        if FP.UI and FP.UI.RenderDetails then FP.UI.RenderDetails() end
        printChat("imported " .. link .. " into TODO list.")
        return true
      end
    end
  elseif link:find("|Hitem:") then
    editorPanel.add:SetText(link)
    addItemFromInputs()
    return true
  end
  return false
end

-- 1. Chat links / active edit box inserts
if hooksecurefunc and _G.ChatEdit_InsertLink then
  hooksecurefunc("ChatEdit_InsertLink", importLinkIntoEditor)
end

-- 2. Shift-clicking items/recipes from bags, professions, or loot
if hooksecurefunc and _G.HandleModifiedItemClick then
  hooksecurefunc("HandleModifiedItemClick", function(link)
    if IsShiftKeyDown and IsShiftKeyDown() then
      importLinkIntoEditor(link)
    end
  end)
end

-- 3. Classic Quest Log Shift-click (when no chat edit box is open, WoW does not call ChatEdit_InsertLink)
if hooksecurefunc and _G.QuestLogTitleButton_OnClick then
  hooksecurefunc("QuestLogTitleButton_OnClick", function(self, button)
    if not (editorPanel and editorPanel:IsShown() and IsShiftKeyDown and IsShiftKeyDown()) then return end
    local questIndex = self and (self.GetID and self:GetID() or self.questIndex)
    if not questIndex or not _G.GetQuestLogTitle then return end
    local title, level, _, isHeader, _, _, _, questID = _G.GetQuestLogTitle(questIndex)
    if isHeader or not questID then return end
    local link = string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", questID, level or 0, title or "Quest")
    importLinkIntoEditor(link)
  end)
end

-- 4. Modern Quest Map Log Shift-click
if hooksecurefunc and _G.QuestMapLogTitleButton_OnClick then
  hooksecurefunc("QuestMapLogTitleButton_OnClick", function(self, button)
    if not (editorPanel and editorPanel:IsShown() and IsShiftKeyDown and IsShiftKeyDown()) then return end
    local questID = self and self.questID
    if not questID then return end
    local title = (C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)) or "Quest"
    local link = string.format("|cffffff00|Hquest:%d:0|h[%s]|h|r", questID, title)
    importLinkIntoEditor(link)
  end)
end
