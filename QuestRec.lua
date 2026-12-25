-- Sunstone: remembers the quests you do, for all your characters: who gives and takes each one and where, and the places its
-- objectives moved forward. That's how Forever's new quests, which no Classic database has, get onto the route and the map.
-- Kept only on this computer (SunstoneDB.qrec). It reads the quest log, the quest window you have open and where you stand;
-- nothing else. Information only.
-- It also times the objectives while you work on them: each step forward (a kill that counts, a quest item looted) gets the
-- playing time since the step before it on any quest, on the recorder's clock (fights, loot and the walks between them; a break
-- or a long trip doesn't run it), so the planner can say how long a quest really takes, its drop luck included.
-- Only questing counts: out in the world, on your own. An errand (a vendor, the bank, the auction house, mail, a trainer, a
-- flight, crafting, fishing, a loading screen, a town or inn) starts the timer over; skinning a kill or a herb or vein on the way
-- is taken off the step; more than STRAYS kills of creatures no quest in your log wants since the last step is grinding, not
-- this quest; nothing is timed in a dungeon or a group (kills come faster there).

local _, NS = ...
local R = NS.Module("QuestRec")
NS.QuestRec = R

local MAX_POINTS, APART = 12, 1.2   -- spots kept per objective; percent of a zone between two
local MAX_QUESTS = 3000
local STEP_MOST = 600 -- seconds of play: more since the last step forward on any quest is a trip or something else, not this step
local STRAYS = 3      -- kills of creatures no quest in your log wants, since the last step: more is grinding
local BY_MOST = 8     -- creatures remembered per objective as the ones that moved it forward

local function Store()
  if not NS.db then return {} end
  if type(NS.db.qrec) ~= "table" then NS.db.qrec = {} end
  return NS.db.qrec
end

local function Rec(id, make)
  if type(id) ~= "number" or id <= 0 then return nil end
  local s = Store()
  local r = s[id]
  if type(r) ~= "table" then
    if not make then return nil end
    r = {}
    s[id] = r
  end
  return r
end

