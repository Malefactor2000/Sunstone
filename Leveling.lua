-- Sunstone: the leveling guide. A plan from where you are to 60, over every zone and city your side can get to, not just the one you're in
-- (asked for by the user, 23 December 2026). It plays your character forward: at each step it weighs every place with quests for your
-- level by what they'd give for the time, the way there by foot, flight, boat and zeppelin included, goes to the best one, does its round,
-- levels up and looks again. Quests that only take talking, carrying or picking things up cost no fights, so they come first while you're
-- weak and slow; class quests come when they open; each dungeon near your path is run once, with its quests picked up first.
-- The numbers are a character's that starts from nothing. Yours are used once you've fought enough to know them.
-- Information only: it plans and shows; it accepts, moves and presses nothing.

local _, NS = ...
local Lv = NS.Module("Leveling")
NS.Leveling = Lv
local E, R, X = NS.Engine, NS.Route, NS.XPRun
local floor, max, min, sqrt, huge = math.floor, math.max, math.min, math.sqrt, math.huge

local function List(t) return type(t) == "table" and t or {} end

---------------------------------------------------------------------------
-- What things take and give
---------------------------------------------------------------------------
Lv.K = {
  theta = 0.70,     -- a quest joins a round when it pays at least this share of what the round pays so far
  chain = 0.35,     -- a quest that opens another gets this share of the next one's XP
  class = 0.60,     -- a quest for a class spell (a pet, a demon, a form, a stance) that's open counts as this share of a level on top
  own = 0.05,       -- any other quest only your class gets
  gold = 1.0,       -- XP a copper is worth while training costs more than you have, at level 10 (falls as you level)
  most = 16,        -- quests a round
  long = 95 * 60,   -- seconds a round may take before nothing more is added
  hubs = 8,         -- places looked at closely at each step
  deep = 2,         -- of those, how many are played on for a while before one is chosen
  ahead = 2,        -- rounds played on
  wide = 1100,      -- yards: givers this close to a place belong to its round
  dungeon = 25,     -- minutes a dungeon may be away to be on the plan
  near = 0.3,       -- of that, how close another place has to be to be taken for the same one
  grind = 0.75,     -- plain killing only when the best place pays less than this share of it
  camp = 1,         -- a kill's time in one spot against the usual one, until your own is known
  over = 3,         -- levels above you a quest with fights in it may be
  along = 12,       -- quests taken along on a round to deliver later (the log holds 40)
  dq = 14,          -- quests picked up ahead for a dungeon
  fair = 0.8,       -- share of the pace outside a dungeon you're about to outgrow has to pay
  visit = 0,        -- for this many seconds of the plan, a dungeon in the zone the next round is in is done on that visit (tried: LevelGuide.lua)
  way = 0.5,        -- kills a minute on foot through a zone about your level (see ByTheWay)
  slog = 0.5,       -- a slog's kills count this share of their XP (see Fact)
  save = 0,         -- 0 = the best XP for the time; above that, a place counts by what it gives over this share of your usual pace
}
local K = Lv.K
local RUN, DETOUR = 7, 1.3
local XPNEXT = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200, 25200,
  27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000,
  106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
Lv.XPNEXT = XPNEXT

-- seconds a kill, the walk to the next one and resting included, for a character without help (the user's own characters' pace, 7 to 28)
local function Pace(L) return L < 5 and 36 or L < 10 and 46 or 50 end
Lv.Pace = Pace
local function KillSecs(st, M)
  local d = M - st.L
  local f = d >= 0 and (1 + 0.15 * d) * (d >= 3 and 1.3 or 1) or max(0.45, 1 + 0.07 * d)
  return Pace(st.L) * (0.35 + 0.65 * f) * st.pace * (1 + 0.03 * max(0, st.L - (st.trained or st.L) - 2))
end
local function Speed(L) return L >= 40 and 1.6 or 1 end
-- copper a kill leaves you with, coins and what vendors pay for the rest (the same characters)
local function Coin(L) return L < 6 and 9 or L < 13 and 22 or L < 18 and 33 or L < 23 and 60 or L < 30 and 95 or 95 + (L - 30) * 14 end

---------------------------------------------------------------------------
-- Getting there: Travel.lua's borders, boats, zeppelins and flight masters. One search from a place answers for every place, and is kept.
---------------------------------------------------------------------------
local fromMemo, fromCount = {}, 0
local cutOff = {}
-- A zone no walking way into is known for (Hyjal and the like): it's still on its continent, so the trip is a guess from the distance
local function CutOff(m)
  local c = NS.Travel.Canon(m)
  if cutOff[c] == nil then
    cutOff[c] = true
    for _, o in ipairs(NS.Travel.Graph().byMap[c] or {}) do
      for _, e in ipairs(o.edges or {}) do if e.how ~= "fly" then cutOff[c] = false end end
    end
  end
  return cutOff[c]
end
Lv.CutOff = CutOff
local GUESS = 1.9 -- the detour such a trip counts
local function Danger(m, L)
  local lv = NS.Travel.ZoneLevels()[m]
  local over = lv and lv[1] - (L + 5) or 0
  return over > 0 and over * 60 or 0
end
local function From(p, L)
  local band = floor(L / 5)
  local key = p.m .. ":" .. floor(p.wx / 60) .. ":" .. floor(p.wy / 60) .. ":" .. band
  local memo = fromMemo[key]
  if memo then return memo end
  if fromCount > 400 then fromMemo, fromCount = {}, 0 end
  local g, Canon = NS.Travel.Graph(), NS.Travel.Canon
  local dist, done, heap, n = {}, {}, {}, 0
  local function Push(node, d)
    if dist[node] and dist[node] <= d then return end
    dist[node] = d
    n = n + 1
    local i = n
    heap[i] = { d, node }
    while i > 1 do
      local h = floor(i / 2)
      if heap[h][1] <= heap[i][1] then break end
      heap[h], heap[i] = heap[i], heap[h]
      i = h
    end
  end
  local function Pop()
    local top = heap[1]
    heap[1] = heap[n]
    heap[n] = nil
    n = n - 1
    local i = 1
    while true do
      local l, s = i * 2, i
      if l <= n and heap[l][1] < heap[s][1] then s = l end
      if l + 1 <= n and heap[l + 1][1] < heap[s][1] then s = l + 1 end
      if s == i then break end
      heap[s], heap[i] = heap[i], heap[s]
      i = s
    end
    return top[2], top[1]
  end
  local function Walks(a, d)
    for _, o in ipairs(g.byMap[Canon(a.m)] or {}) do
      if not done[o] and o.inst == a.inst then
        local dx, dy = a.wx - o.wx, a.wy - o.wy
        Push(o, d + sqrt(dx * dx + dy * dy) * DETOUR / RUN)
      end
    end
  end
  Walks(p, 0)
  if CutOff(p.m) then
    for _, o in ipairs(g.nodes) do
      if o.inst == p.inst and not CutOff(o.m) then Push(o, sqrt((p.wx - o.wx) ^ 2 + (p.wy - o.wy) ^ 2) * GUESS / RUN) end
    end
  end
  local count = 0
  while n > 0 do
    local cur, d = Pop()
    if not done[cur] then
      done[cur] = true
      count = count + 1
      if count % 12 == 0 then E.Yield() end
      Walks(cur, d)
      for _, e in ipairs(cur.edges or {}) do
        if e.how ~= "fly" and not done[e.to] then Push(e.to, d + e.cost + (Canon(e.to.m) ~= Canon(cur.m) and Danger(e.to.m, L) or 0)) end
      end
    end
  end
  fromMemo[key], fromCount = dist, fromCount + 1
  return dist
