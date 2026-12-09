-- Guild Craft Book - window: search recipes, see who can craft them, click to whisper.
local ADDON, ns = ...
local ROWS, ROW_H = 14, 22
local frame, search, rows, results, offset, status = nil, nil, {}, {}, 0, nil

local CLASS_COLOR = function(class)
  local c = class and (RAID_CLASS_COLORS or {})[class]
  return c and c.colorStr or "ffffffff"
end

-- Build the result list: one line per recipe, with every guildmate who knows it.
local function build()
  wipe(results)
  local gd = ns.guildData() or {}
  local q = (search and search:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local online = ns.onlineSet()
  local byRecipe = {}
  for who, e in pairs(gd) do
    for prof, p in pairs(e.profs or {}) do
      local profHit = q ~= "" and prof:lower():find(q, 1, true)
      for id, item in pairs(p.recipes or {}) do
        local name = ns.recipeName(id)
        if name and (q == "" or profHit or name:lower():find(q, 1, true)) then
          local r = byRecipe[id]
          if not r then
            r = { id = id, name = name, item = item, prof = prof, crafters = {} }
            byRecipe[id] = r
            results[#results + 1] = r
          end
          r.crafters[#r.crafters + 1] = { who = who, class = e.class, online = online[who] or online[ns.short(who)], skill = p.skill }
        end
      end
    end
  end
  table.sort(results, function(a, b) if a.prof ~= b.prof then return a.prof < b.prof end return a.name < b.name end)
  for _, r in ipairs(results) do
    table.sort(r.crafters, function(a, b) if a.online ~= b.online then return a.online and true or false end return a.who < b.who end)
  end
end

local function crafterText(r)
  local t = {}
  for i, c in ipairs(r.crafters) do
    if i > 4 then t[#t + 1] = "+" .. (#r.crafters - 4) break end
    local name = ns.short(c.who)
    t[#t + 1] = c.online and ("|c" .. CLASS_COLOR(c.class) .. name .. "|r") or ("|cff808080" .. name .. "|r")
  end
  return table.concat(t, ", ")
end

local function whisper(r)
  local target
  for _, c in ipairs(r.crafters) do if c.online then target = c.who break end end
  if not target then
    print("|cff7fbfffGuild Craft Book:|r nobody who knows " .. r.name .. " is online right now. Crafters: " .. crafterText(r))
    return
  end
  if target == ns.myName() then print("|cff7fbfffGuild Craft Book:|r that's you!") return end
  local what = ns.itemLink(r.item) or r.name
  -- Opens a whisper with the text filled in. YOU press Enter to send it.
  ChatFrame_OpenChat("/w " .. ns.short(target) .. " Hi! Could you craft " .. what .. " for me? I can bring the mats.")
end

local function draw()
  if not frame or not frame:IsShown() then return end
  local total = #results
  if offset > math.max(0, total - ROWS) then offset = math.max(0, total - ROWS) end
  for i = 1, ROWS do
    local row, r = rows[i], results[i + offset]
    if r then
      row.r = r
      local icon = r.item and r.item ~= 0 and (GetItemIcon and GetItemIcon(r.item)) or "Interface\\Icons\\INV_Misc_QuestionMark"
      row.icon:SetTexture(icon)
      row.name:SetText(r.name .. "  |cff909090" .. r.prof .. "|r")
      row.who:SetText(crafterText(r))
      row:Show()
    else
      row.r = nil
      row:Hide()
    end
  end
  local people = 0
  for _ in pairs(ns.guildData() or {}) do people = people + 1 end
  status:SetText(string.format("%d recipes  •  %d guildmates shared  •  click = whisper, shift-click = link", total, people))
end

function ns.refreshUI(rosterOnly)
  if not frame or not frame:IsShown() then return end
  build()
  draw()
end

local function makeFrame()
  frame = CreateFrame("Frame", "GuildCraftBookFrame", UIParent, "BackdropTemplate")
  frame:SetSize(520, 420)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("DIALOG")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 } })
  tinsert(UISpecialFrames, "GuildCraftBookFrame")   -- Esc closes it

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOP", 0, -14)
  title:SetText("Guild Craft Book")
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  search:SetSize(300, 22)
  search:SetPoint("TOPLEFT", 22, -42)
  search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function() offset = 0 build() draw() end)
  search:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
  local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", search, "RIGHT", 10, 0)
  hint:SetText("search a recipe or profession")

  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(484, ROW_H)
    row:SetPoint("TOPLEFT", 18, -70 - (i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(250)
    row.name:SetJustifyH("LEFT")
    row.who = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.who:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.who:SetWidth(200)
    row.who:SetJustifyH("LEFT")
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", function(self)
      if not self.r then return end
      if IsShiftKeyDown() then
        local link = ns.itemLink(self.r.item) or self.r.name
        if ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
      else
        whisper(self.r)
      end
    end)
    row:SetScript("OnEnter", function(self)
      if not self.r then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if self.r.item and self.r.item ~= 0 then GameTooltip:SetItemByID(self.r.item) else GameTooltip:SetText(self.r.name) end
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Crafters:", 1, 0.82, 0)
      for _, c in ipairs(self.r.crafters) do
        GameTooltip:AddLine((c.online and "|cff20ff20online|r  " or "|cff808080offline|r  ") .. ns.short(c.who) ..
          "  (" .. (c.skill or "?") .. ")", 1, 1, 1)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
  end
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta * 3)
    draw()
  end)

  status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  status:SetPoint("BOTTOMLEFT", 20, 16)
  frame:SetScript("OnShow", function() if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end build() draw() end)
  frame:Hide()
end

function ns.toggle()
  if not frame then makeFrame() end
  if not IsInGuild() then print("|cff7fbfffGuild Craft Book:|r you're not in a guild.") return end
  frame:SetShown(not frame:IsShown())
end

-- minimap button (drag to move around the minimap)
local function makeMinimapButton()
  local s = ns.db().settings.minimap
  local b = CreateFrame("Button", "GuildCraftBookMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 1)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  local function place()
    local a = math.rad(s.angle or 200)
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
  end
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      s.angle = math.deg(math.atan2(cy / sc - my, cx / sc - mx))
      self:ClearAllPoints()
      place()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", ns.toggle)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Guild Craft Book")
    GameTooltip:AddLine("Click: who in your guild can craft what", 1, 1, 1)
    GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  if s.hidden then b:Hide() end
  place()
  ns.minimapButton = b
end

function ns.initUI()
  makeMinimapButton()
end

SLASH_GUILDCRAFTBOOK1 = "/gcb"
SLASH_GUILDCRAFTBOOK2 = "/craftbook"
SlashCmdList.GUILDCRAFTBOOK = function(msg)
  msg = (msg or ""):lower()
  if msg == "minimap" then
    local s = ns.db().settings.minimap
    s.hidden = not s.hidden
    if ns.minimapButton then ns.minimapButton:SetShown(not s.hidden) end
    print("|cff7fbfffGuild Craft Book:|r minimap button " .. (s.hidden and "hidden" or "shown") .. ".")
  elseif msg == "sync" then
    ns.broadcastHello()
    print("|cff7fbfffGuild Craft Book:|r asked guildmates for updates.")
  else
    if msg ~= "" then                      -- /gcb elixir  -> open and search
      if not frame then makeFrame() end
      if not IsInGuild() then return ns.toggle() end
      frame:Show()
      search:SetText(msg)
    else
      ns.toggle()
    end
  end
end
