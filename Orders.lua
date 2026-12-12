-- Guild Craft Book - materials, orders (online meetup / offline mail), trade check, trust & reports.
-- Every action here starts from a click by the player. Nothing is sent, mailed or traded on its own.
local ADDON, ns = ...
local function db() return ns.db() end
local function now() return time() end
local PRE = "|cff7fbfffGuild Craft Book:|r "
local GIC = (C_Item and C_Item.GetItemCount) or GetItemCount
local short = function(n) return ns.short(n) end
local function same(a, b) return a and b and short(a) == short(b) end

ns.REASONS = { "Scam", "No-show", "Overcharged", "Rude" }

local function store(key)
  local d = db()
  d[key] = d[key] or {}
  return d[key]
end

-- ------------------------------------------------------------------ materials
function ns.reagentsFor(recipeID)
  local r = store("reagents")[recipeID]
  if r and next(r) then return r end
  if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then        -- the game may know it even if you don't
    local ok, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if ok and sch and sch.reagentSlotSchematics then
      local t = {}
      for _, slot in ipairs(sch.reagentSlotSchematics) do
        local r1 = slot.reagents and slot.reagents[1]
        if r1 and r1.itemID and (slot.reagentType == nil or slot.reagentType == 1) then
          t[r1.itemID] = (t[r1.itemID] or 0) + (slot.quantityRequired or 1)
        end
      end
      if next(t) then store("reagents")[recipeID] = t return t end
    end
  end
end

function ns.have(itemID) return (GIC and GIC(itemID, false)) or 0 end   -- bags only, live

function ns.craftable(reag)
  if not reag then return nil end
  local n
  for item, q in pairs(reag) do
    local c = math.floor(ns.have(item) / q)
    n = n and math.min(n, c) or c
  end
  return n or 0
end

local asked = {}
function ns.askReagents(recipeID, crafter)
  if not crafter or (asked[recipeID] and now() - asked[recipeID] < 30) then return end
  asked[recipeID] = now()
  ns.send("M|" .. recipeID, "WHISPER", crafter)
end

-- ------------------------------------------------------------------ orders
-- order = { id, role = "buyer"|"crafter", partner, recipe, item, qty, how = "meet"|"mail", status, t, rated }
local function newOrder(role, partner, recipe, item, qty, how)
  local o = { id = now() .. math.random(1000, 9999), role = role, partner = partner, recipe = recipe,
              item = item, qty = qty, how = how, status = "open", t = now() }
  store("orders")[o.id] = o
  return o
end

function ns.openOrderWith(partner)
  local best
  for _, o in pairs(store("orders")) do
    if same(o.partner, partner) and o.status ~= "done" and now() - o.t < 7 * 86400 then
      if not best or o.t > best.t then best = o end
    end
  end
  return best
end

function ns.hadOrderWith(partner)
  for _, o in pairs(store("orders")) do if same(o.partner, partner) then return true end end
  return false
end

