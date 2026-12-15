R = r"C:\repos\FarmPlanner" + "\\"
p = R + r"Farm\Session.lua"
s = open(p, encoding="utf-8", newline="").read()
crlf = "\r\n" in s
s = s.replace("\r\n", "\n")


def rep(o, n):
    global s
    assert s.count(o) == 1, o[:60]
    s = s.replace(o, n)


# a scrolling text area
rep('''  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.text:SetPoint("TOPLEFT", 10, -28)
  f.text:SetSize(232, 100)
  f.text:SetJustifyH("LEFT")
  f.text:SetJustifyV("TOP")
  f.text:SetSpacing(3)
''', '''  -- the text scrolls: the steps of a long route do not always fit
  f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  f.scroll:SetPoint("TOPLEFT", 10, -28)
  f.scroll:SetPoint("BOTTOMRIGHT", -28, 36)
  f.content = CreateFrame("Frame", nil, f.scroll)
  f.content:SetSize(212, 100)
  f.scroll:SetScrollChild(f.content)
  f.text = f.content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.text:SetPoint("TOPLEFT", 0, 0)
  f.text:SetWidth(212)
  f.text:SetJustifyH("LEFT")
  f.text:SetJustifyV("TOP")
  f.text:SetSpacing(3)
''')

# helper after buildHUD definition start: insert before "function S.RefreshHUD()"
rep('''function S.RefreshHUD()
  if not hud or not hud:IsShown() then return end''', '''-- Sets the text and sizes the window to it: a window that grows with the text up to maxHeight, then scrolls.
local shownText
local function setText(text, width, maxHeight)
  hud:SetWidth(width)
  hud.content:SetWidth(width - 38)
  hud.text:SetWidth(width - 38)
  hud.text:SetText(text)
  local h = hud.text:GetStringHeight()
  h = type(h) == "number" and h or 100
  hud.content:SetHeight(math.max(h + 6, 1))
  hud:SetHeight(math.min(maxHeight, math.max(110, h + 74)))
  if text ~= shownText then
    shownText = text
    hud.scroll:SetVerticalScroll(0)
  end
end

function S.RefreshHUD()
  if not hud or not hud:IsShown() then return end''')

rep('''      hud.title:SetText("Navigating")
      hud.text:SetText(FP.Details.PointNavText(target))
      hud.primary:Hide()
      hud.stop:Show()
      hud.stop:SetText("Stop")
      hud:SetWidth(310)
      hud.text:SetWidth(292)
      local h = hud.text:GetStringHeight()
      hud:SetHeight(type(h) == "number" and math.min(420, math.max(110, h + 74)) or 200)
      return''', '''      hud.title:SetText("Navigating")
      hud.primary:Hide()
      hud.stop:Show()
      hud.stop:SetText("Stop")
      setText(FP.Details.PointNavText(target), 330, 460)
      return''')
rep('''  hud:SetWidth(250)
  hud.text:SetWidth(232)
  hud:SetHeight(168)
  if not s then
    hud.title:SetText("Farming session")
    hud.text:SetText("No active session.\\nPick an area and press Navigate (the session starts when you arrive), or press Start session in the window.")''', '''  if not s then
    hud.title:SetText("Farming session")
    setText("No active session.\\nPick an area and press Navigate (the session starts when you arrive), or press Start session in the window.", 250, 168)''')
rep('''      hud.text:SetText(FP.Details.PointNavText(t))
      hud:SetWidth(310)
      hud.text:SetWidth(292)
      local h = hud.text:GetStringHeight()
      hud:SetHeight(type(h) == "number" and math.min(420, math.max(110, h + 74)) or 200)
    else
      hud.text:SetText("Heading to the farming area.\\nThe timer starts when you arrive.")
    end''', '''      setText(FP.Details.PointNavText(t), 330, 460)
    else
      setText("Heading to the farming area.\\nThe timer starts when you arrive.", 250, 168)
    end''')
rep('''  hud.stop:SetText("Stop")
  hud.text:SetText(table.concat({''', '''  hud.stop:SetText("Stop")
  setText(table.concat({''')
rep('''    string.format("|cff9d9d9dcoin %s + vendor value %s|r", S.FormatMoney(s.money), S.FormatMoney(s.itemValue)),
  }, "\\n"))''', '''    string.format("|cff9d9d9dcoin %s + vendor value %s|r", S.FormatMoney(s.money), S.FormatMoney(s.itemValue)),
  }, "\\n"), 250, 168)''')
open(p, "w", encoding="utf-8", newline="").write(s.replace("\n", "\r\n") if crlf else s)
