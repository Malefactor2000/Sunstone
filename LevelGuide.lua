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
function Lg.Paced(t, k) -- (the recorder tells: seconds of solo play, kills)
  if not NS.cdb then return end
  local L = Level()
  NS.cdb.pace = type(NS.cdb.pace) == "table" and NS.cdb.pace or {}
  local p = type(NS.cdb.pace[L]) == "table" and NS.cdb.pace[L] or { t = 0, k = 0 }
  p.t, p.k = p.t + (t or 0), p.k + (k or 0)
  NS.cdb.pace[L] = p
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
  local st = { L = Level(), xp = UnitXP and UnitXP("player") or 0, pos = here, done = {}, inlog = {}, shun = {}, ran = {}, fp = {}, money = GetMoney and GetMoney() or 0, pace = Lg.PaceFactor() }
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
  return st
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
local plan -- { L, at, steps, to = { [level] = seconds }, snap }
function Lg.Busy() return E.Busy("leveling") end
function Lg.Plan() return plan end

-- Rounds one after another in the same zone: one sweep, as long as all of it is open to you from the start (its quests picked up together, the
-- areas done once, handed in together). The planner takes the best round, then the next best; done one by one that's back and forth.
Lg.SWEEP, Lg.SWEEPSECS = 16, 6000 -- quests at once (the log holds 20), seconds
local function Joins(a, b)
  if a.kind ~= "quests" or b.kind ~= "quests" or a.m ~= b.m or b.travel >= 240 then return false end
  if #a.ids + #b.ids > Lg.SWEEP or a.secs + b.secs > Lg.SWEEPSECS then return false end
  for _, id in ipairs(b.ids) do
    local f = Lv.Info(id)
    if not f or f.req > a.from or f.lvl - a.from > (f.kind == "kill" and Lv.K.over or f.kind == "gather" and 4 or 9) or (a.half and a.half[id]) then return false end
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
    if s.kind == "dungeon" then c.d, c.m = s.d.n, s.d.m
    elseif s.kind == "grind" then c.m = s.pos.m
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

-- the step you're at, finished: what's left of it is taken as done before the rest is planned
local function PlayNow(st, c)
  if type(c) ~= "table" then return end
  local left = 0
  for _, id in ipairs(List(c.ids)) do
    if List(c.half)[id] then st.inlog[id] = { done = c.half[id] == "do", left = c.half[id] == "do" and 0 or 1 }
    elseif not st.done[id] then
      left = left + 1
      local f = Lv.Facts()[id]
      if f then
        st.xp = st.xp + E.AdjustedXP(f.lvl, f.xp, st.L) + f.kills * E.KillXP(st.L, f.lvl)
        if f.F[1] then st.pos = f.F[1] end
      end
      st.done[id], st.inlog[id] = true, nil
    end
  end
  for _, l in ipairs({ List(c.along), List(c.dq) }) do for _, id in ipairs(l) do if not st.done[id] then st.inlog[id] = { done = true, left = 0 } end end end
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
function Lg.Make(keep, done)
  if Lg.Busy() or Level() >= 60 or (InCombatLockdown and InCombatLockdown() and not plan) then return false end
  Lg.why = nil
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
    local best, bk
    local to = min(60, you.L + 8)
    if #Lg.TRY > 1 then
      for _, k in ipairs(Lg.TRY) do
        Use(k)
        local st = Lv.Simulate(you, { to = to, deep = 1, policy = k.policy, snap = false })
        if st.L >= to and (not best or st.t < best) then best, bk = st.t, k end
      end
    end
    bk = bk or Lg.TRY[1]
    Use(bk)
    return { st = Lv.Simulate(you, { to = 60, deep = 1, policy = bk.policy }), L = Level(), now = now, you = you }
  end, function(res)
    if type(res) == "table" and res.st then res.steps = Steps(res.st) end
    Lv.Rest()
    if type(res) ~= "table" or res.none then
      Lg.why = "Sunstone can't tell where you are, or its quest list isn't ready yet. Try again in a moment, out in the open."
      if Cfg().follow and not Cfg().now then Lg.Again() end
      Refresh()
      return
    end
    plan = { L = res.L, at = time(), steps = res.steps or {}, to = res.st and res.st.at or {}, snap = res.st and res.st.snap or {}, from = res.you }
    Lg.zones = nil
    if Cfg().follow and not Cfg().now then Lg.Begin(plan.steps[1]) end
    if done then NS.Safe("leveling guide", done) end
    Refresh()
  end)
