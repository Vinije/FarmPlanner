local ADDON, FP = ...

-- The farm list editor. It is a panel that covers the details of the main window while a list is edited (pencil
-- button); the check mark button saves it and shows the plan again. You can rename the list, favourite it, delete it,
-- add items ("20 silk cloth") and remove them.
local Ls = {}
FP.Lists = Ls

local L, W = FP.Layout, FP.Widgets
local panel
local editedId, selectedItem, pending
local confirmDelete = false

local function grey(s) return "|cff9d9d9d" .. s .. "|r" end

local function say(msg) if FP.UI and FP.UI.Chat then FP.UI.Chat(msg) end end

local function itemLabel(row, d)
  local n = d.need
  local _, quality, icon = FP.Data.GetItemInfo(n.id)
  row.icon:SetTexture(icon or 134400)
  row.text:SetText(string.format("%s  %d/%d%s", n.name, n.owned, n.target, n.remaining == 0 and "  |cff40ff40done|r" or ""))
  row.text:SetTextColor(FP.Data.ItemColor(quality or n.quality))
end

local function editBox(parent, x, y, width, hint)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width - 10, 20)
  box:SetPoint("TOPLEFT", x + 6, y)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")
  local h = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  h:SetPoint("LEFT", 2, 0)
  h:SetText(hint)
  box:SetScript("OnTextChanged", function(self) h:SetShown(self:GetText() == "") end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

local function trimmed(box)
  return (box:GetText() or ""):match("^%s*(.-)%s*$")
end

function Ls.Refresh()
  if not panel then return end
  local list = editedId and FP.Plan.GetList(editedId)
  if not list then return end
  local items = {}
  for _, n in ipairs(FP.Plan.Needs(false, list)) do items[#items + 1] = { id = n.id, need = n } end
  local found = false
  for _, it in ipairs(items) do found = found or it.id == selectedItem end
  if not found then selectedItem = nil end
  panel.items.selected = selectedItem
  panel.items:SetData(items)
  panel.itemsTitle:SetText(string.format("Items %s", grey(string.format("(%d)", #items))))
  panel.empty:SetShown(#items == 0)
  panel.fav:SetText(list.fav and "Unfavourite" or "Favourite")
  panel.delete:SetText(confirmDelete and "Sure? Click again" or "Delete list")
  panel.removeItem:SetEnabled(selectedItem ~= nil)
end

-- Starts editing a list: shows its name and items in the panel.
function Ls.Open(id)
  if not panel then return end
  editedId, selectedItem, confirmDelete = id, nil, false
  local list = FP.Plan.GetList(id)
  panel.name:SetText(list and list.name or "")
  panel.add:SetText("")
  panel.count:SetText("1")
  pending = nil
  panel.drop:Hide()
  Ls.Refresh()
end

local function addItem()
  local qty = tonumber(panel.count:GetText()) or 1
  if qty < 1 then qty = 1 end
  local item = pending
  if not item then
    local text = trimmed(panel.add)
    if text == "" then return false end
    item = FP.Plan.FindItem(text)
    if not item then say("no item matches \"" .. text .. "\".") return false end
  end
  FP.Plan.SetActive(editedId)
  FP.Plan.AddNeed(item.id, qty)
  pending = nil
  panel.add:SetText("")
  panel.count:SetText("1")
  panel.drop:Hide()
  Ls.Refresh()
  return true
end

-- Lists the items of every source whose name matches the typed text.
function Ls.RefreshMatches(text)
  if not panel then return end
  if text == "" then panel.drop:Hide() return end
  local out = {}
  for _, it in ipairs(FP.Data.GetAllItems()) do
    if W.Matches(it.name, text) then out[#out + 1] = it end
  end
  panel.matches:SetData(out)
  panel.dropEmpty:SetShown(#out == 0)
  panel.drop:Show()
end

-- Picks a match: its name goes into the search box and the count box takes focus.
function Ls.Pick(item)
  pending = item
  panel.add:SetText(item.name)
  panel.drop:Hide()
  panel.add:ClearFocus()
  panel.count:SetFocus()
  panel.count:HighlightText()
end

local function rename()
  local list = editedId and FP.Plan.GetList(editedId)
  local name = trimmed(panel.name)
  if list and name ~= "" and name ~= list.name then FP.Plan.RenameList(editedId, name) end
  if list then panel.name:SetText(list.name) end
end

-- Saves what is typed in the name and add boxes; called when editing is finished.
function Ls.Commit()
  if not (panel and editedId and FP.Plan.GetList(editedId)) then return end
  rename()
  addItem()
  panel.drop:Hide()
end

-- Builds the editor on the main window f, hidden until a list is edited.
function Ls.Build(f)
  local p = CreateFrame("Frame", nil, f)
  panel = p
  p:SetSize(L.DETAILS_W, L.DETAILS_H)
  p:SetPoint("TOPLEFT", L.RIGHT, L.DETAILS_Y)
  p:Hide()
  f.listEditor = p

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 0, 0)
  title:SetText("Editing farm list")

  p.name = editBox(p, 0, -22, L.DETAILS_W, "List name")
  p.name:SetScript("OnEnterPressed", function(self) rename() self:ClearFocus() end)

  p.fav = W.Button(p, "Favourite", 0, -50, 96, 22, function()
    FP.Plan.ToggleListFavorite(editedId)
    Ls.Refresh()
  end, "Favourite lists are shown first when you search for a list.")
  p.delete = W.Button(p, "Delete list", 102, -50, 120, 22, function()
    if not confirmDelete then
      confirmDelete = true
      Ls.Refresh()
      return
    end
    confirmDelete = false
    local id = editedId
    editedId = nil
    FP.UI.DeleteList(id)
  end, "Delete this list. Click twice.")

  p.itemsTitle = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  p.itemsTitle:SetPoint("TOPLEFT", 0, -84)
  p.items = W.List(p, 0, -100, L.DETAILS_W, 208, true, function(d)
    selectedItem = d.id
    Ls.Refresh()
  end)
  p.items.render = itemLabel
  p.empty = p:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  p.empty:SetPoint("TOP", p.items.scroll, "TOP", 0, -20)
  p.empty:SetText("This list is empty.")

  p.removeItem = W.Button(p, "Remove item", 0, -314, 110, 22, function()
    if selectedItem then
      FP.Plan.SetActive(editedId)
      FP.Plan.RemoveNeed(selectedItem)
    end
    Ls.Refresh()
  end, "Take the selected item off the list.")

  p.add = W.SearchBox(p, 0, -346, 190, function(text)
    pending = nil
    Ls.RefreshMatches(text)
  end)
  p.add:HookScript("OnEditFocusLost", function()
    FP.Compat.After(0.3, function()
      if p.drop and not p.drop:IsMouseOver() and not p.add:HasFocus() then p.drop:Hide() end
    end)
  end)
  p.add:HookScript("OnEscapePressed", function() p.drop:Hide() end)
  p.add:SetScript("OnEnterPressed", function(self)
    if p.drop:IsShown() and p.matches.data[1] then
      Ls.Pick(p.matches.data[1])
    else
      addItem()
    end
    self:ClearFocus()
  end)

  p.count = editBox(p, 192, -346, 50, "Qty")
  p.count:SetNumeric(true)
  p.count:SetMaxLetters(5)
  p.count:SetText("1")
  p.count:SetScript("OnEnterPressed", function() addItem() end)
  W.Tip(p.count, "How many of the item you need.")
  W.Button(p, "Add", 244, -344, 56, 22, addItem, "Add the item with this count to the list. Search for the item first and pick it from the drop-down.")

  -- the matches of the search box, over the item list, from all sources
  p.drop = W.Popup(p, L.DETAILS_W, 230, 0, -112)
  p.matches = W.List(p.drop, 4, -4, L.DETAILS_W, 222, true, Ls.Pick)
  p.matches.render = function(row, d)
    local _, quality, icon = FP.Data.GetItemInfo(d.id)
    row.icon:SetTexture(icon or 134400)
    row.text:SetText(d.name)
    row.text:SetTextColor(FP.Data.ItemColor(quality or d.quality))
  end
  p.dropEmpty = p.drop:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  p.dropEmpty:SetPoint("TOP", 0, -12)
  p.dropEmpty:SetText("No item matches.")

  local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", 0, -376)
  hint:SetWidth(L.DETAILS_W - 8)
  hint:SetJustifyH("LEFT")
  hint:SetText("Search an item from any source, pick it, set the count and press Add. Press the check mark at the top when you are done.")
end
