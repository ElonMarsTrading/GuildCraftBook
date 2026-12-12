-- Guild Craft Book - core.
-- Scans your own recipes and shares them:
--   * with your guild (GUILD add-on channel) - always
--   * realm-wide on a hidden public add-on channel - only if YOU opt in ("List me as a crafter for hire")
-- Also shares a live status (Available / Busy / Off). Never posts in chat. No libraries.

local ADDON, ns = ...
local PREFIX = "GCBOOK1"                  -- add-on message prefix (max 16 chars)
local PUBLIC_CHANNEL = "GCBookForever"    -- hidden channel used only for add-on messages
local VERSION = "@project-version@"
if VERSION:find("@", 1, true) then VERSION = "0.4.0-dev" end
ns.VERSION = VERSION
ns.DISCORD = "discord.gg/cRPufwzbun"
ns.MADE_BY = "Casual Collective"

local function now() return time() end
local function short(name) return name and (Ambiguate and Ambiguate(name, "none") or name:match("^[^-]+")) or "?" end
ns.short = short
local function try(f, ...) if not f then return nil end local ok, a, b, c = pcall(f, ...) if ok then return a, b, c end end

-- ------------------------------------------------------------------ saved data
-- GuildCraftBookDB = {
--   guilds = { [guild] = { [fullName] = entry } },          -- guildmates (kept while you stay in the guild)
--   public = { [fullName] = entry },                        -- public crafters you have seen (expire after 14 days)
--   me = { [fullName] = entry },                            -- your own characters
--   settings = { public = false, searchPublic = true, status = "a", minimap = { angle = 200 } } }
-- entry = { class=, updated=, seen=, hash=, status=, profs = { [prof] = { skill=, max=, recipes = { [recipeID] = itemID } } } }
local function db()
  GuildCraftBookDB = GuildCraftBookDB or {}
  local d = GuildCraftBookDB
  d.guilds, d.public, d.me = d.guilds or {}, d.public or {}, d.me or {}
  d.settings = d.settings or {}
  local s = d.settings
  if s.public == nil then s.public = false end
  if s.searchPublic == nil then s.searchPublic = true end
  s.status = s.status or "a"
  s.minimap = s.minimap or { angle = 200 }
  return d
end
ns.db = db

local function myName()
  local n, r = UnitFullName("player")
  r = r or (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName() or ""):gsub("%s", "")
  return (r and r ~= "") and (n .. "-" .. r) or n
end
ns.myName = myName

-- ------------------------------------------------------------------ prices (meetup fees; mail orders are always free / tip)
-- settings.prices[recipeID] = copper, settings.defaultFee = copper or nil, settings.guildDiscount = 0..100
local function copyPricesTo(entry)
  local s = db().settings
  entry.prices = {}
  for id, c in pairs(s.prices or {}) do entry.prices[id] = c end
  entry.defFee = s.defaultFee
  entry.gdisc = (s.guildDiscount or 0) > 0 and s.guildDiscount or nil
end
-- fee a crafter charges for a meetup, after their guildmate discount (nil = "ask")
function ns.feeFor(entry, recipeID, buyerIsGuildmate)
  if not entry then return nil end
  local c = (entry.prices or {})[recipeID] or entry.defFee
  if not c then return nil end
  if buyerIsGuildmate and entry.gdisc then c = math.floor(c * (100 - entry.gdisc) / 100) end
  return c
end
function ns.money(c)
  if not c then return "ask" end
  if c == 0 then return "free" end
  local g, s = math.floor(c / 10000), math.floor((c % 10000) / 100)
  return (g > 0 and (g .. "g") or "") .. ((s > 0) and ((g > 0 and " " or "") .. s .. "s") or "")
end
-- "1.5" -> 15000 copper; "" -> nil
function ns.parseGold(txt)
  txt = (txt or ""):gsub(",", "."):gsub("%s", ""):gsub("g$", "")
  if txt == "" then return nil end
  local v = tonumber(txt)
  if not v or v < 0 then return nil end
  return math.floor(v * 10000 + 0.5)
