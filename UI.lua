-- Guild Craft Book - window: Search / Orders / Settings / Help / About tabs.
local ADDON, ns = ...
local ROWS, ROW_H = 13, 22
local frame, search, rows, results, offset, status = nil, nil, {}, {}, 0, nil
local panels, tabs = {}, {}

local DOT = {
  a = "|TInterface\\COMMON\\Indicator-Green:14|t",
  b = "|TInterface\\COMMON\\Indicator-Yellow:14|t",
  o = "|TInterface\\COMMON\\Indicator-Gray:14|t",
}
local STATUS_NAME = { a = "Available", b = "Busy", o = "Off" }
local TAG = { [0] = "|cffffd100You|r", [1] = "|cff00ff96Guild|r", [2] = "|cff82c5ffFriend|r", [3] = "|cffaaaaaaPublic|r" }

local function classColor(class)
  local c = class and (RAID_CLASS_COLORS or {})[class]
  return c and c.colorStr or "ffffffff"
end

-- who is this crafter to me, and are they online + available right now?
local function describe(who, e, rank)
  local online
  if rank == 0 then online = true
  elseif rank == 1 then online = ns.guildOnline(who)
  else
    local fr, conn = ns.isFriend(who)
    if fr then rank = 2 online = conn end
    if online == nil then online = e.seen and (time() - e.seen) < 900 end   -- public: heard from in the last 15 min
  end
  local st = online and (e.status or "a") or "o"
  return rank, online, st
end

