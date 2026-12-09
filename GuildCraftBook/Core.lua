-- Guild Craft Book - core: scan your own recipes, share them with guildmates over the hidden guild
-- add-on channel, and keep everyone's recipes (also of offline members you have seen before).
-- No libraries. Only talks on the GUILD / WHISPER add-on channels, never in chat.

local ADDON, ns = ...
local PREFIX = "GCBOOK1"          -- add-on message prefix (max 16 chars)
local VERSION = "@project-version@"
if VERSION:find("@", 1, true) then VERSION = "0.1.0-dev" end
ns.VERSION = VERSION

local function now() return time() end
local function short(name) return name and (Ambiguate and Ambiguate(name, "none") or name:match("^[^-]+")) or "?" end
ns.short = short

-- ------------------------------------------------------------------ saved data
-- GuildCraftBookDB = { guilds = { [guildName] = { [fullCharName] = { class=, updated=, hash=, profs = {
--                     [profName] = { skill=, max=, recipes = { [recipeID] = productItemID or 0 } } } } } },
--                     settings = { minimap = { angle = 200 } } }
local function db()
  GuildCraftBookDB = GuildCraftBookDB or {}
  GuildCraftBookDB.guilds = GuildCraftBookDB.guilds or {}
  GuildCraftBookDB.settings = GuildCraftBookDB.settings or { minimap = { angle = 200 } }
  return GuildCraftBookDB
end
ns.db = db

local function guildName()
  local g = IsInGuild() and GetGuildInfo("player")
  return g
end

function ns.guildData()
  local g = guildName()
  if not g then return nil end
  local d = db()
  d.guilds[g] = d.guilds[g] or {}
  return d.guilds[g]
end