end

function ns.guildData()
  local g = IsInGuild() and GetGuildInfo("player")
  if not g then return nil end
  local d = db()
  d.guilds[g] = d.guilds[g] or {}
  return d.guilds[g]
end

function ns.myEntry() return db().me[myName()] end

-- is this player in my guild right now?
local guildSet = {}
local function rebuildGuildSet()
  wipe(guildSet)
  if not IsInGuild() then return end
  for i = 1, (GetNumGuildMembers() or 0) do
    local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
    if name then guildSet[name] = online and "on" or "off"; guildSet[short(name)] = guildSet[name] end
  end
end
function ns.inGuild(name) return guildSet[name] ~= nil or guildSet[short(name)] ~= nil end
function ns.guildOnline(name) return guildSet[name] == "on" or guildSet[short(name)] == "on" end

function ns.isFriend(name)
  if C_FriendList and C_FriendList.IsFriend then
    local info = C_FriendList.GetFriendInfo and try(C_FriendList.GetFriendInfo, short(name))
    if info then return true, info.connected end
  end
  return false
end

-- stable hash of a character's recipe data
local function hashOf(entry)
  local parts = {}
  for prof, p in pairs(entry.profs or {}) do
    local ids = {}
    for id in pairs(p.recipes or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    parts[#parts + 1] = prof .. ":" .. (p.skill or 0) .. ":" .. table.concat(ids, ",")
  end
  if entry.prices or entry.defFee or entry.gdisc then
    local ids = {}
    for id, c in pairs(entry.prices or {}) do ids[#ids + 1] = id .. "=" .. c end
    table.sort(ids)
    parts[#parts + 1] = "~fee:" .. (entry.defFee or "") .. ":" .. (entry.gdisc or "") .. ":" .. table.concat(ids, ",")
  end
  table.sort(parts)
  local s, h = table.concat(parts, "|"), 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

-- ------------------------------------------------------------------ scanning your own professions
local function scanOpenProfession()
  if C_TradeSkillUI then
    if C_TradeSkillUI.IsTradeSkillLinked and try(C_TradeSkillUI.IsTradeSkillLinked) then return end   -- someone else's link
    if C_TradeSkillUI.IsTradeSkillGuild and try(C_TradeSkillUI.IsTradeSkillGuild) then return end
  end
  local prof, skill, max
  local recipes, reagents = {}, {}
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local info = try(C_TradeSkillUI.GetBaseProfessionInfo) or try(C_TradeSkillUI.GetChildProfessionInfo)
    if info then prof, skill, max = info.professionName or info.parentProfessionName, info.skillLevel, info.maxSkillLevel end
    for _, id in ipairs(try(C_TradeSkillUI.GetAllRecipeIDs) or {}) do
      local r = try(C_TradeSkillUI.GetRecipeInfo, id)
      if r and r.learned then
        local out = 0
        local sch = C_TradeSkillUI.GetRecipeSchematic and try(C_TradeSkillUI.GetRecipeSchematic, id, false)
        if sch and sch.reagentSlotSchematics then
          local rg = {}
          for _, slot in ipairs(sch.reagentSlotSchematics) do
            local r1 = slot.reagents and slot.reagents[1]
            if r1 and r1.itemID and (slot.reagentType == nil or slot.reagentType == 1) then
              rg[r1.itemID] = (rg[r1.itemID] or 0) + (slot.quantityRequired or 1)
            end
          end
          if next(rg) then reagents[id] = rg end
        end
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
        if id then
          recipes[id] = il and tonumber(il:match("item:(%d+)")) or 0
          local rg = {}
          for j = 1, (GetTradeSkillNumReagents and try(GetTradeSkillNumReagents, i) or 0) do
            local _, _, cnt = try(GetTradeSkillReagentInfo, i, j)
            local rl2 = GetTradeSkillReagentItemLink and try(GetTradeSkillReagentItemLink, i, j)
            local rid = rl2 and tonumber(rl2:match("item:(%d+)"))
            if rid then rg[rid] = cnt or 1 end
          end
          if next(rg) then reagents[id] = rg end
        end
      end
    end
  end
  if not prof or prof == "" or prof == "UNKNOWN" or not next(recipes) then return end
  local d = db()
  d.reagents = d.reagents or {}
  for id, rg in pairs(reagents) do d.reagents[id] = rg end
  local me = myName()
  local entry = d.me[me] or { profs = {} }
  entry.class = select(2, UnitClass("player"))
  entry.profs = entry.profs or {}
  entry.profs[prof] = { skill = skill or 0, max = max or 0, recipes = recipes }
  entry.updated = now()
  copyPricesTo(entry)
  local old = entry.hash
  entry.hash = hashOf(entry)
  d.me[me] = entry
  if old ~= entry.hash then
    ns.hello()
    if ns.refreshUI then ns.refreshUI() end
  end
end

-- ------------------------------------------------------------------ public channel
local function publicId()
  local id = GetChannelName and GetChannelName(PUBLIC_CHANNEL)
  return (id and id > 0) and id or nil
end
local function hideFromChat()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local cf = _G["ChatFrame" .. i]
    if cf and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, cf, PUBLIC_CHANNEL) end
  end
end
function ns.joinPublic()
  local s = db().settings
  if not (s.public or s.searchPublic) then return end
  if not publicId() then
    if JoinTemporaryChannel then pcall(JoinTemporaryChannel, PUBLIC_CHANNEL) elseif JoinChannelByName then pcall(JoinChannelByName, PUBLIC_CHANNEL) end
  end
  C_Timer.After(2, hideFromChat)
end
function ns.leavePublic()
  if publicId() and LeaveChannelByName then pcall(LeaveChannelByName, PUBLIC_CHANNEL) end
end

-- ------------------------------------------------------------------ sending (throttled queue)
local queue, sending = {}, false
local function rawSend(msg, channel, target)
  if C_ChatInfo and C_ChatInfo.SendAddonMessage then return pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel, target) end
  if SendAddonMessage then return pcall(SendAddonMessage, PREFIX, msg, channel, target) end
end
local function pump()
  local m = table.remove(queue, 1)
  if not m then sending = false return end
  if m[2] == "CHANNEL" then
    local id = publicId()
    if id then rawSend(m[1], "CHANNEL", id) end
  else
    rawSend(m[1], m[2], m[3])
  end
  C_Timer.After(0.25, pump)
end
local function send(msg, channel, target)
  if channel == "GUILD" and not IsInGuild() then return end
  queue[#queue + 1] = { msg, channel, target }
  if not sending then sending = true C_Timer.After(0.05, pump) end
end
ns.send = send
function ns.publicJoined() return publicId() ~= nil end

-- H|version|hash|status|public(1/0)
function ns.hello(onlyChannel)
  local me = ns.myEntry()
  local s = db().settings
  local msg = "H|" .. VERSION .. "|" .. ((me and me.hash) or "-") .. "|" .. (s.status or "a") .. "|" .. (s.public and "1" or "0")
  if onlyChannel ~= "CHANNEL" then send(msg, "GUILD") end
  if s.public and onlyChannel ~= "GUILD" then send(msg, "CHANNEL") end
end

function ns.setStatus(st)
  db().settings.status = st
  ns.hello()
  if ns.refreshUI then ns.refreshUI() end
end

function ns.setPublic(on)
  db().settings.public = on and true or false
  if on then ns.joinPublic(); C_Timer.After(3, function() ns.hello("CHANNEL") end) end
  if ns.refreshUI then ns.refreshUI() end
end

local function republish()
  local me = ns.myEntry()
  if me then
    copyPricesTo(me)
    me.hash = hashOf(me)
    ns.hello()
  end
  if ns.refreshUI then ns.refreshUI() end
end
function ns.setPrice(recipeID, copper)
  local s = db().settings
  s.prices = s.prices or {}
  s.prices[recipeID] = copper
  republish()
end
function ns.setFeeDefaults(defCopper, discount)
  local s = db().settings
  s.defaultFee = defCopper
  s.guildDiscount = math.max(0, math.min(100, math.floor(discount or 0)))
  republish()
end

-- send my recipe data to the guild (one broadcast for many requests) or to one public player by whisper
local function sendData(channel, target)
  local me = ns.myEntry()
  if not me then return end
  send("B|" .. (me.class or "") .. "|" .. me.hash, channel, target)
  for prof, p in pairs(me.profs or {}) do
    send(string.format("P|%s|%d|%d", prof, p.skill or 0, p.max or 0), channel, target)
    local chunk, len = {}, 0
    for id, item in pairs(p.recipes or {}) do
      local piece = id .. ":" .. (item or 0)
      if len + #piece + 1 > 220 then
        send("R|" .. prof .. "|" .. table.concat(chunk, ","), channel, target)
        chunk, len = {}, 0
      end
      chunk[#chunk + 1] = piece
      len = len + #piece + 1
    end
    if #chunk > 0 then send("R|" .. prof .. "|" .. table.concat(chunk, ","), channel, target) end
  end
  local chunk, len = {}, 0
  local function flushF()
    send("F|" .. (me.defFee or "") .. "|" .. (me.gdisc or "") .. "|" .. table.concat(chunk, ","), channel, target)
    chunk, len = {}, 0
  end
  for id, c in pairs(me.prices or {}) do
    local piece = id .. ":" .. c
    if len + #piece + 1 > 200 then flushF() end
    chunk[#chunk + 1] = piece
    len = len + #piece + 1
  end
  if #chunk > 0 or me.defFee or me.gdisc then flushF() end
  send("E|" .. me.hash, channel, target)
end
local guildDataPending = false
local function scheduleGuildData()
  if guildDataPending then return end
  guildDataPending = true
  C_Timer.After(3 + math.random() * 3, function() guildDataPending = false sendData("GUILD") end)
end
local whisperSent = {}   -- don't re-send to the same public player more than once every 10 min
local function sendDataTo(target)
  if whisperSent[target] and now() - whisperSent[target] < 600 then return end
  whisperSent[target] = now()
  C_Timer.After(1 + math.random() * 2, function() sendData("WHISPER", target) end)
end

-- ------------------------------------------------------------------ receiving
local incoming = {}   -- [sender] = entry being built
local function storeFor(sender, fromPublic)
  if ns.inGuild(sender) then return ns.guildData() end
  if fromPublic then return db().public end
  return nil
end

local function onMessage(prefix, text, channel, sender)
  if prefix ~= PREFIX or not text or not sender then return end
  if sender == myName() or short(sender) == UnitName("player") then return end
  local fromPublic = channel ~= "GUILD"
  local kind, a, b, c = strsplit("|", text, 4)
  if kind == "H" then
    local hash, rest = b, c or ""
    local status, pub = strsplit("|", rest)
    local store = storeFor(sender, pub == "1") or (channel == "GUILD" and ns.guildData())
    if not store then return end
    local known = store[sender]
    if known then known.status, known.seen = status or known.status, now() end
    if hash and hash ~= "-" and (not known or known.hash ~= hash) then send("Q", "WHISPER", sender) end
    if a and a ~= VERSION and a > VERSION and not a:find("dev") and not ns.toldNewer then
      ns.toldNewer = true
      print("|cff7fbfffGuild Craft Book:|r version " .. a .. " is out - update when you can.")
    end
    if ns.refreshUI then ns.refreshUI() end
  elseif kind == "A" then                   -- someone logged in: say hello on the same channel
    if channel == "GUILD" then ns.hello("GUILD")
    elseif db().settings.public then C_Timer.After(math.random() * 8, function() ns.hello("CHANNEL") end) end
  elseif kind == "Q" then                   -- someone wants my data
    if ns.inGuild(sender) then scheduleGuildData()
    elseif db().settings.public then sendDataTo(sender) end
  elseif kind == "B" then
    incoming[sender] = { class = a, hash = b, profs = {}, public = fromPublic }
  elseif kind == "P" and incoming[sender] then
    incoming[sender].profs[a] = { skill = tonumber(b) or 0, max = tonumber(c) or 0, recipes = {} }
  elseif kind == "R" and incoming[sender] and incoming[sender].profs[a] then
    local rec = incoming[sender].profs[a].recipes
    for id, item in (b or ""):gmatch("(%d+):(%d+)") do rec[tonumber(id)] = tonumber(item) end
  elseif kind == "F" and incoming[sender] then
    local e = incoming[sender]
    e.defFee, e.gdisc = tonumber(a), tonumber(b)
    e.prices = e.prices or {}
    for id, cp in (c or ""):gmatch("(%d+):(%d+)") do e.prices[tonumber(id)] = tonumber(cp) end
  elseif kind == "E" and incoming[sender] then
    local e = incoming[sender]
    incoming[sender] = nil
    local store = storeFor(sender, true)
    if not store then return end
    local old = store[sender]
    e.status, e.seen, e.updated = old and old.status or "a", now(), now()
    store[sender] = e
    if ns.refreshUI then ns.refreshUI() end
  elseif ns.onExtra then
    ns.onExtra(kind, text, channel, sender)
  end
end

-- forget public crafters not seen for 14 days
local function prunePublic()
  local p = db().public
  for name, e in pairs(p) do
    if not e.seen or now() - e.seen > 14 * 86400 then p[name] = nil end
  end
end

-- ------------------------------------------------------------------ events
local f = CreateFrame("Frame")
local scanTimer
f:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    db()
    prunePublic()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    elseif RegisterAddonMessagePrefix then RegisterAddonMessagePrefix(PREFIX) end
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
    C_Timer.After(6, ns.joinPublic)
    C_Timer.After(10, function()
      local me = ns.myEntry()
      if me and not me.hash then me.hash = hashOf(me) end
      ns.hello()
      if IsInGuild() then send("A", "GUILD") end
      if db().settings.searchPublic then send("A", "CHANNEL") end
    end)
    C_Timer.After(25, function() if ns.resendTickets then ns.resendTickets() end end)
    C_Timer.NewTicker(600, function() if db().settings.public then ns.hello("CHANNEL") end end)   -- keep public status fresh
    if ns.initUI then ns.initUI() end
  elseif event == "CHAT_MSG_ADDON" then
    onMessage(...)
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    if scanTimer then scanTimer:Cancel() end
    scanTimer = C_Timer.NewTimer(1, scanOpenProfession)
  elseif event == "GUILD_ROSTER_UPDATE" then
    rebuildGuildSet()
    if ns.refreshUI then ns.refreshUI() end
  elseif event == "CHANNEL_UI_UPDATE" then
    hideFromChat()
  elseif ns.onEvent then
    ns.onEvent(event, ...)
  end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_ADDON", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE",
                     "TRADE_SKILL_DATA_SOURCE_CHANGED", "GUILD_ROSTER_UPDATE", "CHANNEL_UI_UPDATE",
                     "BAG_UPDATE_DELAYED", "MAIL_SHOW", "MAIL_CLOSED", "TRADE_SHOW", "TRADE_CLOSED",
                     "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
                     "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE", "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS",
                     "MAIL_FAILED" }) do
  pcall(f.RegisterEvent, f, e)
end

-- names for recipes / items (resolved locally, so messages only carry ids)
function ns.recipeName(id)
  return (C_Spell and C_Spell.GetSpellName and try(C_Spell.GetSpellName, id)) or (GetSpellInfo and try(GetSpellInfo, id))
end
function ns.itemLink(itemID)
  if not itemID or itemID == 0 then return nil end
  local _, link = GetItemInfo(itemID)
  if not link and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  return link
end
