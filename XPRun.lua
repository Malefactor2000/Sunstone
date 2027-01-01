-- Sunstone: XP runs (the XP & Route tab). With picking up switched on, the route isn't only what's in your log: the quests near you that pay
-- best for the extra time they take are picked up, done and handed in on the same round, in the shortest order. Which ones is yours to say:
-- every quest has On / Off. New ones that open up as you hand things in join by themselves. Information only: it accepts nothing.
-- Quests are weighed by XP with their gold and gear counted in (X.Worth); the ones in your log that aren't worth the time are left off
-- the round and listed, and the next quest hub says where to go when these run out. Abandoning: only from its button, after the
-- game's own "are you sure" (the user asked for it, 13 December 2026).

local _, NS = ...
local X = NS.Module("XPRun")
NS.XPRun = X
local E, R = NS.Engine, NS.Route
local C = NS.C
local I = "Interface\\Icons\\"

X.MAX = 20          -- quests to pick up at once
X.LOG = 40          -- quests the log holds in Forever (the game says so itself; this is for when it doesn't)
X.SPARE = 6         -- of those, slots kept free. With more free than that a quest nobody's in a hurry for just waits in the log
X.FLOOR = 0.75      -- one has to pay at least this share of what plain killing pays for the time
X.LENGTHS = { 30, 60, 90, 150 } -- minutes a round may take
X.QUICK = 150       -- seconds: one this quick is worth it even when the round is full
X.FAR = 2200        -- yards: that far from where it was chosen, the choice is made afresh
local FRESH = 420   -- seconds the list of quests near you is good for
local DETOUR = 1.3  -- walking goes around things
local RUN = 7       -- yards a second

local function List(t) return type(t) == "table" and t or {} end
local function Cfg() return NS.cdb.route end
function X.On() return Cfg().run == true end
local function Picks() local c = Cfg(); if type(c.picks) ~= "table" then c.picks = {} end return c.picks end
local function Set(key) local c = Cfg(); if type(c[key]) ~= "table" then c[key] = {} end return c[key] end
local function Guided() return X.On() and NS.LevelGuide ~= nil and (NS.LevelGuide.Following() or NS.LevelGuide.Waiting()) end
X.Guided = Guided
function X.Want(qid) return List(Cfg().wantPick)[qid] == true end
function X.Never(qid) return List(Cfg().noPick)[qid] == true end

local function Done(qid) return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(qid) end
local function LogIds() local out = {} for _, q in ipairs(R.Quests()) do out[q.id] = q end return out end

-- Switched on long ago, and outgrown since: two levels on, one that's well below you is judged like any other again. Without this, "Go" on a quest hub
-- at level 16 still sent a level 22 to Kolkar Leaders and Centaur Bracers, ahead of everything else and with no XP for the kills (the user,
-- 1 January 2027). One you switched on by itself holds longer, and for as long as it gives you an upgrade.
X.LAPSE, X.BELOW, X.BELOWOWN = 2, 3, 5
local function Unwant(qid) for _, key in ipairs({ "wantPick", "wantAt", "wantL", "wantHub" }) do if type(Cfg()[key]) == "table" then Cfg()[key][qid] = nil end end end
function X.Lapse()
  local L, gone = UnitLevel("player") or 1, {}
  if type(Cfg().wantPick) ~= "table" or L >= 60 then return gone end
  for qid in pairs(Cfg().wantPick) do
    local since, lvl = List(Cfg().wantL)[qid], E.QuestLevel(qid) or 0
    local mine = since ~= nil and not List(Cfg().wantHub)[qid] -- (from before the level was kept: nobody knows)
    if lvl > 0 and (not since or L - since >= X.LAPSE) and L - lvl >= (mine and X.BELOWOWN or X.BELOW) then
      local w = mine and X.Worth(qid, 0) or {}
      if not w.up then gone[#gone + 1] = qid end
    end
  end
  if #gone == 0 then return gone end
  table.sort(gone)
  local names = {}
  for _, qid in ipairs(gone) do Unwant(qid) if not Done(qid) and not LogIds()[qid] then names[#names + 1] = E.QuestName(qid) end end
  if #names > 0 then
    local more = #names - 4
    NS.Print(string.format("%d quest%s you switched on a while ago (a quest hub's Go counts) %s well below your level now, so the route stops going out of its way for %s: %s%s. Switch one on again to do it anyway.",
      #names, #names == 1 and "" or "s", #names == 1 and "is" or "are", #names == 1 and "it" or "them", table.concat(names, ", ", 1, math.min(4, #names)), more > 0 and string.format(" and %d more", more) or ""))
  end
  R.sig = nil
  if Cfg().enabled then R.Compute(true) end
  return gone
end

-- The quests to pick up now: the ones you switched on yourself, then the run's own. Never one that's in the log or done.
function X.List()
  local out, seen, log = {}, {}, LogIds()
  local function Add(qid)
    if type(qid) == "number" and not seen[qid] and not log[qid] and not Done(qid) then seen[qid] = true; out[#out + 1] = qid end
  end
  local mine = {}
  for qid, on in pairs(List(Cfg().wantPick)) do if on then mine[#mine + 1] = qid end end
  table.sort(mine)
  for _, qid in ipairs(mine) do if not Guided() or NS.LevelGuide.WantNow(qid) then Add(qid) end end
  if Guided() then for _, qid in ipairs(NS.LevelGuide.Picks()) do Add(qid) end -- (the leveling guide's step instead of the run's own choice)
  elseif X.On() then for _, qid in ipairs(Picks()) do if not X.Never(qid) then Add(qid) end end end
  return out
end
function X.Picked(qid)
  for _, id in ipairs(X.List()) do if id == qid then return true end end
  return false
end
-- A quest in the log belongs to the run unless you switched it off (elite ones and far ones stay out until you switch them on)
function X.InRun(qid)
  if not X.On() then return false end
  if Guided() then return NS.LevelGuide.InStep(qid) end
  local t = Cfg().runLog
  return type(t) ~= "table" or t[qid] == true
end
function X.Key() -- what the route's plan depends on
  return (X.On() and "run" or "") .. table.concat(X.List(), ",")
end

---------------------------------------------------------------------------
-- Which ones: the XP they give for the extra time they take on your round (a background job)
---------------------------------------------------------------------------
local function Dist(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
local function Walk(a, b) return Dist(a, b) * DETOUR / RUN end

-- The cheapest places in a round (list of spots, 1 = where you are) for a quest's stops, in the order they have to come
-- -> extra seconds, where: { { position, spot }, ... }
local function Insert(seq, nodes)
  local round, extra, from = {}, 0, 1
  for k = 1, #seq do round[k] = seq[k] end
  local function Put(nd, after)
    local bc, bp, bs
    for _, c in ipairs(nd.cands) do
      for p = after, #round do
        local a, b = round[p], round[p + 1]
        local t = Walk(a, c) + (b and (Walk(c, b) - Walk(a, b)) or 0)
        if not bs or t < bs then bc, bp, bs = c, p, t end
      end
    end
    if not bc then return nil end
    table.insert(round, bp + 1, bc)
    extra = extra + bs + (nd.work or 0)
    return bp + 1
  end
  local last = 1
  for _, nd in ipairs(nodes) do
    if nd.kind == "pickup" then from = Put(nd, 1); last = from or 1
    elseif nd.kind == "obj" then
      local p = Put(nd, from or 1)
      if p then last = p <= last and last + 1 or p end
    else Put(nd, last) end
  end
  return extra, round
end
X.Insert = Insert

local function LogRoom()
  local most = (C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()) or X.LOG
  local n = 0
  for _ in pairs(LogIds()) do n = n + 1 end
  return math.max(0, (tonumber(most) or X.LOG) - n)
end
X.LogRoom = LogRoom
-- Room to take one along that isn't for now? The log holds 40, and taking it while you're there saves the way back (the user, 25 December 2026:
-- told to leave quests it sent them back for later, and to drop 15 with half the log empty).
function X.Room(more) return LogRoom() - (more or 0) > X.SPARE end
function X.CanWait(qid) -- one you'd still want when you get to it: about your level, or a bit over
  local lvl, L = E.QuestLevel(qid) or 0, UnitLevel("player") or 1
  return X.Room() and (lvl <= 0 or lvl >= L - 4 and lvl <= L + 5) and not E.QuestElite(qid)
end

local function Fresh()
  local c = E.cache.xp
  if not c or c.level ~= UnitLevel("player") or time() - (c.t or 0) > FRESH or c.stale then return false end
  local y = c.from and E.Yards(c.from)
  return not y or y <= 900
end

function X.Ready() return E.cache.xp ~= nil end
function X.Busy() return E.Busy("xp quests") or E.Busy("xp run") end

-- killing at your level: XP a second, for what's not worth the walk
local function KillRate()
  local L = UnitLevel("player") or 1
  local pace = NS.Farm and NS.Farm.Pace and NS.Farm.Pace() or 60
  return E.KillXP(L, L) / math.max(12, pace)
end

function X.Choose(afresh)
  X.Lapse()
  if not X.On() or X.Busy() or Guided() then return end
  if not Fresh() then
    E.FindQuests(function(res)
      res.from = E.Here()
      NS.Safe("xp run", X.Choose, afresh)
      if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
    end)
    return
  end
  local here = R.HereNow and R.HereNow()
  if not here then return end
  local rows = E.cache.xp.rows or {}
  E.Job("xp run", function()
    local log, L = LogIds(), UnitLevel("player") or 1
    -- what's in the log already: worth doing on this round?
    local mine, drop = {}, {}
    X.judged = nil
    for _, e in ipairs(X.Judge()) do if e.drop or e.wait then drop[e.id] = true end end -- (not worth the time now: left off the round)
    for _, r in ipairs(rows) do
      if r.inLog and not r.elite and r.mins <= 45 and not drop[r.id] then mine[r.id] = true end
    end
    for id, q in pairs(log) do if R.Finished(q) then mine[id] = true end end
    -- the round without pickups, in its order
    local seq = { { wx = here.wx, wy = here.wy } }
    for _, s in ipairs(R.stops or {}) do
      local qid = s.node.quest and s.node.quest.id
      if not qid or log[qid] then seq[#seq + 1] = s end
    end
    local function Nodes(id)
      local nodes, e, u = {}, {}, {}
      local ok = R.QuestNodes(id, here, nodes, e, u)
      if ok and #e == 0 and #u == 0 and #nodes >= 2 then return nodes end
    end
    local cands, byId = {}, {}
    for _, r in ipairs(rows) do
      E.Yield()
      if not r.inLog and not r.elite and not X.Never(r.id) and not log[r.id] and #cands < 60 then
        local nodes = Nodes(r.id)
        if nodes then
          local kills = 0
          for _, nd in ipairs(nodes) do kills = kills + (nd.kills or 0) * E.KillXP(L, math.min(L, nd.ml or r.level)) end
          local c = { id = r.id, nodes = nodes, xp = (r.worth or r.xp) + kills, quest = r.xp }
          cands[#cands + 1] = c
          byId[r.id] = c
        end
      end
    end
    local out, room = {}, math.min(X.MAX, LogRoom())
    local total, most = 0, X.Length() * 60 -- the time the round takes as it stands
    for k = 2, #seq do total = total + Walk(seq[k - 1], seq[k]) + ((seq[k].node and seq[k].node.work) or 0) end
    local function Take(c, extra, round)
      out[#out + 1] = c.id
      c.taken, c.extra, seq = true, extra, round
      total = total + extra
    end
    -- the ones you asked for come first, then the ones already chosen (a plan that keeps changing its mind is no plan)
    for qid in pairs(List(Cfg().wantPick)) do
      local c = byId[qid]
      if c and not c.taken then local ex, ro = Insert(seq, c.nodes); c.taken, c.extra, seq, total = true, ex, ro, total + ex end
    end
    if not afresh then
      for _, qid in ipairs(Picks()) do
        local c = byId[qid]
        if c and not c.taken and #out < room then local ex, ro = Insert(seq, c.nodes); Take(c, ex, ro) end
      end
    end
    local floor = KillRate() * X.FLOOR
    while #out < room do
      local bc, be, br, bv
      for _, c in ipairs(cands) do
        if not c.taken then
          E.Yield()
          local extra, round = Insert(seq, c.nodes)
          local v = c.xp / math.max(20, extra)
          if (total + extra <= most or extra <= X.QUICK) and (not bv or v > bv) then bc, be, br, bv = c, extra, round, v end
        end
      end
      if not bc or bv < floor then break end
      Take(bc, be, br)
    end
    -- the log is what stopped it: how well the best one left out pays (a minute), so slow quests in the log can make room
    local bestLeft
    if #out >= room then
      for _, c in ipairs(cands) do
        if not c.taken then
          E.Yield()
          local extra = Insert(seq, c.nodes)
          local v = c.xp / math.max(20, extra) * 60
          if v >= floor * 60 and (not bestLeft or v > bestLeft) then bestLeft = v end
        end
      end
    end
    local extra = {}
    for _, c in ipairs(cands) do if c.extra then extra[c.id] = c.extra end end
    return { picks = out, log = mine, extra = extra, at = here, bestLeft = bestLeft }
  end, function(res)
    if not res or not X.On() then return end
    Cfg().picks, Cfg().runLog = res.picks, res.log
    X.extra, X.at, X.chosenAt, X.level, X.bestLeft = res.extra, res.at, GetTime(), UnitLevel("player"), res.bestLeft
    X.judged = nil
    if Cfg().enabled then R.sig = nil; R.Compute(true) end
    R.UpdatePanel()
    if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
  end)
end

-- something changed that opens or closes quests: look again, soon
function X.Again(delay, afresh)
  if not X.On() then return end
  NS.Debounce("xp run", delay or 4, function()
    if E.cache.xp then E.cache.xp.stale = true end
    NS.Safe("xp run", X.Choose, afresh)
  end)
end

---------------------------------------------------------------------------
-- What a quest is worth. XP first, but gold and gear count too: you need the money for your training and the gear to keep
-- killing fast. All of it in XP, so one number compares any two quests:
--  · gold at the rate quests about your level pay XP for their money (Questie / Classic's quest data): three quarters of that while
--    your training (now and the next few levels) costs more than you have, a quarter once you can pay for it;
--  · a gear upgrade by how much it adds to what you wear, as a share of a level's XP;
--  · a quest that opens a next one gets part of that one's XP.
-- The Quests tab's route order changes the mix: XP = XP only, Rewards = gold and gear count double.
---------------------------------------------------------------------------
X.MONEY_SHORT = 0.75 -- money while you can't pay for your training yet
X.MONEY_SPARE = 0.25 -- money once you can
X.GEAR = 0.6         -- an upgrade that adds a share s to what you wear counts as GEAR x s of a level's XP (s at most a half)
X.NEXT = 0.35        -- the share of the next quest's XP a quest that opens it gets
X.DROP = 0.5         -- a quest in your log paying less than this share of what killing would in its time isn't worth keeping
X.CROWD = 0.6        -- log full: one paying less than this share of the best quest left out for room isn't either
X.HUB_R = 400        -- yards: quest givers this close together are one place
X.LOW = 7            -- levels below you from which a quest pays only a fraction of its XP
X.OVERSEAS = 20      -- minutes a quest on the other continent costs for the boat or zeppelin (half of there and back)

-- a quest's money: what it paid one of your characters (Forever's own quests are in no database), else the databases (Questie's
-- has none, so Sunstone's own, Classic's, is asked as well)
local function QuestMoney(qid)
  local paid = E.PaidMoney and E.PaidMoney(qid)
  if paid then return paid end
  local v = tonumber(E.Q("Quest", qid, "rewardMoney"))
  local own = NS.QuestDB and NS.QuestDB.own
  if not v and own and own.Quest then v = tonumber(own.Quest.Get(qid, "rewardMoney")) end
  return v
end
X.QuestMoney = QuestMoney

local rateMemo = {}
local function CopperXP(L) -- XP per copper, in the quests about your level
  local m = rateMemo[L]
  if m ~= nil then return m or nil end
  local sx, sm, n = 0, 0, 0
  for qid, e in pairs(E.QuestXPTable() or {}) do
    local lvl = type(e) == "table" and tonumber(e[1])
    local base = lvl and lvl >= L - 3 and lvl <= L + 3 and E.QuestXP(qid) -- (what it really paid, where one of yours did it)
    if base and base > 0 then
      local money = QuestMoney(qid)
      if money and money > 0 then sx, sm, n = sx + E.AdjustedXP(lvl, base, L), sm + money, n + 1 end
    end
  end
  m = n >= 8 and sm > 0 and sx > 0 and sx / sm or false
  rateMemo[L] = m
  return m or nil
end
X.CopperXP = CopperXP

-- copper your training still needs (what your trainer teaches now and at your next few levels, less what you have)
local shortMemo
function X.Shortfall()
  local now = GetTime()
  if shortMemo and now - shortMemo.t < 30 then return shortMemo.v, shortMemo.need end
  local need = 0
  local Gd = NS.Guide
  if Gd and Gd.Training and Gd.Cost then
    pcall(function()
      local t = Gd.Training()
      need = tonumber(t.cost) or 0
      for _, s in ipairs(t.soon or {}) do
        local c = Gd.Cost(s[3], s[4], s[1])
        if type(c) == "number" then need = need + c end
      end
    end)
  end
  local purse = GetMoney and tonumber(GetMoney()) or 0
  shortMemo = { t = now, v = math.max(0, need - purse), need = need }
  return shortMemo.v, need
end

-- the best gear upgrade among a quest's rewards (Upgrades.lua's scan)
local upIdx, upFrom
local function Upgrade(qid)
  local all = NS.Upgrades and NS.Upgrades.all
  if all ~= upFrom or not upIdx then
    upIdx, upFrom = {}, all
    for _, e in ipairs(all or {}) do
      for _, q in ipairs(e.quests or {}) do
        local id = type(q) == "table" and q.id
        if id and (e.gain or 0) > 0 and (not upIdx[id] or e.gain > upIdx[id].gain) then upIdx[id] = e end
      end
    end
  end
  return upIdx[qid]
end

-- xp: the quest's XP for you (kills on the way may be added); money: its copper, nil = the quest data's
-- -> { v = all of it in XP, xp, money, goldXP, gearXP, up = upgrade, nextXP, next = name of the quest it opens, short = training needs money }
function X.Worth(qid, xp, money)
  local L = UnitLevel("player") or 1
  xp = tonumber(xp) or 0
  money = (tonumber(money) or 0) > 0 and tonumber(money) or QuestMoney(qid) or 0
  money = math.max(0, money)
  local w = { xp = xp, money = money, goldXP = 0, gearXP = 0, nextXP = 0 }
  local rate = money > 0 and CopperXP(L)
  if rate then
    local short = X.Shortfall()
    local need = math.min(money, short)
    w.goldXP = (need * X.MONEY_SHORT + (money - need) * X.MONEY_SPARE) * rate
    w.short = short > 0 or nil
  end
  local up = Upgrade(qid)
  if up then
    local total = NS.Upgrades.GearTotal and NS.Upgrades.GearTotal() or 0
    local share = math.min(0.5, up.gain / math.max(total, 3 * L + 10))
    local level = UnitXPMax and tonumber(UnitXPMax("player")) or 0
    w.up, w.gearXP = up, X.GEAR * share * level
  end
  local nxt = tonumber(E.Q("Quest", qid, "nextQuestInChain"))
  if nxt and nxt > 0 and nxt ~= qid and not Done(nxt) then
    local base, lvl = E.QuestXP(nxt)
    if base and lvl and lvl <= L + 4 then
      w.nextXP = X.NEXT * E.AdjustedXP(lvl, base, L)
      w.next = E.QuestName(nxt)
    end
  end
  local mode = R.Optimize and R.Optimize() or "all"
  local rw = w.goldXP + w.gearXP
  w.v = xp + w.nextXP + (mode == "xp" and 0 or mode == "rewards" and 2 * rw or rw)
  return w
end

---------------------------------------------------------------------------
-- The quests in your log: worth keeping? Picking up every quest you pass fills the log with ones that cost more time than they
-- pay. Those are left off the XP run's round, and the XP & Route tab can abandon them (only when you click and say yes).
---------------------------------------------------------------------------
local function Progress(q) -- the share of the work still to do
  local objs = type(q.objectives) == "table" and q.objectives or {}
  if #objs == 0 then return 1 end
  local left = 0
  for _, o in ipairs(objs) do
    if not o.finished then
      local need, have = tonumber(o.numRequired) or 0, tonumber(o.numFulfilled) or 0
      left = left + (need > 0 and math.max(0, need - have) / need or 1)
    end
  end
  return left / #objs
end

-- seconds the route spends on a quest (its stops taken out and the walk joined up again), and the kills on them; nil = not on it
local function OnRound(qid, here)
  local stops = R.stops or {}
  if #stops == 0 or not here then return nil end
  local with, without, work, kills, mine = 0, 0, 0, 0, false -- (kills: the XP of them, by the creatures' own level)
  local a, b = here, here
  for _, s in ipairs(stops) do
    local q = s.node.quest
    with = with + Walk(a, s); a = s
    if type(q) == "table" and q.id == qid and s.node.kind ~= "sell" and s.node.kind ~= "travel" then
      mine, work = true, work + (s.node.work or 0)
      kills = kills + (s.node.kills or 0) * E.KillXP(UnitLevel("player") or 1, math.min(UnitLevel("player") or 1, s.node.ml or s.node.ql or 60))
    else
      without = without + Walk(b, s); b = s
    end
  end
  if not mine then return nil end
  return math.max(0, with - without) + work, kills
end

local function Overseas(qid) -- its objectives or its turn-in on another continent
  local spots = E.ObjectiveSpots(qid)
  for _, pts in ipairs(spots or {}) do
    local c = E.Centroid(pts)
    if c and E.Yards(nil, c) == math.huge then return true end
  end
  local fin = E.Q("Quest", qid, "finishedBy")
  for _, id in ipairs(type(fin) == "table" and type(fin[1]) == "table" and fin[1] or {}) do
    local pt = E.Points("Npc", id)[1]
    if pt then return E.Yards(nil, pt) == math.huge end
  end
  return false
end

local function Special(qid) -- class and profession quests are never called not worth it
  local cl = tonumber(E.Q("Quest", qid, "requiredClasses"))
  if cl and cl > 0 then return true end
  return E.Q("Quest", qid, "requiredSkill") ~= nil
end

local function Comma(n)
  n = math.floor(n + 0.5)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end
local function Money(c) return NS.Money and NS.Money(math.floor((c or 0) + 0.5)) or tostring(c) end

-- With the leveling guide on, by its plan instead: what the plan never comes back to is to go even with room in the log, and each says why. What only
-- may be in the way (soft) stays unless you say Drop, or your log is nearly full.
X.NEARLY = 0.5 -- a quest with less than this left to do is kept unless you say so
function X.JudgeGuided(now)
  local Lg = NS.LevelGuide
  if not Lg.Now() then return X.judged or {} end -- (between two steps: as it was)
  local keep, group = Set("keep"), Set("dropGroup")
  local log, inLog, out, tight = R.Quests(), {}, {}, not X.Room()
  for _, q in ipairs(log) do inLog[q.id] = true end
  for id in pairs(keep) do if not inLog[id] then keep[id] = nil end end
  for id in pairs(group) do if not inLog[id] then group[id] = nil end end
  for _, q in ipairs(log) do
    local id, why, kind, soft = q.id, nil, nil, nil
    if q.failed then why, kind = "Failed: it can only be abandoned now (and taken again, if its giver offers it).", "failed"
    elseif not (q.complete or (R.Finished and R.Finished(q))) and not Special(id) and not X.Want(id) then
      why, kind, soft = Lg.Outlived(id, q)
      local w = why and X.Worth(id, 0)
      if why then
        local left, leads, _, _, item = Progress(q), Lg.LeadsTo(id), E.QuestStart(id)
        if w.up then why, soft = why .. " But it gives you an upgrade: " .. (w.up.name or "?") .. ".", true
        elseif leads then why, soft = why .. " But it leads to " .. leads .. ".", true end
        if type(item) == "number" then why, soft = why .. " Something you looted started it, so you may not be able to get it again.", true end
        if left < 1 then why = why .. string.format(" You've done %d%% of it.", math.floor((1 - left) * 100 + 0.5)) end
        if left < X.NEARLY then soft = true end
      end
    end
    if why then
      local drop
      if soft then drop = group[id] == true or tight and not keep[id] and kind ~= "group" else drop = not keep[id] end
      out[#out + 1] = { id = id, title = q.title or E.QuestName(id), level = q.level, why = why, kind = kind, drop = drop, kept = not drop, soft = soft }
    end
  end
  table.sort(out, function(a, b)
    if a.drop ~= b.drop then return a.drop end
    return (a.title or "") < (b.title or "")
  end)
  X.judged, X.judgedAt = out, now + 8 -- (the plan changes with your steps, not by the second)
  return out
end

-- -> list of { id, title, level, why, kind = "slow" | "low" | "far" | "crowd" | "failed" | "group", drop = true when it's to go,
--              wait = it stays in the log, off the round: there's room, kept = you said keep, xp, mins }
function X.Judge()
  local now = GetTime()
  if X.judged and now - (X.judgedAt or 0) < 2 then return X.judged end
  if Guided() then return X.JudgeGuided(now) end
  local L = UnitLevel("player") or 1
  local here = R.HereNow and R.HereNow()
  local c = E.cache.xp
  local info = {}
  for _, r in ipairs(c and c.rows or {}) do if r.inLog then info[r.id] = r end end
  local perMin = KillRate() * 60
  local keep, group = Set("keep"), Set("dropGroup")
  local focus = type(Cfg().focus) == "table" and Cfg().focus.id
  local goal = {}
  local g = NS.cdb.goal
  for _, id in ipairs(type(g) == "table" and type(g.quests) == "table" and g.quests or {}) do goal[id] = true end
  local log, inLog = R.Quests(), {}
  for _, q in ipairs(log) do inLog[q.id] = true end
  for id in pairs(keep) do if not inLog[id] then keep[id] = nil end end
  for id in pairs(group) do if not inLog[id] then group[id] = nil end end
  local full, tight, best = LogRoom() == 0, not X.Room(), X.bestLeft
  local out = {}
  for _, q in ipairs(log) do
    local qid, why, kind = q.id, nil, nil
    local xp, mins, w = 0, nil, nil
    if q.failed then
      why, kind = "Failed: it can only be abandoned now (and taken again, if its giver offers it).", "failed"
    elseif not (q.complete or (R.Finished and R.Finished(q))) and qid ~= focus and not goal[qid] and not Special(qid) then
      local v = R.QuestValue(qid)
      xp = (v.xp or 0) > 0 and v.xp or (info[qid] and info[qid].xp) or 0
      local secs, kills = OnRound(qid, here)
      local overseas
      if secs then mins = secs / 60
      elseif info[qid] then
        mins = info[qid].mins * (0.3 + 0.7 * Progress(q))
        overseas = Overseas(qid)
        if overseas then mins = mins + X.OVERSEAS end
      end
      local killXP = kills or 0
      w = X.Worth(qid, xp + killXP, v.money)
      local lvl = tonumber(q.level) or E.QuestLevel(qid)
      do
        local rate = mins and mins > 0 and w.v / mins
        local paid = Comma(xp) .. " XP" .. (w.money > 0 and (" and " .. Money(w.money)) or "")
        if lvl and lvl > 0 and lvl <= L - X.LOW and not w.up then -- (far below you, unless it gives you an upgrade)
          why, kind = string.format("%d levels below you: it pays %s now, for about %d min.", L - lvl, paid, math.floor((mins or 0) + 0.5)), "low"
          if not mins then why = string.format("%d levels below you: it pays only %s now.", L - lvl, paid) end
        elseif rate and rate < perMin * X.DROP then
          why = string.format("%s for about %d min%s: killing pays about %s XP in that time.", paid, math.floor(mins + 0.5),
                              secs and " on your round" or overseas and ", most of it getting to the other continent" or "", Comma(perMin * mins))
          kind = "slow"
        elseif rate and full and best and rate < best * X.CROWD then
          why, kind = string.format("Your log is full, and quests near you pay far better for the time (%s for about %d min here).", paid, math.floor(mins + 0.5)), "crowd"
        elseif E.QuestElite(qid) and (lvl or 0) >= L - 2 then
          why, kind = "Elite: it needs a group, or a few more levels.", "group"
        end
      end
    end
    if why then
      local drop, wait
      if kind == "group" then drop = group[qid] == true
      elseif keep[qid] then drop = false
      elseif tight or kind == "failed" then drop = true
      else drop, wait = false, true end
      out[#out + 1] = { id = qid, title = q.title or E.QuestName(qid), level = q.level, why = why, kind = kind, drop = drop, wait = wait, kept = not drop and not wait,
                        xp = xp, mins = mins, w = w }
    end
  end
  table.sort(out, function(a, b)
    if a.drop ~= b.drop then return a.drop end
    if a.wait ~= b.wait then return a.wait == true end
    return (a.title or "") < (b.title or "")
  end)
  X.judged, X.judgedAt = out, now
  return out
end
function X.Drops()
  local out = {}
  for _, e in ipairs(X.Judge()) do if e.drop then out[#out + 1] = e end end
  return out
end
function X.Dropping(qid) -- -> to go / it can wait
  for _, e in ipairs(X.judged or {}) do if e.id == qid then return e.drop, e.wait end end
  return false
end
function X.KeepToggle(e)
  if e.soft then
    Set("dropGroup")[e.id] = not e.drop or nil
    Set("keep")[e.id] = e.drop or nil
  elseif e.kind == "group" then Set("dropGroup")[e.id] = not e.drop or nil
  else Set("keep")[e.id] = (e.drop or e.wait) or nil end
  X.judged = nil
  X.Again(1)
  if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
end

-- Abandoning: the game's own abandon, one quest after another, only from the button and the "are you sure" that follows
local function AbandonOne(qid)
  local L = C_QuestLog
  if L and L.SetSelectedQuest and L.SetAbandonQuest and L.AbandonQuest then
    L.SetSelectedQuest(qid); L.SetAbandonQuest(); L.AbandonQuest()
    return true
  end
  local i = L and L.GetLogIndexForQuestID and L.GetLogIndexForQuestID(qid)
  if i and SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
    SelectQuestLogEntry(i); SetAbandonQuest(); AbandonQuest()
    return true
  end
end
function X.Abandon(ids)
  if type(ids) ~= "table" then return end
  local log, n = LogIds(), 0
  for _, qid in ipairs(ids) do
    if log[qid] then
      local ok, did = pcall(AbandonOne, qid)
      if ok and did then
        n = n + 1
        if not log[qid].failed then Set("noPick")[qid] = true end -- (the run won't send you back for it; a failed one can be taken again)
        Unwant(qid)
      end
    end
  end
  C_Timer.After(2, function()
    local still, left = LogIds(), {}
    for _, qid in ipairs(ids) do if still[qid] then left[#left + 1] = still[qid].title or E.QuestName(qid) end end
    local gone = #ids - #left
    if gone > 0 then NS.Print(string.format("abandoned %d quest%s: more room for better ones.", gone, gone == 1 and "" or "s")) end
    if #left > 0 then NS.Print("the game kept " .. table.concat(left, ", ") .. ": abandon " .. (#left == 1 and "it" or "them") .. " from your quest log (L).") end
    X.judged = nil
    R.sig = nil
    if Cfg().enabled then R.Compute(true) end
    R.UpdatePanel()
    X.Again(2)
    if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
  end)
  return n
end
X.KINDS = { failed = "failed", low = "outgrown", far = "off your plan", slow = "slow for what it pays", crowd = "taking room", group = "elite" }
-- A level up with the guide on: said once there are a few more to abandon than the last time it was said
function X.TellDrops()
  if not Guided() or (InCombatLockdown and InCombatLockdown()) then return end
  X.judged = nil
  local drops, names = X.Drops(), {}
  local told = math.min(tonumber(Cfg().dropsTold) or 0, #drops)
  Cfg().dropsTold = told
  if #drops < told + 3 then return end
  Cfg().dropsTold = #drops
  for k = 1, math.min(3, #drops) do names[k] = drops[k].title end
  NS.Print(string.format("your plan has no more use for %d quests in your log (%s%s). XP & Route says why for each, and can abandon them.", #drops, table.concat(names, ", "), #drops > 3 and ", ..." or ""))
end
function X.ConfirmAbandon(list)
  list = list or X.Drops()
  if #list == 0 then return end
  local names, ids = {}, {}
  for i, e in ipairs(list) do
    ids[#ids + 1] = e.id
    if i <= 12 then names[#names + 1] = (e.title or ("quest " .. e.id)) .. (X.KINDS[e.kind] and " (" .. X.KINDS[e.kind] .. ")" or "") end
  end
  if #list > 12 then names[#names + 1] = string.format("and %d more", #list - 12) end
  local text = string.format("Abandon %d quest%s? What you've done on them and their quest items are lost.\n\n%s", #list, #list == 1 and "" or "s",
                             table.concat(names, "\n"))
  if not (StaticPopupDialogs and StaticPopup_Show) then
    NS.Print("can't ask first here, so nothing was abandoned.")
    return
  end
  StaticPopupDialogs.SUNSTONE_ABANDON = StaticPopupDialogs.SUNSTONE_ABANDON or {
    text = "%s", button1 = ABANDON_QUEST_ABBREV or "Abandon", button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) X.Abandon(data) end,
    timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
  }
  StaticPopup_Show("SUNSTONE_ABANDON", text, nil, ids)
end

local function Waits() local out = {} for _, e in ipairs(X.Judge()) do if e.wait then out[#out + 1] = e end end return out end
X.Waits = Waits
function X.DropRow()
  local all = X.Judge()
  if #all == 0 then return nil end
  local drops, waits = X.Drops(), Waits()
  local names = {}
  local show = #drops > 0 and drops or waits
  for i, e in ipairs(show) do if i <= 4 then names[#names + 1] = e.title end end
  if #show > 4 then names[#names + 1] = string.format("%d more", #show - 4) end
  local d
  if Guided() then return X.GuidedRow(all, drops, names) end
  if #drops > 0 then
    d = table.concat(names, ", ") .. (LogRoom() > X.SPARE and ". Failed, or marked Drop by you." or ". Your log is nearly full, and these pay little for the time they take, are far below you or failed.")
      .. " Abandon drops them from your log (it asks first)."
  elseif #waits > 0 then
    d = table.concat(names, ", ") .. string.format(". They pay little for the time they'd take now, so they're off the round. Your log has room for %d more: there's no need to drop any.", LogRoom())
  else
    d = "Everything it would leave out you've chosen to keep. The list says why each one is slow."
  end
  return { t = #drops > 0 and string.format("%d quest%s to drop", #drops, #drops == 1 and "" or "s")
             or #waits > 0 and string.format("%d quest%s can wait in your log", #waits, #waits == 1 and "" or "s") or "Quests you're keeping anyway",
           key = "xpdrop", tex = I .. "INV_Misc_Note_02", ring = #drops > 0 and "warn" or "good", d = d, page = X.DropPage,
           actLabel = #drops > 0 and "Abandon" or nil, act = #drops > 0 and function() X.ConfirmAbandon(drops) end or nil }
end
-- The same with the leveling guide on
local KIND = { { "failed", "failed" }, { "low", "outgrown" }, { "far", "far off your plan" }, { "slow", "slow for what they pay" }, { "group", "elite" } }
function X.GuidedRow(all, drops, names)
  local n, bits = {}, {}
  for _, e in ipairs(drops) do n[e.kind] = (n[e.kind] or 0) + 1 end
  for _, k in ipairs(KIND) do if n[k[1]] then bits[#bits + 1] = n[k[1]] .. " " .. k[2] end end
  if #drops == 0 then
    return { t = string.format("%d quest%s you could abandon", #all, #all == 1 and "" or "s"), key = "xpdrop", tex = I .. "INV_Misc_Note_02", ring = "good", dim = true, page = X.DropPage,
             d = "Not on your plan, but marked Keep. The list says what speaks for and against each one." }
  end
  return { t = string.format("%d quest%s to abandon", #drops, #drops == 1 and "" or "s"), key = "xpdrop", tex = I .. "INV_Misc_Note_02", ring = "warn", page = X.DropPage,
           d = "Your plan has no more use for " .. table.concat(names, ", ") .. " (" .. table.concat(bits, ", ") .. "). Click here for the reason for each. Abandon drops them from your log (it asks first).",
           actLabel = "Abandon", act = function() X.ConfirmAbandon(drops) end }
end
function X.DropPage()
  local all, rows = X.Judge(), {}
  local drops = X.Drops()
  local waits = Waits()
  local guided = Guided()
  rows[1] = { t = #drops > 0 and string.format("Abandon %d quest%s", #drops, #drops == 1 and "" or "s") or "Nothing to drop", still = true,
              tex = I .. "INV_Misc_Note_02", ring = #drops > 0 and "warn" or "good",
              d = #drops > 0 and "The ones marked Drop below. The game asks you to say yes first, and Sunstone won't send you back for them." 
                or guided and "Nothing below is marked Drop. Click Keep on one to mark it."
                or #waits > 0 and string.format("Your log has room for %d more quests. The ones marked Waits stay in it, off the round, until they pay or you're done with them.", LogRoom())
                or "Every quest below is marked Keep.",
              actLabel = #drops > 0 and "Abandon" or nil, act = #drops > 0 and function() X.ConfirmAbandon(drops) end or nil }
  for _, e in ipairs(all) do
    rows[#rows + 1] = { t = string.format("%s (%s)", e.title or "?", e.level or "?"), d = e.why, key = "xd" .. e.id, ring = e.drop and "warn" or "good", dim = not e.drop or nil,
                        actLabel = e.drop and "Drop" or e.wait and "Waits" or "Keep", act = function() X.KeepToggle(e) end,
                        page = NS.QuestFind and function() return NS.QuestFind.Page(e.id) end or nil }
  end
  rows[#rows + 1] = { t = "How it's judged", dim = true, still = true,
    d = guided and "By the leveling guide's plan. Whatever a step of it uses stays off this list, and so do class and profession quests, finished ones, "
      .. "ones too hard for you yet and ones you switched on yourself. Of the rest, those marked Drop are " .. NS.LevelGuide.FARBELOW .. " or more levels below you, for a dungeon you've outgrown, "
      .. "or slow for what they pay. Marked Keep to begin with: ones that still pay but are off your plan's way, more than half done, started by something you looted, "
      .. "or with a reward you'd want, their own or a later one's. Those go to Drop when your log is nearly full."
      or "What a quest still pays (its XP, plus its gold and gear counted as XP; see How quests are chosen on the XP run's page) against the minutes it still "
      .. "takes: the extra time on your round if it's on it, else the way there and back. Under half of what killing creatures your level pays in that time, it isn't "
      .. "worth doing now. Neither are quests " .. X.LOW .. " or more levels below you. They stay in your log, off the round: it holds " .. X.LOG .. ". Only with " .. X.SPARE
      .. " slots or fewer left are they marked Drop, and failed ones always are. Keep puts one back on the round. Elite ones are listed but kept unless you say Drop. Class and "
      .. "profession quests, ones with a gear upgrade, finished ones and the one you're routing alone are never on this list." }
  return { title = guided and "Quests to abandon" or #drops > 0 and "Quests to drop" or "Quests that can wait", icon = I .. "INV_Misc_Note_02", rows = rows, sub = "Click a quest's button to change it; Abandon asks first" }
end

---------------------------------------------------------------------------
-- The next quest hub: where the quest givers for your level stand together and pay best for the trip, when this place runs out
---------------------------------------------------------------------------
function X.Hubs()
  local c = E.cache.xp
  if not c then return {} end
  if X.hubMemo and X.hubMemo.c == c and X.hubMemo.key == X.Key() then return X.hubMemo.list end
  local log = LogIds()
  local all = {}
  for _, r in ipairs(c.rows or {}) do all[#all + 1] = r end
  for _, r in ipairs(c.far or {}) do all[#all + 1] = r end
  table.sort(all, function(a, b) return (a.rate or 0) > (b.rate or 0) end)
  local list = {}
  for _, r in ipairs(all) do
    if not r.inLog and not r.elite and r.p and not log[r.id] and not X.Never(r.id) and not Done(r.id) and not X.Picked(r.id) then
      local hub
      for _, h in ipairs(list) do
        local y = E.Yards(h.p, r.p)
        if y and y ~= math.huge and y <= X.HUB_R then hub = h; break end
      end
      if not hub then hub = { p = r.p, who = r.who, rows = {}, trip = r.trip or 0, v = 0, xp = 0, money = 0, work = 0, ups = 0 }; list[#list + 1] = hub end
      if #hub.rows < X.MAX then
        hub.rows[#hub.rows + 1] = r
        hub.trip = math.min(hub.trip, r.trip or hub.trip)
        hub.v, hub.xp = hub.v + (r.worth or r.xp or 0), hub.xp + (r.xp or 0)
        hub.money = hub.money + (r.w and r.w.money or 0)
        if r.w and r.w.up then hub.ups = hub.ups + 1 end
        hub.work = hub.work + math.max(1, (r.mins or 1) - (r.trip or 0))
      end
    end
  end
  local out = {}
  for _, h in ipairs(list) do
    if #h.rows >= 3 then
      h.mins = h.trip + h.work
      h.rate = h.v / math.max(1, h.mins)
      out[#out + 1] = h
    end
  end
  table.sort(out, function(a, b) return a.rate > b.rate end)
  X.hubMemo = { c = c, key = X.Key(), list = out }
  return out
end

local function HubName(h)
  local zone = NS.Travel and NS.Travel.MapName and NS.Travel.MapName(h.p.m) or ""
  return (h.who and (h.who .. ", ") or "") .. zone, zone
end
-- the best place that isn't where you are (the run already covers the quests around you)
function X.NextHub()
  for _, h in ipairs(X.Hubs()) do if (h.trip or 0) >= 4 then return h end end
end
function X.GoHub(h)
  local room = LogRoom() - #X.List()
  if room <= 0 then
    NS.Print("your quest log is full (counting what the route picks up on the way): hand in or abandon some first; XP & Route lists the slowest ones.")
    return
  end
  local want, n = Set("wantPick"), 0
  for _, r in ipairs(h.rows) do
    if n >= room then break end
    n = n + 1
    want[r.id] = true
    Set("wantAt")[r.id] = time()
    Set("wantL")[r.id], Set("wantHub")[r.id] = UnitLevel("player") or 1, true
    Set("noPick")[r.id] = nil
  end
  if not Cfg().enabled then R.Enable(true) else R.sig = nil; R.Compute(true); R.UpdatePanel() end
  NS.Print(string.format("the route now picks up %d quest%s at %s.", n, n == 1 and "" or "s", (HubName(h))))
end
function X.HubPage(h)
  local rows = {}
  local name = HubName(h)
  rows[1] = { t = name, d = string.format("About %d min to get there. %d quests for your level, about %d min of work in all.", math.floor(h.trip + 0.5), #h.rows, math.floor(h.work + 0.5)),
              m = h.p.m, x = h.p.x, y = h.p.y, still = true, actLabel = "Go", act = function() X.GoHub(h) end }
  for _, r in ipairs(h.rows) do
    local bits = { Comma(r.xp or 0) .. " XP" }
    if r.w and r.w.money > 0 then bits[#bits + 1] = Money(r.w.money) end
    if r.w and r.w.up then bits[#bits + 1] = "upgrade: " .. (r.w.up.name or "?") end
    if r.w and r.w.next then bits[#bits + 1] = "opens " .. r.w.next end
    bits[#bits + 1] = string.format("about %d min there", math.max(1, math.floor((r.mins or 1) - (r.trip or 0) + 0.5)))
    if r.who then bits[#bits + 1] = r.who end
    rows[#rows + 1] = { t = string.format("%s (%d)", r.name or E.QuestName(r.id), r.level or 0), d = table.concat(bits, "  ·  "), tex = X.ICON.pickup, still = true,
                        page = NS.QuestFind and function() return NS.QuestFind.Page(r.id) end or nil }
  end
  return { title = "Next quest hub", icon = I .. "INV_Misc_Map_01", rows = rows, sub = "Go switches its quests on: the route takes you there to pick them up" }
end
function X.HubRow()
  local h = X.NextHub()
  if not h then return nil end
  local name = HubName(h)
  local bits = { Comma(h.xp) .. " XP" }
  if h.money > 0 then bits[#bits + 1] = Money(h.money) end
  if h.ups > 0 then bits[#bits + 1] = string.format("%d upgrade%s", h.ups, h.ups == 1 and "" or "s") end
  return { t = "Next quest hub: " .. name, key = "xphub", tex = I .. "INV_Misc_Map_01", m = h.p.m, x = h.p.x, y = h.p.y, page = function() return X.HubPage(h) end,
           d = string.format("%d quests for your level, about %d min away: %s, about %s XP an hour with the trip. For when the quests around you run out; "
                             .. "Go has the route pick them up.", #h.rows, math.floor(h.trip + 0.5), table.concat(bits, ", "), Comma(h.xp / math.max(1, h.mins) * 60)),
           actLabel = "Go", act = function() X.GoHub(h) end }
end

---------------------------------------------------------------------------
-- Switches
---------------------------------------------------------------------------
local function Changed()
  R.sig = nil
  if Cfg().enabled then R.Compute(true) end
  R.UpdatePanel()
end
function X.Length() return tonumber(Cfg().runMins) or 60 end
function X.NextLength()
  local now, pick = X.Length(), X.LENGTHS[1]
  for k, m in ipairs(X.LENGTHS) do if m == now then pick = X.LENGTHS[k % #X.LENGTHS + 1] end end
  Cfg().runMins = pick
  if X.On() then X.Choose(true) end
  R.UpdatePanel()
  if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
end
function X.SetOn(on)
  Cfg().run = on and true or false
  if on then
    if type(Cfg().focus) == "table" then R.Focus(nil) end
    Cfg().event = nil -- (the run and an event focus don't go together: switching the run on ends the focus)
    if not Cfg().enabled then R.Enable(true) else Changed() end
    X.Choose(true)
  else
    if NS.LevelGuide then NS.LevelGuide.Off() end -- (nothing to follow it with)
    Changed()
  end
end
function X.Add(qid) -- pick this one up, whether the run is on or not
  Set("noPick")[qid] = nil
  Set("wantPick")[qid] = true
  Set("wantAt")[qid] = time()
  Set("wantL")[qid], Set("wantHub")[qid] = UnitLevel("player") or 1, nil
  if type(Cfg().off) == "table" then Cfg().off[qid] = nil end
  if not Cfg().enabled then R.Enable(true) else Changed() end
end
function X.Drop(qid)
  Unwant(qid)
  Set("noPick")[qid] = true
  Changed()
  if X.On() then X.Choose() end
end
function X.Reset() local c = Cfg() c.noPick, c.wantPick, c.wantAt, c.wantL, c.wantHub = nil, nil, nil, nil, nil; Changed(); X.Choose(true) end

---------------------------------------------------------------------------
-- What it comes to
---------------------------------------------------------------------------
function X.Totals() -- stops, minutes, quest XP, kill XP
  local xp, kills, L = 0, 0, UnitLevel("player") or 1
  for _, s in ipairs(R.stops or {}) do
    local nd = s.node
    if nd.kind == "turnin" then xp = xp + (nd.xp or 0) end
    if nd.kills then kills = kills + nd.kills * E.KillXP(L, math.min(L, nd.ml or nd.ql or L)) end
  end
  return #(R.stops or {}), (R.eta or 0) / 60, xp, kills
end
local function Comma(n)
  n = math.floor(n + 0.5)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end
function X.Short() -- for the list
  local n, mins, xp, kills = X.Totals()
  if n == 0 then return nil end
  return string.format("%d stop%s, %d min%s", n, n == 1 and "" or "s", math.floor(mins + 0.5), xp + kills > 0 and (", " .. Comma(xp + kills) .. " XP") or "")
end
function X.Summary()
  local n, mins, xp, kills = X.Totals()
  if n == 0 then return nil end
  local out = string.format("%d stop%s, about %d min", n, n == 1 and "" or "s", math.floor(mins + 0.5))
  if xp > 0 then
    out = out .. string.format(": %s XP from quests%s", Comma(xp), kills >= 50 and (" and about " .. Comma(kills) .. " from kills") or "")
    if mins >= 2 then out = out .. string.format(", about %s an hour", Comma((xp + kills) / mins * 60)) end
    local need = UnitXPMax and UnitXPMax("player")
    if type(need) == "number" and need > 0 then out = out .. string.format(" (%d%% of a level)", (xp + kills) / need * 100 + 0.5) end
  end
  return out .. "."
end

---------------------------------------------------------------------------
-- The page: the round on a map, and every stop
---------------------------------------------------------------------------
X.ICON = { pickup = "Interface\\GossipFrame\\AvailableQuestIcon", turnin = "Interface\\GossipFrame\\ActiveQuestIcon", sell = I .. "INV_Misc_Coin_01", travel = I .. "INV_Misc_Map_01", visit = I .. "INV_Misc_Book_09", corpse = I .. "INV_Misc_Bone_HumanSkull_01" }
function X.StopIcon(s)
  local k = s.node.kind
  if X.ICON[k] then return X.ICON[k] end
  return (s.node.kills or 0) > 0 and I .. "Ability_DualWield" or I .. "INV_Misc_Bag_08"
end
local STATE = { pickup = "pick", turnin = "hand", obj = "do", sell = "done" }
function X.Map()
  local stops = R.stops or {}
  if #stops == 0 then return nil end
  local here = E.Here()
  local pins, path = {}, {}
  if here then path[1] = { m = here.m, x = here.x, y = here.y, wx = here.wx, wy = here.wy } end
  for i, s in ipairs(stops) do
    pins[i] = { n = i, m = s.m, x = s.x, y = s.y, t = X.Text(s), d = s.node.kind == "obj" and s.node.quest.title or nil, state = i == 1 and "next" or STATE[s.node.kind] or "do" }
    path[#path + 1] = { m = s.m, x = s.x, y = s.y, wx = s.wx, wy = s.wy }
  end
  local m = stops[1].m
  return { m = m, name = NS.Travel and NS.Travel.MapName and NS.Travel.MapName(m) or "", pins = pins, path = path, title = "Your round" }
end
function X.Text(s)
  local q = s.node.quest
  if s.node.kind == "sell" then return "Sell at a merchant" end
  return (s.node.kind == "turnin" and "Turn in: " .. (q.title or "?")) or (s.node.kind == "pickup" and R.PickText(s)) or s.node.label
end
function X.Page()
  local rows = {}
  local on, route = X.On(), Cfg().enabled
  rows[1] = { t = on and "Picking up quests: on" or "Picking up quests: off", tex = X.ICON.pickup, ring = on and "good" or "warn", actLabel = on and "On" or "Off", act = function() X.SetOn(not on) end,
              d = Guided() and "The route follows the leveling guide: this step's quests, picked up, done and handed in."
                or on and "The route picks up, does and hands in the quests that pay best for the extra time, in one round with yours."
                or "The route covers the quests in your log that you switched on, and any you switch on below." }
  if on then
    rows[#rows + 1] = { t = string.format("A round of about %d minutes", X.Length()), d = "How long one may get before no more quests are added (quick ones on the way still are).", tex = I .. "INV_Misc_PocketWatch_01", still = true,
                        actLabel = "Change", act = X.NextLength }
  end
  local sum = route and X.Summary()
  if sum then rows[#rows + 1] = { t = "This round", d = sum, tex = I .. "INV_Misc_Map_01", still = true } end
  if X.Busy() then rows[#rows + 1] = { t = "Looking for quests around here...", d = "A few seconds.", dim = true, still = true } end
  local map = route and X.Map()
  if map then rows[#rows + 1] = { zmap = map } end
  if route and #(R.stops or {}) > 0 then
    rows[#rows + 1] = { h = "In this order" }
    for i, s in ipairs(R.stops) do
      local bits = {}
      if s.node.kind == "obj" then bits[1] = s.node.quest.title end
      if s.node.kind == "turnin" and (s.node.xp or 0) > 0 then bits[1] = Comma(s.node.xp) .. " XP" end
      local t = s.secs and s.secs >= 50 and math.floor(s.secs / 60 + 0.5)
      if t then bits[#bits + 1] = s.fly and string.format("fly part of the way, %d min", t) or string.format("%d min walk", t) end
      if s.node.work and s.node.work >= 60 then bits[#bits + 1] = string.format("%d min there", math.floor(s.node.work / 60 + 0.5)) end
      local qid = s.node.quest and s.node.quest.id
      rows[#rows + 1] = { t = i .. ". " .. X.Text(s), d = #bits > 0 and table.concat(bits, "  ·  ") or nil, tex = X.StopIcon(s), m = s.m, x = s.x, y = s.y, hot = i == 1 or nil,
                          actLabel = "Zoom in", act = NS.Atlas and function() NS.Atlas.Focus(s.m, s.x, s.y) end or nil,
                          page = qid and NS.QuestFind and function() return NS.QuestFind.Page(qid) end or nil }
    end
  elseif not route then
    rows[#rows + 1] = { t = "The route is off", d = "Switching picking up on starts it. Route on (above) starts it with just the quests in your log.", still = true }
  end
  rows[#rows + 1] = { t = "How quests are chosen", dim = true, still = true,
    d = "By what they give for the extra minutes they add to your round (walking, the work, and the way back): their XP and kills, and their gold and gear "
      .. "counted as XP. Gold counts at the rate quests your level pay XP for their money: three quarters of that while your training costs more than you have, "
      .. "a quarter once you can pay for it; a gear upgrade by how much it adds to what you wear; a quest that opens a good next one gets part of that one's XP. "
      .. "Each has to beat plain killing, more or less. Up to " .. X.MAX .. " at a time and no more than your log has room for; elite and "
      .. "dungeon quests only if you switch them on yourself. When you hand something in and a new quest opens up, it's looked at too. The Quests tab's route "
      .. "order changes the mix: XP counts XP only, Rewards counts gold and gear double. Creature XP on its own is on the Grind tab.\n\n"
      .. "Your own play comes first: a quest one of your characters has turned in counts what it really paid (Forever pays its dungeon quests and some "
      .. "others two to three times Classic's XP), kills are timed at your own pace, quest items drop at the rate your own corpses gave them, and "
      .. "objectives your characters have worked on count how long they really took, drop luck included. Only questing is timed: a break, a long trip "
      .. "or an errand (a vendor, the bank, mail, a trainer, a flight, crafting, fishing, a town) starts the timer over, skinning or a herb on the way "
      .. "comes off, grinding creatures no quest wants is left out, and dungeons and groups aren't timed. The more often a quest's been timed, the more "
      .. "it counts against the estimate." }
  return { title = "Your round", icon = I .. "INV_Misc_Map_01", rows = rows, sub = "Pick up, do, hand in: one loop" }
end

-- The list's rows: what's picked up on the way, what else could be, with On / Off
function X.Rows(rows)
  local c = E.cache.xp
  if not c and not E.Busy("xp quests") then
    E.FindQuests(function(res) res.from = E.Here(); if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end end)
  elseif c and not Fresh() and not X.Busy() and (not X.lookedAt or GetTime() - X.lookedAt > 30) then
    X.lookedAt = GetTime()
    if X.On() then X.Choose() else E.FindQuests(function(res) res.from = E.Here(); if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end end) end
  end
  local info = {}
  for _, r in ipairs(c and c.rows or {}) do info[r.id] = r end
  for _, r in ipairs(c and c.other or {}) do info[r.id] = info[r.id] or r end
  local function Row(qid, on)
    local r = info[qid] or {}
    local bits = {}
    if r.xp then bits[#bits + 1] = Comma(r.xp) .. " XP" end
    if r.w and (r.w.money or 0) > 0 then bits[#bits + 1] = Money(r.w.money) end
    if r.w and r.w.up then bits[#bits + 1] = "upgrade: " .. (r.w.up.name or "?") end
    if r.w and r.w.next then bits[#bits + 1] = "opens " .. r.w.next end
    local ex = on and X.extra and X.extra[qid]
    if ex then bits[#bits + 1] = string.format("%d min more", math.max(1, math.floor(ex / 60 + 0.5)))
    elseif r.xp and r.mins then bits[#bits + 1] = string.format("about %d min", math.floor(r.mins + 0.5)) end
    if r.elite then bits[#bits + 1] = "elite" end
    if r.who then bits[#bits + 1] = r.who end
    local lv = r.level or E.QuestLevel(qid)
    return { t = string.format("%s (%d)", r.name or E.QuestName(qid), lv or 0), d = table.concat(bits, "  ·  "), key = "xq" .. qid, tex = X.ICON.pickup, ring = on and "good" or "warn", dim = not on or nil,
             actLabel = on and "On" or "Off", act = function() if on then X.Drop(qid) else X.Add(qid) end end, page = NS.Lists and NS.Lists.QuestPage and r.name and function() return NS.Lists.QuestPage(r) end
               or (NS.QuestFind and function() return NS.QuestFind.Page(qid) end) or nil }
  end
  local list, inList = X.List(), {}
  if #list > 0 then
    rows[#rows + 1] = { h = string.format("Picked up on the way (%d)", #list) }
    for _, qid in ipairs(list) do inList[qid] = true; rows[#rows + 1] = Row(qid, true) end
  end
  local more, n = {}, 0
  local log = LogIds()
  for _, r in ipairs(c and c.rows or {}) do
    if not r.inLog and not inList[r.id] and not log[r.id] and not X.Never(r.id) then more[#more + 1] = r.id end
  end
  if #more > 0 then
    rows[#rows + 1] = { h = "More you could pick up, best for the time first" }
    for _, qid in ipairs(more) do
      n = n + 1
      if n > 16 then break end
      rows[#rows + 1] = Row(qid, false)
    end
  end
  local other = {}
  for _, r in ipairs(c and c.other or {}) do if not inList[r.id] and not log[r.id] and #other < 10 then other[#other + 1] = r.id end end
  if #other > 0 then
    rows[#rows + 1] = { h = "Near you, XP not recorded yet" }
    for _, qid in ipairs(other) do rows[#rows + 1] = Row(qid, false) end
  end
  if not c then rows[#rows + 1] = { t = "Looking for quests near you...", d = "A few seconds the first time.", dim = true, key = "status", still = true }
  elseif #list == 0 and #more == 0 and #other == 0 then
    rows[#rows + 1] = { t = "No more quests for your level within reach", d = "Within about 25 minutes of you. Try again in another zone.", still = true }
  end
  if next(List(Cfg().noPick)) or next(List(Cfg().wantPick)) then
    rows[#rows + 1] = { t = "Your own On and Off", d = "Forget them and let Sunstone choose again.", still = true, key = "xqreset", actLabel = "Forget", act = X.Reset }
  end
end

function X:Init()
  -- a set added from the old XP tab becomes quests you switched on
  local goal = NS.cdb.goal
  if type(goal) == "table" and goal.name == "XP plan" and type(goal.quests) == "table" then
    for _, qid in ipairs(goal.quests) do if type(qid) == "number" then Set("wantPick")[qid] = true end end
    NS.cdb.goal = nil
  end
  -- Before 25 December 2026 it had you drop slow quests with the log half empty, and never offered them again: those count again, once.
  local cfg = Cfg()
  if type(cfg) == "table" and not cfg.log40 then
    cfg.log40 = true
    for id in pairs(List(cfg.noPick)) do if List(cfg.include)[id] then cfg.noPick[id] = nil end end
  end
  NS.On("QUEST_ACCEPTED", function(a, b)
    local qid = (type(b) == "number" and b > 0) and b or a
    local want = Cfg().wantPick
    if type(want) == "table" and type(qid) == "number" and want[qid] then Unwant(qid) end
  end)
  NS.On("QUEST_TURNED_IN", function() X.Again(5) end)
  NS.On("QUEST_REMOVED", function() X.Again(8) end)
  NS.On("PLAYER_LEVEL_UP", function() X.Again(6, true) C_Timer.After(6, function() NS.Safe("switched on", X.Lapse) end) end)
  C_Timer.After(12, function() NS.Safe("switched on", X.Lapse) end) -- (with the leveling guide on, X.Choose has nothing to do)
  C_Timer.NewTicker(20, function()
    if not (X.On() and Cfg().enabled) or X.Busy() or (InCombatLockdown and InCombatLockdown()) then return end
    local now = R.HereNow and R.HereNow()
    if not now then return end
    if not X.at or now.inst ~= X.at.inst or Dist(now, X.at) > X.FAR then NS.Safe("xp run", X.Choose, X.at ~= nil) end
  end)
end

NS.Command("xp", "[on|off] - an XP run: the route picks up, does and hands in the quests that pay best, in one round", function(rest)
  rest = (rest or ""):lower()
  local on = rest == "on" or (rest ~= "off" and not X.On())
  X.SetOn(on)
  NS.Print(on and "XP run on: quests worth the time are picked up on the way." or "XP run off: the route covers the quests in your log.")
end)
