-- Sunstone: walking where the outdoor ground data can't help: inside buildings, caves, mines and tunnels, and the city under the
-- ground (Undercity), with floors at several heights in one spot, the walls between them, and elevators. The floors come from
-- LayerData.lua (tools/terrain/build_floors.py, read from the game's own files). The trail (Trail.lua) plans here when you or
-- your destination are on such a floor: it follows the real corridors and stairs, rides the elevators, and leaves by a way out
-- to the outdoor ground (Nav.lua).
-- Which floor you're on: the game doesn't give your height, so Sunstone follows you from floor to floor as you walk (from the way
-- in you came by), checked against what the game does say: indoors or out, swimming, and Undercity's own map. Which floor a
-- destination is on: the floors where people and things stand (marked in the data).
-- Information only: it draws a line to follow. It never moves the character.

local _, NS = ...
local L = NS.Module("Layers")
NS.Layers = L

local floor, abs, sqrt, min, max, ceil = math.floor, math.abs, math.sqrt, math.min, math.max, math.ceil
local yield = coroutine.yield
local SQ2 = sqrt(2)
local STEP_S, STEP_D, SWIM_STEP = 2.5, 3.3, 6.5   -- most height between neighbouring floors (heights are whole yards here)
local LIFT_COST = 60                              -- yards' worth of waiting for an elevator and riding it
local WATER = 3                                   -- swimming costs three times walking
local MAX_EXPAND = 160000
local BUCKET = 128                                -- yards: the buildings are found by these squares
local PER = 16                                    -- floors a cell can have
local DI = { -1, 1, 0, 0, -1, -1, 1, 1 }
local DJ = { 0, 0, -1, 1, -1, 1, -1, 1 }
local OPP = { 2, 1, 4, 3, 8, 7, 6, 5 }
local POW = { 1, 2, 4, 8, 16, 32, 64, 128 }
local DIR = {}                                     -- DIR[di * 3 + dj] = d
for d = 1, 8 do DIR[DI[d] * 3 + DJ[d]] = d end

local regions, index                              -- index[inst][bucket] = { R, ... }
local function Regions()
  if regions then return regions end
  regions, index = {}, {}
  for key, R in pairs(_G.SunstoneLayers or {}) do
    if type(R) == "table" and R.rows then
      R.key, R.cache, R.mcache = key, {}, {}
      regions[#regions + 1] = R
      local b = R.box
      if b then
        local ix = index[R.inst] or {}
        index[R.inst] = ix
        for gx = floor(b[1] / BUCKET), floor(b[3] / BUCKET) do
          for gy = floor(b[2] / BUCKET), floor(b[4] / BUCKET) do
            local k = (gx + 200) * 1000 + gy + 200
            ix[k] = ix[k] or {}
            ix[k][#ix[k] + 1] = R
          end
        end
      end
    end
  end
  return regions
end

-- Positions here are HereBeDragons world coordinates (x = the game's west axis, y = its north axis, like Nav.lua); the data's
-- box, doors and lifts are in the game's own (north, west, height).
local function InBox(R, x, y)
  local b = R.box
  return b and y >= b[1] and y <= b[3] and x >= b[2] and x <= b[4]
end

-- every building whose floors' box holds a spot
local NONE = {}
local function RegionsAt(inst, x, y)
  Regions()
  local ix = index[inst]
  local list = ix and ix[(floor(y / BUCKET) + 200) * 1000 + floor(x / BUCKET) + 200]
  if not list then return NONE end
  local out
  for _, R in ipairs(list) do
    if InBox(R, x, y) then
      out = out or {}
      out[#out + 1] = R
    end
  end
  return out or NONE
end
L.RegionsAt = RegionsAt

-- the region at a spot, if any (Undercity first)
function L.Region(inst, x, y)
  local list, first = RegionsAt(inst, x, y), nil
  for _, R in ipairs(list) do
    if R.ui then return R end
    first = first or R
  end
  return first
end

-- Is the player down in a region's own map (Undercity), not up on the ground above it?
function L.Down(R)
  local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  return R ~= nil and R.ui ~= nil and m == R.ui
end

-- The map of the region you're down in (Undercity's), or nil (the smooth map shows it over the ground above)
function L.DownMap()
  local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if not m then return nil end
  for _, R in ipairs(Regions()) do
    if R.ui and R.ui == m then return m end
  end
end

---------------------------------------------------------------------------
-- The floors: a cell's floors are numbers, (height + 200) * 16 + 1 under water + 2 a way out to the ground + 4 indoors
-- + 8 someone stands here; the walls round a floor are a mask of the 8 directions it can't go
---------------------------------------------------------------------------
local function Row(R, i)
  local r = R.cache[i]
  if r then return r, R.mcache[i] end
  r = {}
  local mr
  local s = R.rows[i + 1]
  if s and s ~= "" then
    for run in s:gmatch("[^;]+") do
      local c, n, hs = run:match("^(%d+)%*?(%d*):(.+)$")
      if c then
        c, n = tonumber(c), tonumber(n) or 1
        local fl, mk = {}, nil
        for h in hs:gmatch("[^,]+") do
          local v = tonumber(h:match("^%-?%d+")) or 0 -- (a floor below -200: a negative number)
          fl[#fl + 1] = v * 16 + (h:find("~", 1, true) and 1 or 0) + (h:find("^", 1, true) and 2 or 0)
                        + (h:find("!", 1, true) and 4 or 0) + (h:find("*", 1, true) and 8 or 0)
          local m = h:match("/(%x+)$")
          if m then
            mk = mk or {}
            mk[#fl] = tonumber(m, 16)
          end
        end
        for j = c, c + n - 1 do
          r[j] = fl
          if mk then
            mr = mr or {}
            mr[j] = mk
          end
        end
      end
    end
  end
  R.cache[i], R.mcache[i] = r, mr or false
  return r, mr
end

local function Floors(R, i, j)
  if i < 0 or i >= R.nrows or j < 0 then return nil end
  return (Row(R, i))[j]
end

local function Mask(R, i, j, n)
  if i < 0 or i >= R.nrows or j < 0 then return 0 end
  local _, mr = Row(R, i)
  local m = mr and mr[j]
  return m and m[n] or 0
end

local function Bit(m, d) return m >= POW[d] and floor(m / POW[d]) % 2 == 1 end
local function Height(code) return floor(code / 16) - 200 end
local function Wet(code) return code % 2 == 1 end
local function Door(code) return floor(code / 2) % 2 == 1 end
local function Indoor(code) return floor(code / 4) % 2 == 1 end
local function Stand(code) return floor(code / 8) % 2 == 1 end

local function CellOf(R, x, y) return floor((R.x1 - y) / R.cell), floor((R.y1 - x) / R.cell) end
local function Centre(R, i, j) return R.y1 - (j + 0.5) * R.cell, R.x1 - (i + 0.5) * R.cell end
local function Key(R, i, j, n) return (i * R.ncols + j) * PER + n - 1 end
local function Unkey(R, k)
  local n = k % PER
  local c = (k - n) / PER
  local j = c % R.ncols
  return (c - j) / R.ncols, j, n + 1
end
local function Code(R, k)
  local i, j, n = Unkey(R, k)
  local fl = Floors(R, i, j)
  return fl and fl[n]
end
L.Floors, L.CellOf, L.Height, L.Key, L.Unkey, L.Code = Floors, CellOf, Height, Key, Unkey, Code

-- the floor nearest a spot and height (within a few cells): its key
local function Nearest(R, x, y, z, rad)
  local ci, cj = CellOf(R, x, y)
  local best, bk
  for i = ci - rad, ci + rad do
    for j = cj - rad, cj + rad do
      local fl = Floors(R, i, j)
      if fl then
        local cx, cy = Centre(R, i, j)
        for n = 1, #fl do
          local d = sqrt((cx - x) ^ 2 + (cy - y) ^ 2) + abs(Height(fl[n]) - z) * 2
          if not best or d < best then best, bk = d, Key(R, i, j, n) end
        end
      end
    end
  end
  return bk
end

local function Lifts(R)
  if R.lift then return R.lift end
  R.lift = {}
  for _, l in ipairs(R.lifts or {}) do
    local a, b = l[1], l[2]
    local ka, kb = Nearest(R, a[2], a[1], a[3], 2), Nearest(R, b[2], b[1], b[3], 2)
    if ka and kb then
      R.lift[ka] = { kb, b[3] > a[3] and "up" or "down" }
      R.lift[kb] = { ka, a[3] > b[3] and "up" or "down" }
    end
  end
  return R.lift
end

-- The floors at a spot on one side of the region's height line (down = below it): { [key] = true }, looking a few cells round
local function At(R, x, y, down, rad)
  local ci, cj = CellOf(R, x, y)
  for r = 0, rad do
    local out, any = {}, false
    for i = ci - r, ci + r do
      for j = cj - r, cj + r do
        if max(abs(i - ci), abs(j - cj)) == r then
          local fl = Floors(R, i, j)
          for n = 1, fl and #fl or 0 do
            if (Height(fl[n]) < R.under) == down then out[Key(R, i, j, n)] = true; any = true end
          end
        end
      end
    end
    if any then return out end
  end
end

-- The floors where someone stands, nearest a spot (up to `rad` cells off): { [key] = true }, or nil. ok(code): only such floors.
-- (Two people a few yards apart can be on two storeys: Apothecary Zinge has a guard of the Royal Quarter 27 yards overhead. The
-- nearer one's floor it is.)
local function Marked(R, x, y, rad, ok)
  local ci, cj = CellOf(R, x, y)
  local all, best, bd = {}, nil, nil
  for i = ci - rad, ci + rad do
    for j = cj - rad, cj + rad do
      local fl = Floors(R, i, j)
      for n = 1, fl and #fl or 0 do
        if Stand(fl[n]) and ok(fl[n]) then
          local cx, cy = Centre(R, i, j)
          local d = (cx - x) ^ 2 + (cy - y) ^ 2
          local k = Key(R, i, j, n)
          all[k] = d
          if not bd or d < bd then best, bd = k, d end
        end
      end
    end
  end
  if not best then return nil end
  local h, g = Height(Code(R, best)), {}
  for k, d in pairs(all) do
    if d <= bd + 0.1 and abs(Height(Code(R, k)) - h) < 3 then g[k] = true end
  end
  return g
end

-- Down in Undercity, the Royal Quarter's halls lie right over the Apothecarium: a spot there has a floor in each. Which one is
-- meant: the only one there is; else the one someone stands on right there; else the one at the height of the nearest people
-- (up to 24 yards off) that has a floor here too; else any of them. -> { [key] = true }, and its height when it's told apart
-- (Every hand-in in the Apothecarium led to the Royal Quarter's entrance: the way to the floor above was shorter. 25 December 2026.)
local PEOPLE = 12
local function DownAt(R, x, y, rad)
  local all = At(R, x, y, true, rad)
  if not all then return nil end
  local lo, hi
  for k in pairs(all) do
    local h = Height(Code(R, k))
    lo, hi = lo and min(lo, h) or h, hi and max(hi, h) or h
  end
  if hi - lo < 3 then return all, lo end
  local function Under(c) return Height(c) < R.under end
  local g = Marked(R, x, y, 2, Under)
  if g then return g, Height(Code(R, (next(g)))) end
  local ci, cj = CellOf(R, x, y)
  for r = 3, PEOPLE do
    local best, bd
    for i = ci - r, ci + r do
      for j = cj - r, cj + r do
        if max(abs(i - ci), abs(j - cj)) == r then
          local fl = Floors(R, i, j)
          for n = 1, fl and #fl or 0 do
            if Stand(fl[n]) and Under(fl[n]) then
              for k in pairs(all) do
                local d = abs(Height(Code(R, k)) - Height(fl[n]))
                if d < 3 and (not bd or d < bd) then best, bd = Height(Code(R, k)), d end
              end
            end
          end
        end
      end
    end
    if best then
      g = {}
      for k in pairs(all) do if abs(Height(Code(R, k)) - best) < 3 then g[k] = true end end
      return g, best
    end
  end
  return all
end

-- each way on from a floor: fn(next key, cost in yards). Walls in the way (either side's) block it. walk: no elevators.
local function Each(R, k, fn, walk)
  local i, j, n = Unkey(R, k)
  local fl = Floors(R, i, j)
  local code = fl[n]
  local h, wet = Height(code), Wet(code)
  if wet then -- under water you can swim up and down
    for m = 1, #fl do
      if m ~= n and Wet(fl[m]) then fn(Key(R, i, j, m), 1 + abs(Height(fl[m]) - h) * 0.5) end
    end
  end
  local mk = Mask(R, i, j, n)
  for d = 1, 8 do
    if not Bit(mk, d) then
      local ni, nj = i + DI[d], j + DJ[d]
      local f2 = Floors(R, ni, nj)
      if f2 then
        local lim = d > 4 and STEP_D or STEP_S
        local len = (d > 4 and SQ2 or 1) * R.cell
        for m = 1, #f2 do
          local w2 = Wet(f2[m])
          local dz = abs(Height(f2[m]) - h)
          if (dz <= lim or (wet and w2 and dz <= SWIM_STEP)) and not Bit(Mask(R, ni, nj, m), OPP[d]) then
            fn(Key(R, ni, nj, m), len * ((wet or w2) and WATER or 1))
          end
        end
      end
    end
  end
  if not walk then
    local l = Lifts(R)[k]
    if l then fn(l[1], LIFT_COST) end
  end
end

---------------------------------------------------------------------------
-- A* over the floors: from any of `src` ({ [key] = starting cost }) to any of `goals` ({ [key] = true }), or out of a door
-- when `exit` is set (finishing costs the straight way from that door to tx, ty)
---------------------------------------------------------------------------
local EXIT = -1
local function Search(R, src, goals, exit, tx, ty)
  local gs, parent, closed = {}, {}, {}
  local hk, hf, hn = {}, {}, 0
  local function Push(k, f)
    hn = hn + 1
    local i = hn
    while i > 1 do
      local p = floor(i / 2)
      if hf[p] <= f then break end
      hk[i], hf[i] = hk[p], hf[p]
      i = p
    end
    hk[i], hf[i] = k, f
  end
  local function Pop()
    local k = hk[1]
    local lk, lf = hk[hn], hf[hn]
    hk[hn], hf[hn] = nil, nil
    hn = hn - 1
    if hn > 0 then
      local i = 1
      while true do
        local c = i * 2
        if c > hn then break end
        if c < hn and hf[c + 1] < hf[c] then c = c + 1 end
        if hf[c] >= lf then break end
        hk[i], hf[i] = hk[c], hf[c]
        i = c
      end
      hk[i], hf[i] = lk, lf
    end
    return k
  end
  local function H(k)
    local i, j = Unkey(R, k)
    local x, y = Centre(R, i, j)
    return sqrt((x - tx) ^ 2 + (y - ty) ^ 2)
  end
  for k, g in pairs(src) do
    gs[k] = g
    Push(k, g + H(k))
  end
  local expanded = 0
  while hn > 0 do
    local k = Pop()
    if k == EXIT or goals[k] then return k, parent, gs end
    if not closed[k] then
      closed[k] = true
      expanded = expanded + 1
      if expanded > MAX_EXPAND then return nil, "too far around to plan" end
      if expanded % 400 == 0 then yield() end
      local g = gs[k]
      Each(R, k, function(nk, cost)
        local ng = g + cost
        if not closed[nk] and (not gs[nk] or ng < gs[nk]) then
          gs[nk] = ng
          parent[nk] = k
          Push(nk, ng + H(nk))
        end
      end)
      if exit then
        local i, j, n = Unkey(R, k)
        if Door(Floors(R, i, j)[n]) then
          local x, y = Centre(R, i, j)
          local ng = g + sqrt((x - tx) ^ 2 + (y - ty) ^ 2) * 1.1
          if not gs[EXIT] or ng < gs[EXIT] then
            gs[EXIT] = ng
            parent[EXIT] = k
            Push(EXIT, ng)
          end
        end
      end
    end
  end
  return nil, "no walkable way found"
end

-- Can you walk straight from floor a to floor b? (staying on floors that follow each other in height, no wall in between, dry
-- unless `swim`)
local function Clear(R, ka, kb, swim)
  local ai, aj, an = Unkey(R, ka)
  local bi, bj = Unkey(R, kb)
  local h = Height(Floors(R, ai, aj)[an])
  local di, dj = bi - ai, bj - aj
  local steps = floor(max(abs(di), abs(dj)) * 2) + 1
  local pi, pj, pn = ai, aj, an
  for s = 1, steps do
    local t = s / steps
    local ci, cj = floor(ai + 0.5 + di * t), floor(aj + 0.5 + dj * t)
    local fl = Floors(R, ci, cj)
    if not fl then return false end
    local best
    for m = 1, #fl do
      local dz = abs(Height(fl[m]) - h)
      if dz <= STEP_S and (swim or not Wet(fl[m])) and (not best or dz < abs(Height(fl[best]) - h)) then best = m end
    end
    if not best then return false end
    if ci ~= pi or cj ~= pj then
      local d = DIR[(ci - pi) * 3 + (cj - pj)]
      if not d or Bit(Mask(R, pi, pj, pn), d) or Bit(Mask(R, ci, cj, best), OPP[d]) then return false end
      if d > 4 then -- a corner: the two cells beside it mustn't both be walled off
        local f1 = Floors(R, pi + DI[d], pj)
        local f2 = Floors(R, pi, pj + DJ[d])
        if not f1 and not f2 then return false end
      end
    end
    pi, pj, pn = ci, cj, best
    h = Height(fl[best])
  end
  return true
end

-- the floors' path as points { x, y, water, note }, with only the turns kept (and both ends of every elevator ride)
local function Points(R, keys)
  local pts = {}
  local lift = Lifts(R)
  local function Add(k, note)
    local i, j, n = Unkey(R, k)
    local x, y = Centre(R, i, j)
    pts[#pts + 1] = { x, y, Wet(Floors(R, i, j)[n]), note = note }
  end
  local i, n = 1, #keys
  Add(keys[1])
  while i < n do
    local a = keys[i]
    local l = lift[a]
    if l and l[1] == keys[i + 1] then
      pts[#pts].note = "elevator " .. l[2]
      Add(keys[i + 1])
      i = i + 1
    else
      local ai, aj, an = Unkey(R, a)
      local swim = Wet(Floors(R, ai, aj)[an])
      local j = i + 1
      while j < n do
        local c = keys[j + 1]
        local lc = lift[keys[j]]
        if lc and lc[1] == c then break end
        local ci, cj, cn = Unkey(R, c)
        if not Clear(R, a, c, swim or Wet(Floors(R, ci, cj)[cn])) then break end
        j = j + 1
      end
      Add(keys[j])
      i = j
    end
    if #pts % 50 == 0 then yield() end
  end
  return pts
end

---------------------------------------------------------------------------
-- Which floor you're on: followed as you walk (L.Track, a few times a second)
---------------------------------------------------------------------------
local cur                -- { R = region, k = floor key }; nil = on the outdoor ground
local lastX, lastY, lastInst

-- From floor k0, having walked to (x, y): the floor you're on now (in your cell, or right next to it), or nil
local function Follow(R, k0, x, y, reach)
  local ti, tj = CellOf(R, x, y)
  local si, sj = Unkey(R, k0)
  local dist, q, head = { [k0] = 0 }, { k0 }, 1
  local best, bc, near, nc
  while head <= #q do
    local k = q[head]
    head = head + 1
    local i, j = Unkey(R, k)
    local c = dist[k]
    local di, dj = abs(i - ti), abs(j - tj)
    if di == 0 and dj == 0 then
      if not best or c < bc then best, bc = k, c end
    elseif di <= 1 and dj <= 1 and (not near or c < nc) then
      near, nc = k, c
    end
    if c < reach and #q < 4000 then
      Each(R, k, function(nk)
        if dist[nk] == nil then
          local ni, nj = Unkey(R, nk)
          if abs(ni - si) <= reach + 1 and abs(nj - sj) <= reach + 1 then
            dist[nk] = c + 1
            q[#q + 1] = nk
          end
        end
      end, true)
    end
  end
  return best or near
end

-- The likeliest floor at a spot, from what the game says (indoors, swimming) and the height you were at (falling: lower)
local function Pick(R, x, y, h0, indoors, swimming, filter)
  local ci, cj = CellOf(R, x, y)
  local best, bs
  for r = 0, 1 do
    for i = ci - r, ci + r do
      for j = cj - r, cj + r do
        if max(abs(i - ci), abs(j - cj)) == r then
          local fl = Floors(R, i, j)
          for n = 1, fl and #fl or 0 do
            local c = fl[n]
            if not filter or filter(c) then
              local s = r * 5 + ((indoors ~= nil and Indoor(c) ~= indoors) and 20 or 0) + ((swimming ~= nil and Wet(c) ~= swimming) and 30 or 0)
              if h0 then s = s + abs(Height(c) - h0) * 0.2 + (Height(c) > h0 + 1 and 50 or 0) else s = s + Height(c) * 0.01 end
              if not bs or s < bs then best, bs = Key(R, i, j, n), s end
            end
          end
        end
      end
      if best and r == 0 then return best end
    end
  end
  return best
end

-- From the outdoor ground: onto a building's floor where it meets the ground (a way in), or wherever the game says you're
-- indoors now
local function Enter(R, x, y, indoors, swimming)
  local k = Pick(R, x, y, nil, nil, swimming, function(c) return Door(c) end)
  if k then return k end
  if indoors then return Pick(R, x, y, nil, true, swimming) end
end

-- Cities that are one building from wall to wall, streets and all: there's no outdoor ground to be on, so wherever you turn up
-- (out of Ragefire, off a portal, after a /reload) you're on one of its floors, way in or not. Every listed person in them
-- stands on one. (Undercity has its own rule: its map says which side of the ground you're on.)
local CITY = { [1453] = true, [1454] = true, [1455] = true }   -- Stormwind, Orgrimmar, Ironforge
L.CITY = CITY
-- The height you were at when you logged out or reloaded, if you're still on that spot
local function Kept(inst, x, y)
  local s = NS.cdb and NS.cdb.floorAt
  if type(s) == "table" and s[1] == inst and abs(s[2] - x) < 6 and abs(s[3] - y) < 6 then return s[4] end
end
function L.Keep()
  if not NS.cdb then return end
  local c = cur and lastX and Code(cur.R, cur.k)
  NS.cdb.floorAt = c and { lastInst, floor(lastX + 0.5), floor(lastY + 0.5), Height(c) } or nil
end
-- the city building at a spot: the one that takes up the most ground there, with a floor within a step
local function CityAt(inst, x, y, rad)
  local best, size
  for _, R in ipairs(RegionsAt(inst, x, y)) do
    local n = R.nrows * R.ncols
    if not R.ui and (not size or n > size) then
      local ci, cj = CellOf(R, x, y)
      local has
      for i = ci - rad, ci + rad do for j = cj - rad, cj + rad do local fl = Floors(R, i, j) if fl and #fl > 0 then has = true end end end
      if has then best, size = R, n end
    end
  end
  return best
end

function L.Track()
  local hbd = NS.HBD and NS.HBD()
  if not hbd then return end
  local px, py, inst = hbd:GetPlayerWorldPosition()
  if not px or (IsInInstance and IsInInstance()) or (UnitOnTaxi and UnitOnTaxi("player")) then
    cur, lastX = nil, nil
    return
  end
  local indoors = IsIndoors and IsIndoors() and true or false
  local swimming = IsSwimming and IsSwimming() and true or false
  local moved = (lastX and lastInst == inst) and sqrt((px - lastX) ^ 2 + (py - lastY) ^ 2) or math.huge
  lastX, lastY, lastInst = px, py, inst
  if cur and (cur.R.inst ~= inst or not InBox(cur.R, px, py) or moved > 40) then cur = nil end
  if cur then
    local R = cur.R
    local k = Follow(R, cur.k, px, py, ceil(moved / R.cell) + 2)
    if k then
      cur.k = k
    else
      local c = Code(R, cur.k)
      if c and Door(c) then
        cur = nil -- stepped off a way out: on the ground
      else
        k = Pick(R, px, py, c and Height(c), indoors, swimming) -- dropped down, or something the walk didn't follow
        if k then cur.k = k else cur = nil end
      end
    end
  end
  if not cur then
    for _, R in ipairs(RegionsAt(inst, px, py)) do
      local k = Enter(R, px, py, indoors, swimming)
      if k then
        cur = { R = R, k = k }
        break
      end
    end
  end
  if not cur and CITY[C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or 0] then
    local R = CityAt(inst, px, py, 1)
    local k = R and Pick(R, px, py, nil, nil, swimming) -- (the lowest: the street, not the roof or the canyon's rim over it)
    if k then cur = { R = R, k = k } end
  end
  -- Undercity: its own map says whether you're down in the city or up in the ruins
  for _, R in ipairs(RegionsAt(inst, px, py)) do
    if R.ui then
      local down = L.Down(R)
      local c = cur and cur.R == R and Code(R, cur.k)
      if down and not (c and Height(c) < R.under) then
        local h0 = Kept(inst, px, py)
        if not h0 then local _, h = DownAt(R, px, py, 1); h0 = h end
        local k = Pick(R, px, py, h0, nil, swimming, function(cc) return Height(cc) < R.under end)
        cur = k and { R = R, k = k } or cur
      elseif not down and c and Height(c) < R.under then
        local k = Pick(R, px, py, nil, nil, swimming, function(cc) return Height(cc) >= R.under end)
        cur = k and { R = R, k = k } or nil
      end
    end
  end
end

-- Talking to someone: you're on their floor. The floor of whoever it is, when Sunstone knows where they stand; else, when everyone
-- marked within 6 yards is on one floor, that one. If Sunstone thought you were on another, it knows better now.
function L.Meet()
  if UnitExists and not UnitExists("npc") then return end
  if not lastX then return end
  local guid = NS.GUID and NS.GUID("npc")
  local id = type(guid) == "string" and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
  local spot
  for _, p in ipairs(id and NS.Engine and NS.Engine.Points and NS.Engine.Points("Npc", id) or NONE) do
    local d = p.wx and p.inst == lastInst and (p.wx - lastX) ^ 2 + (p.wy - lastY) ^ 2
    if d and d < 144 and (not spot or d < spot[3]) then spot = { p.wx, p.wy, d } end
  end
  for _, R in ipairs(RegionsAt(lastInst, lastX, lastY)) do
    local down = R.ui ~= nil and L.Down(R)
    if down or (cur and cur.R == R and not R.ui) then
      local ci, cj = CellOf(R, lastX, lastY)
      local lo, hi
      for i = ci - 3, ci + 3 do
        for j = cj - 3, cj + 3 do
          local fl = Floors(R, i, j)
          for n = 1, fl and #fl or 0 do
            local h = Height(fl[n])
            if Stand(fl[n]) and (not down or h < R.under) then lo, hi = lo and min(lo, h) or h, hi and max(hi, h) or h end
          end
        end
      end
      local g = spot and Marked(R, spot[1], spot[2], 1, function(cc) return not down or Height(cc) < R.under end)
      if g then lo = Height(Code(R, (next(g)))); hi = lo end
      local c = cur and cur.R == R and Code(R, cur.k)
      if lo and hi - lo < 3 and not (c and abs(Height(c) - lo) < 4) then
        local k = Nearest(R, lastX, lastY, lo, 3)
        if k and abs(Height(Code(R, k)) - lo) < 3 then cur = { R = R, k = k } return true end
      end
      return
    end
  end
end

-- The floor you're on: region, key, height (nil: the outdoor ground)
function L.Current()
  if not cur then return nil end
  local c = Code(cur.R, cur.k)
  return cur.R, cur.k, c and Height(c)
end
function L.Forget() cur, lastX = nil, nil end

-- Somewhere the outdoor ground data doesn't describe? (on a building's floor away from its ways out, or down in Undercity):
-- the walked-paths recorder keeps out of it (those cells would open the ground above)
function L.AnyDown()
  local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if m then
    for _, R in ipairs(Regions()) do
      if R.ui and R.ui == m then return true end
    end
  end
  if cur then
    local c = Code(cur.R, cur.k)
    return c ~= nil and not Door(c)
  end
  return false
end

-- Changes when you go in or out of a building, or down or up in Undercity (the trail plans again)
function L.Token()
  return (cur and cur.R.key or "") .. (L.DownMap() and "v" or "")
end

---------------------------------------------------------------------------
-- The trail's planner when a building's floors are involved. Runs inside a coroutine. -> points, or nil and why; nil, "skip"
-- when it's the outdoor ground's job (neither you nor where you're going is on such a floor).
---------------------------------------------------------------------------
-- where you are: region and start floors ({ [key] = 0 }), or nil (the outdoor ground); nil floors and why when lost
local function StartAt(inst, px, py)
  for _, R in ipairs(RegionsAt(inst, px, py)) do
    if R.ui and L.Down(R) then
      local c = cur and cur.R == R and Code(R, cur.k)
      if c and Height(c) < R.under then return R, { [cur.k] = 0 } end
      local here = At(R, px, py, true, 8)
      if not here then return R, nil, "you're somewhere the floor data doesn't have" end
      local src = {}
      for k in pairs(here) do src[k] = 0 end
      return R, src
    end
  end
  if cur and cur.R.inst == inst and InBox(cur.R, px, py) and Code(cur.R, cur.k) then return cur.R, { [cur.k] = 0 } end
end

-- where to: region and goal floors ({ [key] = true }), or nil (the outdoor ground); nil goals and why when it's off the floors
local function GoalAt(inst, tx, ty, m)
  local list = RegionsAt(inst, tx, ty)
  for _, R in ipairs(list) do
    if R.ui and m == R.ui then
      local g = DownAt(R, tx, ty, 6)
      if g then return R, g end
      return R, nil, "the destination is off every floor in the ground data"
    end
  end
  -- someone or something stands on a building's floor there (not one at the ground by a way out): that floor
  for _, R in ipairs(list) do
    local g = Marked(R, tx, ty, 2, function(c) return not Door(c) and not (R.ui and Height(c) < R.under) end)
    if g then return R, g end
  end
  -- in a city that's all one building, a spot nobody is marked at (Forever's own people) is on its street
  if CITY[m] then
    local R = CityAt(inst, tx, ty, 2)
    local k = R and (Pick(R, tx, ty, nil, nil, false) or Nearest(R, tx, ty, 0, 2))
    if k then return R, { [k] = true } end
  end
end

-- the heights of the floors a destination is taken to be on (for tests and looking into things)
function L.GoalHeights(inst, x, y, m)
  local R, g = GoalAt(inst, x, y, m)
  local out = {}
  for k in pairs(g or {}) do out[#out + 1] = Height(Code(R, k)) end
  table.sort(out)
  return out
end

-- One building's part: from `src` floors (or, from outside at px, py, its ways in) to `goals` (or out to the ground toward
-- tx, ty; without the outdoor walk after it when `noTail`)
local function Leg(R, src, px, py, goals, tx, ty, inst, noTail)
  local fromOut = src == nil
  if fromOut then
    src = {}
    for _, d in ipairs(R.doors or {}) do
      local k = Nearest(R, d[2], d[1], d[3], 1)
      if k then src[k] = sqrt((d[2] - px) ^ 2 + (d[1] - py) ^ 2) * 1.2 end
    end
    if not next(src) then return nil, "no way in found in the floor data" end
  end
  local exit = goals == nil
  local has = NS.Nav and NS.Nav.Has(inst)
  local pts, lead
  for _ = 1, fromOut and 3 or 1 do
    local goal, parent = Search(R, src, goals or {}, exit, tx, ty)
    if not goal then return nil, parent end
    local keys, k = {}, goal == EXIT and parent[EXIT] or goal
    while k do
      keys[#keys + 1] = k
      k = parent[k]
    end
    for a = 1, floor(#keys / 2) do keys[a], keys[#keys - a + 1] = keys[#keys - a + 1], keys[a] end
    pts = Points(R, keys)
    if not fromOut or not has then break end
    -- the outdoor walk to the way in; none (a way in on a ledge, or past a cliff): the next best way in
    local why
    lead, why = NS.Nav.Find(inst, px, py, pts[1][1], pts[1][2])
    if lead then break end
    src[keys[1]] = nil
    pts = nil
    if not next(src) then return nil, why end
  end
  -- no walk to any way in: a gray line (tried again nearer) beats a gold one through the hills
  if not pts then return nil, "no walk found to a way in" end
  if not fromOut then pts[1][1], pts[1][2] = px, py end
  if not exit then pts[#pts][1], pts[#pts][2] = tx, ty end
  if fromOut then
    -- the way in carries the note; the outdoor walk to it goes in front
    pts[1].note = pts[1].note or (R.name and ("down into " .. R.name) or "the entrance")
    if lead and #lead >= 2 then
      for a = #lead - 1, 1, -1 do table.insert(pts, 1, lead[a]) end
      pts[1][1], pts[1][2] = px, py
    else
      table.insert(pts, 1, { px, py, false })
    end
  end
  if exit then
    local last = pts[#pts]
    last.note = last.note or (not R.name and "the way out" or nil)
    if not noTail then
      local has = NS.Nav and NS.Nav.Has(inst)
      local tail, why = nil, nil
      if has then tail, why = NS.Nav.Find(inst, last[1], last[2], tx, ty) end
      if has and not tail then return nil, why end
      for a = 2, tail and #tail or 0 do pts[#pts + 1] = tail[a] end
      if not tail then pts[#pts + 1] = { tx, ty, false } end
    end
  end
  return pts
end

function L.Find(inst, px, py, tx, ty, m)
  local sR, src, why = StartAt(inst, px, py)
  if sR and not src then return nil, why end
  local gR, goals, why2 = GoalAt(inst, tx, ty, m)
  if gR and not goals then return nil, why2 end
  if not sR and not gR then return nil, "skip" end
  if sR and sR == gR then return Leg(sR, src, px, py, goals, tx, ty, inst) end
  if not sR then return Leg(gR, nil, px, py, goals, tx, ty, inst) end
  -- out of this one (toward the destination), then outdoors and in to the other one, if any
  local pts, w = Leg(sR, src, px, py, nil, tx, ty, inst, gR ~= nil)
  if not pts or not gR then return pts, w end
  local last = pts[#pts]
  local p2, w2 = Leg(gR, nil, last[1], last[2], goals, tx, ty, inst)
  if not p2 then return nil, w2 end
  for a = 2, #p2 do pts[#pts + 1] = p2[a] end
  return pts
end

-- Are you and the destination on the same level? (false: one is on a floor of a building, or down in the city, and the other
-- isn't, or a floor apart, so standing right over it isn't being there)
local STOREY = 8 -- yards: down in Undercity, a floor this far above or below is another storey (its steps are less)
local same = {}  -- the last spot asked about there and its height (asked many times a second)
function L.SameLevel(inst, px, py, tx, ty, m)
  for _, R in ipairs(RegionsAt(inst, px, py)) do
    if R.ui then
      for _, R2 in ipairs(RegionsAt(inst, tx, ty)) do
        if R2 == R then
          local down = L.Down(R)
          if down ~= (m == R.ui) then return false end
          local c = down and cur and cur.R == R and Code(R, cur.k)
          if not c then return true end
          if same.x ~= tx or same.y ~= ty then
            local _, h = DownAt(R, tx, ty, 6)
            same.x, same.y, same.h = tx, ty, h
          end
          return not same.h or abs(same.h - Height(c)) < STOREY
        end
      end
    end
  end
  local gR, goals = GoalAt(inst, tx, ty, m)
  if not gR then
    if not cur then return true end
    local c = Code(cur.R, cur.k)
    return c ~= nil and Door(c) -- on a way out, at the ground's height
  end
  if not cur or cur.R ~= gR or not goals then return false end
  local h = Height(Code(cur.R, cur.k) or 0)
  for k in pairs(goals) do
    local c = Code(gR, k)
    if c and abs(Height(c) - h) < 3 then return true end
  end
  return false
end

-- Are these two maps a region and the ground above it (Undercity and Tirisfal Glades)? Then the trail plans between them itself.
function L.Linked(a, b)
  for _, R in ipairs(Regions()) do
    if R.top and ((a == R.ui and b == R.top) or (a == R.top and b == R.ui)) then return true end
  end
  return false
end

-- A crossing given on a region's own map while you're down in it is up on the ground: -> that spot on the ground's map
function L.Up(here, m, x, y)
  for _, R in ipairs(Regions()) do
    if R.top and here == R.ui and m == R.ui then
      local hbd = NS.HBD and NS.HBD()
      if not (hbd and hbd.GetZoneCoordinatesFromWorld) then return nil end
      local wx, wy = hbd:GetWorldCoordinatesFromZone(x, y, m)
      if not wx then return nil end
      local ok, zx, zy = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, wx, wy, R.top, true)
      if ok and zx then return R.top, zx, zy end
    end
  end
end

-- "down in Undercity", "up above Undercity", or "inside, N yards under the ground", for /sun where and the arrow
function L.Where(inst, x, y)
  local R = L.Region(inst, x, y)
  if R and R.ui then return L.Down(R) and ("down in " .. R.name) or ("up above " .. R.name) end
  if cur and cur.R.inst == inst then
    local c = Code(cur.R, cur.k)
    if c and not Door(c) then return Indoor(c) and "inside (on a floor Sunstone follows)" or "on a raised or sunken way (Sunstone follows it)" end
  end
  return nil
end

-- The floor you're on and the ones at about its height, as strokes for the map ({ x0, y0, x1, y1 } world points, one per run of
-- cells in a row) and the cell size: the tunnels, halls and rooms around you. Cached per building and height band.
local outlines = {}
function L.Outline(tol)
  if not cur then return nil end
  local R = cur.R
  local c = Code(R, cur.k)
  if not c then return nil end
  local h = Height(c)
  tol = tol or 5
  local band = R.key .. ":" .. floor((h + 2) / 4)
  local o = outlines[band]
  if o then return o, R.cell end
  o = {}
  for i = 0, R.nrows - 1 do
    local r = Row(R, i)
    local j0, jl
    local js = {}
    for j in pairs(r) do js[#js + 1] = j end
    table.sort(js)
    local function Flush()
      if j0 then
        local x0, y0 = Centre(R, i, j0)
        local x1, y1 = Centre(R, i, jl)
        o[#o + 1] = { x0 + R.cell * 0.5, y0, x1 - R.cell * 0.5, y1 }
      end
    end
    for _, j in ipairs(js) do
      local fl, hit = r[j], false
      for n = 1, #fl do
        if abs(Height(fl[n]) - h) <= tol then hit = true break end
      end
      if hit and jl and j == jl + 1 then
        jl = j
      else
        Flush()
        if hit then j0, jl = j, j else j0, jl = nil, nil end
      end
    end
    Flush()
  end
  outlines[band] = o
  return o, R.cell
end

function L:Init()
  Regions()
  C_Timer.NewTicker(0.2, function() NS.Safe("floors", L.Track) end)
  NS.On("PLAYER_LOGOUT", function() NS.Safe("floors", L.Keep) end)
  for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "MERCHANT_SHOW", "TRAINER_SHOW", "TAXIMAP_OPENED" }) do
    NS.On(e, function() NS.Safe("floors", function() if L.Meet() and NS.Trail and NS.Trail.Refresh then NS.Trail.Refresh() end end) end)
  end
end