local function Plain(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

local function Here()
  local hbd = NS.HBD()
  if not hbd or (IsInInstance and IsInInstance()) then return nil end
  local x, y, m = hbd:GetPlayerZonePosition()
  if not (x and m) then return nil end
  return { m, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 }
end

-- who you're talking to: "n", id for a creature, "o", id for an object, "i" for an item in your bags
local function Giver()
  local g = NS.GUID("questnpc") or NS.GUID("npc")
  if type(g) ~= "string" then return nil end
  local kind, _, _, _, _, id = strsplit("-", g)
  id = tonumber(id)
  if (kind == "Creature" or kind == "Vehicle") and id then return "n", id end
  if kind == "GameObject" and id then return "o", id end
  if kind == "Item" then return "i" end
end

local function Mark(id, field)
  local kind, who = Giver()
  if not kind then return end
  local r = Rec(id, true)
  local p = kind ~= "i" and Here() or nil
  r[field] = { kind, who, p and p[1], p and p[2], p and p[3] }
end

-- what the window in front of you says the quest gives: items to choose from, items you get, money
local function Rewards(id)
  if not (GetNumQuestChoices and GetNumQuestRewards and GetQuestItemLink) then return end
  local function Items(kind, n)
    local out = {}
    for i = 1, math.min(tonumber(n) or 0, 10) do
      local ok, link = pcall(GetQuestItemLink, kind, i)
      local item = ok and type(Plain(link)) == "string" and tonumber(link:match("item:(%d+)"))
      if item then
        local num
        if GetQuestItemInfo then
          local ok2, _, _, c = pcall(GetQuestItemInfo, kind, i)
          num = ok2 and type(c) == "number" and c > 1 and c or nil
        end
        out[#out + 1] = { item, num or 1 }
      end
    end
    return out
  end
  local choice, given = Items("choice", GetNumQuestChoices()), Items("reward", GetNumQuestRewards())
  local money = GetRewardMoney and tonumber(GetRewardMoney()) or 0
  local r = Rec(id, true)
  -- (items not loaded yet have no link: a shorter list never replaces a longer one)
  local old = type(r.w) == "table" and r.w or {}
  r.w = { c = #choice >= #(old.c or {}) and choice or old.c, g = #given >= #(old.g or {}) and given or old.g, m = money > 0 and money or old.m }
end

-- what the hand-in window asks you to bring: { { item, count }, ... }. That's how an item learns which quest takes it, for
-- Forever's quests no database has (Darkmoon Faire turn-ins and the like)
local wanting -- [item] = { quest, ... }, built when first asked
local function Needs(id)
  if not (GetNumQuestItems and GetQuestItemLink) then return end
  local out = {}
  for i = 1, math.min(tonumber(GetNumQuestItems()) or 0, 6) do
    local ok, link = pcall(GetQuestItemLink, "required", i)
    link = ok and Plain(link)
    local item = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if item then
      local c
      if GetQuestItemInfo then
        local ok2, _, _, n = pcall(GetQuestItemInfo, "required", i)
        c = ok2 and type(n) == "number" and n > 0 and n or nil
      end
      out[#out + 1] = { item, c or 1 }
    end
  end
  if #out == 0 then return end
  local r = Rec(id, true)
  if type(r.need) == "table" and #r.need > #out then return end -- (items not loaded yet have no link)
  r.need = out
  if not r.n and GetTitleText then
    local t = Plain(GetTitleText())
    if type(t) == "string" and t ~= "" then r.n = NS.Clean(t, 80) end
  end
  wanting = nil
  if NS.Sell and NS.Sell.Forget then NS.Sell.Forget() end
end
-- quests whose hand-in window asked one of your characters for this item: { quest, ... } or nil
function R.Wanting(item)
  if not wanting then
    wanting = {}
    for id, r in pairs(Store()) do
      for _, e in ipairs(type(r) == "table" and type(r.need) == "table" and r.need or {}) do
        local i = type(e) == "table" and e[1]
        if type(i) == "number" then wanting[i] = wanting[i] or {} table.insert(wanting[i], id) end
      end
    end
  end
  return wanting[item]
end

-- what the log says about a quest
local function FromLog(id)
  local L = C_QuestLog
  if not (L and L.GetLogIndexForQuestID and L.GetInfo) then return end
  local ok, i = pcall(L.GetLogIndexForQuestID, id)
  local info = ok and i and L.GetInfo(i)
  if type(info) ~= "table" then return end
  local r = Rec(id, true)
  local title = Plain(info.title)
  if type(title) == "string" then r.n = NS.Clean(title, 80) end
  if type(info.level) == "number" then r.l = info.level end
  r.side = (UnitFactionGroup("player") or "Horde"):sub(1, 1)
  if GetQuestLogRewardXP then
    local ok2, xp = pcall(GetQuestLogRewardXP, id)
    if ok2 and type(xp) == "number" and xp > 0 and type(info.level) == "number" and info.level >= (UnitLevel("player") or 1) - 4 then r.xp = xp end
  end
end

---------------------------------------------------------------------------
-- Objectives: a place where the number went up
---------------------------------------------------------------------------
local counts = {}   -- [quest] = { [objective] = number }
local lastActive   -- the recorder's clock at the last step forward on any quest
local aside, strays = 0, 0 -- since then: seconds gathering on the spot, kills no quest wanted
local lastKill     -- { creature, when }

-- an errand starts the timer over; gathering on the spot (secs) comes off the step
function R.Break(why, secs)
  if secs then aside = aside + secs return end
  lastActive, aside, strays = nil, 0, 0
end

-- the creatures the quests in your log want killed (or drop what they want), and the ones that moved an objective forward for you
local related
local function Related()
  if related then return related end
  related = {}
  local L, E = C_QuestLog, NS.Engine
  if not (L and L.GetNumQuestLogEntries and L.GetInfo and E and E.Q) then return related end
  local function Add(n) if type(n) == "number" then related[n] = true end end
  for i = 1, L.GetNumQuestLogEntries() or 0 do
    local info = L.GetInfo(i)
    local id = type(info) == "table" and not info.isHeader and info.questID
    if type(id) == "number" and id > 0 then
      local ok, o = pcall(E.Q, "Quest", id, "objectives")
      if ok and type(o) == "table" then
        for _, e in pairs(type(o[1]) == "table" and o[1] or {}) do if type(e) == "table" then Add(e[1]) end end
        for _, e in pairs(type(o[5]) == "table" and o[5] or {}) do
          if type(e) == "table" then
            Add(e[2])
            for _, n in pairs(type(e[1]) == "table" and e[1] or {}) do Add(n) end
          end
        end
        for _, e in pairs(type(o[3]) == "table" and o[3] or {}) do
          local okD, drops = pcall(E.Q, "Item", type(e) == "table" and e[1] or 0, "npcDrops")
          for _, n in pairs(okD and type(drops) == "table" and drops or {}) do Add(n) end
        end
      end
      local r = Rec(id)
      for _, e in pairs(r and type(r.o) == "table" and r.o or {}) do
        for _, n in ipairs(type(e) == "table" and type(e.by) == "table" and e.by or {}) do Add(n) end
      end
    end
  end
  return related
end
function R.Killed(npc)
  lastKill = { npc, GetTime() }
  if not Related()[npc] then strays = strays + 1 end
end

-- out in the world on your own: the only questing that's timed
local function Questing()
  if IsInInstance then
    local ok, inside = pcall(IsInInstance)
    if ok and inside then return false end
  end
  if IsInGroup and IsInGroup() then return false end
  if IsResting and IsResting() then return false end
  return true
end

-- steps forward: { { id, objective, steps, o }, ... } -> each objective's e.s (seconds), e.sn (steps timed), e.need (how many it wants)
local function Timed(prog)
  local Rc = NS.Recorder
  local now = Rc and Rc.Active and Rc.Active()
  if type(now) ~= "number" or (NS.db and NS.db.recOff) then return end
  local d = lastActive and now - lastActive
  if d then d = math.max(0, d - aside) end
  if strays > STRAYS or not Questing() then d = nil end
  lastActive, aside, strays = Questing() and now or nil, 0, 0
  local killed = lastKill and GetTime() - lastKill[2] < 8 and lastKill[1]
  for _, st in ipairs(prog) do
    local r = Rec(st[1], true)
    local e = type(r.o) == "table" and r.o[st[2]]
    if type(e) == "table" then
      if tonumber(st[4].numRequired) then e.need = tonumber(st[4].numRequired) end
      if d and d <= STEP_MOST then e.s, e.sn = (e.s or 0) + d, (e.sn or 0) + st[3] end
      r.wl = UnitLevel("player")
      if killed and (st[4].type == "monster" or st[4].type == "item") then -- the creature that moved it forward
        e.by = type(e.by) == "table" and e.by or {}
        local known = false
        for _, n in ipairs(e.by) do if n == killed then known = true end end
        if not known and #e.by < BY_MOST then e.by[#e.by + 1] = killed; if related then related[killed] = true end end
      end
    end
  end
end

local function AddSpot(r, i, o)
  local p = Here()
  if not p then return end
  r.o = r.o or {}
  local e = r.o[i]
  if type(e) ~= "table" then
    e = { k = o.type, t = NS.Clean((Plain(o.text) or ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*:?%s*", ""), 60), p = {} }
    r.o[i] = e
  end
  for _, q in ipairs(e.p) do
    if q[1] == p[1] and math.abs(q[2] - p[2]) < APART and math.abs(q[3] - p[3]) < APART then return end
  end
  if #e.p < MAX_POINTS then e.p[#e.p + 1] = p end
end

function R.Look()
  local L = C_QuestLog
  if not (L and L.GetNumQuestLogEntries and L.GetInfo and L.GetQuestObjectives) then return end
  local prog
  for i = 1, L.GetNumQuestLogEntries() or 0 do
    local info = L.GetInfo(i)
    local id = type(info) == "table" and not info.isHeader and info.questID
    if type(id) == "number" and id > 0 then
      local obj = L.GetQuestObjectives(id) or {}
      local was = counts[id]
      local now = {}
      for k, o in ipairs(obj) do
        local n = type(o.numFulfilled) == "number" and o.numFulfilled or (o.finished and 1 or 0)
        if o.finished and n == 0 then n = 1 end
        now[k] = n
        if was and was[k] and n > was[k] then
          local r = Rec(id, true)
          AddSpot(r, k, o)
          r.on = #obj
          prog = prog or {}
          prog[#prog + 1] = { id, k, n - was[k], o }
        end
      end
      if not was then FromLog(id) end
      counts[id] = now
    end
  end
  if prog then Timed(prog) end
end

---------------------------------------------------------------------------
-- In the shape of a quest database (QuestDB.lua asks for what nobody else has)
---------------------------------------------------------------------------
local function Who(e)
  if type(e) ~= "table" then return nil end
  if e[1] == "n" and e[2] then return { { e[2] } } end
  if e[1] == "o" and e[2] then return { nil, { e[2] } } end
end
local places -- [npc or object] = { m, x, y }
local function Places()
  if places then return places end
  places = { n = {}, o = {} }
  for _, r in pairs(Store()) do
    if type(r) == "table" then
      for _, f in ipairs({ "s", "f" }) do
        local e = r[f]
        if type(e) == "table" and e[2] and e[3] and places[e[1]] then places[e[1]][e[2]] = { e[3], e[4], e[5] } end
      end
    end
  end
  return places
end
function R.Quest(id, field)
  local r = Rec(id)
  if not r then return nil end
  if field == "name" then return r.n
  elseif field == "questLevel" then return r.l
  elseif field == "requiredLevel" then return nil
  elseif field == "requiredRaces" then return r.side and (r.side == (UnitFactionGroup("player") or "Horde"):sub(1, 1) and 0 or 1099511627776) or nil
  elseif field == "startedBy" then return Who(r.s)
  elseif field == "finishedBy" then return Who(r.f)
  elseif field == "triggerEnd" and type(r.o) == "table" then
    -- every spot where something moved forward, as places to go
    local out = { "Where it went forward", {} }
    for _, e in pairs(r.o) do
      for _, p in ipairs(type(e) == "table" and e.p or {}) do
        out[2][-p[1]] = out[2][-p[1]] or {}
        table.insert(out[2][-p[1]], { p[2], p[3] })
      end
    end
    return next(out[2]) and out or nil
  end
end
-- what a quest gave one of your characters: choice = { { item, count }, ... }, given = { ... }, money; nil = not seen yet
function R.Rewards(id)
  local r = Rec(id)
  local w = r and type(r.w) == "table" and r.w
  if not w then return nil end
  return w.c or {}, w.g or {}, w.m
end
function R.Npc(id, field)
  if field == "spawns" then
    local p = Places().n[id]
    return p and { [-p[1]] = { { p[2], p[3] } } } or nil
  end
end
function R.Item() return nil end

-- spots seen for one objective of a quest (for the route: what the databases don't know) -> { { m, x, y }, ... }
function R.Spots(id, i)
  local r = Rec(id)
  local e = r and type(r.o) == "table" and r.o[i]
  return type(e) == "table" and e.p or nil
end

-- Timed work (see Timed): seconds one step of an objective took while working on it, the steps timed, how many it wants
function R.StepSecs(id, i)
  local r = Rec(id)
  local e = r and type(r.o) == "table" and r.o[i]
  if type(e) ~= "table" or not tonumber(e.sn) or e.sn < 1 or not tonumber(e.s) then return nil end
  return e.s / e.sn, e.sn, tonumber(e.need)
end
-- the whole quest: seconds its objectives took, at the pace they were timed, and the steps timed; nil until every one of them is
function R.WorkSecs(id)
  local r = Rec(id)
  if not r or type(r.o) ~= "table" or not tonumber(r.on) then return nil end
  local secs, n, k = 0, 0, 0
  for _, e in pairs(r.o) do
    if type(e) == "table" and tonumber(e.sn) and e.sn >= 1 and tonumber(e.s) and tonumber(e.need) then
      secs, n, k = secs + e.s / e.sn * e.need, n + e.sn, k + 1
    end
  end
  if k < r.on then return nil end
  return secs, n, r.wl
end

function R.Count()
  local n = 0
  for _ in pairs(Store()) do n = n + 1 end
  return n
end

local function Prune()
  local s, ids = Store(), {}
  for id, r in pairs(s) do
    if type(id) ~= "number" or type(r) ~= "table" then s[id] = nil else ids[#ids + 1] = id end
  end
  if #ids > MAX_QUESTS then
    table.sort(ids)
    for i = 1, #ids - MAX_QUESTS do s[ids[i]] = nil end -- the oldest content goes first
  end
end

---------------------------------------------------------------------------
-- What a quest giver really offers you. Every database, the game's own cache too, said Sticks and Bones (Brill) opens at 4, but a
-- mage at 6 couldn't take it (23 December 2026): so when you open a giver's window and a quest Sunstone would send you for isn't
-- in its list, that quest waits until your next level (NS.cdb.notyet; Engine.QuestReq), or until you see it offered.
---------------------------------------------------------------------------
local function Offered(greeting)
  local out = {}
  if greeting then
    if not (GetNumAvailableQuests and GetAvailableQuestInfo) then return nil end
    for i = 1, GetNumAvailableQuests() or 0 do
      local id = select(5, GetAvailableQuestInfo(i))
      if type(id) ~= "number" or id <= 0 then return nil end -- (can't tell which: nothing is learned from this window)
      out[id] = true
    end
    return out
  end
  if not (C_GossipInfo and C_GossipInfo.GetAvailableQuests) then return nil end
  local list = C_GossipInfo.GetAvailableQuests()
  if type(list) ~= "table" then return nil end
  for _, q in ipairs(list) do
    if type(q) ~= "table" or type(q.questID) ~= "number" then return nil end
    out[q.questID] = true
  end
  return out
end

-- The next part of a chain comes a moment after the part before it is handed in, and the giver's window can be back before it's in the list
-- (A New Plague, the user's own mage, 23 December 2026: marked as "not at 9", taken at 9 a moment later). So nothing is learned about it just then.
R.JUSTNOW = 60
local handed = {} -- [quest] = when you handed it in
local function JustOpened(id)
  local E = NS.Engine
  for _, field in ipairs({ { "preQuestSingle", 6 }, { "preQuestGroup", 7 } }) do
    local l = E.QuestField(id, field[1], field[2])
    for _, p in pairs(type(l) == "table" and l or {}) do if handed[p] and GetTime() - handed[p] < R.JUSTNOW then return true end end
  end
  for p, at in pairs(handed) do if GetTime() - at < R.JUSTNOW and E.Q("Quest", p, "nextQuestInChain") == id then return true end end
  return false
end
function R.HandedIn(id) if type(id) == "number" then handed[id] = GetTime() end end
function R.GotIt(id) -- offered to you, or taken: whatever was noted about it is wrong
  local n = NS.cdb and NS.cdb.notyet
  if type(n) == "table" and id and n[id] then n[id] = nil end
end

R.Offered = Offered
function R.AtGiver(greeting)
  local E, offered = NS.Engine, Offered(greeting)
  local g = NS.GUID("npc")
  local npc = type(g) == "string" and g:match("^Creature%-") and tonumber((select(6, strsplit("-", g))))
  if not (offered and npc and NS.cdb) then return end
  NS.cdb.notyet = type(NS.cdb.notyet) == "table" and NS.cdb.notyet or {}
  local not_, level, changed, log = NS.cdb.notyet, UnitLevel("player") or 1, false, E.Log()
  for id, at in pairs(not_) do if offered[id] or log[id] or type(at) ~= "number" or at < level then not_[id] = nil changed = changed or offered[id] end end
  local name = E.NpcName(npc)
  local ask = {}
  local starts = E.Q("Npc", npc, "questStarts")
  for _, id in pairs(type(starts) == "table" and starts or {}) do ask[id] = true end
  local goal = NS.cdb.goal
  for _, l in ipairs({ NS.XPRun and NS.XPRun.List() or {}, type(goal) == "table" and type(goal.quests) == "table" and goal.quests or {} }) do
    for _, id in ipairs(l) do
      if type(id) == "number" and not ask[id] then
        local _, who, item = E.QuestStart(id)
        if who and who == name and not item then ask[id] = true end
      end
    end
  end
  for id in pairs(ask) do
    if type(id) == "number" and not offered[id] and not not_[id] and not log[id] and not E.Past(id) and E.QuestReq(id) <= level and E.QuestOK(id) then
      local chain = E.Chain(id)
      if chain and #chain == 0 and not JustOpened(id) then
        not_[id], changed = level, true
        local routed = false
        for _, s in ipairs(NS.Route and NS.Route.stops or {}) do if s.key == id .. ":pickup" then routed = true end end
        if routed then NS.Print(string.format("%s hasn't got \"%s\" for you yet. Sunstone will look again at level %d.", name or "This quest giver", E.QuestName(id), level + 1)) end
      end
    end
  end
  if changed then
    if NS.QuestPins and NS.QuestPins.Refresh then NS.Safe("quest pins", NS.QuestPins.Refresh) end
    if NS.XPRun and NS.XPRun.Again then NS.XPRun.Again(1) end
    if NS.Route and NS.Route.Compute then NS.Safe("route", NS.Route.Compute, true) end
  end
end

function R:Init()
  NS.Safe("quest record", Prune)
  NS.On("QUEST_TURNED_IN", function(id) R.HandedIn(id) end)
  NS.On("GOSSIP_SHOW", function() NS.Safe("quests offered", R.AtGiver) end)
  NS.On("QUEST_GREETING", function() NS.Safe("quests offered", R.AtGiver, true) end)
  NS.On("QUEST_DETAIL", function()
    local id = GetQuestID and GetQuestID()
    if type(id) == "number" and id > 0 then
      R.GotIt(id)
      NS.Safe("quest record", Mark, id, "s")
      NS.Safe("quest record", Rewards, id)
      R.detail = { id, GetTime() }
      C_Timer.After(1, function() if GetQuestID and GetQuestID() == id then NS.Safe("quest record", Rewards, id) end end)
    end
  end)
  NS.On("QUEST_ACCEPTED", function(a, b)
    local id = type(b) == "number" and b or a
    if type(id) ~= "number" then return end
    places = nil
    R.GotIt(id)
    C_Timer.After(1, function() NS.Safe("quest record", FromLog, id) end)
  end)
  local function Ending()
    local id = GetQuestID and GetQuestID()
    if type(id) == "number" and id > 0 then NS.Safe("quest record", Mark, id, "f") places = nil end
  end
  NS.On("QUEST_COMPLETE", function()
    Ending()
    local id = GetQuestID and GetQuestID()
    if type(id) == "number" and id > 0 then
      NS.Safe("quest record", Rewards, id)
      C_Timer.After(1, function() if GetQuestID and GetQuestID() == id then NS.Safe("quest record", Rewards, id) end end)
    end
  end)
  NS.On("QUEST_PROGRESS", function()
    Ending()
    local id = GetQuestID and GetQuestID()
    if type(id) == "number" and id > 0 then
      NS.Safe("quest record", Needs, id)
      C_Timer.After(1, function() if GetQuestID and GetQuestID() == id then NS.Safe("quest record", Needs, id) end end)
    end
  end)
  NS.On("QUEST_LOG_UPDATE", function() NS.Debounce("quest record", 0.4, R.Look) end)
  for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do NS.On(ev, function() related = nil end) end
  NS.On("GROUP_ROSTER_UPDATE", function() R.Break("group") end)
end
