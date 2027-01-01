-- Sunstone: the leveling guide in the game. Leveling.lua plays your character forward; this keeps the plan it finds for you as you are now,
-- shows it (XP & Route tab: Leveling guide), and with Follow on hands the step you're at to the route: what to pick up, do and hand in.
-- Information only, like the route: it accepts, abandons and moves nothing.

local _, NS = ...
local Lg = NS.Module("LevelGuide")
NS.LevelGuide = Lg
local Lv, E, R, X = NS.Leveling, NS.Engine, NS.Route, NS.XPRun
local floor, max, min = math.floor, math.max, math.min
local I = "Interface\\Icons\\"
Lg.ICON = I .. "INV_Misc_Book_11"

local function List(t) return type(t) == "table" and t or {} end
local function Level() return UnitLevel("player") or 1 end
local function Cfg() -- { follow, now = the step you're at, ran = { [dungeon] = when }, held = quests in your log that wait for their step }
  NS.cdb.leveling = type(NS.cdb.leveling) == "table" and NS.cdb.leveling or {}
  local c = NS.cdb.leveling
  if type(c.ran) ~= "table" then c.ran = {} end
  if type(c.held) ~= "table" then c.held = {} end
  return c
end
Lg.Cfg = Cfg
local function Refresh() if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end end
local function Zone(m) return m and NS.Travel and NS.Travel.MapName and NS.Travel.MapName(m) or "?" end
local function Comma(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(floor(n + 0.5)) or tostring(floor(n + 0.5)) end
local function Mins(s)
  local m = max(1, floor(s / 60 + 0.5))
  if m < 90 then return m .. " min" end
  return string.format("%d h %02d min", floor(m / 60), m % 60)
end

-- Settings the search outside the game found fastest (tools/guide/search.py): the first is the best over every starting place, the others
-- each did best somewhere. Your plan is worked out with every one of them and the fastest kept.
Lg.GRIND = { 0.9, 1.05, 1.2 }
Lg.WORTH = 0.95 -- more killing has to finish in this share of the time or less: quests bring gear, coin and a change of scene too, and the guess isn't finer than that
Lg.TRY = {
  { theta = 0.575, chain = 0.427, wide = 1991, long = 5102, most = 15, save = 0, over = 3, dungeon = 43, gold = 1.131, hubs = 12, grind = 0.737, near = 0.342 },
  { theta = 0.835, chain = 0.312, wide = 2111, long = 5571, most = 17, save = 0, over = 3, dungeon = 23, gold = 1.449, hubs = 13, grind = 0.737, near = 0.243 },
  { theta = 0.586, chain = 0.354, wide = 2035, long = 4488, most = 14, save = 0, over = 3, dungeon = 37, gold = 1.5, hubs = 11, grind = 0.785, near = 0.402 },
  { theta = 0.659, chain = 0.403, wide = 2600, long = 7532, most = 16, save = 0, over = 3, dungeon = 32, gold = 1.374, hubs = 10, grind = 0.806, near = 0.345 },
  { theta = 0.599, chain = 0.27, wide = 2176, long = 5320, most = 15, save = 0, over = 3, dungeon = 34, gold = 1.234, hubs = 14, grind = 0.767, near = 0.232, policy = "near" },
  { theta = 0.736, chain = 0.529, wide = 2300, long = 4125, most = 17, save = 0, over = 4, dungeon = 36, gold = 1.371, hubs = 13, grind = 0.585, near = 0.344 },
}

---------------------------------------------------------------------------
-- Your own pace: seconds a kill of this character's, alone, against what the plan counts. A newcomer to a level starts from the usual one.
---------------------------------------------------------------------------
Lg.GAP, Lg.EXTRA = 60, 16 -- seconds: the longest between two kills of one stretch; what a kill takes on top of its fight
local lastKill
function Lg.Paced(t, k) -- (the recorder tells: seconds of solo play, kills)
  if not NS.cdb then return end
  local L = Level()
  NS.cdb.pace = type(NS.cdb.pace) == "table" and NS.cdb.pace or {}
  local p = type(NS.cdb.pace[L]) == "table" and NS.cdb.pace[L] or { t = 0, k = 0 }
  p.t, p.k = p.t + (t or 0), p.k + (k or 0)
  if (k or 0) > 0 then -- one kill right after another: what killing in one spot takes, without the walks between quests
    local now = GetTime()
    if lastKill and now - lastKill <= Lg.GAP then p.ct, p.ck = (p.ct or 0) + now - lastKill, (p.ck or 0) + 1 end
    lastKill = now
  end
  NS.cdb.pace[L] = p
end
function Lg.Broke() lastKill = nil end -- (a quest taken or handed in: the next kill isn't part of the same stretch)
-- Seconds one of your class's fights takes near your level, and how many were timed: your own characters', else what players shared.
-- One class says nothing about another: a warlock's fights here took 26 to 33 seconds, a mage's 8 to 14 (at lower levels).
function Lg.FightSecs()
  local _, class = UnitClass("player")
  local L, n, s = Level(), 0, 0
  if class == "DRUID" and L >= 10 then -- in the shapes she fights in now, once there are enough: the caster's fights were slower
    for _, key in ipairs({ "BEAR", "CAT" }) do
      for l = max(1, L - 3), L do
        for d = -3, 1 do
          local e = List(List(List(List(NS.cdb and NS.cdb.shapes)[key])[l])[d])
          if type(e[1]) == "number" and type(e[2]) == "number" then n, s = n + e[1], s + e[2] end
        end
      end
    end
    if n >= 10 then return s / n, n end
    n, s = 0, 0
  end
  local kt = NS.Finds and NS.Finds.DB and List(List(List(NS.Finds.DB()).kt)[class]) or {}
  for l = max(1, L - 3), L do
    for d = -3, 1 do
      local e = List(List(kt[l])[d])
      if type(e[1]) == "number" and type(e[2]) == "number" then n, s = n + e[1], s + e[2] end
    end
  end
  if n >= 10 then return s / n, n end
  n, s = 0, 0
  for l = max(1, L - 2), L + 1 do
    for d = -3, 1 do
      local secs, k = nil, nil
      if NS.Community and NS.Community.Fight then secs, k = NS.Community.Fight(class, l, d) end
      if type(secs) == "number" and type(k) == "number" then n, s = n + k, s + secs * k end
    end
  end
  if n >= 10 then return s / n, n end
end
-- Seconds a kill in one spot takes you, walking up, looting and resting included, and how many stretches it's from; nil = not known yet.
function Lg.CampSecs()
  if not NS.cdb then return nil end
  local L, t, k = Level(), 0, 0
  for l = max(1, L - 3), L do
    local p = List(List(NS.cdb.pace)[l])
    if type(p.ct) == "number" and type(p.ck) == "number" then t, k = t + p.ct, k + p.ck end
  end
  local fight = Lg.FightSecs()
  if not fight and k < 15 then return nil end
  local first = fight and fight + Lg.EXTRA or t / k
  return max(12, min(150, (t + 15 * first) / (k + 15))), k, fight
end
-- Creatures in your way on this step: worth the stop? A fight with the looting and some of the resting, against what the step pays for the time.
-- -> XP an hour of such kills, the lowest creature level that still beats the step, the step's XP an hour; nil = not known, or they aren't.
function Lg.InTheWay(c)
  local fight = Lg.FightSecs()
  if not c or c.kind ~= "quests" or not fight or (c.secs or 0) <= 0 then return nil end
  local L, step = Level(), (c.xp or 0) / c.secs
  local twice = (GetXPExhaustion and GetXPExhaustion() or 0) > 5 * E.KillXP(L, L) and 2 or 1 -- (rested, for more than a few kills)
  local function Rate(M) return E.KillXP(L, M) * twice / (fight * max(0.45, 1 + 0.07 * (M - L)) + Lg.EXTRA / 2) end
  if Rate(L) <= step then return nil end
  local low = L
  while low > 1 and Rate(low - 1) > step do low = low - 1 end
  return Rate(L) * 3600, low, step * 3600, twice == 2
end
-- How many levels above you an enemy may be on the plan: what your own spells, weapon and health can take on (CharSheet's estimate), and less
-- once you've said they're too strong (for two levels). nil = can't tell: the usual three. Never under two levels below you: those still pay.
local reachMemo
function Lg.Easier() local e = Cfg().easy return type(e) == "table" and type(e.L) == "number" and Level() < e.L + 2 and e.n or 0 end
function Lg.Reach()
  local L = Level()
  if not reachMemo or reachMemo.L ~= L or GetTime() - reachMemo.t > 120 then
    if InCombatLockdown and InCombatLockdown() and reachMemo then return reachMemo.now end
    local ok, d = pcall(NS.CharSheet and NS.CharSheet.Reach or error, 3)
    reachMemo = { L = L, t = GetTime(), can = ok and type(d) == "number" and d or nil }
  end
  local less = Lg.Easier()
  local can = reachMemo.can or less > 0 and 3 or nil
  reachMemo.now = can and max(-2, max(L < 6 and 1 or -2, min(3, can)) - less) or nil -- (the starting valleys are made for anyone)
  return reachMemo.now
end
function Lg.TooStrong(on) -- "too strong for me": one level less than now, and the plan worked out again; false = back to the estimate
  local cfg, now = Cfg(), Lg.Reach() or 3
  if on == false then cfg.easy = nil
  elseif now > -2 then cfg.easy = { L = Level(), n = Lg.Easier() + 1 } end
  if type(cfg.now) == "table" and cfg.now.kind ~= "train" then cfg.now = nil end
  E.cache.camps = nil
  if not Lg.Make(cfg.now ~= nil) then Lg.Again() end
  Refresh()
end
function Lg.PaceFactor()
  local L, t, want = Level(), 0, 0
  for l = max(1, L - 3), L do
    local p = List(NS.cdb.pace)[l]
    if type(p) == "table" and (p.k or 0) > 0 then t, want = t + p.t, want + p.k * Lv.Pace(l) end
  end
  local prior = 40 * Lv.Pace(L) -- (forty kills' worth of the usual pace, so a lucky few don't count for much)
  return max(0.5, min(1.6, (t + prior) / (want + prior)))
end
-- Plain killing in one spot against that: a quest's kills come with looking for the right creatures and walking between them, a camp's don't.
-- (Checked on a real hour, 23 December: quests gave 10,000 XP an hour of play where the plan said 9,100.)
function Lg.CampFactor()
  local camp = Lg.CampSecs()
  return camp and max(0.4, min(1.3, camp / (Lv.Pace(Level()) * Lg.PaceFactor()))) or nil
end

---------------------------------------------------------------------------
-- You, as the plan starts
---------------------------------------------------------------------------
local function Left(q) -- the share of a quest still to do
  if R.Finished(q) then return 0 end
  local objs = List(q.objectives)
  if #objs == 0 then return 0 end -- (nothing to do but bring it to someone)
  local n = 0
  for _, o in ipairs(objs) do
    if not o.finished then
      local need, have = tonumber(o.numRequired) or 0, tonumber(o.numFulfilled) or 0
      n = n + (need > 0 and max(0, need - have) / need or 1)
    end
  end
  return n / #objs
end
local function Off(id) return List(NS.cdb.route.off)[id] == true end
local function Passed(id) -- in your log, but you skipped its step: left alone until two levels later, or until you switch it on
  local at = List(Cfg().passed)[id]
  return type(at) == "number" and Level() < at + 2
end
local function You()
  local here = E.Here()
  if not here or not here.wx then return nil end
  local fs = Lv.Facts()
  local st = { L = Level(), xp = UnitXP and UnitXP("player") or 0, pos = here, done = {}, inlog = {}, shun = {}, ran = {}, fp = {}, money = GetMoney and GetMoney() or 0, pace = Lg.PaceFactor(), camp = Lg.CampFactor(),
               noGrind = tonumber(Cfg().noGrind), reach = Lg.Reach(), reachL = Level() }
  local log = E.Log()
  for id, f in pairs(fs) do
    E.Yield()
    if not log[id] then if E.Behind(id) then st.done[id] = true elseif E.Past(id) then st.shun[id] = true end end
    if X.Never(id) or Off(id) then st.shun[id] = true end
    for _, l in ipairs({ f.preG, f.preS }) do for _, p in pairs(l) do if st.done[p] == nil and E.Behind(p) and not log[p] then st.done[p] = true end end end
    if f.item and E.Have(f.item) > 0 then for _, p in pairs(f.preS) do st.done[p] = true end end -- (the book is in your bags: what gives it is behind you)
    if E.NotYet(id) then f.req = max(f.req, E.QuestReq(id)) end
  end
  for _, e in ipairs(List(Lv.dq)) do
    if E.Past(e.id) and not log[e.id] then st.done[e.id] = true end
    for _, l in ipairs({ e.preG, e.preS }) do for _, p in pairs(l) do if st.done[p] == nil and E.Behind(p) and not log[p] then st.done[p] = true end end end
  end
  for id, q in pairs(log) do
    if q.failed or Off(id) or Passed(id) then st.shun[id] = true
    else local left = Left(q) st.inlog[id] = { done = left <= 0, left = left } end
  end
  for n in pairs(Cfg().ran) do st.ran[n] = true end
  local known = NS.Travel.Known()
  for _, o in ipairs(NS.Travel.Graph().nodes) do
    if o.kind == "flight" and known[string.format("%d:%.1f:%.1f", o.m, o.x, o.y)] then st.fp[#st.fp + 1] = o end
  end
  local ok, t = pcall(NS.Guide.Training)
  if ok and type(t) == "table" then
    st.owe = t.cost or 0
    local low
    for _, s in ipairs(List(t.now)) do if not low or s[1] < low then low = s[1] end end
    st.trained = low and max(1, low - 1) or st.L
  end
  if Cfg().noTrain == st.L then st.trained = st.L end -- (you skipped the trip to your trainer: not this level)
  return st
end
Lg.You = You

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
local plan -- { L, at, steps, to = { [level] = seconds }, snap }
function Lg.Busy() return E.Busy("leveling") end
function Lg.Plan() return plan end

-- Rounds one after another in the same zone: one sweep, as long as all of it is open to you from the start (its quests picked up together, the
-- areas done once, handed in together). The planner takes the best round, then the next best; done one by one that's back and forth.
Lg.SWEEP, Lg.SWEEPSECS = 24, 6000 -- quests at once (the log holds 40), seconds
local function Joins(a, b)
  if a.kind ~= "quests" or b.kind ~= "quests" or a.m ~= b.m or b.travel >= 240 then return false end
  if #a.ids + #b.ids > Lg.SWEEP or a.secs + b.secs > Lg.SWEEPSECS then return false end
  for _, id in ipairs(b.ids) do
    local f = Lv.Info(id)
    if not f or f.req > a.from or not Lv.Fits(f, a.from, a.from <= Level() + 1 and Lg.Reach() or nil) or (a.half and a.half[id]) then return false end
  end
  return true
end
local function Joined(steps)
  local out = {}
  for _, c in ipairs(steps) do
    local a = out[#out]
    if a and Joins(a, c) then
      a.to, a.secs, a.xp, a.train = c.to, a.secs + c.secs, a.xp + c.xp, a.train or c.train
      for _, l in ipairs({ "ids", "along", "dq" }) do
        local has, all = {}, {}
        for _, t in ipairs({ a[l], c[l] }) do for _, id in ipairs(t) do if not has[id] then has[id] = true all[#all + 1] = id end end end
        a[l] = all
      end
      for id, how in pairs(List(c.half)) do a.half = a.half or {} a.half[id] = how end
    else out[#out + 1] = c end
  end
  return out
end
Lg.Joined = Joined
local function Steps(st)
  local brings = {} -- what's taken along counts only if the plan ever gets it to where it goes
  for _, s in ipairs(st.log) do for _, id in ipairs(s.ids or {}) do brings[id] = true end end
  local out = {}
  for _, s in ipairs(st.log) do
    local c = { kind = s.kind, from = s.from, to = s.to, secs = s.t, xp = s.xp, travel = s.travel or 0, at = s.at, ids = s.ids or {}, m = s.m, train = s.train and { L = s.train.L, cost = s.train.cost, short = s.train.short,
                m = s.train.at.m, x = s.train.at.x, y = s.train.at.y, name = s.train.at.name } or nil }
    if s.kind == "dungeon" then c.d, c.m, c.inside = s.d.n, s.d.m, s.inside
    elseif s.kind == "grind" then c.m, c.pos = s.pos.m, { m = s.pos.m, wx = s.pos.wx, wy = s.pos.wy, inst = s.pos.inst }
    elseif s.kind == "quests" then
      c.place = { m = s.h.p.m, x = s.h.p.x, y = s.h.p.y, wx = s.h.p.wx, wy = s.h.p.wy, inst = s.h.p.inst }
      c.along, c.dq = {}, s.dq or {}
      if s.half and #s.half > 0 then -- (done here but for the end, which is over the sea)
        c.half = {}
        for _, id in ipairs(s.half) do c.half[id] = Lv.Facts()[id].blind and "take" or "do" end
      end
      for _, f in ipairs(s.along or {}) do if brings[f.id] then c.along[#c.along + 1] = f.id end end
    end
    out[#out + 1] = c
  end
  return Joined(out)
end

-- Who gives the quests of the steps ahead, for Lg.Beside: taken from the planner's facts, which are dropped afterwards
Lg.AHEAD = 8 -- levels
local function Givers(steps)
  local out, seen, dq = {}, {}, {}
  for _, e in ipairs(List(Lv.dq)) do dq[e.id] = e end
  for _, c in ipairs(steps) do
    if c.from > steps[1].from + Lg.AHEAD then break end
    for _, l in ipairs({ c.ids, List(c.along), List(c.dq) }) do
      for _, id in ipairs(l) do
        local f = Lv.Facts()[id] or dq[id]
        local p = f and (f.S and f.S[1] or f.at)
        if p and p.wx and not seen[id] and not f.item then
          seen[id] = true
          out[#out + 1] = { id = id, m = p.m, wx = p.wx, wy = p.wy, inst = p.inst, req = f.req, preG = f.preG, preS = f.preS }
        end
      end
    end
  end
  return out
end

-- Where each of the steps ahead takes you, roughly: enough to know whether another quest's places are on the way (Lg.Later). Kept with the step.
Lg.SPOTS, Lg.APART = 14, 150 -- places a step, yards between two of them
local function Ways(steps)
  local dq = {}
  for _, e in ipairs(List(Lv.dq)) do dq[e.id] = e end
  for _, c in ipairs(steps) do
    if c.from > steps[1].from + Lg.AHEAD then break end
    local all, way = {}, {}
    local function Add(p)
      if not (p and p.wx and p.inst) or #all >= Lg.SPOTS then return end
      for _, q in ipairs(all) do if q.inst == p.inst and (q.wx - p.wx) ^ 2 + (q.wy - p.wy) ^ 2 < Lg.APART ^ 2 then return end end
      all[#all + 1] = { m = p.m, wx = p.wx, wy = p.wy, inst = p.inst }
    end
    if c.kind == "grind" then Add(c.pos) end
    if c.train then Add(E.Point(c.train.m, c.train.x, c.train.y)) end
    local d = c.kind == "dungeon" and NS.Dungeons and NS.Dungeons.Get(c.d)
    if d and d.m then Add(E.Point(d.m, d.x / 100, d.y / 100)) end
    for _, id in ipairs(c.ids) do
      local q = Lv.Facts()[id] or Lv.Hand(id)
      if q then
        if c.kind == "quests" or not d then for _, o in ipairs(List(q.O)) do Add(o.c and o.c[1]) end end
        Add(q.F and q.F[1])
        Add(q.S and q.S[1])
      elseif dq[id] then Add(dq[id].at) end
    end
    local at = table.remove(all, 1) -- one after another, the nearest next
    while at do
      way[#way + 1] = at
      local bi, bd
      for i, p in ipairs(all) do
        local dd = p.inst == at.inst and (p.wx - at.wx) ^ 2 + (p.wy - at.wy) ^ 2 or 1e12
        if not bd or dd < bd then bi, bd = i, dd end
      end
      at = bi and table.remove(all, bi) or nil
    end
    c.way, c.pos = #way > 0 and way or nil, nil
  end
end

-- the step you're at, finished: what's left of it is taken as done before the rest is planned
local function PlayNow(st, c)
  if type(c) ~= "table" then return end
  local left = 0
  for _, id in ipairs(List(c.ids)) do
    if List(c.half)[id] then st.inlog[id] = { done = c.half[id] == "do", left = c.half[id] == "do" and 0 or 1 }
    elseif c.kind == "dungeon" and Lv.Hand(id) then left = left + 1 st.inlog[id] = { done = true, left = 0 } -- (handed in on a round after it)
    elseif not st.done[id] then
      left = left + 1
      local f = Lv.Facts()[id]
      if f then
        st.xp = st.xp + E.AdjustedXP(f.lvl, f.xp, st.L) + f.kills * E.KillXP(st.L, f.ml or f.lvl)
        if f.F[1] then st.pos = f.F[1] end
      end
      st.done[id], st.inlog[id] = true, nil
    end
  end
  for _, l in ipairs({ List(c.along), List(c.dq) }) do for _, id in ipairs(l) do if not st.done[id] then st.inlog[id] = { done = true, left = 0 } end end end
  for _, id in ipairs(List(c.inside)) do if not st.done[id] and Lv.Hand(id) then st.inlog[id] = { done = true, left = 0 } end end
  if c.kind == "dungeon" then st.ran[c.d], st.xp = true, st.xp + (c.xp or 0) elseif c.kind == "grind" then st.L, st.xp = max(st.L, c.to), 0 elseif c.kind == "train" then st.trained, st.owe = st.L, 0 end
  while st.L < 60 and st.xp >= Lv.XPNEXT[st.L] do st.xp, st.L = st.xp - Lv.XPNEXT[st.L], st.L + 1 end
  return left
end

local base
local function Use(k) -- one set of the planner's numbers
  base = base or (function() local b = {} for n, v in pairs(Lv.K) do b[n] = v end return b end)()
  local wide = Lv.K.wide
  for n, v in pairs(base) do Lv.K[n] = v end
  for n, v in pairs(k or {}) do if n ~= "policy" then Lv.K[n] = v end end
  if Lv.K.wide ~= wide then Lv.Rewide() end
end

-- What a plan takes, for choosing between them. A zone left with its dungeon still to do and come back for costs extra: on paper the trip is a few
-- minutes, played it's "why go to Ashenvale THEN back down towards Thunder Bluff and BACK to Ashenvale?" (the user, 25 December 2026)
Lg.SPLIT = 3600 -- seconds
Lg.VISIT = 7200 -- ...and how far ahead a dungeon in the zone you're off to is pulled into that visit, to see whether that's as quick
local function Took(st)
  local facts, Canon, t = Lv.Facts(), NS.Travel.Canon, st.t
  for i, s in ipairs(st.log) do
    if s.kind == "dungeon" then
      local z = Canon(s.d.m)
      for j = i - 1, max(1, i - 5), -1 do
        local q = st.log[j]
        local here, away = 0, i - j > 1
        for _, id in ipairs(q.kind == "quests" and q.ids or {}) do
          local f = facts[id]
          if f then
            if Lv.In(f)[z] then here = here + 1 end
            if Canon(f.F[1].m) ~= z then away = true end
          end
        end
        if here >= 2 and away then t = t + Lg.SPLIT break end
      end
    end
  end
  return t
end

-- keep: the step you're at stays (a plan that keeps changing its mind is no plan); its rest is worked out anew
-- On, but with no step: the last one ended where nothing could be planned (in a dungeon, in a fight right after logging in). Tried again
-- until there is one.
function Lg.Again()
  NS.Debounce("leveling guide again", 20, function()
    local c = Cfg()
    if not c.follow or c.now or Level() >= 60 or Lg.Busy() then return end
    local here = E.Here() -- (cheap to ask; the plan isn't)
    if not here or not here.wx or not NS.Safe("leveling guide", Lg.Make, false) then Lg.Again() end
  end)
end
-- The next levels are settled a good while before the way to 60 is: the first step starts as soon as it's known.
local function Coming(steps) -- the next few after the one you're at, kept over a reload: Lg.Next goes on to them
  local out, now = {}, Cfg().now
  for _, s in ipairs(steps) do
    if #out >= 4 then break end
    if s ~= now then out[#out + 1] = s end
  end
  Cfg().coming = out
end
local function Early(st)
  local steps = Steps(st)
  if not steps[1] then return end
  Ways(steps)
  C_Timer.After(0, function() -- (not in the job: starting a step works out the route)
    NS.Safe("leveling guide", function()
      if not Cfg().follow or Cfg().now then return end
      Coming(steps)
      Lg.Begin(steps[1])
      if NS.Giver then NS.Giver.Refresh() end
    end)
  end)
end
-- The step you're at in a plan that was still being made when it began: the plan goes on from it.
local function Same(a, b)
  if a.kind ~= b.kind or a.m ~= b.m or a.d ~= b.d then return false end
  if a.kind ~= "quests" then return a.from == b.from end
  local n, has = 0, {}
  for _, id in ipairs(a.ids) do has[id] = true end
  for _, id in ipairs(b.ids) do if has[id] then n = n + 1 end end
  return n > 0 and n >= 0.5 * min(#a.ids, #b.ids)
end
local function Adopt(steps, kept)
  local now = Cfg().now
  if type(now) ~= "table" then return end
  for i = 1, min(4, #steps) do
    if Same(steps[i], now) then
      for _ = 1, i - 1 do table.remove(steps, 1) end
      now.way = now.way or steps[1].way
      steps[1] = now
      return
    end
  end
  if not kept then table.insert(steps, 1, now) end
end
function Lg.Make(keep, done)
  if Lg.Busy() or Level() >= 60 or (InCombatLockdown and InCombatLockdown() and not plan) then return false end
  Lg.why = nil
  if not keep then Cfg().coming = nil end
  if Lg.Waiting() and NS.cdb.route.enabled then R.sig = nil R.Compute(true) end -- (the old step's stops go at once)
  return E.Job("leveling", function()
    local at = E.Here()
    if not at or not at.wx then return { none = true } end
    if E.Log and R.HereNow then R.HereNow() end
    Lv.Facts()
    local you = You()
    if not you or #List(Lv.Order()) == 0 then return { none = true } end
    local now = keep and Cfg().now or nil
    if now then PlayNow(you, now) end
    if you.L >= 60 then return { st = nil, L = Level(), now = now } end
    local best, bk, first
    local to = min(60, you.L + 8)
    if #Lg.TRY > 1 then
      for _, k in ipairs(Lg.TRY) do
        Use(k)
        local st = Lv.Simulate(you, { to = to, deep = 1, policy = k.policy, snap = false })
        if st.L >= to and (not best or Took(st) < best) then best, bk, first = Took(st), k, st end
      end
    end
    bk = bk or Lg.TRY[1]
    if best then -- when plain killing takes over: how much depends on how fast you kill, so it's tried on you
      for _, g in ipairs(Lg.GRIND) do
        local k = {}
        for n, v in pairs(bk) do k[n] = v end
        k.grind = g
        Use(k)
        local st = Lv.Simulate(you, { to = to, deep = 1, policy = k.policy, snap = false })
        if st.L >= to and Took(st) < best * Lg.WORTH then best, bk, first = Took(st), k, st end
      end
      if Lv.WithDungeons() then
        local k = {}
        for n, v in pairs(bk) do k[n] = v end
        k.visit = Lg.VISIT
        Use(k)
        local st = Lv.Simulate(you, { to = to, deep = 1, policy = k.policy, snap = false })
        if st.L >= to and Took(st) < best then best, bk, first = Took(st), k, st end
      end
    end
    Use(bk)
    if first and not now then Early(first) end
    return { st = Lv.Simulate(you, { to = 60, deep = 1, policy = bk.policy }), L = Level(), now = now, you = you }
  end, function(res)
    if type(res) == "table" and res.st then
      res.steps = Steps(res.st)
      res.givers = res.steps[1] and Givers(res.steps) or nil
      Ways(res.steps)
    end
    Lv.Rest()
    if type(res) ~= "table" or res.none then
      Lg.failed = true
      Lg.why = "Sunstone can't tell where you are, or its quest list isn't ready yet. Try again in a moment, out in the open."
      if Cfg().follow and not Cfg().now then Lg.Again() end
      Refresh()
      return
    end
    Lg.failed = nil
    plan = { L = res.L, at = time(), steps = res.steps or {}, to = res.st and res.st.at or {}, snap = res.st and res.st.snap or {}, givers = res.givers or {}, from = res.you, kept = res.now ~= nil or nil }
    Lg.zones = nil
    if Cfg().follow then
      Adopt(plan.steps, plan.kept)
      if not Cfg().now then Lg.Begin(plan.steps[1])
      elseif Lg.Finished(Cfg().now) then NS.Debounce("leveling guide", 2, function() NS.Safe("leveling guide", Lg.Check) end) end -- (done while the rest was worked out)
      Coming(plan.steps)
    end
    if done then NS.Safe("leveling guide", done) end
    Refresh()
    if NS.Giver then NS.Safe("giver note", NS.Giver.Refresh) end
  end)
end

---------------------------------------------------------------------------
-- Following it: the step you're at, given to the route
---------------------------------------------------------------------------
function Lg.Following() return NS.cdb ~= nil and type(NS.cdb.leveling) == "table" and NS.cdb.leveling.follow == true and type(NS.cdb.leveling.now) == "table" and Level() < 60 end
-- Between two steps, while the next one is worked out: the route shows only what's ready to hand in, and nobody advises on quests. (It went back
-- to the XP run's own choice for that time: the route led to a quest and the note beside its giver, by the new step, said leave it. 25 December.)
Lg.WAIT = 240 -- seconds; longer than that and something's wrong: the quests around you again
local waiting
function Lg.Waiting()
  local c = NS.cdb and NS.cdb.leveling
  if type(c) ~= "table" or c.follow ~= true or type(c.now) == "table" or Level() >= 60 or Lg.failed then waiting = nil return false end
  waiting = waiting or GetTime()
  return GetTime() - waiting < Lg.WAIT
end
function Lg.Now() return Lg.Following() and Cfg().now or nil end
local function Has(l, id) for _, v in ipairs(List(l)) do if v == id then return true end end return false end
local function Changed()
  R.sig = nil
  if NS.cdb.route.enabled then R.Compute(true) end
  R.UpdatePanel()
  Refresh()
end
-- What has to be handed in before it's offered, all there by Has_(quest)? (Something in your bags that starts it: nothing else is needed.)
local function Opens(id, Has_)
  local f = Lv.Info(id)
  if f and f.item and E.Have(f.item) > 0 then return true end
  for _, p in pairs(f and f.preG or List(E.QuestField(id, "preQuestGroup", 7))) do if not Has_(p) then return false end end
  local one = f and f.preS or List(E.QuestField(id, "preQuestSingle", 6))
  if next(one) == nil then return true end
  for _, p in pairs(one) do if Has_(p) then return true end end
  return false
end
-- nothing to wait for with this one: done, switched off, its giver hasn't got it for you, or the same goes for the one before it
local function Closed(id, seen)
  if E.Log()[id] then return Off(id) end
  if E.Past(id) or X.Never(id) or Off(id) or E.NotYet(id) ~= nil then return true end
  seen = seen or {}
  if seen[id] then return false end
  seen[id] = true
  local c = List(Cfg().now)
  return not Opens(id, function(p)
    if E.Behind(p) then return true end
    if E.Log()[p] then return not Off(p) and not List(Cfg().held)[p] end
    return (Has(c.ids, p) or Has(c.along, p) or Has(c.dq, p)) and not Closed(p, seen)
  end)
end
local function Halfway(c, id) -- one handed in over the sea: this step's part of it done?
  local how, q = List(c.half)[id], E.Log()[id]
  return how ~= nil and q ~= nil and (how == "take" or R.Finished(q) or #List(q.objectives) == 0)
end
function Lg.Left(c) -- what's still to do in a step
  local n = 0
  for _, id in ipairs(List(c.ids)) do if not Closed(id) and not Halfway(c, id) then n = n + 1 end end
  -- (taken along for a later step: one that isn't open at your level yet isn't waited for)
  for _, l in ipairs({ List(c.along), List(c.dq) }) do for _, id in ipairs(l) do if not E.Log()[id] and not Closed(id) and E.QuestReq(id) <= Level() then n = n + 1 end end end
  return n
end
function Lg.Finished(c)
  if c.kind == "quests" then return Lg.Left(c) == 0 end
  if c.kind == "dungeon" then return Cfg().ran[c.d] ~= nil end
  if c.kind == "grind" then return Level() >= (c.to or 0) or Level() > (c.from or 60) end -- (looked at again every level: by then your speed is known better)
  if c.kind == "train" then return c.doneTrain == true end
  return true
end

-- quests in your log that aren't this step's wait: off the route until their own step
local function Hold()
  local c, held = Cfg().now, {}
  for id in pairs(E.Log()) do
    -- (on the way to a dungeon, one Sunstone can't weigh waits too: nothing but the dungeon's own and what you pass)
    if not Has(c.ids, id) and not List(Cfg().free)[id]
       and (c.kind == "dungeon" or Lv.Info(id) or Lv.forDungeon[id] or Cfg().held[id] or Has(c.along, id) or Has(c.dq, id)) then held[id] = true end
  end
  Cfg().held = held
end
-- One more quest on this step's round: does it pay about what the step does? (nil: Sunstone can't tell.) A place on your way costs seconds, one
-- across the zone minutes; asked for by the user's mage, 24 December 2026: finished quests were left out with their taker through the next
-- door, and every quest taken along the way sent the route off to do it.
Lg.PASSING = 25 -- seconds out of the way: always worth it for one that's finished
Lg.HOUR = 3600
-- XP a second over the next hour or so of the plan. (By the step alone, one that's only two hand-ins paid so well a minute that nothing else ever
-- measured up: every quest at the Sepulcher was "slower than your step", 25 December 2026.)
function Lg.Bar()
  local c, L = Lg.Now(), Level()
  if not c then return Lv.Usual(L) end
  local xp, secs = c.kind ~= "train" and c.xp or 0, c.secs or 0
  local camp = Lg.CampSecs()
  if c.kind == "grind" and camp then return E.KillXP(L, L) / camp end
  for _, s in ipairs(plan and plan.steps or List(Cfg().coming)) do
    if secs >= Lg.HOUR then break end
    if s ~= c then
      local part = min(1, max(0, Lg.HOUR - secs) / max(1, s.secs))
      xp, secs = xp + s.xp * part, secs + s.secs * part
    end
  end
  if xp <= 0 or secs <= 0 then return Lv.Usual(L) end
  return secs >= 600 and xp / secs or min(xp / secs, 1.5 * Lv.Usual(L))
end
function Lg.Pays(id, taken)
  local c, here, f = Lg.Now(), E.Here(), Lv.Info(id)
  local q, L = E.Log()[id], Level()
  if not f and q and R.Finished(q) then f = Lv.Hand(id) end -- (a dungeon's, done: only the way to its taker counts)
  if not c or not here or not here.wx or not f then return nil end
  local left = q and Left(q) or 1
  local has = (q or taken) and { done = left <= 0, left = left } or nil
  if left > 0 and (f.elite and not f.cls or f.lvl > L + Lv.K.over or not Lv.Fits(f, L, Lg.Reach())) then return false end
  local seq = { here }
  for i, s in ipairs(List(R.stops)) do
    if i > 30 then break end
    if s.wx and (s.inst == nil or s.inst == here.inst) and s.node and s.node.quest and s.node.quest.id ~= id then seq[#seq + 1] = { wx = s.wx, wy = s.wy, inst = here.inst, m = s.m } end
  end
  local secs, xp = Lv.Extra(f, seq, L, Lg.PaceFactor(), has)
  if not secs then return false end
  if left <= 0 and secs <= Lg.PASSING then return true, secs, xp end
  return xp / max(20, secs) >= Lv.K.theta * Lg.Bar(), secs, xp
end
local near = {} -- { [quest] = { when it was looked at, worth handing in now } }
local function HandIn(id) -- held for a later step, but finished: handed in now when that's hardly out of your way
  local q = E.Log()[id]
  if not q or not R.Finished(q) or Passed(id) or Off(id) then near[id] = nil return false end
  local n = near[id]
  if n and (n[2] or GetTime() - n[1] < 4) then return n[2] end -- (once it's on the route it stays there)
  near[id] = { GetTime(), Lg.Pays(id) == true }
  return near[id][2]
end
function Lg.Holds(id)
  if Lg.Waiting() then
    local q = E.Log()[id]
    return not (q and R.Finished(q)) and not List(Cfg().free)[id]
  end
  return Lg.Following() and Cfg().held[id] == true and not HandIn(id)
end
function Lg.Passing() -- you've come by the taker of a finished one: onto the route with it
  if not Lg.Following() or Lg.Busy() or not NS.cdb.route.enabled then return end
  for id in pairs(List(Cfg().held)) do
    if not (near[id] and near[id][2]) and HandIn(id) then Changed() return end
  end
end
function Lg.Free(id, on) -- you switched one on or off yourself: that's how it stays
  local c = Cfg()
  if on and type(c.passed) == "table" then c.passed[id] = nil end
  if not Lg.Following() then return end
  c.free = type(c.free) == "table" and c.free or {}
  c.free[id] = on or nil
  if on then c.held[id] = nil end
end
function Lg.Begin(c)
  local cfg = Cfg()
  cfg.now, cfg.free, near = c, nil, {}
  if not c then return end
  for i, s in ipairs(List(cfg.coming)) do
    if s == c then for _ = 1, i do table.remove(cfg.coming, 1) end break end
  end
  c.began, c.reach = time(), Lg.Reach()
  Hold()
  Changed()
end
-- the quests the route picks up now
function Lg.Picks()
  local c, out = Lg.Now(), {}
  if not c then return out end
  local room, log, want, got = X.LogRoom(), E.Log(), {}, {}
  if room <= 0 then return out end
  for _, l in ipairs({ List(c.ids), List(c.along), List(c.dq) }) do
    for _, id in ipairs(l) do if not log[id] and not Closed(id) and E.QuestReq(id) <= Level() then want[#want + 1] = id end end
  end
  local function There(p) return got[p] or log[p] ~= nil or E.Behind(p) end
  local more = true
  while more do -- (what fits in the log, never the next of a chain without the one before it)
    more = false
    for _, id in ipairs(want) do
      if #out < room and not got[id] and Opens(id, There) then out[#out + 1], got[id], more = id, true, true end
    end
  end
  for _, id in ipairs(List(c.extra)) do -- (later steps', from givers you pass: Lg.Beside)
    if room - #out > X.SPARE and not got[id] and not log[id] and not Closed(id) and E.QuestReq(id) <= Level() then out[#out + 1], got[id] = id, true end
  end
  return out
end
function Lg.PickOnly(id) -- picked up here, but for a dungeon or for later: the route goes no further with it
  local c = Lg.Now()
  if not c then return false end
  return c.kind == "dungeon" and Has(c.ids, id) or ((Has(c.along, id) or Has(c.dq, id) or Has(c.extra, id)) and not Has(c.ids, id))
end
-- One you switched on yourself: onto the route at once. Left over from an earlier step it waits for the step that takes you to its zone, and doesn't
-- drag this one back there.
function Lg.WantNow(id)
  local c, at = Lg.Now(), List(NS.cdb.route.wantAt)[id]
  if not c or (tonumber(at) and at >= (c.began or 0)) or Has(c.ids, id) then return true end
  local f, Canon, here = Lv.Info(id), NS.Travel.Canon, E.Here()
  if not f then return true end
  local z = Canon(f.S[1].m)
  if z == Canon(c.m or 0) or here and here.m and z == Canon(here.m) then return true end
  for _, q in ipairs(c.kind == "quests" and c.ids or {}) do
    local g = Lv.Info(q)
    if g and Lv.In(g)[z] then return true end
  end
  return false
end
-- Quests of the steps ahead whose givers you pass on this one: taken now and left in the log till their step comes. The log holds 40, and coming
-- back for them costs more than carrying them (the user, 25 December 2026: "no reason not to get them while there"). A few at a time are added
-- as the route is known, never taken off again before the step is done.
Lg.BESIDE, Lg.EXTRAS = 30, 14 -- seconds out of the way at most; how many wait to be picked up at once
local function Way(c, here) -- where this step's route takes you: you, its stops, the flight masters in between
  local pts, T = { here }, NS.Travel
  for i, s in ipairs(List(R.stops)) do
    if i > 30 then break end
    local q = s.node and s.node.quest
    if s.wx and (s.inst == nil or s.inst == here.inst) and s.node and s.node.kind ~= "travel" and not (s.node.kind == "pickup" and q and Has(c.extra, q.id)) then
      local p = { wx = s.wx, wy = s.wy, m = s.m, inst = here.inst }
      local fp = s.fly and T and T.FlightOnTheWay and T.FlightOnTheWay(pts[#pts], p)
      for _, f in ipairs(fp and fp.points or {}) do
        local e = E.Point(f.m, f.x / 100, f.y / 100)
        if e and e.wx and e.inst == here.inst then pts[#pts + 1] = { wx = e.wx, wy = e.wy, m = e.m, inst = e.inst, flown = f.ride } end
      end
      pts[#pts + 1] = p
    end
  end
  return pts
end
local function Walk(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) * 1.3 / 7 end
local function Aside(pts, g) -- seconds out of the way
  local best
  for i, a in ipairs(pts) do
    if a.inst == g.inst then
      local la, b = Walk(a, g), pts[i + 1]
      local d = 2 * la
      if b and not b.flown then
        local ab = Walk(a, b)
        if ab < 200 then d = min(d, la + Walk(g, b) - ab) end
      end
      if not best or d < best then best = d end
    end
  end
  return best
end
local besideAt, besideFor = 0, nil
function Lg.Beside()
  local c = Lg.Now()
  if not c or not plan or Lg.Busy() or not NS.cdb.route.enabled or #List(plan.givers) == 0 or (InCombatLockdown and InCombatLockdown()) then return end
  if besideFor == c and GetTime() < besideAt then return end
  besideFor, besideAt = c, GetTime() + 20
  local n, wait = #Lg.Picks(), 0
  local log, L = E.Log(), Level()
  for _, id in ipairs(List(c.extra)) do if not log[id] and not Closed(id) then wait = wait + 1 end end
  if wait >= Lg.EXTRAS or not X.Room(n) then return end
  local here = E.Here()
  if not here or not here.wx then return end
  local pts, added = Way(c, here), 0
  for _, g in ipairs(plan.givers) do
    if wait + added >= Lg.EXTRAS or not X.Room(n + added) then break end
    local id = g.id
    if g.req <= L and not (Has(c.ids, id) or Has(c.along, id) or Has(c.dq, id) or Has(c.extra, id)) and not log[id] then
      local d = Aside(pts, g)
      if d and d <= Lg.BESIDE and not E.Past(id) and not X.Never(id) and not Off(id) and E.NotYet(id) == nil and not (E.Hidden and E.Hidden(id)) then
        local open, any = true, next(List(g.preS)) == nil
        for _, p in pairs(List(g.preG)) do if not E.Behind(p) then open = false end end
        for _, p in pairs(List(g.preS)) do if E.Behind(p) then any = true end end
        if open and any then c.extra = List(c.extra) c.extra[#c.extra + 1] = id added = added + 1 end
      end
    end
  end
  if added > 0 then Changed() end
end
-- Where a step leads besides its quests: your trainer (once you're the level it's for), a dungeon's door
local there, lookedAt = false, nil -- a killing step: at its camp? when it was last looked for
function Lg.Stop()
  local c = Lg.Now()
  if not c then return nil end
  if c.kind == "grind" and type(c.spot) == "table" and not there then -- (a step with nothing on the map looked broken: 25 December 2026)
    return E.Point(c.spot.m, c.spot.x, c.spot.y), "Kill " .. c.spot.t, "Until level " .. (c.to or Level() + 1)
  end
  local t = c.train
  if t and t.m and not c.doneTrain and (c.kind == "train" or Level() >= (t.L or 60)) then
    return E.Point(t.m, t.x, t.y), "Train at " .. (t.name or "your trainer"), "New spells"
  end
  local d = c.kind == "dungeon" and NS.Dungeons and NS.Dungeons.Get(c.d)
  if d and d.m then
    local first = {}
    for _, id in ipairs(List(c.ids)) do first[id] = true end
    return E.Point(d.m, d.x / 100, d.y / 100), "The way into " .. d.n, "Leveling guide", first -- (its quests come before the door)
  end
end
-- A killing step's camp goes on the route till you're there, and comes back when you've wandered well off.
function Lg.Spot()
  local c = Lg.Now()
  if not c or c.kind ~= "grind" or Lg.Busy() or not NS.cdb.route.enabled then there = false return end
  if type(c.spot) ~= "table" then
    if (InCombatLockdown and InCombatLockdown()) or lookedAt and GetTime() - lookedAt < 60 and not E.cache.camps then return end
    lookedAt = GetTime()
    local r, names = Lg.Camp(c)
    if not r then return end
    c.spot, there = { m = r.p.m, x = r.p.x, y = r.p.y, t = names }, false
    Changed()
    return
  end
  local at, p = E.Here(), E.Point(c.spot.m, c.spot.x, c.spot.y)
  if not (at and at.wx and p and p.wx) or at.inst ~= p.inst then return end
  local d = math.sqrt((at.wx - p.wx) ^ 2 + (at.wy - p.wy) ^ 2)
  if there and d > 200 or not there and d < 60 then
    there = not there
    Changed()
  end
end
function Lg.Status() -- the route has nothing to show: why
  if Lg.Waiting() then return "The leveling guide is working out your next step. This can take a minute." end
  if not Lg.Following() then return nil end
  local c = Lg.Now()
  if not c then return nil end
  if c.kind == "grind" then
    local r, names, n = Lg.Camp(c)
    return "Leveling guide: plain killing pays best here until level " .. c.to .. (r and string.format(": %s, about %d kills. %s", names, n, there and "You're at the spot." or "Go in the guide leads you there.")
      or ". Looking for the best spot near you; the Grind tab has them all.")
  end
  local names, log = {}, E.Log()
  for _, id in ipairs(List(c.ids)) do if not Closed(id) then names[#names + 1] = (E.QuestName(id) or "?") .. (log[id] and "" or " (to pick up)") end end
  if #names > 0 then
    local n, here = #names, E.Here()
    if here and here.inst and c.place and c.place.inst and here.inst ~= c.place.inst then
      return "Leveling guide: this step is in " .. Zone(c.m) .. ", and Sunstone knows no way there from here. Once you're over there the route goes on, or press Skip in the guide."
    end
    if X.LogRoom() <= 0 then return "Leveling guide: your quest log is full, so this step's quests can't be picked up. Hand in or abandon one to go on." end
    return "Leveling guide: the route can't lead you to what's left of this step: " .. table.concat(names, ", ", 1, min(3, n)) .. (n > 3 and " and " .. (n - 3) .. " more" or "")
      .. ". Do it if you know where, or press Skip in the guide to go on."
  end
  return "Leveling guide: nothing for the route in this step right now. Open the guide to see it."
end
function Lg.InStep(id) local c = Lg.Now() return c ~= nil and Has(c.ids, id) end
-- Would a quest in your log get done on this way, for what it's worth? way: places in order. -> yes; or false, and whether it's too far off it
Lg.BYTHEWAY = 0.6 -- share of the plan's pace: less than for a quest you'd go to on its own, it's only while you're there
Lg.FAR = 1000 -- yards off the way each of its places may be
function Lg.OnTheWay(f, way, L, bar)
  local function Off(cands) -- (looked at first: it's quick, and most are far from most steps)
    for _, p in ipairs(cands) do
      for _, w in ipairs(way) do if w.inst == p.inst and (w.wx - p.wx) ^ 2 + (w.wy - p.wy) ^ 2 <= Lg.FAR ^ 2 then return false end end
    end
    return true
  end
  if Off(f.F) then return false, true end
  for _, o in ipairs(f.O) do if Off(o.c) then return false, true end end
  local secs, xp = Lv.Extra(f, way, L, Lg.PaceFactor(), { done = false, left = 1 })
  if not secs then return false, true end
  return xp / max(20, secs) >= Lg.BYTHEWAY * bar, false
end
function Lg.Where(f) return Zone((f.O[1] and f.O[1].c[1] or f.F[1]).m) end -- the zone it's done in
-- Does the plan come by a quest that's not on it, in the next levels, and does it pay by then? -> the step; or false and why not; or nil, there's
-- no plan to go by yet. (With room in the log everything was "Take for later", even what the plan never goes near: the user, 25 December 2026.)
local laterOf, laterAt = {}, nil
function Lg.Later(id, f)
  local steps, now, L0 = plan and plan.steps or List(Cfg().coming), Lg.Now(), Level()
  local key = tostring(steps) .. tostring(now) .. L0
  if laterAt ~= key then laterOf, laterAt = {}, key end
  local m = laterOf[id]
  if m then return m[1], m[2] end
  local bar, reach, walk, slow, ways = Lg.Bar(), Lg.Reach(), nil, nil, 0
  local function Try(s, way)
    local L = max(L0, s.from or L0)
    if not way or #way == 0 or L > L0 + Lg.AHEAD then return false end
    ways = ways + 1
    if f.lvl < L - 4 or f.req > L or not Lv.Fits(f, L, reach and reach + floor((L - L0) / 2)) then return false end
    local ok, far = Lg.OnTheWay(f, way, L, bar)
    if ok then return true end
    if far then walk = true else slow = true end
    return false
  end
  local here = now and not now.way and E.Here() -- (a step from before places were kept with it: by its route)
  local hit = now and Try(now, now.way or here and here.wx and Way(now, here)) and now or nil
  if not hit then for _, s in ipairs(steps) do if s ~= now and Try(s, s.way) then hit = s break end end end
  if not hit and (ways == 0 or not plan) then return nil end -- (a few steps kept over a reload say what's on the way, not what isn't)
  local out
  if hit then out = { hit }
  elseif slow then out = { false, "slow for what it pays" }
  elseif walk then out = { false, "out of your way, " .. Lg.Where(f) }
  else out = { false } end
  laterOf[id] = out
  return out[1], out[2]
end
local function DungeonAhead(d) -- on the plan? nil: no plan to go by yet
  local steps = plan and plan.steps or List(Cfg().coming)
  for _, s in ipairs(steps) do if s.kind == "dungeon" and s.d == d and s.from <= Level() + 12 then return true end end
  if Lv.WithDungeons() and not plan then return nil end
  return false
end

-- One a giver has for you: take it now? -> true and what for, or false and why not (Giver.lua shows it). A third true: not for now, but the plan comes
-- by where it's done, there's room for it in your log and the way back is saved. nil and why: Sunstone can't say (yet).
function Lg.Unsure() return Lg.Waiting() or Lg.Following() and not plan and Lg.Busy() end -- (the note fills in once the plan is there)
function Lg.Advice(id)
  local c, L = Lg.Now(), Level()
  local wait = not c and Lg.Waiting() -- (between two steps: what the plan so far says for sure)
  if not c and not wait then return nil end
  if X.Never(id) or Off(id) then return false, "you switched it off" end
  c = c or { kind = "none" }
  if Has(c.ids, id) then return true end
  if Has(c.dq, id) then return true, "for a dungeon coming up" end
  if Has(c.along, id) then return true, "to deliver on a later step" end
  if List(NS.cdb.route.wantPick)[id] then return true, "you switched it on" end
  local room, dun = X.Room(), Lv.forDungeon[id]
  if dun and c.kind == "dungeon" and c.d == dun[1] then return true, "for " .. c.d end
  if Has(c.extra, id) then return true, "for a later step", true end
  if (c.kind == "quests" or c.kind == "grind") and Lg.Pays(id) then return true, "worth it on this round" end
  for i, s in ipairs(plan and plan.steps or List(Cfg().coming)) do
    if (i > 1 or s ~= c) and s.from <= L + 12 and (Has(s.ids, id) or Has(s.along, id) or Has(s.dq, id)) then
      if room then return true, s.from > L and "for around level " .. s.from or "for a later step", true end
      return false, s.from > L and "comes later, around level " .. s.from or "comes on a later step"
    end
  end
  if dun then
    local on = DungeonAhead(dun[1])
    if on == nil and Lg.Unsure() then return nil, "still being worked out" end
    if on == false then return false, "for " .. dun[1] .. ", not on your plan" end
    if room then return true, "for " .. dun[1], true end
    return false, "for " .. dun[1]
  end
  local f = Lv.Info(id)
  if not f then
    if X.CanWait(id) then return nil, "Sunstone can't tell where it takes you" end
    return false, "not in the guide"
  end
  if f.elite and not f.cls then return false, "needs a group" end
  -- (between two steps: only what the new plan can't change)
  if wait and f.lvl >= L - 7 and f.lvl <= L + 12 then return nil, "still being worked out" end
  if f.slog then return false, string.format("slow for what it pays, about %d kills", floor(f.kills + 0.5)) end
  if f.lvl < L - 4 then return false, "far below you" end
  if not wait then
    local s, why = Lg.Later(id, f)
    if s then
      why = s == c and "on your way, no hurry" or s.from > L and string.format("you'll be in %s around level %d", Lg.Where(f), s.from) or "you'll be in " .. Lg.Where(f) .. " soon"
      if room then return true, why, true end
      return false, "your log is nearly full"
    end
    if s == nil then return nil, Lg.Unsure() and "still being worked out" or "no plan to go by yet" end
    if why and f.lvl <= L + Lv.K.over and Lv.Fits(f, L, Lg.Reach()) then return false, why end
  end
  if f.lvl > L + Lv.K.over then return false, "level " .. f.lvl .. ", hard for you now" end
  if not Lv.Fits(f, L, Lg.Reach()) then return false, f.foe and string.format("its enemies are about level %d, hard for you now", floor(f.foe + 0.5)) or "level " .. f.lvl .. ", hard for you now" end
  return false, "slower than your step"
end

-- The quests in your log the plan has no more use for, and why (the user, 1 January 2027: a few dungeon runs off the plan and the log is full of
-- quests you've outgrown). -> why, what kind, and true when it's only worth a mention (it stays unless you say so); nil: it has its place.
Lg.FARBELOW = 6 -- levels below you: from there a quest pays less and less of its XP (five below it still pays all of it)
local function OnPlan(c, id)
  if Has(c.ids, id) or Has(c.along, id) or Has(c.dq, id) or Has(c.extra, id) then return true end
  for _, s in ipairs(plan and plan.steps or {}) do if Has(s.ids, id) or Has(s.along, id) or Has(s.dq, id) then return true end end
  return false
end
function Lg.Outlived(id, q)
  local c, L = Lg.Now(), Level()
  if not c or not plan or List(Cfg().free)[id] or OnPlan(c, id) then return nil end
  local f, dun = Lv.Info(id), Lv.forDungeon[id]
  local base, lvl = E.QuestXP(id)
  lvl = f and f.lvl or tonumber(lvl) or tonumber(q.level) or 0
  local below, xp = L - lvl, base and E.AdjustedXP(lvl, base, L)
  local pays = xp and "it pays " .. Comma(xp) .. " XP now" or nil
  if dun then
    local d = NS.Dungeons and NS.Dungeons.Get(dun[1])
    if not d or DungeonAhead(dun[1]) or L <= (d.hi or 60) then return nil end
    return string.format("For %s (levels %d to %d), which you've outgrown%s.", dun[1], d.lo or 0, d.hi or 0, pays and ": " .. pays or ""), "low"
  end
  if lvl <= 0 then return nil end
  if below >= Lg.FARBELOW then
    local none = f and f.kills > 0 and E.KillXP(L, floor(f.ml or lvl)) == 0
    return string.format("%d levels below you%s%s, and your plan never comes back to it.", below, pays and ": " .. pays or "", none and ", with nothing for the kills" or ""), "low"
  end
  if not f then return nil end
  if f.elite and not f.cls then return lvl >= L - 2 and "Elite, and not on your plan: it needs a group, or a few more levels." or nil, "group", true end
  if f.lvl > L + Lv.K.over or not Lv.Fits(f, L, Lg.Reach()) then return nil end -- (too hard for now: it waits for you to grow into it)
  if (c.kind == "quests" or c.kind == "grind") and Lg.Pays(id) then return nil end
  if f.slog then return string.format("Slow for what it pays: about %d kills for %s XP, and it's not on your plan.", floor(f.kills + 0.5), Comma(xp or 0)), "slow", below < 3 or nil end
  local s, why = Lg.Later(id, f)
  if s or s == nil or not why then return nil end
  if why:find("^out of your way") then
    return string.format("Your plan doesn't come near it (%s) in the next levels%s.", Lg.Where(f), pays and ": " .. pays or ""), "far", true
  end
  return string.format("Slow for what it pays, even when your plan comes by%s.", pays and ": " .. pays or ""), "slow", below < 3 or nil
end
-- What you'd lose with it beyond its XP: where the quests after it lead. -> what, or nil
function Lg.LeadsTo(id)
  local camp, nxt = List(_G.SunstoneCamp), id
  for _ = 1, 8 do
    nxt = tonumber(E.Q("Quest", nxt, "nextQuestInChain")) or 0
    if nxt <= 0 or nxt == id or E.Done(nxt) then return nil end
    if camp.bag and (nxt == camp.bag.last) then return camp.bag.name or "the Cozy Sleeping Bag" end
    local f = Lv.Info(nxt)
    if f and f.cls then return E.QuestName(nxt) .. ", a quest for your class" end
    local w = X.Worth(nxt, 0)
    if w.up then return w.up.name or "an upgrade" end
  end
end

-- A step made before with a quest that's now clearly too much for you (more than a level over what you can take on)?
local function TooHard(c)
  local reach = Lg.Reach()
  if not reach or c.kind ~= "quests" then return false end
  for _, id in ipairs(List(c.ids)) do
    local f, q = Lv.Info(id), E.Log()[id]
    if f and not Closed(id) and not List(Cfg().free)[id] and not (q and R.Finished(q)) and not Lv.Fits(f, Level(), reach + 1) then return true end
  end
  return false
end
Lg.TooHard = TooHard
-- killing because the quests were too hard, and now you can take on more (Bear Form, a better weapon): quests again
local function Outgrown(c) return c.kind == "grind" and Lg.Reach() ~= nil and Lg.Reach() > (c.reach or -3) end
-- The step after this one, off the plan there is, when it still fits: you go on at once while the rest is worked out again. (Working out a whole
-- plan takes the game a minute or more, and that was just when you'd handed in and stood among the quest givers, with no route and no note:
-- the user, 25 December 2026.) nil: nothing that fits, a new plan first.
function Lg.Next()
  local cfg, L = Cfg(), Level()
  local was, out = cfg.now, nil
  for _, s in ipairs(List(cfg.coming)) do
    if s.from < L - 2 or s.from > L + (s.kind == "quests" and 1 or 0) then break end
    cfg.now = s -- (what's open in a step is asked with that step in mind)
    local done = Lg.Finished(s)
    local fits = not done and not TooHard(s) and not (s.kind == "grind" and L < (cfg.noGrind or 0)) and not (s.kind == "train" and cfg.noTrain == L)
                 and not (s.kind == "dungeon" and not Lv.WithDungeons())
    cfg.now = was
    if fits then out = s end
    if not done then break end
  end
  return out
end
function Lg.Check() -- anything new: the step done, or the character past it?
  if not Lg.Following() then return end
  local c = Cfg().now
  if Lg.Busy() then -- (the plan's being worked out: on to the next one it had, if that still fits)
    local nxt = Lg.Finished(c) and Lg.Next()
    if nxt then Lg.Begin(nxt) end
    return
  end
  local hard = Cfg().hard ~= Level() and TooHard(c) -- (once a level)
  if hard then Cfg().hard = Level() end
  if hard or Outgrown(c) or Lg.Finished(c) or (c.kind == "quests" and Level() >= (c.to or 60) + 2) then
    local nxt = not hard and not Outgrown(c) and Lg.Next() or nil
    Cfg().now = nil
    if nxt then Lg.Begin(nxt) end
    if not Lg.Make(nxt ~= nil) and not nxt then Lg.Again() end
  else
    Hold()
    Changed()
  end
end
function Lg.Skip() -- this step isn't for you: the plan goes on without it
  local c = Cfg().now
  if not c then return end
  if c.kind == "dungeon" then Cfg().ran[c.d] = time()
  elseif c.kind == "train" then c.doneTrain = true Cfg().noTrain = Level()
  elseif c.kind == "grind" then Cfg().noGrind = Level() + 2 -- (quests instead, for two levels)
  elseif c.kind == "quests" then
    NS.cdb.route.noPick = type(NS.cdb.route.noPick) == "table" and NS.cdb.route.noPick or {}
    local cfg = Cfg()
    cfg.passed = type(cfg.passed) == "table" and cfg.passed or {}
    for _, id in ipairs(List(c.ids)) do
      if E.Log()[id] then cfg.passed[id] = Level() elseif not E.Past(id) then NS.cdb.route.noPick[id] = true end
    end
  end
  Cfg().now = nil
  if not Lg.Make(false) then Changed() Lg.Again() end
  Refresh()
end
function Lg.Off() local cfg = Cfg() cfg.follow, cfg.now, cfg.held, cfg.free, cfg.coming = false, nil, {}, nil, nil end
function Lg.Follow(on)
  local cfg = Cfg()
  cfg.follow = on and true or false
  X.judged = nil -- (the quests to abandon go by the plan, or by the run)
  cfg.now, cfg.held, cfg.free, cfg.passed, cfg.noGrind, cfg.noTrain, cfg.coming = nil, {}, nil, nil, nil, nil, nil
  if on then
    if not X.On() then X.SetOn(true) end
    if plan and not plan.kept and plan.L == Level() and time() - plan.at < 600 then Lg.Begin(plan.steps[1]) Coming(plan.steps) -- (kept: it starts after the step you were at)
    elseif not Lg.Make(false) then Lg.Again() end
    if not NS.cdb.route.enabled then R.Enable(true) end
  else
    Changed()
    if X.On() then X.Choose(true) end
  end
  Refresh()
end

---------------------------------------------------------------------------
-- What it looks like
---------------------------------------------------------------------------
local function Title(c)
  if c.kind == "dungeon" then return c.d end
  if c.kind == "train" then return "Your trainer, " .. Zone(c.m) end
  if c.kind == "grind" then
    local r = c == Lg.Now() and E.cache.camps and List(E.cache.camps.rows)[1]
    -- (a later one: where you'd be standing when it starts, often a city. The camp is picked once you're there)
    return "Kill creatures your level, " .. (r and r.p and Zone(r.p.m) or "near " .. Zone(c.m))
  end
  return Zone(c.m)
end
Lg.Title = Title
local function Icon(c)
  if c.kind == "dungeon" then local d = NS.Dungeons and NS.Dungeons.Get(c.d) return d and d.icon ~= "" and d.icon or I .. "INV_Misc_Key_10" end
  return c.kind == "train" and I .. "INV_Misc_Book_09" or c.kind == "grind" and I .. "Ability_DualWield" or I .. "INV_Misc_Map_01"
end
local function Levels(c) return c.from == c.to and ("level " .. c.from) or ("level " .. c.from .. " to " .. c.to) end
local function Bits(c)
  local b = { Levels(c) }
  if c.kind == "quests" then b[#b + 1] = #c.ids .. (#c.ids == 1 and " quest" or " quests") end
  if c.kind == "dungeon" then b[#b + 1] = "needs a group" if #c.ids > 0 then b[#b + 1] = #c.ids .. (#c.ids == 1 and " quest" or " quests") .. " for it" end end
  b[#b + 1] = "about " .. Mins(c.secs)
  if c.travel >= 240 then b[#b + 1] = Mins(c.travel) .. " of that getting there" end
  if c.xp > 0 then b[#b + 1] = Comma(c.xp) .. " XP" end
  if c.train then b[#b + 1] = "train on the way" .. (c.train.cost > 0 and ": about " .. NS.Money(floor(c.train.cost)) or "") end
  return table.concat(b, "  ·  ")
end
local function Soon(delay) NS.Debounce("leveling guide", delay or 3, function() NS.Safe("leveling guide", Lg.Check) end) end
local function Switch(id, on) -- a quest of a step, on or off
  if E.Log()[id] then R.Toggle(id)
  else
    local r = NS.cdb.route
    r.noPick = type(r.noPick) == "table" and r.noPick or {}
    r.noPick[id] = not on or nil
    if on and type(r.off) == "table" then r.off[id] = nil end
    Changed()
  end
  Soon(2)
end
local function QuestRow(id, note, how)
  local f = Lv.Info(id)
  local log, state, ring = E.Log()[id], nil, nil
  local off = X.Never(id) or Off(id)
  if E.Done(id) then state, ring = "done", "good"
  elseif log then state, ring = R.Finished(log) and "ready to hand in" or "in your log", "good"
  elseif off then state = "you switched it off"
  elseif E.NotYet(id) then state = "its giver hasn't got it for you yet"
  elseif f and f.item and E.Have(f.item) > 0 then state = "use " .. (E.ItemName(f.item) or "what starts it") .. " from your bags"
  elseif how then state = how
  else state = f and f.who and ("pick up from " .. f.who) or "to pick up" end
  local b = { state }
  if not f then
    local base, lvl = E.QuestXP(id)
    if base and base > 0 then b[#b + 1] = Comma(E.AdjustedXP(lvl or 0, base, Level())) .. " XP" end
  end
  if f then
    b[#b + 1] = Comma(E.AdjustedXP(f.lvl, f.xp, Level())) .. " XP"
    if f.kind == "errand" then b[#b + 1] = "no fights" elseif f.kind == "gather" then b[#b + 1] = "to find or use, not to kill" else b[#b + 1] = "about " .. max(1, floor(f.kills + 0.5)) .. " kills" end
    if f.cls then b[#b + 1] = "class quest" end
  end
  local up = not log and NS.QuestFind and NS.QuestFind.SPOT and NS.QuestFind.SPOT[id]
  if up then b[#b + 1] = up[1] end
  if note then b[#b + 1] = note end
  return { t = string.format("%s (%d)", E.QuestName(id) or "?", f and f.lvl or E.QuestLevel(id) or 0), d = table.concat(b, "  ·  "), key = "lg" .. id, tex = X.ICON.pickup, ring = ring, dim = E.Done(id) or off or nil, still = true,
           actLabel = not E.Done(id) and (off and "Off" or "On") or nil, act = not E.Done(id) and function() Switch(id, off) end or nil,
           page = NS.QuestFind and function() return NS.QuestFind.Page(id) end or nil }
end
local function GoRow(rows, t, d, m, x, y, label, icon)
  rows[#rows + 1] = { t = t, d = d, tex = icon or I .. "Ability_Tracking", m = m, x = x, y = y, still = true, go = label }
end
-- the best place near you for plain killing: the camp, its creatures' names, the kills it takes to the step's level, seconds a kill
function Lg.Camp(c)
  local res = E.cache.camps
  if not res or res.level ~= Level() or c == Lg.Now() and time() - (res.t or 0) > 900 then
    if c == Lg.Now() and not E.Busy("grind spots") then E.FindCamps(function() Refresh() end) end
    return nil
  end
  local r = List(res.rows)[1]
  if not r or not r.p or (r.xph or 0) <= 0 then return nil end
  local names = {}
  for i = 1, min(2, #r.mobs) do names[i] = E.NpcName(r.mobs[i].id) end
  local need = (UnitXPMax and UnitXPMax("player") or 0) - (UnitXP and UnitXP("player") or 0)
  for l = Level() + 1, (c.to or 0) - 1 do need = need + (Lv.XPNEXT[l] or 0) end
  local secs = 3600 / r.kph
  return r, table.concat(names, " and "), max(1, math.ceil(need / (r.xph / r.kph))), secs
end
-- The rest of a dungeon's quests for you: the ones given inside, the ones a drop starts, and givers too far off to be worth the trip
-- (the user, 25 December 2026: "should have the quests for each dungeon it sends to")
function Lg.DungeonQuests(c)
  local out, d = {}, NS.Dungeons and NS.Dungeons.Get(c.d)
  for _, q in ipairs(List(d and d.quests)) do
    local id = q[1]
    if (q[5] == nil or q[5] == "" or q[5] == E.Side()) and not Has(c.ids, id) and E.QuestOK(id) and (not E.Past(id) or E.Log()[id]) and (q[3] or 0) <= Level() then
      local state, d2, k = tostring(q[6] or ""), nil, 2
      local inside = state:find("inside", 1, true) ~= nil
      local at, _, thing = E.QuestStart(id)
      for _, p in ipairs(List(q.pre)) do -- (what it opens with, when that's a thing somebody drops)
        if not p[3] and not E.Behind(p[1]) and not E.Log()[p[1]] then
          local _, name, item = E.QuestStart(p[1])
          local from = item and List(E.Q("Item", item, "npcDrops"))[1]
          if item then state = "starts with the " .. (name or "?") .. (from and ", a drop from " .. (E.NpcName(from) or "?") or "") .. ". Then " .. state
          else state = "after " .. (p[2] or E.QuestName(p[1]) or "another quest") .. ". " .. state end
          k = 3
        end
      end
      if inside or thing and k == 2 then k = 1 end
      if at and at.wx and k == 2 then state, d2 = "from " .. state, "off your way: only if you're near" end
      out[#out + 1] = { id = id, state = state, d = d2, k = k, xp = select(1, E.QuestXP(id)) or 0 }
    end
  end
  table.sort(out, function(a, b) if a.k ~= b.k then return a.k < b.k end if a.xp ~= b.xp then return a.xp > b.xp end return a.id < b.id end)
  return out
end
local toldIn
function Lg.Entered() -- in the dungeon your step is for: what to look out for in there, said once
  local c = Lg.Now()
  if not c or c.kind ~= "dungeon" or toldIn == c or not (IsInInstance and IsInInstance()) then return end
  local name = GetInstanceInfo and GetInstanceInfo()
  if name ~= c.d then return end
  toldIn = c
  local bits = {}
  for _, m in ipairs(Lg.DungeonQuests(c)) do if m.k == 1 and not E.Log()[m.id] and #bits < 4 then bits[#bits + 1] = (E.QuestName(m.id) or "?") .. " (" .. m.state .. ")" end end
  if #bits > 0 then NS.Print("quests to get in here: " .. table.concat(bits, "; ") .. ".") end
end

local function StepRows(rows, c) -- one step, whole
  if c == Lg.Now() then
    local xph, low, step, rested = Lg.InTheWay(c)
    if xph then
      rows[#rows + 1] = { t = "Kill what's in your way" .. (low < Level() and ", level " .. low .. " and up" or " at your level"), tex = I .. "Ability_DualWield", still = true, key = "lgway",
        d = string.format("At your speed that's about %s XP an hour%s, against %s for the step as a whole. Worth stopping for when they're in your path.", Comma(xph), rested and " while you're rested" or "", Comma(step)) }
    end
  end
  if c.kind == "quests" and Lv.CutOff(c.m) then
    rows[#rows + 1] = { t = "The way into " .. Zone(c.m) .. " isn't in Sunstone's maps", d = "The time to get there is a guess from the distance.", dim = true, still = true }
  end
  if c.kind == "dungeon" then
    local d = NS.Dungeons and NS.Dungeons.Get(c.d)
    if d then rows[#rows + 1] = { t = c.d, d = "Levels " .. d.lo .. "-" .. d.hi .. ". Its bosses, loot, upgrades for you and map.", tex = Icon(c), still = true, page = function() return NS.Dungeons.Page(d) end,
                                  actLabel = d.m and "Go" or nil, act = d.m and function() NS.Arrow.Go(d.m, d.x / 100, d.y / 100, d.n) end or nil } end
  elseif c.kind == "grind" then
    rows[#rows + 1] = { t = "Plain killing beats the quests in reach for now", d = "Until level " .. c.to .. ". The Grind tab has more camps near you.", tex = Icon(c), still = true,
                        actLabel = "Grind tab", act = function() NS.Window.Open("grind") end }
    local r, names, n, secs = Lg.Camp(c)
    if r then
      GoRow(rows, names, string.format("The best camp near you, %s. About %d kills to level %d, some %s at your speed.", (E.Far(r.p)), n, c.to, Mins(n * secs)), r.p.m, r.p.x, r.p.y, "Camp", Icon(c))
    elseif c == Lg.Now() then rows[#rows + 1] = { t = "Looking for the best camp near you...", dim = true, still = true } end
  end
  if #List(c.ids) > 0 then rows[#rows + 1] = { h = c.kind == "dungeon" and "Pick these up first" or string.format("Its quests (%d)", #c.ids) } end
  for _, id in ipairs(List(c.ids)) do
    local f = Lv.Info(id)
    rows[#rows + 1] = QuestRow(id, List(c.half)[id] and "handed in over the sea, on a later step" or f and f.blind and "Sunstone doesn't know where all of it is done" or nil)
  end
  if c.kind == "dungeon" then
    local more = Lg.DungeonQuests(c)
    if #more > 0 then rows[#rows + 1] = { h = "More quests for it" } end
    for _, m in ipairs(more) do rows[#rows + 1] = QuestRow(m.id, m.d, m.state) end
  end
  local extra = {}
  for _, id in ipairs(List(c.extra)) do if not Has(c.ids, id) and not Has(c.along, id) and not Has(c.dq, id) then extra[#extra + 1] = id end end
  if #List(c.along) + #List(c.dq) + #extra > 0 then rows[#rows + 1] = { h = "Pick these up too, for later" } end
  for _, id in ipairs(List(c.along)) do rows[#rows + 1] = QuestRow(id, "to deliver on a later step") end
  for _, id in ipairs(List(c.dq)) do rows[#rows + 1] = QuestRow(id, "for a dungeon coming up") end
  for _, id in ipairs(extra) do rows[#rows + 1] = QuestRow(id, "on your way, for a later step: it waits in your log") end
  local t = c.train
  if t then
    GoRow(rows, "Train at " .. (t.name or "your trainer"), Zone(t.m) .. "  ·  up to level " .. t.L .. (t.cost > 0 and ("  ·  about " .. NS.Money(floor(t.cost))) or "")
      .. (t.short > 0 and ("  ·  about " .. NS.Money(floor(t.short)) .. " more than you'd have then: take the spells you use most") or ""), t.m, t.x, t.y, t.name or "Trainer", I .. "INV_Misc_Book_09")
  end
end
local function StepPage(cs)
  local rows = {}
  for i, c in ipairs(cs) do
    if #cs > 1 then rows[#rows + 1] = { h = string.format("Round %d: %s", i, Bits(c)) } end
    StepRows(rows, c)
  end
  return { title = Title(cs[1]), icon = Icon(cs[1]), rows = rows, sub = #cs == 1 and Bits(cs[1]) or string.format("level %d to %d", cs[1].from, cs[#cs].to) }
end
-- rounds one after another in the same zone read as one stay
local function Stays(steps)
  local out = {}
  for _, c in ipairs(steps) do
    local l = out[#out]
    if l and c.kind == "quests" and l[1].kind == "quests" and l[1].m == c.m then l[#l + 1] = c else out[#out + 1] = { c } end
  end
  return out
end
local function StayRow(cs, k)
  local a, b = cs[1], cs[#cs]
  local all = a
  if #cs > 1 then
    all = { kind = a.kind, m = a.m, from = a.from, to = b.to, travel = a.travel, secs = 0, xp = 0, ids = {}, train = nil }
    for _, c in ipairs(cs) do
      all.secs, all.xp, all.train = all.secs + c.secs, all.xp + c.xp, all.train or c.train
      for _, id in ipairs(c.ids) do all.ids[#all.ids + 1] = id end
    end
  end
  return { t = k .. ". " .. Title(a), d = Bits(all), tex = Icon(a), key = "lgs" .. k, still = true, m = a.place and a.place.m, x = a.place and a.place.x, y = a.place and a.place.y, page = function() return StepPage(cs) end }
end

local HOW = "Sunstone plays your character forward, from where you are to 60. At each step it weighs every quest giver your side can get to for your level: "
  .. "what their quests give (XP, the creatures on the way, coin for your training, what they open next) for the time they take: the way there on foot, by flight, boat or "
  .. "zeppelin, the walking, the kills with their drop chances. It goes to the best place, does its round, levels up and looks again.\n\n"
  .. "When plain killing beats the quests in reach, that's the step instead. How fast you kill is timed on you: your class's own fights, and kills one after another in "
  .. "one spot apart from kills on a quest's rounds.\n\n"
  .. "Quests without fights come early, while kills are slow. Class quests count extra as soon as they open. Your trainer is on the plan whenever new spells are worth the stop. "
  .. "Each dungeon near your path is run once, two levels or so into its range, with its quests picked up in the towns you pass before it.\n\n"
  .. "The times are a character's that starts with nothing, at the pace recorded on ordinary ones; yours takes over as you fight. Several plans are "
  .. "worked out and the fastest kept. It's an estimate: luck, other players and breaks aren't in it.\n\n"
  .. "Follow gives the step you're at to the route. Quests in your log that belong to a later step wait (Quests tab: On brings one back now), and later steps' quests "
  .. "are picked up when you pass their givers anyway: your log holds " .. X.LOG .. ". It's worked out again when a step is done."

function Lg.Page()
  local rows, cfg = {}, Cfg()
  local L = Level()
  if L >= 60 then return { title = "Leveling guide", icon = Lg.ICON, rows = { { t = "You're level 60", d = "Nothing left to plan here.", still = true } } } end
  if not plan and not Lg.Busy() and not Lg.why then Lg.Make(cfg.now ~= nil) end
  local on = cfg.follow == true
  rows[1] = { t = on and "Following the guide" or "Follow the guide", tex = Lg.ICON, ring = on and "good" or "warn", actLabel = on and "On" or "Off", act = function() Lg.Follow(not on) end,
              d = on and "The route picks up, does and hands in this step's quests. Off goes back to the quests around you."
                or "On gives the route each step's quests in turn, from zone to zone. Off, this page is just to read." }
  if Lg.Busy() then rows[#rows + 1] = { t = plan and "Working it out again..." or "Working out your plan...", d = "A minute or so, in the background.", dim = true, still = true }
  elseif Lg.why then rows[#rows + 1] = { t = Lg.why, still = true, actLabel = "Try again", act = function() Lg.Make(cfg.now ~= nil) Refresh() end } end
  local now = Lg.Now()
  if now then
    rows[#rows + 1] = { h = "Now" }
    rows[#rows + 1] = { t = Title(now), d = Bits(now), tex = Icon(now), hot = true, still = true, page = function() return StepPage({ now }) end, actLabel = "Skip", act = Lg.Skip }
    StepRows(rows, now)
    local drop = X.DropRow() -- what's in your log that the plan has no more use for
    if drop then rows[#rows + 1] = drop end
    local reach, less = Lg.Reach(), Lg.Easier()
    local top = L + (reach or 3)
    rows[#rows + 1] = { t = "Enemies up to level " .. top, key = "lgreach", tex = I .. "Ability_Creature_Cursed_02", still = true, dim = less == 0 or nil,
      d = less > 0 and "Lowered by you, until level " .. (Cfg().easy.L + 2) .. ". Usual goes back to what your health and damage say."
        or (reach and "What you can beat alone with health to spare, going by your own spells, weapon and health now." or "The usual limit.") .. " Still too strong? Easier takes a level off and plans again.",
      actLabel = less > 0 and top <= L - 2 and "Usual" or "Easier", act = function() Lg.TooStrong(not (less > 0 and top <= L - 2)) end }
    if less > 0 and top > L - 2 then rows[#rows + 1] = { t = "Back to the usual enemies", key = "lgusual", tex = I .. "Ability_DualWield", still = true, dim = true, actLabel = "Usual", act = function() Lg.TooStrong(false) end } end
  end
  if plan and #plan.steps > 0 then
    rows[#rows + 1] = { h = now and "After that" or "The plan from here" }
    local n, stays = 0, Stays(plan.steps)
    -- (the plan's own first step is the one being followed, when it was made with it)
    for i, cs in ipairs(stays) do
      if not (now and cs[1] == now) then
        n = n + 1
        rows[#rows + 1] = StayRow(cs, n)
        if n >= 14 and cs[#cs].to > L + 4 or n >= 24 then break end
      end
    end
    local t = {}
    for l = (floor(L / 5) + 1) * 5, 60, 5 do if plan.to[l] then t[#t + 1] = string.format("level %d in %s", l, plan.to[l] < 5400 and Mins(plan.to[l]) or string.format("%d hours", floor(plan.to[l] / 3600 + 0.5))) end end
    if #t > 0 then rows[#rows + 1] = { h = "How long" } rows[#rows + 1] = { t = "About, of play", d = table.concat(t, "  ·  "), tex = I .. "INV_Misc_PocketWatch_01", still = true } end
    if #stays > n + 1 then
      rows[#rows + 1] = { t = "The whole way to 60", d = #stays .. " stops in all.", tex = Lg.ICON, still = true, page = function()
        local all = {}
        for i, cs in ipairs(Stays(plan.steps)) do all[i] = StayRow(cs, i) end
        return { title = "The whole way to 60", icon = Lg.ICON, rows = all, sub = "It's worked out again as you go: the far end will change" }
      end }
    end
    rows[#rows + 1] = { t = "Best zones by level", d = "Where the quests pay best at your level, and at 40, 45, 50 and 55.", tex = I .. "INV_Misc_Map_01", still = true, page = Lg.ZonesPage }
  end
  rows[#rows + 1] = { h = "Settings" }
  local dun = Lv.WithDungeons()
  rows[#rows + 1] = { t = "Dungeons on the plan", d = "One run of each near your path. Off for playing alone.", tex = I .. "INV_Misc_Key_10", ring = dun and "good" or "warn", still = true, actLabel = dun and "On" or "Off",
                      act = function() cfg.dungeons = not dun if type(cfg.now) == "table" and cfg.now.kind == "dungeon" then cfg.now = nil end Lg.Make(cfg.now ~= nil) Refresh() end }
  rows[#rows + 1] = { t = "Plan again from here", d = "Forgets the step you're at and looks at everything anew.", tex = I .. "Spell_Nature_TimeStop", still = true, actLabel = "Plan", act = function() cfg.now = nil Lg.Make(false) Refresh() end }
  rows[#rows + 1] = { t = "How it's worked out", d = HOW, dim = true, still = true }
  return { title = "Leveling guide", icon = Lg.ICON, rows = rows, sub = "Every zone and city your side can get to, weighed for the fastest way to 60" }
end

function Lg.ZonesPage()
  local rows = {}
  if not plan then return { title = "Best zones by level", icon = I .. "INV_Misc_Map_01", rows = { { t = "The plan comes first", d = "Open the leveling guide.", still = true } } } end
  if not Lg.zones and not Lg.Busy() and not E.Busy("leveling zones") then
    E.Job("leveling zones", function()
      local out = { { L = plan.from.L, list = Lv.Zones(Lv.Fresh(plan.from)) } }
      for _, L in ipairs({ 40, 45, 50, 55 }) do if plan.snap[L] and L > plan.from.L then out[#out + 1] = { L = L, list = Lv.Zones(plan.snap[L]) } end end
      return out
    end, function(res) Lv.Rest() Lg.zones = res Refresh() end)
  end
  if not Lg.zones then rows[1] = { t = "Comparing the zones...", d = "Half a minute or so.", dim = true, still = true } end
  for _, z in ipairs(Lg.zones or {}) do
    rows[#rows + 1] = { h = "At level " .. z.L }
    for i, e in ipairs(z.list) do
      if i > 7 then break end
      rows[#rows + 1] = { t = i .. ". " .. Zone(e.m), still = true, tex = I .. "INV_Misc_Map_01",
        d = string.format("about %s XP an hour with the way there (%s)  ·  %d quests worth it, %s, %s XP", Comma(e.xp / e.t * 3600), Mins(e.travel), e.n, Mins(e.t), Comma(e.xp)) }
    end
    if #z.list == 0 then rows[#rows + 1] = { t = "Nothing beats plain killing by much", still = true, dim = true } end
  end
  return { title = "Best zones by level", icon = I .. "INV_Misc_Map_01", rows = rows, sub = "Doing the quests worth it in one zone, one after another, with what you'd have done by then" }
end

function Lg.Row() -- on the XP & Route tab
  if Level() >= 60 then return nil end
  local on, now, d = Cfg().follow == true, Lg.Now(), nil
  if Lg.Busy() and not now then d = "Working out your plan..."
  elseif now then
    local left = Lg.Left(now)
    d = "Now: " .. Title(now) .. (now.kind == "quests" and string.format(", %d of %d quests left", min(left, #now.ids), #now.ids) or "")
    local nxt = plan and plan.steps[1] ~= now and plan.steps[1] or plan and plan.steps[2]
    if nxt then d = d .. ". Then: " .. Title(nxt) end
  else d = "The fastest way to 60 from where you are: which zones, cities and dungeons in what order, and what to do in each." end
  return { t = "Leveling guide", key = "lvguide", tex = Lg.ICON, page = Lg.Page, ring = on and "good" or "warn", actLabel = on and "On" or "Off", act = function() Lg.Follow(not on) end, d = d }
end

---------------------------------------------------------------------------
-- Keeping up with you
---------------------------------------------------------------------------
local function Accepted(id)
  local c = Lg.Now()
  if not c or type(id) ~= "number" or Has(c.ids, id) or Has(c.along, id) or Has(c.dq, id) then return end
  local f = Lv.Info(id)
  -- one you took yourself or a next one just offered: with this step if it pays for the time it adds, else it waits for its own
  if f and (c.kind == "quests" or c.kind == "grind") and Lg.Pays(id, true) then c.ids = List(c.ids) c.ids[#c.ids + 1] = id return end
  if f and not Has(c.extra, id) then
    local yes = Lg.Advice(id)
    NS.Print((E.QuestName(id) or "that quest") .. (yes == false and " isn't on the leveling guide's way, so it stays off the route." or " waits for a later step of the leveling guide.") .. " The Quests tab's On brings it onto the route now.")
  end
end
local ranAt
local function Ran() -- a dungeon you've been through counts as run, on the plan or not
  local Bt = NS.BossTrack
  local s = Bt and Bt.State and Bt.State()
  -- (the cheap questions first: looking its bosses up by name takes a few milliseconds)
  if not s or type(s.kills) ~= "table" or next(s.kills) == nil or (IsInInstance and IsInInstance()) then return end
  local spent = (s.t or 0) + (s.inAt and max(0, time() - s.inAt) or 0)
  if spent < 20 * 60 or ranAt == spent then return end
  ranAt = spent
  local d = Bt.Current(s)
  local kills = 0
  for _, k in pairs(List(d and List(s.kills)[d.n])) do if k then kills = kills + 1 end end
  if d and kills >= 2 and not Cfg().ran[d.n] then
    Cfg().ran[d.n] = time()
    Soon(5)
  end
end
function Lg:Init()
  NS.On("QUEST_ACCEPTED", function(a, b)
    local id = (type(b) == "number" and b > 0) and b or a
    Lg.Broke()
    NS.Safe("leveling guide", Accepted, id)
    Soon(3)
  end)
  NS.On("QUEST_TURNED_IN", function() Lg.Broke() Soon(4) end)
  NS.On("QUEST_REMOVED", function() Soon(5) end)
  NS.On("PLAYER_LEVEL_UP", function() Soon(6) C_Timer.After(90, function() NS.Safe("quests to abandon", X.TellDrops) end) end)
  local craft = false
  NS.On("TRAINER_SHOW", function() craft = IsTradeskillTrainer ~= nil and IsTradeskillTrainer() == true end) -- (a cooking trainer doesn't end the step)
  NS.On("TRAINER_CLOSED", function()
    local c = Lg.Now()
    if c and c.train and not craft and (c.kind == "train" or Level() >= (c.train.L or 60)) then c.doneTrain = true Soon(2) end
  end)
  C_Timer.NewTicker(60, function() NS.Safe("leveling guide", Ran) end)
  NS.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(8, function() NS.Safe("leveling guide", Lg.Entered) end) end)
  C_Timer.NewTicker(5, function() NS.Safe("leveling guide", Lg.Passing) NS.Safe("leveling guide", Lg.Beside) end)
  C_Timer.NewTicker(4, function() NS.Safe("leveling guide", Lg.Spot) end)
  C_Timer.After(20, function() -- (back in the game: the step you were at goes on, the rest is worked out again)
    if Cfg().follow and Level() < 60 and not plan then
      local c = Cfg().now
      if type(c) ~= "table" or Lg.Finished(c) or Level() >= (c.to or 60) + 2 or TooHard(c) or Outgrown(c) then
        local nxt = Lg.Next()
        Cfg().now = nil
        if nxt then Lg.Begin(nxt) end
      end
      NS.Safe("leveling guide", Lg.Make, Cfg().now ~= nil)
    end
  end)
end

NS.Command("guide", "[on|off] - the leveling guide: the fastest way to 60 from where you are, zone by zone", function(rest)
  rest = (rest or ""):lower()
  if rest == "on" or rest == "off" then
    Lg.Follow(rest == "on")
    NS.Print(rest == "on" and "following the leveling guide: each step's quests go to the route." or "the leveling guide is off: back to the quests around you.")
    return
  end
  NS.Window.Open("route")
  NS.Window.OpenPage(Lg.Page)
end)