end
-- seconds on foot, boats and zeppelins included
local function Walked(a, b, L)
  local Canon = NS.Travel.Canon
  local best = huge
  if a.inst == b.inst then
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    local d = sqrt(dx * dx + dy * dy)
    if Canon(a.m) == Canon(b.m) then best = d * DETOUR / RUN elseif d < 500 then best = d * 1.6 / RUN end
    if best < 200 then return best end
  end
  local dist = From(a, L)
  for _, o in ipairs(NS.Travel.Graph().byMap[Canon(b.m)] or {}) do
    local t = dist[o]
    if t and o.inst == b.inst then
      local dx, dy = o.wx - b.wx, o.wy - b.wy
      t = t + sqrt(dx * dx + dy * dy) * DETOUR / RUN
      if t < best then best = t end
    end
  end
  if CutOff(b.m) and Canon(a.m) ~= Canon(b.m) then
    if a.inst == b.inst then best = min(best, sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) * GUESS / RUN) end
    for _, o in ipairs(NS.Travel.Graph().nodes) do
      local t = dist[o]
      if t and o.inst == b.inst and t < best then
        t = t + sqrt((o.wx - b.wx) ^ 2 + (o.wy - b.wy) ^ 2) * GUESS / RUN
        if t < best then best = t end
      end
    end
  end
  return best
end
-- ...and by the flight masters you've been to on the plan (or know already)
local function Travel(st, a, b)
  local w = Walked(a, b, st.L)
  local foot = w
  if w > 240 and #st.fp > 1 then
    for _, f in ipairs(st.fp) do
      if f.inst == a.inst then
        local w1 = Walked(a, f, st.L)
        if w1 < w then
          for _, g in ipairs(st.fp) do
            if g ~= f and g.inst == f.inst then
              local dx, dy = f.wx - g.wx, f.wy - g.wy
              local secs, none = NS.Travel.FlySecs(f, g)
              local t = none and w or w1 + (secs or sqrt(dx * dx + dy * dy) * 1.1 / 32) + 20
              if t < w then local w2 = Walked(g, b, st.L) t = t + w2 if t < w then w, foot = t, w1 + w2 end end
            end
          end
        end
      end
    end
  end
  return w / Speed(st.L), foot / Speed(st.L)
end
Lv.Travel = Travel
-- What gets killed on the way: running through a zone about your level isn't time for nothing, creatures stand in it (the user, 25 December 2026:
-- "consider the time running across the zone and xp gained from killing mobs on the way as well"). Half a kill a minute: two characters' play has
-- about one a minute outside stretches in one spot, quests' own among them. Only where a fight beats what the plan makes anyway: else you run past.
-- -> seconds the fights add, their XP, kills
local function ByTheWay(st, secs, m)
  local lv = K.way > 0 and secs > 30 and m and NS.Travel.ZoneLevels()[m]
  if not lv then return 0, 0, 0 end
  local M = max(lv[1], min(st.L, lv[2]))
  if M > st.L + 1 then return 0, 0, 0 end
  local xp, each = E.KillXP(st.L, M), KillSecs(st, M) * 0.7 -- (0.7: no looking for the next one)
  if xp / each < Lv.Usual(st.L) * 0.8 then return 0, 0, 0 end
  local n = min(secs, 1200) / 60 * K.way
  return n * each, n * xp, n
end

---------------------------------------------------------------------------
-- The quests: where each one starts, what it takes, where it ends (once for your character; a background job)
---------------------------------------------------------------------------
local facts, order, hubs, follow
local one = {} -- single quests looked up while there's no plan being made
Lv.forDungeon = {}
local function Cands(nd, most)
  local out = {}
  for i, c in ipairs(nd.cands) do
    if i > most then break end
    out[i] = { wx = c.wx, wy = c.wy, inst = c.inst, m = c.m, x = c.x, y = c.y }
  end
  return out