end

---------------------------------------------------------------------------
-- Following it: the step you're at, given to the route
---------------------------------------------------------------------------
function Lg.Following() return NS.cdb ~= nil and type(NS.cdb.leveling) == "table" and NS.cdb.leveling.follow == true and type(NS.cdb.leveling.now) == "table" and Level() < 60 end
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
  if c.kind == "grind" then return Level() >= (c.to or 0) end
  if c.kind == "train" then return c.doneTrain == true end
  return true
end

-- quests in your log that aren't this step's wait: off the route until their own step
local function Hold()
  local c, held = Cfg().now, {}
  for id in pairs(E.Log()) do
    if not Has(c.ids, id) and not List(Cfg().free)[id] and (Lv.Info(id) or Lv.forDungeon[id] or Cfg().held[id] or Has(c.along, id) or Has(c.dq, id)) then held[id] = true end
  end
  Cfg().held = held
end
function Lg.Holds(id) return Lg.Following() and Cfg().held[id] == true end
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
  cfg.now, cfg.free = c, nil
  if not c then return end
  c.began = time()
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
  return out
end
function Lg.PickOnly(id) -- picked up here, but for a dungeon or for later: the route goes no further with it
  local c = Lg.Now()
  if not c then return false end
  return c.kind == "dungeon" and Has(c.ids, id) or ((Has(c.along, id) or Has(c.dq, id)) and not Has(c.ids, id))
end
-- Where a step leads besides its quests: your trainer (once you're the level it's for), a dungeon's door
function Lg.Stop()
  local c = Lg.Now()
  if not c then return nil end
  local t = c.train
  if t and t.m and not c.doneTrain and (c.kind == "train" or Level() >= (t.L or 60)) then
    return E.Point(t.m, t.x, t.y), "Train at " .. (t.name or "your trainer"), "New spells"
  end
  local d = c.kind == "dungeon" and NS.Dungeons and NS.Dungeons.Get(c.d)
  if d and d.m then return E.Point(d.m, d.x / 100, d.y / 100), "The way into " .. d.n, "Leveling guide", true end
end
function Lg.Status() -- the route has nothing to show: why
  if not Lg.Following() then return nil end
  local c = Lg.Now()
  if not c then return Lg.Busy() and "The leveling guide is working out your plan..." or nil end
  if c.kind == "grind" then return "Leveling guide: plain killing pays best here until level " .. c.to .. ". The Grind tab has the camps near you." end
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