local function matsLine(recipe, qty)
  local reag = ns.reagentsFor(recipe)
  if not reag then return "" end
  local miss = {}
  for item, q in pairs(reag) do
    local need = q * qty - ns.have(item)
    if need > 0 then miss[#miss + 1] = need .. "x " .. (GetItemInfo(item) or ("item " .. item)) end
  end
  if #miss == 0 then return "I have all the mats." end
  if #miss > 2 then miss = { miss[1], miss[2], "more" } end
  return "I still need " .. table.concat(miss, ", ") .. " - or can you supply them?"
end

-- one click: whisper the crafter with the order (you clicked the button, so the game allows it)
function ns.meetup(crafter, recipe, item, qty, fee)
  if not crafter then return end
  local what = ns.itemLink(item) or ns.recipeName(recipe) or "this"
  local ask = fee and ("Can we meet up? Your listed fee is " .. ns.money(fee) .. (qty > 1 and " each." or ".")) or "Can we meet up - what's your fee?"
  local msg = ("[GCB] Hi! Could you craft %dx %s for me? %s %s"):format(qty, what, matsLine(recipe, qty), ask)
  if #msg > 250 then msg = ("[GCB] Hi! Could you craft %dx %s for me? Can we meet up - what's your fee?"):format(qty, what) end
  SendChatMessage(msg, "WHISPER", nil, short(crafter))
  newOrder("buyer", crafter, recipe, item, qty, "meet")
  ns.send(("O|%d|%d|%d|meet"):format(recipe, qty, item or 0), "WHISPER", crafter)
  print(PRE .. "order sent to " .. short(crafter) .. ". Keep talking in whispers; the add-on will check the trade window for you.")
end

-- mailbox: fill in the Send Mail tab and attach the mats. YOU still click Send.
ns.mailOpen = false
local attachQueue = {}
local function nextAttach()
  local job = table.remove(attachQueue, 1)
  if not job or not ns.mailOpen then wipe(attachQueue) return end
  local C = C_Container
  if job.split then
    if C and C.SplitContainerItem then C.SplitContainerItem(job.bag, job.slot, job.count) else SplitContainerItem(job.bag, job.slot, job.count) end
  else
    if C and C.PickupContainerItem then C.PickupContainerItem(job.bag, job.slot) else PickupContainerItem(job.bag, job.slot) end
  end
  ClickSendMailItemButton(job.index)
  if CursorHasItem and CursorHasItem() then ClearCursor() end
  C_Timer.After(0.3, nextAttach)
end

-- find stacks in your bags and queue them into the Send Mail attachment slots (want = { [itemID] = count })
local function bagStacks()
  local C = C_Container
  local slots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local out = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, (slots(bag) or 0) do
      local info = C and C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
      local id, cnt, locked = info and info.itemID, info and info.stackCount, info and info.isLocked
      if not info and GetContainerItemInfo then
        local _, c2, l2, _, _, _, link = GetContainerItemInfo(bag, slot)
        id, cnt, locked = link and tonumber(link:match("item:(%d+)")), c2, l2
      end
      if id and not locked then out[#out + 1] = { bag = bag, slot = slot, id = id, count = cnt or 1 } end
    end
  end
  return out
end
function ns.attachItems(want)
  wipe(attachQueue)
  local stacks, idx, missing = bagStacks(), 1, {}
  for itemID, need in pairs(want) do
    for _, s in ipairs(stacks) do
      if need <= 0 then break end
      if s.id == itemID and idx <= (ATTACHMENTS_MAX_SEND or 12) then
        local take = math.min(s.count, need)
        attachQueue[#attachQueue + 1] = { bag = s.bag, slot = s.slot, count = take, split = take < s.count, index = idx }
        idx, need = idx + 1, need - take
      end
    end
    if need > 0 then missing[#missing + 1] = need .. "x " .. (GetItemInfo(itemID) or itemID) end
  end
  C_Timer.After(0.2, nextAttach)
  return missing
end

function ns.prepareMail(crafter, recipe, item, qty, tipGold)
  if not ns.mailOpen then print(PRE .. "open a mailbox first.") return end
  local reag = ns.reagentsFor(recipe)
  if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
  local name = GetItemInfo(item or 0) or ns.recipeName(recipe) or "craft"
  SendMailNameEditBox:SetText(short(crafter))
  SendMailSubjectEditBox:SetText(("[GCB] %dx %s"):format(qty, name))
  local body = ("Hi! Could you craft %dx %s for me? Mats are attached%s. Please mail the result back when you can. Thank you!")
    :format(qty, name, (tipGold or 0) > 0 and (", plus a " .. tipGold .. "g tip") or "")
  if SendMailBodyEditBox then SendMailBodyEditBox:SetText(body) elseif MailEditBox then MailEditBox:SetText(body) end
  if (tipGold or 0) > 0 and SendMailMoney and MoneyInputFrame_SetCopper then MoneyInputFrame_SetCopper(SendMailMoney, tipGold * 10000) end
  local want = {}
  for itemID, q in pairs(reag or {}) do want[itemID] = q * qty end
  local missing = ns.attachItems(want)
  newOrder("buyer", crafter, recipe, item, qty, "mail")
  ns.send(("O|%d|%d|%d|mail"):format(recipe, qty, item or 0), "WHISPER", crafter)
  if not reag then print(PRE .. "materials for this recipe aren't known yet - add them to the mail yourself.")
  elseif #missing > 0 then print(PRE .. "you're short: " .. table.concat(missing, ", "))
  else print(PRE .. "mail is ready. Check it, then click Send.") end
end

-- ------------------------------------------------------------------ trade check
local tradeFrame, tradePartner, tradeState = nil, nil, {}
local function tradeItems(getInfo, getLink)
  local t = {}
  for i = 1, 6 do
    local _, _, count = getInfo(i)
    local link = getLink(i)
    local id = link and tonumber(link:match("item:(%d+)"))
    if id then t[id] = (t[id] or 0) + (count or 1) end
  end
  return t
end
local OK, BAD = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t", "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t"

local function updateTrade()
  if not tradeFrame or not tradePartner then return end
  local o = ns.openOrderWith(tradePartner)
  if not o then tradeFrame:Hide() return end
  local mine = tradeItems(GetTradePlayerItemInfo, GetTradePlayerItemLink)
  local theirs = tradeItems(GetTradeTargetItemInfo, GetTradeTargetItemLink)
  local myMoney, theirMoney = GetPlayerTradeMoney() or 0, GetTargetTradeMoney() or 0
  local name = GetItemInfo(o.item or 0) or ns.recipeName(o.recipe) or "?"
  local lines = { "|cffffd100Order:|r " .. o.qty .. "x " .. name .. "  (" .. (o.role == "buyer" and "you ordered" or "you craft") .. ")" }
  local crafted = (o.role == "buyer" and theirs or mine)[o.item or -1] or 0
  local itemIn = crafted >= o.qty
  local reag = ns.reagentsFor(o.recipe)
  if reag then
    local matSide = o.role == "buyer" and mine or theirs
    local any = false
    for item in pairs(reag) do if matSide[item] then any = true end end
    if any then
      lines[#lines + 1] = "Materials in this trade:"
      for item, q in pairs(reag) do
        local got, need = matSide[item] or 0, q * o.qty
        lines[#lines + 1] = "  " .. (got >= need and OK or BAD) .. " " .. (GetItemInfo(item) or item) .. "  " .. got .. "/" .. need
      end
    end
  end
  lines[#lines + 1] = (itemIn and OK or BAD) .. " Crafted item in trade: " .. crafted .. "/" .. o.qty
  if o.role == "buyer" then
    if myMoney > 0 and not itemIn then
      lines[#lines + 1] = "|cffff4040Careful: you're paying, but the crafted item isn't in their side yet.|r"
    elseif not itemIn then
      lines[#lines + 1] = "|cffaaaaaaPay in the trade where they give you the item.|r"
    end
  else
    if theirMoney > 0 then lines[#lines + 1] = OK .. " They offer: " .. GetCoinTextureString(theirMoney) end
  end
  tradeState.itemMoved = itemIn
  tradeState.order = o
  tradeFrame.text:SetText(table.concat(lines, "\n"))
  tradeFrame:SetHeight(tradeFrame.text:GetStringHeight() + 20)
  tradeFrame:Show()
end

local function makeTradeFrame()
  tradeFrame = CreateFrame("Frame", nil, TradeFrame or UIParent, "BackdropTemplate")
  tradeFrame:SetWidth(260)
  if TradeFrame then tradeFrame:SetPoint("TOPLEFT", TradeFrame, "TOPRIGHT", 4, -20) else tradeFrame:SetPoint("CENTER", 300, 0) end
  tradeFrame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 4, right = 4, top = 4, bottom = 4 } })
  tradeFrame.text = tradeFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tradeFrame.text:SetPoint("TOPLEFT", 10, -10)
  tradeFrame.text:SetWidth(240)
  tradeFrame.text:SetJustifyH("LEFT")
  local t = tradeFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("BOTTOMLEFT", tradeFrame, "TOPLEFT", 4, 2)
  t:SetText("Guild Craft Book - trade check")
  tradeFrame:Hide()
end

-- ------------------------------------------------------------------ trust & reports
-- trust[target][rater] = { v = 1|-1, r = reason, t = time }   (rater names come from the game, so they can't be faked)
local function addVote(target, rater, v, reason)
  if not target or not rater or same(target, rater) then return end
  local tr = store("trust")
  tr[target] = tr[target] or {}
  tr[target][rater] = { v = v, r = reason ~= "" and reason or nil, t = now() }
  if ns.refreshUI then ns.refreshUI() end
end

function ns.trustOf(target)
  local up, down, reasons = 0, 0, {}
  for rater, e in pairs(store("trust")[target] or {}) do
    if e.v > 0 then up = up + 1 else down = down + 1 if e.r then reasons[e.r] = (reasons[e.r] or 0) + 1 end end
  end
  return up, down, reasons
end

function ns.trustText(target)
  local up, down = ns.trustOf(target)
  if up + down == 0 then return "|cff808080no ratings|r" end
  return "|cff40ff40+" .. up .. "|r / |cffff4040-" .. down .. "|r"
end

function ns.vote(target, v, reason)
  if not ns.hadOrderWith(target) then print(PRE .. "you can only rate or report someone you've placed or taken an order with.") return end
  local me = ns.myName()
  addVote(target, me, v, reason)
  local msg = ("V|%s|%d|%s"):format(target, v, reason or "")
  ns.send(msg, "GUILD")
  if ns.publicJoined() then ns.send(msg, "CHANNEL") end
  if v < 0 then store("blocked")[target] = true end
  print(PRE .. (v > 0 and "thanks - rating shared." or ("report shared" .. (reason and (" (" .. reason .. ")") or "") .. ". " .. short(target) .. " is now hidden from your searches (/gcb unblock " .. short(target) .. " to undo).")))
end

local askedTrust = {}
function ns.askTrust(target)
  if askedTrust[target] and now() - askedTrust[target] < 600 then return end
  askedTrust[target] = now()
  ns.send("T|" .. target, "GUILD")
  if ns.publicJoined() then ns.send("T|" .. target, "CHANNEL") end
end

function ns.isBlocked(name) return store("blocked")[name] and true or false end
function ns.unblock(name)
  for n in pairs(store("blocked")) do if same(n, name) then store("blocked")[n] = nil print(PRE .. short(n) .. " unblocked.") end end
end

-- rate prompt after a finished order
local rateFrame
function ns.promptRate(o)
  if not rateFrame then
    rateFrame = CreateFrame("Frame", "GuildCraftBookRate", UIParent, "BackdropTemplate")
    rateFrame:SetSize(300, 128)
    rateFrame:SetPoint("CENTER", 0, 180)
    rateFrame:SetFrameStrata("DIALOG")
    rateFrame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
      insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    rateFrame.text = rateFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    rateFrame.text:SetPoint("TOP", 0, -16)
    rateFrame.text:SetWidth(270)
    local function btn(label, x, y, w, fn)
      local b = CreateFrame("Button", nil, rateFrame, "UIPanelButtonTemplate")
      b:SetSize(w, 22) b:SetPoint("TOPLEFT", x, y) b:SetText(label)
      b:SetScript("OnClick", function() fn() rateFrame:Hide() end)
    end
    btn(OK .. " Good", 16, -50, 84, function() ns.vote(rateFrame.o.partner, 1) rateFrame.o.rated = true end)
    btn("Skip", 104, -50, 84, function() end)
    btn(BAD .. " Bad", 192, -50, 92, function() ns.vote(rateFrame.o.partner, -1) rateFrame.o.rated = true end)
    local x = 16
    for _, r in ipairs(ns.REASONS) do
      btn(r, x, -82, 64, function() ns.vote(rateFrame.o.partner, -1, r) rateFrame.o.rated = true end)
      x = x + 67
    end
  end
  rateFrame.o = o
  rateFrame.text:SetText("How did your order with |cffffd100" .. short(o.partner) .. "|r go?\n|cffaaaaaaReport reasons:|r")
  rateFrame:Show()
end

-- ------------------------------------------------------------------ add-on messages
local incomingOrders = {}
function ns.onExtra(kind, text, channel, sender)
  local _, a, b, c, e = strsplit("|", text, 5)
  if kind == "M" then                                  -- someone wants a materials list
    local id = tonumber(a)
    local r = id and store("reagents")[id]
    if r then
      local parts = {}
      for item, q in pairs(r) do parts[#parts + 1] = item .. ":" .. q end
      ns.send("m|" .. id .. "|" .. table.concat(parts, ","), "WHISPER", sender)
    end
  elseif kind == "m" then
    local id = tonumber(a)
    if id then
      local r = {}
      for item, q in (b or ""):gmatch("(%d+):(%d+)") do r[tonumber(item)] = tonumber(q) end
      if next(r) then store("reagents")[id] = r if ns.refreshUI then ns.refreshUI() end end
    end
  elseif kind == "O" then                              -- a buyer placed an order with me
    if ns.isBlocked(sender) then return end
    local recipe, qty, item, how = tonumber(a), tonumber(b) or 1, tonumber(c) or 0, e or "meet"
    if not recipe then return end
    if incomingOrders[sender] and now() - incomingOrders[sender] < 20 then return end
    incomingOrders[sender] = now()
    newOrder("crafter", sender, recipe, item, qty, how)
    local what = ns.itemLink(item) or ns.recipeName(recipe) or "?"
    print(PRE .. "|cffffd100" .. short(sender) .. "|r ordered " .. qty .. "x " .. what ..
      (how == "mail" and " by mail - check your mailbox." or " - wants to meet up. Their rating: " .. ns.trustText(sender)))
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.TELL_MESSAGE) end
  elseif kind == "K" or kind == "k" then               -- support tickets (Help tab)
    if ns.onTicketMessage then ns.onTicketMessage(kind, text, sender) end
  elseif kind == "V" then                              -- a rating or report from the sender
    addVote(a, sender, tonumber(b) or 0, c)
  elseif kind == "T" then                              -- someone asks what I think of a player
    local mine = (store("trust")[a] or {})[ns.myName()]
    if mine then
      C_Timer.After(math.random() * 4, function()
        ns.send(("V|%s|%d|%s"):format(a, mine.v, mine.r or ""), "WHISPER", sender)
      end)
    end
  end
end

-- ------------------------------------------------------------------ events
function ns.onEvent(event, ...)
  if event == "BAG_UPDATE_DELAYED" then
    if ns.refreshDetail then ns.refreshDetail() end
  elseif event == "MAIL_SHOW" then
    ns.mailOpen = true
    C_Timer.After(1, ns.scanInbox)
    if ns.refreshUI then ns.refreshUI() end
  elseif event == "MAIL_CLOSED" then
    ns.mailOpen = false
    wipe(attachQueue)
    if ns.refreshUI then ns.refreshUI() end
  elseif event == "TRADE_SHOW" then
    tradePartner = UnitName("NPC") and (GetUnitName and GetUnitName("NPC", true) or UnitName("NPC"))
    wipe(tradeState)
    if not tradeFrame then makeTradeFrame() end
    updateTrade()
  elseif event == "TRADE_CLOSED" then
    if tradeFrame then tradeFrame:Hide() end
    C_Timer.After(1, function() tradePartner = nil end)
  elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_TARGET_ITEM_CHANGED"
      or event == "TRADE_MONEY_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
    updateTrade()
  elseif event == "MAIL_INBOX_UPDATE" then
    ns.scanInbox()
  elseif event == "MAIL_SEND_SUCCESS" then
    ns.mailSent()
  elseif event == "MAIL_FAILED" then
    ns.pendingSend = nil
  elseif event == "UI_INFO_MESSAGE" then
    local _, msg = ...
    if msg == ERR_TRADE_COMPLETE and tradeState.order and tradeState.itemMoved then
      local o = tradeState.order
      o.status = "done"
      wipe(tradeState)
      if not o.rated then C_Timer.After(1.5, function() ns.promptRate(o) end) end
    end
  end
end

-- ------------------------------------------------------------------ order list (Orders tab)
-- statuses: open -> mats (crafter took the mats) -> sent (crafter mailed it back) / done; declined
ns.STATUS_TEXT = { open = "new", mats = "mats received", sent = "sent back", done = "done", declined = "declined" }

function ns.orderList()
  local list = {}
  for _, o in pairs(store("orders")) do
    if now() - o.t < 30 * 86400 and not o.hidden then list[#list + 1] = o end
  end
  table.sort(list, function(a, b)
    local fa, fb = (a.status == "done" or a.status == "declined") and 1 or 0, (b.status == "done" or b.status == "declined") and 1 or 0
    if fa ~= fb then return fa < fb end
    return a.t > b.t
  end)
  return list
end

function ns.openOrderCount()
  local n = 0
  for _, o in pairs(store("orders")) do
    if o.role == "crafter" and (o.status == "open" or o.status == "mats") and not o.hidden and now() - o.t < 30 * 86400 then n = n + 1 end
  end
  return n
end

function ns.orderName(o) return GetItemInfo(o.item or 0) or o.name or ns.recipeName(o.recipe or 0) or "?" end

-- which of MY recipes makes this item name?
local function recipeByName(name)
  local me = ns.myEntry()
  for _, p in pairs(me and me.profs or {}) do
    for id, item in pairs(p.recipes or {}) do
      if (item ~= 0 and GetItemInfo(item) == name) or ns.recipeName(id) == name then return id, item end
    end
  end
end

-- mailbox: turn [GCB] mails into orders (they arrive even while you were offline)
function ns.scanInbox()
  if not GetInboxNumItems then return end
  local changed = false
  for i = 1, GetInboxNumItems() do
    local _, _, sender, subject, money, cod, _, itemCount = GetInboxHeaderInfo(i)
    if sender and subject then
      local qty, name = subject:match("^%[GCB%] (%d+)x (.+)$")
      local dq, dname = subject:match("^%[GCB%] Done: (%d+)x (.+)$")
      if qty and not dq and not ns.isBlocked(sender) then             -- a buyer mailed me mats
        local found
        for _, o in pairs(store("orders")) do
          if o.role == "crafter" and same(o.partner, sender) and o.how == "mail" and o.status == "open"
             and (o.name == name or ns.orderName(o) == name) then found = o end
        end
        if not found then
          local recipe, item = recipeByName(name)
          found = newOrder("crafter", sender, recipe, item, tonumber(qty) or 1, "mail")
          found.name = name
          print(PRE .. "mail order from |cffffd100" .. short(sender) .. "|r: " .. qty .. "x " .. name .. ". Open the Orders tab.")
          changed = true
        end
        found.mail = { subject = subject, items = itemCount or 0, money = money or 0 }
      elseif dq then                                                   -- a crafter mailed my order back
        for _, o in pairs(store("orders")) do
          if o.role == "buyer" and same(o.partner, sender) and o.status ~= "done" and (ns.orderName(o) == dname or o.name == dname) then
            o.status = "done"
            changed = true
            print(PRE .. short(sender) .. " mailed your " .. dq .. "x " .. dname .. " back - it's in your mailbox.")
            if not o.rated then C_Timer.After(1, function() ns.promptRate(o) end) end
          end
        end
      end
    end
  end
  if changed and ns.refreshUI then ns.refreshUI() end
end

local function inboxIndex(o)
  if not (o.mail and GetInboxNumItems) then return nil end
  for i = 1, GetInboxNumItems() do
    local _, _, sender, subject = GetInboxHeaderInfo(i)
    if same(sender, o.partner) and subject == o.mail.subject then return i end
  end
end
function ns.orderMailHere(o) return ns.mailOpen and inboxIndex(o) ~= nil end

-- crafter: take everything attached to the order mail (one click)
function ns.takeMats(o)
  local i = inboxIndex(o)
  if not i then print(PRE .. "open your mailbox - the order mail from " .. short(o.partner) .. " isn't here.") return end
  o.before = ns.have(o.item or 0)
  local _, _, _, _, money, cod, _, itemCount = GetInboxHeaderInfo(i)
  if (cod or 0) > 0 then print(PRE .. "this mail asks for COD payment - take it yourself if you agree.") return end
  local a = ATTACHMENTS_MAX_RECEIVE or 16
  local steps = {}
  for s = 1, a do if GetInboxItem and GetInboxItem(i, s) then steps[#steps + 1] = s end end
  local function nextTake()
    local s = table.remove(steps)        -- from the last slot down, so indices don't shift
    if not s or not ns.mailOpen then return end
    TakeInboxItem(i, s)
    C_Timer.After(0.5, nextTake)
  end
  if (money or 0) > 0 then TakeInboxMoney(i) end
  C_Timer.After(0.3, nextTake)
  o.status = "mats"
  print(PRE .. "taking the mats" .. ((money or 0) > 0 and (" and the " .. ns.money(money) .. " tip") or "") .. ". Craft " .. o.qty .. "x " .. ns.orderName(o) .. ", then click Send back.")
  if ns.refreshUI then ns.refreshUI() end
end

-- crafter: send the mats back untouched (the whole mail is returned to the buyer)
function ns.returnMail(o)
  local i = inboxIndex(o)
  if not i then print(PRE .. "open your mailbox first.") return end
  ReturnInboxItem(i)
  o.status = "declined"
  print(PRE .. "returned the mail to " .. short(o.partner) .. ".")
  if ns.refreshUI then ns.refreshUI() end
end

-- crafter: fill in a mail back to the buyer with what you crafted. YOU click Send.
function ns.prepareSendBack(o)
  if not ns.mailOpen then print(PRE .. "open a mailbox first.") return end
  if not o.item or o.item == 0 then print(PRE .. "unknown item - attach it yourself.") end
  if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
  local made = o.before and (ns.have(o.item or 0) - o.before) or 0   -- what you crafted since taking the mats
  local count = made > 0 and made or o.qty
  local name = ns.orderName(o)
  SendMailNameEditBox:SetText(short(o.partner))
  SendMailSubjectEditBox:SetText(("[GCB] Done: %dx %s"):format(o.qty, name))
  local body = "Here you go - thanks for using Guild Craft Book!"
  if SendMailBodyEditBox then SendMailBodyEditBox:SetText(body) elseif MailEditBox then MailEditBox:SetText(body) end
  local missing = (o.item and o.item ~= 0) and ns.attachItems({ [o.item] = count }) or {}
  ns.pendingSend = o
  if #missing > 0 then print(PRE .. "you're short: " .. table.concat(missing, ", ") .. " - craft them first.")
  else print(PRE .. "mail to " .. short(o.partner) .. " is ready (" .. count .. "x " .. name .. "). Check it, then click Send.") end
end

function ns.mailSent()
  local o = ns.pendingSend
  ns.pendingSend = nil
  if not o then return end
  o.status = "sent"
  if not o.rated then C_Timer.After(1, function() ns.promptRate(o) end) end
  if ns.refreshUI then ns.refreshUI() end
end

function ns.setOrderStatus(o, st)
  o.status = st
  if st == "done" and not o.rated then ns.promptRate(o) end
  if ns.refreshUI then ns.refreshUI() end
end
function ns.hideOrder(o) o.hidden = true if ns.refreshUI then ns.refreshUI() end end

-- ------------------------------------------------------------------ support tickets
-- Guild tickets go to guild officers who use the add-on (hidden add-on message). They are re-sent on login
-- until an officer's add-on confirms it. Everyone can also copy the ticket for Discord or GitHub.
local MAXT = 180
local function isOfficer()
  return (IsGuildLeader and IsGuildLeader()) or (C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote())
    or (CanEditOfficerNote and CanEditOfficerNote()) or false
end
ns.isOfficer = isOfficer

function ns.ticketText(kind, text)
  local v, build = ns.VERSION, (GetBuildInfo and select(1, GetBuildInfo())) or "?"
  return ("[Guild Craft Book %s | %s | client %s | %s] %s"):format(v, kind, build, GetLocale and GetLocale() or "?", text)
end

local function sendTicket(t)
  if not IsInGuild() then return false end
  ns.send(("K|%s|%s|%s"):format(t.id, t.kind, t.text:sub(1, MAXT)), "GUILD")
  return true
end

function ns.submitTicket(kind, text)
  text = (text or ""):gsub("|", "/"):gsub("[\r\n]+", " ")
  if text:gsub("%s", "") == "" then print(PRE .. "write a few words first.") return end
  local t = { id = now() .. math.random(100, 999), kind = kind, text = text, t = now() }
  store("myTickets")[t.id] = t
  if sendTicket(t) then
    print(PRE .. "ticket sent to your guild's officers. You'll get a note when one of them receives it.")
  else
    print(PRE .. "you're not in a guild - use the copy box to post it on Discord or GitHub.")
  end
end

function ns.resendTickets()
  for _, t in pairs(store("myTickets")) do
    if not t.ack and now() - t.t < 14 * 86400 then sendTicket(t) end
  end
end

function ns.onTicketMessage(kind, text, sender)
  local _, id, k, body = strsplit("|", text, 4)
  if kind == "K" then
    if not isOfficer() or not id then return end
    local tk = store("tickets")
    if not tk[id] then
      tk[id] = { from = sender, kind = k, text = body or "", t = now() }
      print(PRE .. "new " .. (k or "ticket") .. " ticket from |cffffd100" .. short(sender) .. "|r - see the Help tab.")
      if ns.refreshUI then ns.refreshUI() end
    end
    ns.send("k|" .. id, "WHISPER", sender)
  elseif kind == "k" and id then
    local t = store("myTickets")[id]
    if t and not t.ack then
      t.ack = short(sender)
      print(PRE .. "your ticket was received by officer " .. t.ack .. ".")
      if ns.refreshUI then ns.refreshUI() end
    end
  end
end