local function build()
  wipe(results)
  local d = ns.db()
  local q = (search and search:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local byRecipe = {}
  local function add(store, rank)
    for who, e in pairs(store or {}) do
      if (rank == 0 or who ~= ns.myName()) and not ns.isBlocked(who) then
      local r0, online, st = describe(who, e, rank)
      for prof, p in pairs(e.profs or {}) do
        local profHit = q ~= "" and prof:lower():find(q, 1, true)
        for id, item in pairs(p.recipes or {}) do
          local name = ns.recipeName(id)
          if name and (q == "" or profHit or name:lower():find(q, 1, true)) then
            local r = byRecipe[id]
            if not r then
              r = { id = id, name = name, item = item, prof = prof, crafters = {}, best = 9 }
              byRecipe[id] = r
              results[#results + 1] = r
            end
            r.crafters[#r.crafters + 1] = { who = who, class = e.class, online = online, status = st, rank = r0, skill = p.skill, e = e }
            if r0 < r.best then r.best = r0 end
          end
        end
      end
      end
    end
  end
  add({ [ns.myName()] = ns.myEntry() }, 0)
  add(ns.guildData(), 1)
  if d.settings.searchPublic then add(d.public, 3) end
  local order = { a = 0, b = 1, o = 2 }
  for _, r in ipairs(results) do
    table.sort(r.crafters, function(x, y)
      if x.rank ~= y.rank then return x.rank < y.rank end
      if order[x.status] ~= order[y.status] then return order[x.status] < order[y.status] end
      return x.who < y.who
    end)
  end
  table.sort(results, function(a, b)
    if a.prof ~= b.prof then return a.prof < b.prof end
    return a.name < b.name
  end)
end

local function crafterText(r)
  local t = {}
  for i, c in ipairs(r.crafters) do
    if i > 3 then t[#t + 1] = "+" .. (#r.crafters - 3) break end
    local name = c.rank == 0 and "You" or ns.short(c.who)
    local col = c.online and ("|c" .. classColor(c.class)) or "|cff808080"
    t[#t + 1] = DOT[c.status] .. col .. name .. "|r"
  end
  return table.concat(t, "  ")
end

local function whisper(r)
  local target
  for _, c in ipairs(r.crafters) do                       -- best: guild > friend > public, Available first
    if c.rank > 0 and c.online and c.status == "a" then target = c.who break end
  end
  if not target then
    for _, c in ipairs(r.crafters) do if c.rank > 0 and c.online then target = c.who break end end
  end
  if not target then
    print("|cff7fbfffGuild Craft Book:|r nobody else who knows " .. r.name .. " is online right now.")
    return
  end
  local what = ns.itemLink(r.item) or r.name
  -- Opens a whisper with the text filled in. YOU press Enter to send it.
  ChatFrame_OpenChat("/w " .. ns.short(target) .. " Hi! Could you craft " .. what .. " for me? I can bring the mats.")
end

local function draw()
  if not frame or not frame:IsShown() or not panels.search:IsShown() then return end
  local total = #results
  if offset > math.max(0, total - ROWS) then offset = math.max(0, total - ROWS) end
  for i = 1, ROWS do
    local row, r = rows[i], results[i + offset]
    if r then
      row.r = r
      row.icon:SetTexture((r.item and r.item ~= 0 and GetItemIcon and GetItemIcon(r.item)) or "Interface\\Icons\\INV_Misc_QuestionMark")
      row.name:SetText(r.name .. "  |cff909090" .. r.prof .. "|r")
      row.who:SetText(crafterText(r))
      row:Show()
    else
      row.r = nil
      row:Hide()
    end
  end
  local s = ns.db().settings
  status:SetText(string.format("%d recipes   You: %s %s%s   Click = details & order",
    total, DOT[s.status], STATUS_NAME[s.status], s.public and " (public)" or ""))
end

function ns.refreshUI()
  if not frame or not frame:IsShown() then return end
  if panels.search:IsShown() then build() draw() end
  if panels.detail:IsShown() and ns.refreshDetail then
    build()
    local cur = panels.detail.r
    if cur then for _, r in ipairs(results) do if r.id == cur.id then panels.detail.r = r end end end
    ns.refreshDetail()
  end
  if panels.settings:IsShown() and panels.settings.sync then panels.settings.sync() end
  if panels.orders:IsShown() and panels.orders.sync then panels.orders.sync() end
  if panels.help:IsShown() and panels.help.sync then panels.help.sync() end
  if tabs.orders then
    local n = ns.openOrderCount and ns.openOrderCount() or 0
    tabs.orders:SetText(n > 0 and ("Orders (" .. n .. ")") or "Orders")
  end
end

local function showTab(name)
  for k, p in pairs(panels) do p:SetShown(k == name) end
  for k, t in pairs(tabs) do if k == name then t:LockHighlight() else t:UnlockHighlight() end end
  ns.refreshUI()
end

-- ------------------------------------------------------------------ panels
local function makeSearch(p)
  search = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  search:SetSize(280, 22)
  search:SetPoint("TOPLEFT", 10, -4)
  search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function() offset = 0 build() draw() end)
  search:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
  local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", search, "RIGHT", 10, 0)
  hint:SetText("search a recipe or profession")
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, p)
    row:SetSize(500, ROW_H)
    row:SetPoint("TOPLEFT", 4, -32 - (i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(240)
    row.name:SetJustifyH("LEFT")
    row.who = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.who:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.who:SetWidth(240)
    row.who:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self)
      if not self.r then return end
      if IsShiftKeyDown() then
        if ChatEdit_InsertLink then ChatEdit_InsertLink(ns.itemLink(self.r.item) or self.r.name) end
      else
        ns.openDetail(self.r)
      end
    end)
    row:SetScript("OnEnter", function(self)
      if not self.r then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if self.r.item and self.r.item ~= 0 then GameTooltip:SetItemByID(self.r.item) else GameTooltip:SetText(self.r.name) end
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Crafters:", 1, 0.82, 0)
      for _, c in ipairs(self.r.crafters) do
        GameTooltip:AddLine(DOT[c.status] .. " " .. TAG[c.rank] .. "  " .. (c.rank == 0 and "You" or ns.short(c.who)) ..
          "  |cffaaaaaa" .. STATUS_NAME[c.status] .. ", skill " .. (c.skill or "?") .. "|r", 1, 1, 1)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
  end
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta) offset = math.max(0, offset - delta * 3) draw() end)
end

local function checkbox(p, y, label, tip, get, set)
  local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
  cb:SetPoint("TOPLEFT", 10, y)
  local t = cb.Text or cb.text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not (cb.Text or cb.text) then t:SetPoint("LEFT", cb, "RIGHT", 2, 0) end
  t:SetText(label)
  local sub = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  sub:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 30, 4)
  sub:SetWidth(440)
  sub:SetJustifyH("LEFT")
  sub:SetText(tip)
  cb:SetScript("OnClick", function(self) set(self:GetChecked()) end)
  cb.sync = function() cb:SetChecked(get()) end
  return cb
end

local function makeSettings(p)
  local s = ns.db().settings
  local cbs = {}
  cbs[1] = checkbox(p, -6, "List me as a crafter for hire (realm-wide)",
    "Off by default. When on, players outside your guild who use Guild Craft Book can find your recipes and whisper you.",
    function() return ns.db().settings.public end, function(v) ns.setPublic(v) end)
  cbs[2] = checkbox(p, -62, "Show public crafters in my search",
    "Adds opted-in crafters from your realm below your guildmates and friends.",
    function() return ns.db().settings.searchPublic end,
    function(v) ns.db().settings.searchPublic = v and true or false if v then ns.joinPublic() end end)
  local lbl = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  lbl:SetPoint("TOPLEFT", 14, -126)
  lbl:SetText("My status (shown next to my name):")
  local x = 14
  local btns = {}
  for _, st in ipairs({ "a", "b", "o" }) do
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    b:SetSize(110, 22)
    b:SetPoint("TOPLEFT", x, -146)
    b:SetText(DOT[st] .. " " .. STATUS_NAME[st])
    b:SetScript("OnClick", function() ns.setStatus(st) p.sync() end)
    btns[st] = b
    x = x + 116
  end
  local mm = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  mm:SetSize(170, 22)
  mm:SetPoint("TOPLEFT", 14, -190)
  mm:SetText("Show/hide minimap button")
  mm:SetScript("OnClick", function() SlashCmdList.GUILDCRAFTBOOK("minimap") end)
  -- prices
  local pl = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  pl:SetPoint("TOPLEFT", 14, -226)
  pl:SetText("My prices (for meetups; mail orders are always free, tips optional):")
  local function box(x, y, w, label)
    local l = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", x, y) l:SetText(label)
    local b = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    b:SetSize(w, 20) b:SetPoint("LEFT", l, "RIGHT", 8, 0) b:SetAutoFocus(false)
    b:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    b:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    return b
  end
  local defBox = box(14, -250, 50, "Default fee (g, empty = ask):")
  local discBox = box(250, -250, 34, "Guildmate discount %:")
  local save = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  save:SetSize(60, 22) save:SetPoint("TOPLEFT", 430, -246) save:SetText("Save")
  save:SetScript("OnClick", function()
    defBox:ClearFocus() discBox:ClearFocus()
    ns.setFeeDefaults(ns.parseGold(defBox:GetText()), tonumber(discBox:GetText()) or 0)
    print("|cff7fbfffGuild Craft Book:|r prices saved and shared.")
  end)
  local help = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("TOPLEFT", 14, -280)
  help:SetWidth(470)
  help:SetJustifyH("LEFT")
  help:SetText("Open each of your profession windows once so your recipes are shared.\n" ..
    "Guildmates always see your recipes. Your guild is listed first in every search, then friends, then public crafters.\n" ..
    "Set a fee for one recipe: click it in Search and use 'My fee' at the bottom.")
  p.sync = function()
    for _, cb in ipairs(cbs) do cb.sync() end
    local st = ns.db().settings
    if not defBox:HasFocus() then defBox:SetText(st.defaultFee and tostring(st.defaultFee / 10000) or "") end
    if not discBox:HasFocus() then discBox:SetText(tostring(st.guildDiscount or 0)) end
    local cur = ns.db().settings.status
    for st, b in pairs(btns) do if st == cur then b:LockHighlight() else b:UnlockHighlight() end end
  end
end

local function makeAbout(p)
  local t = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t:SetPoint("TOPLEFT", 14, -10)
  t:SetWidth(470)
  t:SetJustifyH("LEFT")
  t:SetText("|cffffd100Guild Craft Book|r " .. ns.VERSION .. "\n\nMade by |cff00ff96" .. ns.MADE_BY .. "|r for WoW: Forever.\n\n" ..
    "Bug reports, ideas and help: our community Discord. Everyone is welcome - guild members and non-members alike.")
  local box = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  box:SetSize(240, 22)
  box:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 6, -12)
  box:SetAutoFocus(false)
  box:SetText(ns.DISCORD)
  box:SetScript("OnTextChanged", function(self) self:SetText(ns.DISCORD) self:HighlightText() end)
  box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", box, "RIGHT", 10, 0)
  hint:SetText("click, then Ctrl+C to copy")