function Lg.Check() -- anything new: the step done, or the character past it?
  if not Lg.Following() or Lg.Busy() then return end
  local c = Cfg().now
  if Lg.Finished(c) or (c.kind == "quests" and Level() >= (c.to or 60) + 2) then
    Cfg().now = nil
    if not Lg.Make(false) then Lg.Again() end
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
function Lg.Off() local cfg = Cfg() cfg.follow, cfg.now, cfg.held, cfg.free = false, nil, {}, nil end
function Lg.Follow(on)
  local cfg = Cfg()
  cfg.follow = on and true or false
  cfg.now, cfg.held, cfg.free, cfg.passed = nil, {}, nil, nil
  if on then
    if not X.On() then X.SetOn(true) end
    if plan and plan.L == Level() and time() - plan.at < 600 then Lg.Begin(plan.steps[1]) elseif not Lg.Make(false) then Lg.Again() end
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
  if c.kind == "grind" then return "Kill creatures your level, " .. Zone(c.m) end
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
local function QuestRow(id, note)
  local f = Lv.Info(id)
  local log, state, ring = E.Log()[id], nil, nil
  local off = X.Never(id) or Off(id)
  if E.Done(id) then state, ring = "done", "good"
  elseif log then state, ring = R.Finished(log) and "ready to hand in" or "in your log", "good"
  elseif off then state = "you switched it off"
  elseif E.NotYet(id) then state = "its giver hasn't got it for you yet"
  elseif f and f.item and E.Have(f.item) > 0 then state = "use " .. (E.ItemName(f.item) or "what starts it") .. " from your bags"
  else state = f and f.who and ("pick up from " .. f.who) or "to pick up" end
  local b = { state }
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
local function StepRows(rows, c) -- one step, whole
  if c.kind == "quests" and Lv.CutOff(c.m) then
    rows[#rows + 1] = { t = "The way into " .. Zone(c.m) .. " isn't in Sunstone's maps", d = "The time to get there is a guess from the distance.", dim = true, still = true }
  end
  if c.kind == "dungeon" then
    local d = NS.Dungeons and NS.Dungeons.Get(c.d)
    if d then rows[#rows + 1] = { t = c.d, d = "Levels " .. d.lo .. "-" .. d.hi .. ". Its bosses, loot, upgrades for you and map.", tex = Icon(c), still = true, page = function() return NS.Dungeons.Page(d) end,
                                  actLabel = d.m and "Go" or nil, act = d.m and function() NS.Arrow.Go(d.m, d.x / 100, d.y / 100, d.n) end or nil } end
  elseif c.kind == "grind" then
    rows[#rows + 1] = { t = "No quests in reach pay as well as plain killing here", d = "Until level " .. c.to .. ". The Grind tab has the best camps near you.", tex = Icon(c), still = true,
                        actLabel = "Grind tab", act = function() NS.Window.Open("grind") end }
  end
  if #List(c.ids) > 0 then rows[#rows + 1] = { h = c.kind == "dungeon" and "Pick these up first" or string.format("Its quests (%d)", #c.ids) } end
  for _, id in ipairs(List(c.ids)) do
    local f = Lv.Info(id)
    rows[#rows + 1] = QuestRow(id, List(c.half)[id] and "handed in over the sea, on a later step" or f and f.blind and "Sunstone doesn't know where all of it is done" or nil)
  end
  if #List(c.along) + #List(c.dq) > 0 then rows[#rows + 1] = { h = "Pick these up too, for later" } end
  for _, id in ipairs(List(c.along)) do rows[#rows + 1] = QuestRow(id, "to deliver on a later step") end
  for _, id in ipairs(List(c.dq)) do rows[#rows + 1] = QuestRow(id, "for a dungeon coming up") end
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
  .. "Quests without fights come early, while kills are slow. Class quests count extra as soon as they open. Your trainer is on the plan whenever new spells are worth the stop. "
  .. "Each dungeon near your path is run once, two levels or so into its range, with its quests picked up in the towns you pass before it.\n\n"
  .. "The times are a character's that starts with nothing, at the pace recorded on ordinary ones; yours takes over as you fight. Several plans are "
  .. "worked out and the fastest kept. It's an estimate: luck, other players and breaks aren't in it.\n\n"
  .. "Follow gives the step you're at to the route. Quests in your log that belong to a later step wait (Quests tab: On brings one back now). It's worked out again when a step is done."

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
  -- one you took yourself or a next one just offered: with this step if it's around here, else it waits for its own
  if f and c.kind == "quests" and c.place and not f.elite and f.lvl <= Level() + Lv.K.over then
    local far = 0
    for _, l in ipairs({ f.O[1] and f.O[1].c or f.F, f.F }) do
      local p = l[1]
      far = max(far, p.inst == c.place.inst and math.sqrt((p.wx - c.place.wx) ^ 2 + (p.wy - c.place.wy) ^ 2) or 1e6)
    end
    if far <= max(1800, Lv.K.wide) then c.ids[#c.ids + 1] = id return end
  end
  if f then NS.Print((E.QuestName(id) or "that quest") .. " waits for a later step of the leveling guide. The Quests tab's On brings it onto the route now.") end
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
    NS.Safe("leveling guide", Accepted, id)
    Soon(3)
  end)
  NS.On("QUEST_TURNED_IN", function() Soon(4) end)
  NS.On("QUEST_REMOVED", function() Soon(5) end)
  NS.On("PLAYER_LEVEL_UP", function() Soon(6) end)
  local craft = false
  NS.On("TRAINER_SHOW", function() craft = IsTradeskillTrainer ~= nil and IsTradeskillTrainer() == true end) -- (a cooking trainer doesn't end the step)
  NS.On("TRAINER_CLOSED", function()
    local c = Lg.Now()
    if c and c.train and not craft and (c.kind == "train" or Level() >= (c.train.L or 60)) then c.doneTrain = true Soon(2) end
  end)
  C_Timer.NewTicker(60, function() NS.Safe("leveling guide", Ran) end)
  C_Timer.After(20, function() -- (back in the game: the step you were at goes on, the rest is worked out again)
    if Cfg().follow and Level() < 60 and not plan then
      local c = Cfg().now
      if type(c) ~= "table" or Lg.Finished(c) or Level() >= (c.to or 60) + 2 then Cfg().now = nil end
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