end
local function Ends(qid, field) -- the places of who gives or takes it, and who that is
  local t = E.Q("Quest", qid, field)
  if type(t) ~= "table" then return nil end
  for k, kind in ipairs({ "Npc", "Object" }) do
    local pts, who = {}, nil
    for _, id in pairs(List(t[k])) do
      if kind == "Object" or E.Friendly(id) then
        local got = E.Points(kind, id)
        for i, p in ipairs(got) do if i <= 40 and p.wx then pts[#pts + 1] = p end end
        if #got > 0 and not who then who = kind == "Npc" and E.NpcName(id) or E.Q("Object", id, "name") end
      end
    end
    if #pts > 0 then return pts, who, kind end
  end
end
local function ClassSet()
  local out = {}
  local _, class = UnitClass("player")
  for _, m in ipairs(List(List(List(_G.SunstoneGuide).milestones)[class or ""])) do for _, q in ipairs(m[4]) do out[q] = m end end
  return out
end
local made
local function Made() -- { [item] = true }: what a profession makes
  if not made then
    made = {}
    for _, l in pairs(List(E.Data().recipes)) do for _, r in ipairs(l) do if r.i then made[r.i] = true end end end
  end
  return made
end
local WORLD = { [946] = true, [947] = true, [1414] = true, [1415] = true }
local function Fact(qid, classy)
  if not E.QuestOK(qid) then return nil end
  local lvl, req = E.QuestLevel(qid), E.QuestReq(qid)
  if lvl <= 0 and not classy[qid] then return nil end
  if lvl <= 0 then lvl = max(req, 1) end
  local S, who = Ends(qid, "startedBy")
  local item -- (what starts it, when nobody does: the Tome of Valor, from the quest before it)
  if not S then
    local p, w, it = E.QuestStart(qid)
    item = it
    if p and p.wx then S, who = { p }, w
    elseif classy[qid] then S = Ends(qid, "finishedBy") end -- (begun by something the last one gives: where it goes)
    if not S then return nil end
  end
  if #S > 1 then
    local F = Ends(qid, "finishedBy")
    if F then
      local e, best, bd = F[1], 1, nil
      for i, p in ipairs(S) do
        local d = p.inst == e.inst and (p.wx - e.wx) ^ 2 + (p.wy - e.wy) ^ 2 or 1e12
        if not bd or d < bd - 1 then best, bd = i, d end
      end
      if best > 1 then S = { S[best] } end
    end
  end
  local xp = E.QuestXP(qid) or 0
  local f = { id = qid, lvl = lvl, req = req, xp = xp, money = X.QuestMoney(qid) or 0, who = who, cls = classy[qid], own = (tonumber(E.QuestField(qid, "requiredClasses", 5)) or 0) > 0 or nil, O = {}, kills = 0, work = 0,
              preG = List(E.QuestField(qid, "preQuestGroup", 7)), preS = List(E.QuestField(qid, "preQuestSingle", 6)), ex = List(E.Q("Quest", qid, "exclusiveTo")) }
  if item then
    f.item = item
    if next(f.preS) == nil and next(f.preG) == nil then f.preS = List(E.Q("Item", item, "questRewards")) end
    if next(f.preS) == nil and next(f.preG) == nil and E.Have(item) == 0 then return nil end -- (nothing says where you'd get it)
  end
  local nodes, away, unknown = {}, {}, {}
  local whole = R.QuestNodes(qid, S[1], nodes, away, unknown)
  local function Stops()
    for _, nd in ipairs(nodes) do
      if nd.kind == "pickup" then f.S = Cands(nd, 3)
      elseif nd.kind == "turnin" then f.F = Cands(nd, 3)
      else
        f.O[#f.O + 1] = { c = Cands(nd, 4), work = nd.work or 0, kills = nd.kills }
        if nd.foe and (not f.foe or nd.foe > f.foe) then f.foe = nd.foe end
        if nd.kills then
          if nd.kills > 0 then f.ml = ((f.ml or 0) * f.kills + (nd.ml or lvl) * nd.kills) / (f.kills + nd.kills) end -- (the creatures' own level: a level 16 quest can be about level 12 ones, and they give no XP long before it does)
          f.kills = f.kills + nd.kills
        else f.work = f.work + (nd.work or 0) end
      end
    end
  end
  if whole then Stops()
  else
    -- carried to another continent: nothing to do on the way, only the two ends
    local _, has = E.ObjectiveSpots(qid)
    local F = Ends(qid, "finishedBy")
    local objs, turnin = 0, false
    for _, nd in ipairs(nodes) do if nd.kind == "obj" then objs = objs + 1 elseif nd.kind == "turnin" then turnin = true end end
    if F and F[1].inst ~= S[1].inst and objs > 0 and not turnin and #away + #unknown <= 1 then
      Stops()
      f.F, f.split = { F[1] }, true -- all of it here but the hand-in, which is over the sea
    elseif classy[qid] and F then
      -- a class quest whose task no map places (a demon to beat where it's summoned, a trial): it's still done, at a usual quest's length
      f.S, f.F, f.O, f.kills, f.work, f.blind = { S[1] }, { F[1] }, { { c = { F[1] }, work = 360 } }, 0, 360, true
    elseif has or not F or F[1].inst == S[1].inst then return nil
    else f.S, f.F, f.O, f.kills, f.work = { S[1] }, { F[1] }, {}, 0, 0 end
  end
  if not (f.S and f.S[1] and f.F and f.F[1]) then return nil end
  if f.F[1].inst ~= f.S[1].inst and (f.blind or f.cls) then f.split = true end
  if WORLD[f.S[1].m] or WORLD[f.F[1].m] then return nil end -- (placed on a whole continent's map only: nowhere to walk to)
  if E.QuestElite(qid) then f.elite = true end
  f.kind = f.kills > 0 and "kill" or #f.O > 0 and "gather" or "errand"
  -- A slog: a heap of kills for little on top of them, or three and more things to collect, each in a bag slot of its own (the user, 25 December
  -- 2026, on Ashenvale's: "takes forever and a lot of bag space"). Something only a profession makes has to be bought first.
  local items = E.Q("Quest", qid, "objectives")
  items = type(items) == "table" and List(items[3]) or {}
  local kinds, made = 0, false
  for _, it in pairs(items) do
    local id = type(it) == "table" and it[1]
    if id then
      kinds = kinds + 1
      if Made()[id] and #List(E.Q("Item", id, "npcDrops")) + #List(E.Q("Item", id, "objectDrops")) + #List(E.Q("Item", id, "vendors")) == 0 then made = true end
    end
  end
  if f.kills > 30 and xp < 0.3 * f.kills * E.KillXP(lvl, lvl) or kinds >= 3 and f.kills >= 20 then f.slog = true end
  if made then f.work = f.work + 900 f.O[#f.O + 1] = { c = { f.F[1] }, work = 900 } end
  local s, e = f.S[1], f.F[1]
  if #f.O == 0 and (s.inst ~= e.inst or sqrt((s.wx - e.wx) ^ 2 + (s.wy - e.wy) ^ 2) > 1500) then f.carry = true end
  return f
end

-- A dungeon's quest, done: only the way to whoever takes it. (Nobody's map places what's inside, so these have no facts of their own.)
local handed = {}
function Lv.Hand(id)
  if handed[id] == nil then
    handed[id] = false
    local d = Lv.forDungeon[id]
    local F = d and Ends(id, "finishedBy")
    if F and not WORLD[F[1].m] then
      local base, lvl = E.QuestXP(id)
      if not base then base, lvl = d[2], d[3] end
      local cs = {}
      for i = 1, min(3, #F) do cs[i] = { wx = F[i].wx, wy = F[i].wy, inst = F[i].inst, m = F[i].m, x = F[i].x, y = F[i].y } end
      if (lvl or 0) <= 0 then lvl = max(1, E.QuestReq(id)) end
      handed[id] = { id = id, lvl = lvl, req = 0, xp = base or 0, money = X.QuestMoney(id) or 0, S = cs, F = cs, O = {}, kills = 0, work = 0, kind = "errand", preG = {}, preS = {}, ex = {}, hand = true }
    end
  end
  return handed[id] or nil
end

function Lv.Facts()
  if facts then return facts end
  if R.HereNow then R.HereNow() end -- (opens the quest database for the route's own reader)
  local fs, ord, classy, lib = {}, {}, ClassSet(), E.Lib()
  for _, qid in ipairs(List(lib and lib.Quest.GetAllIds and lib.Quest.GetAllIds())) do
    E.Yield()
    E.hold = true -- (nothing may yield inside a pcall)
    local ok, f = pcall(Fact, qid, classy)
    E.hold = nil
    if ok and f then fs[qid] = f ord[#ord + 1] = f elseif not ok then Lv.bad = { qid, tostring(f) } end
  end
  table.sort(ord, function(a, b) return a.id < b.id end)
  follow = {}
  for _, f in ipairs(ord) do
    for _, l in ipairs({ f.preG, f.preS }) do for _, p in pairs(l) do if type(p) == "number" then follow[p] = follow[p] or {} table.insert(follow[p], f) end end end
  end
  Lv.dq, Lv.forDungeon, one, handed = {}, {}, {}, {}
  for _, d in ipairs(List(List(_G.SunstoneDungeons).list)) do
    if not d.raid and (d.side == "Contested" or d.side == nil or d.side:sub(1, 1) == E.Side()) then
      for _, q in ipairs(List(d.quests)) do
        E.Yield()
        if (q[5] == nil or q[5] == "" or q[5] == E.Side()) and E.QuestOK(q[1]) then
          local base, ql = E.QuestXP(q[1])
          if not base then local x = tostring(q[7] or ""):match("([%d,]+) XP") base, ql = x and tonumber((x:gsub(",", ""))), q[2] end
          local at, _, thing = E.QuestStart(q[1])
          if base then
            local e = { id = q[1], lvl = ql or q[2], req = q[3], xp = base, d = d, at = at and at.wx and at or nil, pre = {}, dungeon = true, preG = List(E.QuestField(q[1], "preQuestGroup", 7)), preS = List(E.QuestField(q[1], "preQuestSingle", 6)) }
            Lv.dq[#Lv.dq + 1] = e
            Lv.forDungeon[e.id] = { d.n, base, ql or q[2] }
            -- given in there: by somebody inside, or by something one of its bosses drops
            if not e.at then e.inside = thing and 0.6 or tostring(q[6] or ""):find("inside", 1, true) and 0.9 or nil end
            Lv.dq[d.n] = Lv.dq[d.n] or {}
            table.insert(Lv.dq[d.n], e)
            for _, l in ipairs({ e.preG, e.preS }) do for _, p in pairs(l) do if type(p) == "number" and not (fs[e.id]) then follow[p] = follow[p] or {} table.insert(follow[p], e) end end end
          end
        end
      end
    end
  end
  -- the places: givers standing close together
  local hs = {}
  for _, f in ipairs(ord) do
    local s = f.S[1]
    local best, bd
    for _, h in ipairs(hs) do
      if h.p.inst == s.inst then
        local dx, dy = h.p.wx - s.wx, h.p.wy - s.wy
        local d = dx * dx + dy * dy
        if d < 300 * 300 and (not bd or d < bd) then best, bd = h, d end
      end
    end
    if not best then best = { p = s, q = {}, near = {} } hs[#hs + 1] = best end
    best.q[#best.q + 1] = f
  end
  facts, order, hubs = fs, ord, hs
  Lv.Rewide()
  return facts
end
function Lv.Rewide() -- which places belong to each other's rounds
  for i, h in ipairs(hubs or {}) do
    h.i, h.near = i, {}
    E.Yield()
    for _, o in ipairs(hubs) do
      if o.p.inst == h.p.inst then
        local dx, dy = h.p.wx - o.p.wx, h.p.wy - o.p.wy
        if dx * dx + dy * dy <= K.wide * K.wide then h.near[#h.near + 1] = o end
      end
    end
  end
end
function Lv.HasFacts() return facts ~= nil end
function Lv.Forget() facts, order, hubs, follow, fromMemo, fromCount = nil, nil, nil, nil, {}, 0 end
-- Planning over: what it needed is dropped (some 30 MB), and built again for the next plan. One quest's facts are looked up when asked for.
function Lv.Rest()
  fromMemo, fromCount = {}, 0
  facts, order, hubs, follow, Lv.dq, made = nil, nil, nil, nil, nil, nil
  E.ForgetPoints() E.ForgetSources() R.ForgetPlaces()
end
function Lv.Info(id)
  if facts then return facts[id] end
  if one[id] == nil then
    E.hold = true
    local ok, f = pcall(Fact, id, ClassSet())
    E.hold = nil
    one[id] = ok and f or false
  end
  return one[id] or nil
end
function Lv.Hubs() return hubs end
function Lv.Order() return order end

---------------------------------------------------------------------------
-- A character being played forward
---------------------------------------------------------------------------
local function Copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end
local function Clone(st)
  local o = Copy(st)
  o.dq, o.shun = Copy(st.dq), Copy(st.shun)
  o.done, o.fp, o.carry, o.ran, o.inlog = Copy(st.done), Copy(st.fp), Copy(st.carry), Copy(st.ran), Copy(st.inlog)
  o.log, o.at, o.snap = nil, nil, nil
  return o
end
Lv.Clone = Clone
local function Gain(st, xp)
  st.total = st.total + xp
  st.xp = st.xp + xp
  while st.L < 60 and st.xp >= XPNEXT[st.L] do
    st.xp = st.xp - XPNEXT[st.L]
    st.L = st.L + 1
    if st.at then st.at[st.L] = st.t end
    if st.snap and st.L % 5 == 0 and st.L >= 40 then st.snap[st.L] = Lv.Clone(st) end
    if st.costs then st.owe = st.owe + (st.costs[st.L] or 0) end
  end
end
-- your trainer: new spells every other level or so. One the round passes is a minute; far behind, it's worth a trip.
local function Trainers()
  if not Lv.trainers then Lv.trainers = NS.Travel.All("trainer:" .. (select(2, UnitClass("player")) or ""):lower()) end
  return Lv.trainers
end
local function TrainHere(st, t)
  local pay = min(max(0, st.money), st.owe)
  st.t, st.money, st.owe, st.trained = st.t + 60, st.money - pay, st.owe - pay, st.L
  local l = st.log and st.log[#st.log]
  if l then l.train = { L = st.L, cost = pay, short = st.owe, at = t } end
end
local function TrainNear(st, stops)
  if not st.costs or st.owe <= 0 or st.L - st.trained < 2 then return end
  for _, t in ipairs(Trainers()) do
    for i = 1, #stops do
      local s = stops[i]
      if s.inst == t.inst then
        local dx, dy = s.wx - t.wx, s.wy - t.wy
        if dx * dx + dy * dy < 450 * 450 then TrainHere(st, t) return end
      end
    end
  end
end
-- Not too strong for you? By the quest's level and its creatures' own; `reach`: how many levels above you this character can take on (nil: the
-- usual). A class quest is only held to its level: it's made for you.
function Lv.Fits(f, L, reach)
  local over = f.lvl - L
  if f.kind == "kill" then
    if over > K.over then return false end
    return f.cls ~= nil or (f.foe or f.lvl) - L <= min(K.over, reach or K.over) + 0.5
  elseif f.kind == "gather" then return over <= (reach and not f.cls and max(1, min(4, reach + 2)) or 4) end
  return over <= 9
end
local function ReachAt(st) -- (two levels on, one more: new spells and gear)
  return st.reach and st.reach + floor(max(0, st.L - (st.reachL or st.L)) / 2) or nil
end
local function Open(st, f)
  if st.done[f.id] or st.carry[f.id] or st.inlog[f.id] or st.shun[f.id] or f.req > st.L or (f.elite and not f.cls) then return false end
  local over = f.lvl - st.L
  if not Lv.Fits(f, st.L, ReachAt(st)) then return false end
  if over < -7 and not f.cls then return false end
  for _, p in pairs(f.preG) do if not st.done[p] then return false end end
  local any = next(f.preS) == nil
  if not any then for _, p in pairs(f.preS) do if st.done[p] then any = true break end end end
  if not any then return false end
  for _, e in pairs(f.ex) do if st.done[e] or st.carry[e] or st.inlog[e] then return false end end
  return true
end
-- XP, and what its money and what it opens count for
local function Value(st, f)
  local L = st.L
  local xp = E.AdjustedXP(f.lvl, f.xp, L)
  local v = xp
  if f.kills > 0 then v = v + f.kills * E.KillXP(L, f.ml or f.lvl) * (f.slog and K.slog or 1) end
  if f.money > 0 and K.gold > 0 then
    local rate = K.gold * XPNEXT[min(59, L)] / XPNEXT[10] / max(1, (L / 10) ^ 2.6)
    v = v + f.money * rate * (st.owe > st.money and 1 or 0.3)
  end
  for _, g in ipairs(follow[f.id] or {}) do
    if g.dungeon then
      if not st.done[g.id] and not st.ran[g.d.n] and g.req <= L + 3 and L < g.d.hi then v = v + K.chain * 0.6 * E.AdjustedXP(g.lvl, g.xp, max(L, g.req)) end
    elseif g.cls and not st.done[g.id] and g.req <= L + 1 then v = v + 0.4 * K.class * XPNEXT[min(59, L)] -- (the way to a class spell)
    elseif not st.done[g.id] and g.req <= L + 1 and g.lvl <= L + 4 and not g.elite then v = v + K.chain * E.AdjustedXP(g.lvl, g.xp, L) end
  end
  if f.cls then v = v + K.class * XPNEXT[min(59, L)] elseif f.own then v = v + K.own * XPNEXT[min(59, L)] end
  return v, xp
end

local function Leg(a, b, fast)
  if a.inst ~= b.inst then return 1e6 end
  local dx, dy = a.wx - b.wx, a.wy - b.wy
  local d = sqrt(dx * dx + dy * dy)
  return d * (a.m ~= b.m and d > 700 and 1.6 or DETOUR) / RUN / fast
end
-- the cheapest places on the round for one quest's stops, in the order they have to come -> extra seconds, and where
local function Insert(seq, f, st, fast, carried)
  local n = #seq
  local extra, at = 0, {}
  local ins, m = {}, 0 -- { after which stop of seq, spot }, in order
  local function Put(cands, lo) -- lo: how many of our own come before it
    local bt, bc, bp, bi
    -- walk along seq with our own stops merged in
    local prev, k = seq[1], 1
    for p = 1, n do
      if p > 1 then prev = seq[p] end
      while true do
        local mine = ins[k]
        local nextStop = (mine and mine[1] == p) and mine[2] or seq[p + 1]
        if k > lo then
          for _, c in ipairs(cands) do
            local t = Leg(prev, c, fast) + (nextStop and (Leg(c, nextStop, fast) - Leg(prev, nextStop, fast)) or 0)
            if not bt or t < bt then bt, bc, bp, bi = t, c, p, k end
          end
        end
        if mine and mine[1] == p then prev = mine[2] k = k + 1 else break end
      end
    end
    if not bt then return nil end
    table.insert(ins, bi, { bp, bc })
    m = m + 1
    extra = extra + bt
    return bi
  end
  local last, left = 0, 1
  if type(carried) == "table" then left = carried.done and 0 or carried.left or 1 elseif carried then left = 0 end
  if not carried then
    last = Put(f.S, 0) or 0
    extra = extra + 8
  end
  local half = f.split and not carried
  if left > 0 and not (half and f.blind) then
    local first = last
    for _, o in ipairs(f.O) do
      local p = Put(o.c, first)
      if p then ins[p][3] = o if p <= last then last = last + 1 else last = p end end
      extra = extra + (o.kills and o.kills * KillSecs(st, f.ml or f.lvl) or o.work) * left
    end
  end
  if not half then
    local p = Put(f.F, last)
    if p then ins[p][4] = f end
    extra = extra + 8
  end
  if extra > 1e5 then return nil end
  return extra, ins
end
local function Merge(seq, ins, f, carried)
  local left = type(carried) == "table" and carried.left or 1
  local out, k = {}, 1
  for p = 1, #seq do
    out[#out + 1] = seq[p]
    while ins[k] and ins[k][1] == p do
      local c = ins[k][2]
      out[#out + 1] = { wx = c.wx, wy = c.wy, inst = c.inst, m = c.m, x = c.x, y = c.y, f = f, o = ins[k][3], fin = ins[k][4], left = left }
      k = k + 1
    end
  end
  return out
end

-- One quest more on a round you're already walking (seq: you, then your stops in order) -> seconds it adds, what it gives.
-- q: nil when it isn't in your log yet, else { done, left = the share of it still to do }
function Lv.Extra(f, seq, L, pace, q)
  local secs, ins = Insert(seq, f, { L = L, pace = pace or 1, trained = L }, Speed(L), q)
  if not secs then return nil end
  local e = ins[#ins]
  if e and e[1] == #seq then secs = secs + Leg(e[2], seq[#seq], Speed(L)) end -- (added at the end: the way back counts too)
  local left = q and (q.done and 0 or q.left or 1) or 1
  return secs, E.AdjustedXP(f.lvl, f.xp, L) + f.kills * left * E.KillXP(L, f.ml or f.lvl) * (f.slog and K.slog or 1) + (f.cls and K.class * XPNEXT[min(59, L)] or 0)
end

-- What's open around a place, and roughly what it's worth: enough to know which places to look at closely
local function Glance(st, h)
  local out, v, w = {}, 0, 0
  for _, o in ipairs(h.near) do
    for _, f in ipairs(o.q) do
      if Open(st, f) then
        local val = Value(st, f)
        if val > 0 then
          out[#out + 1] = { f = f, v = val }
          if #out <= 24 then
            v = v + val
            w = w + 60 + f.work + f.kills * KillSecs(st, f.ml or f.lvl)
          end
        end
      end
    end
  end
  return out, v, w
end
local function CarryIn(st, h, out) -- things you've been carrying for someone around here
  for id in pairs(st.carry) do
    local f = facts[id]
    local p = f.F[1]
    if p.inst == h.p.inst then
      local dx, dy = p.wx - h.p.wx, p.wy - h.p.wy
      if dx * dx + dy * dy <= K.wide * K.wide then out[#out + 1] = { f = f, v = Value(st, f), carried = true } end
    end
  end
  for id, q in pairs(st.inlog) do -- what's in your log already: whatever of it is around here
    local f = facts[id] or q.done and Lv.Hand(id) or nil
    if f and not (f.elite and not f.cls) and (q.done or f.lvl <= st.L + K.over + 1 and (not st.reach or Lv.Fits(f, st.L, ReachAt(st)))) then
      local close = false
      for _, l in ipairs({ f.F, not q.done and f.O[1] and f.O[1].c or f.F, f.S }) do
        local p = l[1]
        if p.inst == h.p.inst then
          local dx, dy = p.wx - h.p.wx, p.wy - h.p.wy
          if dx * dx + dy * dy <= K.wide * K.wide then close = true end
        end
      end
      if close then out[#out + 1] = { f = f, v = Value(st, f), carried = q } end
    end
  end
end

-- XP a second a character of this level usually makes, questing and all (what the plan itself comes to)
local function Usual(L) return (E.KillXP(L, L) / Pace(L)) * 1.25 end
Lv.Usual = Usual

-- One round from a place: quests join while they pay well enough for the time they add
local function Round(st, h, cands, travel, foot) -- foot: seconds of the way there on foot
  local fast = Speed(st.L)
  local close = travel < 45
  local seq = { close and st.pos or h.p }
  if close then travel = 0 end
  local t, v, picks, n = travel + 60, 0, {}, 0
  local taken = {}
  while n < K.most do
    local bc, be, bi, br
    for _, c in ipairs(cands) do
      if not taken[c] then
        E.Yield()
        local extra, ins = Insert(seq, c.f, st, fast, c.carried)
        if extra and not (c.f.carry and not c.f.split and not c.carried and c.f.F[1].inst ~= c.f.S[1].inst) then
          local r = c.v * (c.f.split and not c.carried and not c.f.cls and 0.5 or 1) / max(20, extra)
          if not br or r > br then bc, be, bi, br = c, extra, ins, r end
        end
      end
    end
    if not bc or (n > 0 and br < (K.save > 0 and K.theta * Usual(st.L) or K.theta * v / t)) or (t - travel + be > K.long and n > 0) then break end
    taken[bc] = true
    n = n + 1
    picks[n] = bc
    seq = Merge(seq, bi, bc.f, bc.carried)
    t, v = t + be, v + bc.v * (bc.f.split and not bc.carried and not bc.f.cls and 0.5 or 1)
  end
  if n == 0 then return nil end
  local way = foot and not close and ({ ByTheWay(st, foot, h.p.m) }) or { 0, 0, 0 }
  for i = 2, #seq do
    local s, x = ByTheWay(st, Leg(seq[i - 1], seq[i], fast), seq[i].m)
    t, v = t + s, v + x
  end
  t, v = t + way[1], v + way[2]
  return { h = h, seq = seq, t = t, v = v, travel = travel, foot = close and 0 or foot or 0, picks = picks, rate = v / t, score = K.save > 0 and v - K.save * Usual(st.L) * t or v / t }
end

-- things to take along for later: given on this round's path, taken somewhere far off
local function TakeAlong(st, round)
  local n = 0
  for id, at in pairs(st.carry) do -- (five levels in the bag and never near whoever wants it: no use)
    if st.L - at >= 5 then st.carry[id], st.shun[id] = nil, true else n = n + 1 end
  end
  local out = {}
  for _, o in ipairs(round.h.near) do
    for _, f in ipairs(o.q) do
      if f.carry and not f.split and n < K.along and Open(st, f) and f.lvl <= st.L + 9 then
        local bd
        for _, s in ipairs(round.seq) do
          local d = Leg(s, f.S[1], 1)
          if not bd or d < bd then bd = d end
        end
        if bd and bd < 40 then n = n + 1 out[#out + 1] = f end
      end
    end
  end
  return out
end

local function Opened(st, e) -- nothing left to do before it
  for _, p in pairs(e.preG) do if not st.done[p] then return false end end
  local any = next(e.preS) == nil
  for _, p in pairs(e.preS) do if st.done[p] then any = true end end
  return any
end
local function DungeonQuests(st, round) -- a dungeon's quests, from givers the round passes, ahead of the run
  if not Lv.WithDungeons() then return {} end
  local out, n = {}, 0
  for id in pairs(st.dq) do if not st.done[id] then n = n + 1 end end
  for _, e in ipairs(Lv.dq) do
    if n >= K.dq then break end
    if e.at and not st.dq[e.id] and not st.done[e.id] and not st.inlog[e.id] and not st.ran[e.d.n] and e.req <= st.L and st.L >= e.d.lo - 1 and st.L < e.d.hi - 1 and Opened(st, e) then
      for _, s in ipairs(round.seq) do
        if Leg(s, e.at, 1) < 45 then n = n + 1 st.dq[e.id] = true out[#out + 1] = e.id break end
      end
    end
  end
  return out
end

local function Learn(st, p) -- flight masters passed on the way
  for _, f in ipairs(NS.Travel.Graph().byMap[NS.Travel.Canon(p.m)] or {}) do
    if f.kind == "flight" and f.inst == p.inst then
      local dx, dy = f.wx - p.wx, f.wy - p.wy
      if dx * dx + dy * dy < 350 * 350 then
        local has = false
        for _, k in ipairs(st.fp) do if k == f then has = true end end
        if not has then st.fp[#st.fp + 1] = f end
      end
    end
  end
end
local function Play(st, r) -- the round is done: time, XP, levels, money
  local L0, t0, x0 = st.L, st.t, st.total
  local fast = Speed(st.L)
  st.t = st.t + r.travel + 60
  local function Way(secs, m)
    local s, x, k = ByTheWay(st, secs, m)
    if x > 0 then st.t, st.money = st.t + s, st.money + k * Coin(st.L) Gain(st, x) end
  end
  Way(r.foot or 0, r.h.p.m)
  local prev = r.seq[1]
  for i = 2, #r.seq do
    local s = r.seq[i]
    local leg = Leg(prev, s, fast)
    st.t = st.t + leg
    Way(leg, s.m)
    prev = s
    if s.o then
      if s.o.kills then
        local k = s.o.kills * s.left
        st.t = st.t + k * KillSecs(st, s.f.ml or s.f.lvl)
        st.money = st.money + k * Coin(st.L)
        Gain(st, k * E.KillXP(st.L, s.f.ml or s.f.lvl))
      else st.t = st.t + s.o.work * s.left end
    else
      st.t = st.t + 8
      if s.fin then
        st.done[s.f.id], st.carry[s.f.id], st.inlog[s.f.id] = true, nil, nil
        for _, e in pairs(s.f.ex) do st.done[e] = st.done[e] or false end
        st.money = st.money + s.f.money
        Gain(st, E.AdjustedXP(s.f.lvl, s.f.xp, st.L))
      end
    end
  end
  st.pos = prev
  local halves = {}
  for _, p in ipairs(r.picks) do
    if p.f.split and not p.carried then
      st.inlog[p.f.id] = { done = not p.f.blind, left = p.f.blind and 1 or 0 }
      halves[#halves + 1] = p.f.id
    end
  end
  local along = TakeAlong(st, r)
  for _, f in ipairs(along) do st.carry[f.id] = st.L st.t = st.t + 12 end
  local dq = DungeonQuests(st, r)
  st.t = st.t + 25 * #dq
  for i = 1, #r.seq, 3 do Learn(st, r.seq[i]) end
  Learn(st, r.h.p)
  if st.log then
    local ids = {}
    for _, p in ipairs(r.picks) do ids[#ids + 1] = p.f.id end
    -- the zone most of its stops are in names it
    local n, m = {}, r.h.p.m
    for i = 2, #r.seq do local z = r.seq[i].m n[z] = (n[z] or 0) + 1 end
    for z, c in pairs(n) do if c > (n[m] or 0) or (c == n[m] and z < m) then m = z end end
    st.log[#st.log + 1] = { kind = "quests", h = r.h, m = m, from = L0, to = st.L, t = st.t - t0, xp = st.total - x0, travel = r.travel, ids = ids, along = along, dq = dq, half = halves, r = r, money = st.money, at = t0 }
  end
  TrainNear(st, r.seq)
end

---------------------------------------------------------------------------
-- Dungeons: each one near the path once, when you're comfortably in its range, with the quests that open before you go in
---------------------------------------------------------------------------
Lv.RUNTIME = { ["Ragefire Chasm"] = 45, ["Ruins of Lordaeron"] = 70, ["Wailing Caverns"] = 80, ["Shadowfang Keep"] = 75, ["The Deadmines"] = 75, ["Hall of Thanes"] = 45,
               ["Blackrock Depths"] = 120, ["Maraudon"] = 100, ["The Temple of Atal'Hakkar"] = 100, ["Uldaman"] = 90 }
local GATHER = 12 -- minutes to find a group
local function DungeonSide(d) return d.side == "Contested" or d.side == nil or d.side:sub(1, 1) == E.Side() end
local function DungeonDoor(d)
  if d.door == nil then d.door = d.m and E.Point(d.m, d.x / 100, d.y / 100) or false end
  return d.door or nil
end
-- What a run gives: its creatures, and the quests worth fetching for it -> XP, their IDs, seconds spent on the quests, the XP of its creatures
-- alone, the quests you get inside
local function DungeonXP(st, d, door)
  -- (creatures: a run counts about like this many kills of your own, shared five ways: twenty runs of the user's)
  local xp = 75 * E.KillXP(st.L, min(st.L + 1, d.hi))
  local ids, secs, spots, plain, inside = {}, 0, {}, xp, {}
  for _, e in ipairs(List(Lv.dq[d.n])) do
    local id = e.id
    if e.req <= st.L and e.lvl <= st.L + 5 and not st.done[id] then
      local worth = E.AdjustedXP(e.lvl, e.xp, st.L)
      if st.inlog[id] or st.dq[id] then
        if not (type(st.inlog[id]) == "table" and st.inlog[id].done) then xp = xp + worth ids[#ids + 1] = id end -- (done already: the run adds nothing to it)
      elseif e.inside then
        if Opened(st, e) then xp = xp + worth * e.inside inside[#inside + 1] = id end
      elseif e.at and Opened(st, e) then
        local at, spot = e.at, nil
        for _, s in ipairs(spots) do
          if s.at.inst == at.inst and (s.at.wx - at.wx) ^ 2 + (s.at.wy - at.wy) ^ 2 < 400 * 400 then spot = s end
        end
        if not spot then spot = { at = at, xp = 0, ids = {} } spots[#spots + 1] = spot end
        spot.xp, spot.ids[#spot.ids + 1] = spot.xp + worth, id
      end
    end
  end
  for _, s in ipairs(spots) do
    local way = min((Travel(st, st.pos, s.at)), (Travel(st, door, s.at)))
    local cost = way * 1.4 + 90 * #s.ids
    if way <= 20 * 60 and s.xp / cost > Usual(st.L) then
      xp, secs = xp + s.xp, secs + cost
      for _, id in ipairs(s.ids) do ids[#ids + 1] = id end
    end
  end
  return xp, ids, secs, plain, inside
end
function Lv.In(f) -- the zones a quest takes you to: { [map] = true }
  local out, Canon = {}, NS.Travel.Canon
  for _, l in ipairs({ f.S, f.F }) do if l[1] then out[Canon(l[1].m)] = true end end
  for _, o in ipairs(f.O) do if o.c and o.c[1] and o.c[1].m then out[Canon(o.c[1].m)] = true end end
  return out
end
local function DueDungeon(st, than, going) -- going: { [zone] = quests of the next round given there }, when a dungeon there is to be done on that visit
  if not Lv.WithDungeons() then return nil end
  local best, bv
  for _, d in ipairs(List(List(_G.SunstoneDungeons).list)) do
    if not d.raid and not st.ran[d.n] and DungeonSide(d) and d.hi - d.lo > 0 and d.lo < 60 then
      local sweet = min(d.lo + 2, d.hi - 2)
      if st.L >= max(sweet, d.min or 1) and st.L <= d.hi - 1 then
        local door = DungeonDoor(d)
        if door and door.wx then
          local trip, foot = Travel(st, st.pos, door)
          local late = st.L - sweet
          if trip <= (K.dungeon + late * 5) * 60 then
            local xp, ids, fetch, plain, inside = DungeonXP(st, d, door)
            local secs = trip + ((Lv.RUNTIME[d.n] or 70) + GATHER) * 60 + fetch
            local ws, wx = ByTheWay(st, foot, door.m)
            secs, xp, plain = secs + ws, xp + wx, plain + wx
            local r = xp / secs
            -- (one you're about to outgrow goes in all the same, when it has quests for you and pays a fair share of what's outside)
            local there = going and #ids + #inside > 0 and (going[NS.Travel.Canon(door.m)] or 0) >= 2 and r >= K.fair * Lv.Usual(st.L)
            if there then r = r + 1000 end
            if (there or not than or r >= than or late >= 2 and #ids + #inside > 0 and r >= than * K.fair) and (not bv or r > bv) then best, bv = { d = d, trip = trip, xp = xp, plain = plain, inside = inside, ids = ids, secs = secs, door = door }, r end
          end
        end
      end
    end
  end
  return best
end
local function RunDungeon(st, b)
  local L0, t0, x0 = st.L, st.t, st.total
  st.ran[b.d.n] = true
  st.t = st.t + b.secs
  -- (its quests are done, not handed in: that's a stop of a round afterwards)
  local now = b.plain
  for k, l in ipairs({ b.ids, b.inside }) do
    for _, id in ipairs(l) do
      if Lv.Hand(id) then st.inlog[id] = { done = true, left = 0 }
      else
        for _, e in ipairs(Lv.dq[b.d.n]) do if e.id == id then now = now + E.AdjustedXP(e.lvl, e.xp, st.L) * (k == 2 and e.inside or 1) end end
        st.done[id], st.inlog[id] = true, nil
      end
    end
  end
  st.money = st.money + 60 * Coin(st.L)
  Gain(st, now)
  st.pos = b.door
  if st.log then st.log[#st.log + 1] = { kind = "dungeon", d = b.d, from = L0, to = st.L, t = b.secs, xp = st.total - x0, travel = b.trip, ids = b.ids, inside = b.inside, money = st.money, at = t0 } end
end

---------------------------------------------------------------------------
-- What's next
---------------------------------------------------------------------------
local function CampSecs(st) return KillSecs(st, st.L) * (st.camp or K.camp) end
local function GrindRate(st) return E.KillXP(st.L, st.L) / CampSecs(st) end
local function Choices(st, most, policy, only) -- only: one zone's places
  local list, Canon = {}, NS.Travel.Canon
  for _, h in ipairs(hubs) do
    local cands, v, w = {}, 0, 0
    if not only or Canon(h.p.m) == only then
      cands, v, w = Glance(st, h)
      CarryIn(st, h, cands)
    end
    if #cands > 0 then
      for _, c in ipairs(cands) do
        if c.carried then
          local q = type(c.carried) == "table" and not c.carried.done and (c.carried.left or 1) or 0
          v, w = v + c.v, w + 60 + (c.f.work + c.f.kills * KillSecs(st, c.f.ml or c.f.lvl)) * q
        end
      end
      list[#list + 1] = { h = h, cands = cands, v = v, w = w }
      -- a first guess with the straight way there, so only the promising ones get a real one
      local far = h.p.inst ~= st.pos.inst and 900 or Leg(st.pos, h.p, Speed(st.L))
      list[#list].g = v / (far + w + 120)
      list[#list].far = far
    end
    E.Yield()
  end
  if policy == "old" then -- (Sunstone before the guide, to compare with: the quests on this side of the sea, near first)
    local close, same = {}, {}
    for _, c in ipairs(list) do
      if c.h.p.inst == st.pos.inst then same[#same + 1] = c if c.far <= 25 * 60 then close[#close + 1] = c end end
    end
    list = #close > 0 and close or same
  end
  if policy == "near" then -- what's within reach first, and further out when that runs dry
    local reach = (st.L < 10 and 12 or st.L < 20 and 19 or 25) * 60
    local close = {}
    for _, c in ipairs(list) do if c.far <= reach and c.h.p.inst == st.pos.inst then close[#close + 1] = c end end
    if #close > 0 then list = close end
  end
  table.sort(list, function(a, b) return a.g > b.g end)
  local out, look = {}, most * 4
  for i = 1, min(#list, look) do
    local c = list[i]
    c.travel, c.foot = Travel(st, st.pos, c.h.p)
    c.g = c.v / (c.travel + c.w + 120)
  end
  for i = #list, look + 1, -1 do list[i] = nil end
  table.sort(list, function(a, b) return a.g > b.g end)
  local seen = {}
  for i = 1, #list do
    local c = list[i]
    if #seen >= most then break end
    -- (one place right by another that's been looked at gives the same round)
    local twin = false
    for _, p in ipairs(seen) do
      if p.inst == c.h.p.inst and (p.wx - c.h.p.wx) ^ 2 + (p.wy - c.h.p.wy) ^ 2 < (K.wide * K.near) ^ 2 then twin = true break end
    end
    if not twin then
    seen[#seen + 1] = c.h.p
    -- many quests: the best ones for the time are enough to look at
    if #c.cands > 40 then
      table.sort(c.cands, function(a, b) return a.v / (60 + a.f.work + a.f.kills * 50) > b.v / (60 + b.f.work + b.f.kills * 50) end)
      for k = #c.cands, 41, -1 do c.cands[k] = nil end
    end
    local r = c.travel < 1e5 and Round(st, c.h, c.cands, c.travel, c.foot)
    if r then out[#out + 1] = r end
    end
  end
  -- the most over the usual pace; when nothing's over it, the best pace there is
  table.sort(out, function(a, b)
    if a.score > 0 or b.score > 0 then return a.score > b.score end
    return a.rate > b.rate
  end)
  return out
end
Lv.Choices = Choices

local function Step(st, opts)
  local list = Choices(st, opts.hubs or K.hubs, opts.policy)
  local best = list[1]
  -- (what's ready to hand in a few minutes away goes first: straight out of a dungeon it sent you to your trainer past the ones waiting outside)
  local quick = best and best.t <= 10 * 60 and best.rate >= 2 * Usual(st.L)
  if st.costs and not quick and st.owe > 0 and st.L - st.trained >= (st.L < 20 and 4 or 6) and st.money >= st.owe * 0.5 then -- behind on spells: a trip to your trainer
    local bt, at
    for _, t in ipairs(Trainers()) do
      local s = Travel(st, st.pos, t)
      if not bt or s < bt then bt, at = s, t end
    end
    if at and (bt <= 20 * 60 or st.L - st.trained >= 10) and bt < 1e5 then
      local t0 = st.t
      st.t, st.pos = st.t + bt, at
      if st.log then st.log[#st.log + 1] = { kind = "train", at = t0, m = at.m, from = st.L, to = st.L, t = bt + 60, xp = 0, travel = bt, ids = {}, money = st.money } end
      Learn(st, at)
      TrainHere(st, at)
      return true
    end
  end
  local going
  if st.t < K.visit and best then
    going = {}
    for _, p in ipairs(best.picks) do for m in pairs(Lv.In(p.f)) do going[m] = (going[m] or 0) + 1 end end
  end
  local d = (opts.dungeons ~= false) and DueDungeon(st, best and best.rate, going) or nil
  if d then RunDungeon(st, d) return true end
  if #list > 1 and (opts.deep or K.deep) > 1 and (opts.ahead or K.ahead) > 0 then
    -- play the best few on for a while: a place that opens a string of good quests beats one that's empty after
    local bv
    for i = 1, min(#list, opts.deep or K.deep) do
      local s2 = Clone(st)
      s2.at = nil
      Play(s2, list[i])
      for _ = 1, opts.ahead or K.ahead do
        local l2 = Choices(s2, 3, opts.policy)
        if not l2[1] or s2.L >= 60 then break end
        Play(s2, l2[1])
      end
      local v = (s2.total - st.total) / (s2.t - st.t)
      if K.save > 0 then v = (s2.total - st.total) - K.save * Usual(st.L) * (s2.t - st.t) end
      if not bv or v > bv then bv, best = v, list[i] end
    end
  end
  local grind = GrindRate(st)
  if not best or st.L >= (st.noGrind or 0) and best.rate < grind * K.grind then
    -- nothing pays: creatures your level until the next one
    local L0, t0, need = st.L, st.t, XPNEXT[st.L] - st.xp
    local secs = need / grind
    st.t = st.t + secs
    st.money = st.money + secs / CampSecs(st) * Coin(st.L)
    Gain(st, need)
    if st.log then
      local l = st.log[#st.log]
      if l and l.kind == "grind" then l.to, l.t, l.xp = st.L, l.t + secs, l.xp + need
      else st.log[#st.log + 1] = { kind = "grind", from = L0, to = st.L, t = secs, xp = need, travel = 0, ids = {}, pos = st.pos, money = st.money, at = t0 } end
    end
    return true
  end
  Play(st, best)
  return true
end

-- what your trainer asks at each level, for the spells you'd learn there
function Lv.Costs(L, known)
  local out = {}
  local _, class = UnitClass("player")
  for _, s in ipairs(List(List(E.Data().spells)[class or ""])) do
    if s[5] == 0 and s[6] == 0 and s[7] == "" and s[1] > L and not (known and known(s[2])) then
      out[s[1]] = (out[s[1]] or 0) + (NS.Guide.Cost(s[3], s[4], s[1]) or 0)
    end
  end
  return out
end

-- plays a character on until a level -> its state, with the steps in .log
function Lv.Fresh(start, opts)
  opts = opts or {}
  Lv.Facts()
  return { L = start.L, xp = start.xp or 0, t = 0, total = 0, pos = start.pos, done = Copy(start.done or {}), fp = Copy(start.fp or {}), carry = {}, ran = Copy(start.ran or {}),
               inlog = Copy(start.inlog or {}), dq = {}, shun = Copy(start.shun or {}), pace = start.pace or 1, camp = start.camp, noGrind = start.noGrind, reach = start.reach, reachL = start.reachL, money = start.money or 0, costs = start.costs or Lv.Costs(start.L, start.known), owe = start.owe or 0,
               trained = start.trained or start.L, log = {}, at = { [start.L] = 0 }, snap = opts.snap ~= false and {} or nil }
end
function Lv.Simulate(start, opts)
  opts = opts or {}
  local st = Lv.Fresh(start, opts)
  local to, guard = opts.to or 60, 0
  while st.L < to and guard < 400 do
    guard = guard + 1
    if not Step(st, opts) then break end
  end
  return st
end

function Lv.WithDungeons() local c = NS.cdb and NS.cdb.leveling return not (type(c) == "table" and c.dungeons == false) end

-- The zones compared, for a character as it is: its rounds in one zone until they stop paying -> { { m, xp, t, n, travel }, ... }, best first
function Lv.Zones(from)
  Lv.Facts()
  local Canon, zones, out = NS.Travel.Canon, {}, {}
  for _, h in ipairs(hubs) do zones[Canon(h.p.m)] = true end
  for z in pairs(zones) do
    local st = Clone(from)
    st.log, st.t, st.total, st.carry = {}, 0, 0, {}
    local L0, trip = st.L, 0
    for i = 1, 8 do
      local r = Choices(st, 3, nil, z)[1]
      if not r or r.rate < GrindRate(st) * 0.9 or st.L >= min(60, L0 + 4) then break end
      if i == 1 then trip = r.travel end
      Play(st, r)
    end
    local n = 0
    for _, s in ipairs(st.log) do n = n + #s.ids end
    if st.t >= 40 * 60 and n >= 5 then out[#out + 1] = { m = z, xp = st.total, t = st.t, n = n, travel = trip } end
    E.Yield()
  end
  table.sort(out, function(a, b) return a.xp / a.t > b.xp / b.t end)
  return out
end