local function myName()
  local n, r = UnitFullName("player")
  r = r or (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName():gsub("%s", "")
  return (r and r ~= "") and (n .. "-" .. r) or n
end
ns.myName = myName

-- stable hash of one character's recipe data (so clients only re-sync when something changed)
local function hashOf(entry)
  local parts = {}
  for prof, p in pairs(entry.profs or {}) do
    local ids = {}
    for id in pairs(p.recipes or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    parts[#parts + 1] = prof .. ":" .. (p.skill or 0) .. ":" .. table.concat(ids, ",")
  end
  table.sort(parts)
  local s, h = table.concat(parts, "|"), 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

-- ------------------------------------------------------------------ scanning your own professions
local function try(f, ...) if not f then return nil end local ok, a, b, c = pcall(f, ...) if ok then return a, b, c end end

local function scanOpenProfession()
  local prof, skill, max
  local recipes = {}
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local info = try(C_TradeSkillUI.GetBaseProfessionInfo) or try(C_TradeSkillUI.GetChildProfessionInfo)
    if info then prof, skill, max = info.professionName or info.parentProfessionName, info.skillLevel, info.maxSkillLevel end
    for _, id in ipairs(try(C_TradeSkillUI.GetAllRecipeIDs) or {}) do
      local r = try(C_TradeSkillUI.GetRecipeInfo, id)
      if r and r.learned then
        local out = 0
        local sch = C_TradeSkillUI.GetRecipeSchematic and try(C_TradeSkillUI.GetRecipeSchematic, id, false)
        if sch and sch.outputItemID then out = sch.outputItemID
        elseif C_TradeSkillUI.GetRecipeItemLink then
          local l = try(C_TradeSkillUI.GetRecipeItemLink, id)
          out = l and tonumber(l:match("item:(%d+)")) or 0
        end
        recipes[id] = out
      end
    end
  end
  if not next(recipes) and GetNumTradeSkills then          -- older trade skill API
    local name, rank, maxRank = try(GetTradeSkillLine)
    prof, skill, max = prof or name, skill or rank, max or maxRank
    for i = 1, (try(GetNumTradeSkills) or 0) do
      local n, kind = try(GetTradeSkillInfo, i)
      if n and kind ~= "header" then
        local rl = GetTradeSkillRecipeLink and try(GetTradeSkillRecipeLink, i)
        local id = rl and tonumber(rl:match("enchant:(%d+)") or rl:match("spell:(%d+)"))
        local il = GetTradeSkillItemLink and try(GetTradeSkillItemLink, i)
        if id then recipes[id] = il and tonumber(il:match("item:(%d+)")) or 0 end
      end
    end
  end
  if not prof or prof == "" or prof == "UNKNOWN" or not next(recipes) then return end
  if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillLinked and try(C_TradeSkillUI.IsTradeSkillLinked) then return end  -- someone else's link
  if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillGuild and try(C_TradeSkillUI.IsTradeSkillGuild) then return end
  local gd = ns.guildData()
  if not gd then return end
  local me = myName()
  local entry = gd[me] or { profs = {} }
  entry.class = select(2, UnitClass("player"))
  entry.profs = entry.profs or {}
  entry.profs[prof] = { skill = skill or 0, max = max or 0, recipes = recipes }
  entry.updated = now()
  local old = entry.hash
  entry.hash = hashOf(entry)
  gd[me] = entry
  if old ~= entry.hash then
    ns.broadcastHello()
    if ns.refreshUI then ns.refreshUI() end
  end
end

-- ------------------------------------------------------------------ sending (throttled queue)
local queue, sending = {}, false
local function pump()
  local m = table.remove(queue, 1)
  if not m then sending = false return end
  if C_ChatInfo and C_ChatInfo.SendAddonMessage then
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, m[1], m[2], m[3])
  elseif SendAddonMessage then
    pcall(SendAddonMessage, PREFIX, m[1], m[2], m[3])
  end
  C_Timer.After(0.25, pump)
end
local function send(msg, channel, target)
  if not IsInGuild() then return end
  queue[#queue + 1] = { msg, channel or "GUILD", target }
  if not sending then sending = true C_Timer.After(0.05, pump) end
end

function ns.broadcastHello()
  local gd = ns.guildData()
  local me = gd and gd[myName()]
  send("H|" .. VERSION .. "|" .. ((me and me.hash) or "-"))
end

local pendingData = false
local function sendMyData()
  pendingData = false
  local gd = ns.guildData()
  local me = gd and gd[myName()]
  if not me then return end
  send("B|" .. (me.class or "") .. "|" .. me.hash)
  for prof, p in pairs(me.profs or {}) do
    send(string.format("P|%s|%d|%d", prof, p.skill or 0, p.max or 0))
    local chunk = {}
    local len = 0
    for id, item in pairs(p.recipes or {}) do
      local piece = id .. ":" .. (item or 0)
      if len + #piece + 1 > 220 then
        send("R|" .. prof .. "|" .. table.concat(chunk, ","))
        chunk, len = {}, 0
      end
      chunk[#chunk + 1] = piece
      len = len + #piece + 1
    end
    if #chunk > 0 then send("R|" .. prof .. "|" .. table.concat(chunk, ",")) end
  end
  send("E|" .. me.hash)
end
local function scheduleData()
  if pendingData then return end
  pendingData = true
  C_Timer.After(3 + math.random() * 3, sendMyData)   -- small random delay so many requests become one broadcast
end

-- ------------------------------------------------------------------ receiving
local incoming = {}   -- [sender] = entry being built
local function onMessage(prefix, text, channel, sender)
  if prefix ~= PREFIX or not text then return end
  if sender == myName() or short(sender) == UnitName("player") then return end
  local gd = ns.guildData()
  if not gd then return end
  local kind, a, b, c = strsplit("|", text, 4)
  if kind == "H" then                       -- hello: version + hash of their data
    local known = gd[sender]
    if b ~= "-" and (not known or known.hash ~= b) then send("Q", "WHISPER", sender) end
    ns.lastSeen = ns.lastSeen or {}
    ns.lastSeen[sender] = now()
    if a and a > VERSION and not ns.toldNewer then
      ns.toldNewer = true
      print("|cff7fbfffGuild Craft Book:|r a newer version (" .. a .. ") is out - update when you can.")
    end
  elseif kind == "A" then                   -- someone just logged in and wants to know who has what
    ns.broadcastHello()
  elseif kind == "Q" then                   -- someone wants my data
    scheduleData()
  elseif kind == "B" then
    incoming[sender] = { class = a, hash = b, profs = {} }
  elseif kind == "P" and incoming[sender] then
    incoming[sender].profs[a] = { skill = tonumber(b) or 0, max = tonumber(c) or 0, recipes = {} }
  elseif kind == "R" and incoming[sender] and incoming[sender].profs[a] then
    local rec = incoming[sender].profs[a].recipes
    for id, item in (b or ""):gmatch("(%d+):(%d+)") do rec[tonumber(id)] = tonumber(item) end
  elseif kind == "E" and incoming[sender] then
    local e = incoming[sender]
    incoming[sender] = nil
    e.updated = now()
    gd[sender] = e
    if ns.refreshUI then ns.refreshUI() end
  end
end

-- ------------------------------------------------------------------ events
local f = CreateFrame("Frame")
local scanTimer
f:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    db()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    elseif RegisterAddonMessagePrefix then RegisterAddonMessagePrefix(PREFIX) end
    C_Timer.After(8, function()
      if IsInGuild() then
        local gd = ns.guildData()
        local me = gd and gd[myName()]
        if me and not me.hash then me.hash = hashOf(me) end
        ns.broadcastHello()
        send("A")
      end
    end)
    if ns.initUI then ns.initUI() end
  elseif event == "CHAT_MSG_ADDON" then
    onMessage(...)
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    if scanTimer then scanTimer:Cancel() end
    scanTimer = C_Timer.NewTimer(1, scanOpenProfession)
  elseif event == "GUILD_ROSTER_UPDATE" then
    if ns.refreshUI then ns.refreshUI(true) end
  end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_ADDON", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE",
                     "TRADE_SKILL_DATA_SOURCE_CHANGED", "GUILD_ROSTER_UPDATE" }) do
  pcall(f.RegisterEvent, f, e)
end

-- online guild members (full names) for colouring and whisper targets
function ns.onlineSet()
  local set = {}
  if not IsInGuild() then return set end
  local n = GetNumGuildMembers() or 0
  for i = 1, n do
    local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
    if name and online then set[name] = true; set[short(name)] = true end
  end
  return set
end

-- names for recipes / items (resolved locally, so messages only carry ids)
function ns.recipeName(id)
  local n = (C_Spell and C_Spell.GetSpellName and try(C_Spell.GetSpellName, id)) or (GetSpellInfo and try(GetSpellInfo, id))
  return n
end
function ns.itemLink(itemID)
  if not itemID or itemID == 0 then return nil end
  local _, link = GetItemInfo(itemID)
  if not link and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  return link
end