end

-- ------------------------------------------------------------------ detail: materials, crafters, order buttons
local OKI, BADI = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t", "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t"
local function makeDetail(p)
  local back = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  back:SetSize(60, 20) back:SetPoint("TOPLEFT", 4, -2) back:SetText("< Back")
  back:SetScript("OnClick", function() showTab("search") end)
  p.icon = p:CreateTexture(nil, "ARTWORK") p.icon:SetSize(28, 28) p.icon:SetPoint("TOPLEFT", 74, 0)
  p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  p.title:SetPoint("LEFT", p.icon, "RIGHT", 8, 0) p.title:SetWidth(300) p.title:SetJustifyH("LEFT")
  local ql = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight") ql:SetPoint("TOPRIGHT", -60, -6) ql:SetText("How many:")
  p.qty = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  p.qty:SetSize(36, 20) p.qty:SetPoint("LEFT", ql, "RIGHT", 8, 0) p.qty:SetAutoFocus(false) p.qty:SetNumeric(true) p.qty:SetText("1")
  p.qty:SetScript("OnTextChanged", function() if ns.refreshDetail then ns.refreshDetail() end end)
  p.qty:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
  p.mats = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.mats:SetPoint("TOPLEFT", 8, -40) p.mats:SetWidth(240) p.mats:SetJustifyH("LEFT") p.mats:SetJustifyV("TOP")
  local ch = p:CreateFontString(nil, "OVERLAY", "GameFontNormal") ch:SetPoint("TOPLEFT", 262, -40) ch:SetText("Crafters (click to pick):")
  p.crows = {}
  for i = 1, 7 do
    local b = CreateFrame("Button", nil, p)
    b:SetSize(240, 20) b:SetPoint("TOPLEFT", 258, -40 - i * 21)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.sel = b:CreateTexture(nil, "BACKGROUND") b.sel:SetAllPoints() b.sel:SetColorTexture(1, 0.82, 0, 0.18)
    b.t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") b.t:SetPoint("LEFT", 4, 0) b.t:SetWidth(234) b.t:SetJustifyH("LEFT")
    b:SetScript("OnClick", function(self) p.pick = self.c and self.c.who ns.refreshDetail() end)
    b:SetScript("OnEnter", function(self)
      if not self.c then return end
      local up, down, reasons = ns.trustOf(self.c.who)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(ns.short(self.c.who))
      GameTooltip:AddLine(TAG[self.c.rank] .. "  " .. STATUS_NAME[self.c.status] .. ", skill " .. (self.c.skill or "?"), 1, 1, 1)
      GameTooltip:AddLine("Ratings: " .. up .. " good, " .. down .. " bad", 1, 1, 1)
      for r, n in pairs(reasons) do GameTooltip:AddLine("  reported: " .. r .. " x" .. n, 1, 0.3, 0.3) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.crows[i] = b
  end
  local function btn(label, x, w)
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    b:SetSize(w, 24) b:SetPoint("BOTTOMLEFT", x, 4) b:SetText(label)
    return b
  end
  p.meet = btn("Online Meetup", 4, 130)
  p.mail = btn("Offline Mail", 140, 120)
  local tl = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") tl:SetPoint("BOTTOMLEFT", 268, 10) tl:SetText("Mail tip (g):")
  p.tip = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  p.tip:SetSize(34, 20) p.tip:SetPoint("LEFT", tl, "RIGHT", 6, 0) p.tip:SetAutoFocus(false) p.tip:SetNumeric(true) p.tip:SetText("0")
  p.tip:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
  p.report = btn("Rate / Report", 400, 100)
  -- my own fee for this recipe (only shown when you know it)
  p.feeL = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.feeL:SetPoint("BOTTOMLEFT", 8, 62) p.feeL:SetText("My meetup fee for this (g, empty = default):")
  p.fee = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  p.fee:SetSize(50, 20) p.fee:SetPoint("LEFT", p.feeL, "RIGHT", 8, 0) p.fee:SetAutoFocus(false)
  p.fee:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
  p.feeSave = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  p.feeSave:SetSize(56, 20) p.feeSave:SetPoint("LEFT", p.fee, "RIGHT", 6, 0) p.feeSave:SetText("Save")
  p.feeSave:SetScript("OnClick", function()
    p.fee:ClearFocus()
    ns.setPrice(p.r.id, ns.parseGold(p.fee:GetText()))
    print("|cff7fbfffGuild Craft Book:|r fee for " .. p.r.name .. ": " .. ns.money(ns.feeFor(ns.myEntry(), p.r.id, false)))
  end)
  p.hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  p.hint:SetPoint("BOTTOMLEFT", 6, 32) p.hint:SetWidth(490) p.hint:SetJustifyH("LEFT")
  local function q() return math.max(1, tonumber(p.qty:GetText()) or 1) end
  p.meet:SetScript("OnClick", function() local r = p.r ns.meetup(p.pick, r.id, r.item, q(), p.pickFee) end)
  p.mail:SetScript("OnClick", function() local r = p.r ns.prepareMail(p.pick, r.id, r.item, q(), tonumber(p.tip:GetText()) or 0) end)
  p.report:SetScript("OnClick", function()
    local o = ns.openOrderWith(p.pick)
    if not o then
      for _, x in pairs(ns.db().orders or {}) do if ns.short(x.partner) == ns.short(p.pick or "") then o = x end end
    end
    if o then ns.promptRate(o) else print("|cff7fbfffGuild Craft Book:|r you can only rate someone you've placed or taken an order with.") end
  end)
end

function ns.refreshDetail()
  local p = panels.detail
  if not frame or not p or not p:IsShown() or not p.r then return end
  local r = p.r
  local qty = math.max(1, tonumber(p.qty:GetText()) or 1)
  p.icon:SetTexture((r.item and r.item ~= 0 and GetItemIcon and GetItemIcon(r.item)) or "Interface\\Icons\\INV_Misc_QuestionMark")
  p.title:SetText(r.name .. "  |cff909090" .. r.prof .. "|r")
  -- materials vs. your bags
  local reag = ns.reagentsFor(r.id)
  local firstOnline
  for _, c in ipairs(r.crafters) do if c.rank > 0 and c.online then firstOnline = c.who break end end
  if reag then
    local lines = { "|cffffd100Materials for " .. qty .. "x (your bags):|r" }
    for item, n in pairs(reag) do
      local have, need = ns.have(item), n * qty
      lines[#lines + 1] = (have >= need and OKI or BADI) .. " " .. (GetItemInfo(item) or ("item " .. item)) .. "  " .. have .. "/" .. need
      if not GetItemInfo(item) and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
    end
    local can = ns.craftable(reag) or 0
    lines[#lines + 1] = " "
    lines[#lines + 1] = can > 0 and ("|cff40ff40You have mats for " .. can .. ".|r") or "|cffff6060You don't have all the mats yet.|r"
    p.mats:SetText(table.concat(lines, "\n"))
  else
    if firstOnline then ns.askReagents(r.id, firstOnline) end
    p.mats:SetText(firstOnline and "Asking " .. ns.short(firstOnline) .. " for the materials list..."
      or "Materials list unknown until someone who knows this recipe is online.")
  end
  -- crafters
  if p.pick then
    local still = false
    for _, c in ipairs(r.crafters) do if c.who == p.pick then still = true end end
    if not still then p.pick = nil end
  end
  if not p.pick then
    for _, c in ipairs(r.crafters) do if c.rank > 0 and c.online and c.status == "a" then p.pick = c.who break end end
    if not p.pick then for _, c in ipairs(r.crafters) do if c.rank > 0 then p.pick = c.who break end end end
  end
  local pickC
  for i, b in ipairs(p.crows) do
    local c = r.crafters[i]
    b.c = c
    if c then
      if c.rank > 0 then ns.askTrust(c.who) end
      local fee = ns.feeFor(c.e, r.id, c.rank == 1)
      b.t:SetText(DOT[c.status] .. " " .. (c.rank == 0 and "You" or ns.short(c.who)) .. "  " .. TAG[c.rank] ..
        "  |cffffd100" .. ns.money(fee) .. "|r" .. (c.rank > 0 and ("  " .. ns.trustText(c.who)) or ""))
      if c.who == p.pick then p.pickFee = fee end
      b.sel:SetShown(c.who == p.pick)
      if c.who == p.pick then pickC = c end
      b:Show()
    else b:Hide() end
  end
  local iKnow = false
  for _, c in ipairs(r.crafters) do if c.rank == 0 then iKnow = true end end
  p.feeL:SetShown(iKnow) p.fee:SetShown(iKnow) p.feeSave:SetShown(iKnow)
  if iKnow and not p.fee:HasFocus() then
    local mine = (ns.db().settings.prices or {})[r.id]
    p.fee:SetText(mine and tostring(mine / 10000) or "")
  end
  if not pickC then p.pickFee = nil end
  local online = pickC and pickC.online and pickC.rank > 0
  p.meet:SetEnabled(online and true or false)
  p.mail:SetEnabled(pickC and pickC.rank > 0 and ns.mailOpen or false)
  p.report:SetEnabled(pickC and pickC.rank > 0 and ns.hadOrderWith(pickC.who) or false)
  if not pickC or pickC.rank == 0 then
    p.hint:SetText("You know this recipe yourself." .. (#r.crafters > 1 and " Pick someone else to order from them." or ""))
  elseif online then
    p.hint:SetText("Online Meetup whispers " .. ns.short(pickC.who) .. " your order (fee: " .. ns.money(p.pickFee) .. "). Trade them the mats; pay in the trade where they hand you the item.")
  else
    p.hint:SetText(ns.short(pickC.who) .. " is offline. Mail orders are free (tip optional): at a mailbox click Offline Mail - mats are attached, you click Send." ..
      (ns.mailOpen and "" or " |cffff8080(open a mailbox first)|r"))
  end
end

function ns.openDetail(r)
  panels.detail.r = r
  panels.detail.pick = nil
  panels.detail.qty:SetText("1")
  showTab("detail")
end

-- ------------------------------------------------------------------ Orders tab
local OROWS = 9
local function makeOrders(p)
  local head = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  head:SetPoint("TOPLEFT", 8, -4) head:SetWidth(520) head:SetJustifyH("LEFT")
  p.rows, p.offset = {}, 0
  for i = 1, OROWS do
    local row = CreateFrame("Frame", nil, p)
    row:SetSize(540, 30)
    row:SetPoint("TOPLEFT", 4, -22 - (i - 1) * 32)
    row.bg = row:CreateTexture(nil, "BACKGROUND") row.bg:SetAllPoints() row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
    row.t = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.t:SetPoint("LEFT", 4, 0) row.t:SetWidth(300) row.t:SetJustifyH("LEFT")
    row.b = {}
    for j = 1, 3 do
      local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
      b:SetSize(74, 20) b:SetPoint("RIGHT", -4 - (3 - j) * 77, 0)
      b:SetScript("OnClick", function(self) if self.fn then self.fn() end end)
      row.b[j] = b
    end
    p.rows[i] = row
  end
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, d) p.offset = math.max(0, p.offset - d) p.sync() end)
  local function set(b, label, fn, enabled)
    b:SetText(label) b.fn = fn b:SetEnabled(enabled ~= false) b:Show()
  end
  p.sync = function()
    local list = ns.orderList()
    head:SetText(#list == 0 and "No orders yet. Orders you place or receive (meetup or mail) show up here." or
      ("Mailbox: " .. (ns.mailOpen and "|cff40ff40open|r" or "|cffff8080closed|r (mail buttons need an open mailbox)") ..
       "    Scroll for more. Every send and trade is still your click."))
    if p.offset > math.max(0, #list - OROWS) then p.offset = math.max(0, #list - OROWS) end
    for i, row in ipairs(p.rows) do
      local o = list[i + p.offset]
      for _, b in ipairs(row.b) do b:Hide() b.fn = nil end
      if o then
        local who = "|cffffd100" .. ns.short(o.partner) .. "|r"
        local st = ns.STATUS_TEXT[o.status] or o.status
        local how = o.how == "mail" and "mail" or "meetup"
        row.t:SetText((o.role == "crafter" and ("Craft for " .. who) or ("Ordered from " .. who)) ..
          "  " .. o.qty .. "x " .. ns.orderName(o) .. "\n|cffaaaaaa" .. how .. " - " .. st .. " - " .. date("%b %d", o.t) .. "|r")
        local b1, b2, b3 = row.b[1], row.b[2], row.b[3]
        local finished = o.status == "done" or o.status == "declined" or o.status == "sent"
        if o.role == "crafter" and o.how == "mail" and o.status == "open" then
          set(b1, "Take mats", function() ns.takeMats(o) end, ns.orderMailHere(o))
          set(b2, "Return", function() ns.returnMail(o) end, ns.orderMailHere(o))
        elseif o.role == "crafter" and o.how == "mail" and o.status == "mats" then
          set(b1, "Send back", function() ns.prepareSendBack(o) end, ns.mailOpen)
          set(b2, "Whisper", function() ChatFrame_OpenChat("/w " .. ns.short(o.partner) .. " ") end)
        elseif not finished then
          set(b1, "Whisper", function() ChatFrame_OpenChat("/w " .. ns.short(o.partner) .. " ") end)
          set(b2, "Done", function() ns.setOrderStatus(o, "done") end)
        elseif not o.rated then
          set(b1, "Rate", function() ns.promptRate(o) end)
        end
        set(b3, "Remove", function() ns.hideOrder(o) end)
        row:Show()
      else
        row:Hide()
      end
    end
  end
end

-- ------------------------------------------------------------------ Help tab: tickets
local GITHUB = "github.com/ElonMarsTrading/GuildCraftBook/issues"
local KINDS = { "Bug", "Idea", "Player report", "Question" }
local function copyBox(parent, w, text)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(w, 22) box:SetAutoFocus(false)
  box.value = text
  box:SetText(text)
  box:SetScript("OnTextChanged", function(self, user) if user then self:SetText(self.value) self:HighlightText() end end)
  box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end
local function makeHelp(p)
  p.kind = "Bug"
  local l = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  l:SetPoint("TOPLEFT", 10, -4) l:SetText("Send a ticket:")
  local kb, x = {}, 110
  for _, k in ipairs(KINDS) do
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    b:SetSize(k == "Player report" and 100 or 72, 20) b:SetPoint("TOPLEFT", x, -2) b:SetText(k)
    b:SetScript("OnClick", function() p.kind = k p.sync() end)
    kb[k] = b
    x = x + (k == "Player report" and 104 or 76)
  end
  local bg = CreateFrame("Frame", nil, p, "BackdropTemplate")
  bg:SetPoint("TOPLEFT", 10, -28) bg:SetSize(520, 70)
  bg:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  bg:SetBackdropColor(0, 0, 0, 0.6)
  local eb = CreateFrame("EditBox", nil, bg)
  eb:SetMultiLine(true) eb:SetMaxLetters(400) eb:SetFontObject(ChatFontNormal)
  eb:SetPoint("TOPLEFT", 8, -6) eb:SetPoint("BOTTOMRIGHT", -8, 6) eb:SetAutoFocus(false)
  eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
  bg:EnableMouse(true) bg:SetScript("OnMouseDown", function() eb:SetFocus() end)
  local ph = bg:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ph:SetPoint("TOPLEFT", 10, -8) ph:SetText("What happened, or what would you like? For a player report: name, what they did, when.")
  eb:SetScript("OnTextChanged", function(s) ph:SetShown(s:GetText() == "") end)
  local send = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  send:SetSize(170, 22) send:SetPoint("TOPLEFT", 10, -104) send:SetText("Send to guild officers")
  send:SetScript("OnClick", function() ns.submitTicket(p.kind, eb:GetText()) eb:SetText("") eb:ClearFocus() p.sync() end)
  local mk = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  mk:SetSize(170, 22) mk:SetPoint("LEFT", send, "RIGHT", 8, 0) mk:SetText("Make copy text")
  local out = copyBox(p, 340, "")
  out:SetPoint("TOPLEFT", 16, -134)
  local oh = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  oh:SetPoint("LEFT", out, "RIGHT", 8, 0) oh:SetText("click, Ctrl+C, paste it in Discord")
  mk:SetScript("OnClick", function()
    out.value = ns.ticketText(p.kind, (eb:GetText():gsub("[\r\n]+", " ")))
    out:SetText(out.value) out:SetFocus() out:HighlightText()
  end)
  local info = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  info:SetPoint("TOPLEFT", 14, -164) info:SetWidth(510) info:SetJustifyH("LEFT")
  info:SetText("Guild tickets reach your guild's officers who use the add-on (re-sent each login until one receives it).\n" ..
    "Not in a guild, or a bug for the add-on makers? Post the copy text in our Discord or on GitHub:")
  local d = copyBox(p, 190, ns.DISCORD) d:SetPoint("TOPLEFT", 18, -196)
  local g = copyBox(p, 300, GITHUB) g:SetPoint("LEFT", d, "RIGHT", 12, 0)
  -- my tickets + officer inbox
  p.list = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.list:SetPoint("TOPLEFT", 14, -226) p.list:SetWidth(510) p.list:SetJustifyH("LEFT") p.list:SetJustifyV("TOP")
  p.clear = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  p.clear:SetSize(120, 20) p.clear:SetPoint("BOTTOMRIGHT", -8, 0) p.clear:SetText("Clear tickets")
  p.clear:SetScript("OnClick", function() wipe(ns.db().tickets or {}) p.sync() end)
  p.sync = function()
    for k, b in pairs(kb) do if k == p.kind then b:LockHighlight() else b:UnlockHighlight() end end
    local lines = {}
    local mine = {}
    for _, tk in pairs(ns.db().myTickets or {}) do mine[#mine + 1] = tk end
    table.sort(mine, function(a, b) return a.t > b.t end)
    for i = 1, math.min(2, #mine) do
      local tk = mine[i]
      lines[#lines + 1] = "|cffaaaaaaMy " .. tk.kind .. " (" .. date("%b %d", tk.t) .. "):|r " .. tk.text:sub(1, 60) ..
        (tk.ack and ("  |cff40ff40received by " .. tk.ack .. "|r") or "  |cffffd100waiting for an officer|r")
    end
    local inbox = {}
    for _, tk in pairs(ns.db().tickets or {}) do inbox[#inbox + 1] = tk end
    table.sort(inbox, function(a, b) return a.t > b.t end)
    p.clear:SetShown(#inbox > 0)
    if ns.isOfficer() then
      lines[#lines + 1] = "|cffffd100Officer inbox (" .. #inbox .. "):|r"
      for i = 1, math.min(5, #inbox) do
        local tk = inbox[i]
        lines[#lines + 1] = date("%b %d", tk.t) .. "  |cff00ff96" .. ns.short(tk.from) .. "|r  [" .. (tk.kind or "?") .. "] " .. tk.text:sub(1, 90)
      end
    end
    p.list:SetText(table.concat(lines, "\n"))
  end
end

local function makeFrame()
  frame = CreateFrame("Frame", "GuildCraftBookFrame", UIParent, "BackdropTemplate")
  frame:SetSize(600, 440)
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
  tinsert(UISpecialFrames, "GuildCraftBookFrame")

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 20, -16)
  title:SetText("Guild Craft Book")
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  local x = -36
  for _, def in ipairs({ { "about", "About" }, { "help", "Help" }, { "settings", "Settings" }, { "orders", "Orders" }, { "search", "Search" } }) do
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize(def[1] == "orders" and 84 or 72, 22)
    b:SetPoint("TOPRIGHT", x, -14)
    b:SetText(def[2])
    b:SetScript("OnClick", function() showTab(def[1]) end)
    tabs[def[1]] = b
    x = x - (def[1] == "orders" and 88 or 76)
  end
  for _, name in ipairs({ "search", "orders", "settings", "help", "about", "detail" }) do
    local p = CreateFrame("Frame", nil, frame)
    p:SetPoint("TOPLEFT", 14, -44)
    p:SetPoint("BOTTOMRIGHT", -14, 34)
    panels[name] = p
  end
  makeSearch(panels.search)
  makeSettings(panels.settings)
  makeAbout(panels.about)
  makeOrders(panels.orders)
  makeHelp(panels.help)
  makeDetail(panels.detail)

  status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  status:SetPoint("BOTTOMLEFT", 20, 16)
  frame:SetScript("OnShow", function()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
    showTab("search")
  end)
  frame:Hide()
end

function ns.toggle()
  if not frame then makeFrame() end
  frame:SetShown(not frame:IsShown())
end

-- ------------------------------------------------------------------ minimap button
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
    local st = ns.db().settings.status
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Guild Craft Book")
    GameTooltip:AddLine("Click: find who can craft what", 1, 1, 1)
    GameTooltip:AddLine("Your status: " .. DOT[st] .. " " .. STATUS_NAME[st], 1, 1, 1)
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
  msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local s = ns.db().settings
  if msg == "minimap" then
    s.minimap.hidden = not s.minimap.hidden
    if ns.minimapButton then ns.minimapButton:SetShown(not s.minimap.hidden) end
    print("|cff7fbfffGuild Craft Book:|r minimap button " .. (s.minimap.hidden and "hidden" or "shown") .. ".")
  elseif msg == "sync" then
    ns.hello()
    print("|cff7fbfffGuild Craft Book:|r asked for updates.")
  elseif msg == "available" or msg == "busy" or msg == "off" then
    ns.setStatus(msg:sub(1, 1))
    print("|cff7fbfffGuild Craft Book:|r status: " .. DOT[msg:sub(1, 1)] .. " " .. STATUS_NAME[msg:sub(1, 1)])
  elseif msg == "orders" or msg == "help" then
    if not frame then makeFrame() end
    frame:Show()
    showTab(msg)
  elseif msg:match("^unblock ") then
    ns.unblock(msg:sub(9))
  elseif msg ~= "" then
    if not frame then makeFrame() end
    frame:Show()
    search:SetText(msg)
  else
    ns.toggle()
  end
end
