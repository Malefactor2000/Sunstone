-- Sunstone: walking routes around the terrain, for the minimap trail.
-- Ground data: NavData.lua, built from the game's own map tiles by tools/terrain/build_nav.py. Each 8.33-yard
-- cell is 0 = open ground, 1 = deep water (you can swim it, but routes avoid it), 2 = blocked (too steep,
-- magma, slime, or no ground at all), 3 = a steep slope, 4 = one you can just about get up, 5 = level ground right beside a blocked cell (a cliff's foot or its
-- edge). Routes go round all three where they can. Moves between neighbouring cells can be blocked too, by what stands on the ground
-- (`edges`: buildings' walls, trees, rocks, fences, from the game's own collision shapes: tools/terrain/build_obstacles.py),
-- so a way goes round a building or through its door, and between the trees. Places you've walked (Paths.lua, and Well
-- Trodden's learned paths) always count as open, which covers ramps, bridges and gates the data gets wrong. Ways the ground
-- data can't see at all (LinkData.lua: tools/terrain/build_links.py) are moves of their own: elevators, and the bridges,
-- walkways and tunnels that are part of a building, each from one spot on the outdoor ground to another (one mesa's top to
-- the next, the canyon floor to the top of a lift).
-- Positions are HereBeDragons world coordinates (x, y): x = the game's west axis, y = its north axis.
-- Information only: this draws a line to follow. It never moves the character.

local _, NS = ...
local N = NS.Module("Nav")
NS.Nav = N

local floor, abs, sqrt, min, max = math.floor, math.abs, math.sqrt, math.min, math.max
local byte = string.byte
local yield = coroutine.yield

local LEN = {}
do
  local s = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  for i = 1, #s do LEN[byte(s, i)] = i end
  LEN[byte("!")] = 0
end

local ALL_OPEN, VOID = {}, {}
local tiles = {}    -- [instance] = { [tile key] = 4096 cell states | ALL_OPEN | VOID }
local walked = {}   -- [instance] = { [cell key] = true }: where you've been

function N.Has(inst)
  return NS.NAV and NS.NAV.maps and NS.NAV.maps[inst] ~= nil
end

local function Fill(s, t, value)
  local pos = 1
  for row = 0, 63 do
    local i, stop, mark = row * 64, row * 64 + 64, false
    while i < stop do
      local L = LEN[byte(s, pos)] or 64
      pos = pos + 1
      if mark then
        for k = i, i + L - 1 do t[k] = value end
      end
      i = i + L
      mark = not mark
    end
  end
end

local function Tile(inst, key)
  local m = tiles[inst]
  if not m then m = {}; tiles[inst] = m end
  local t = m[key]
  if t then return t end
  local d = NS.NAV.maps[inst]
  local b, w, r, h = d.blocked[key], d.water and d.water[key], d.rough and d.rough[key], d.sheer and d.sheer[key]
  if not b then
    t = VOID
  elseif b == true and not (w or r or h) then
    t = ALL_OPEN
  else
    t = {}
    for k = 0, 4095 do t[k] = 0 end
    if r then Fill(r, t, 3) end
    if h then Fill(h, t, 4) end
    if type(b) == "string" then
      Fill(b, t, 2)
      for k = 0, 4095 do -- (beside a cliff: a line that hugs one leads up its foot)
        if t[k] == 2 then
          local c = k % 64
          if k > 63 and t[k - 64] == 0 then t[k - 64] = 5 end
          if k < 4032 and t[k + 64] == 0 then t[k + 64] = 5 end
          if c > 0 and t[k - 1] == 0 then t[k - 1] = 5 end
          if c < 63 and t[k + 1] == 0 then t[k + 1] = 5 end
        end
      end
    end
    if w then Fill(w, t, 1) end
  end
  m[key] = t
  return t
end

-- what the ground data itself says, wherever you've been
local function Ground(inst, gx, gy)
  if gx < 0 or gy < 0 or gx > 4095 or gy > 4095 then return 2 end
  local t = Tile(inst, floor(gx / 64) * 64 + floor(gy / 64))
  if t == ALL_OPEN then return 0 elseif t == VOID then return 2 end
  return t[(gx % 64) * 64 + gy % 64]
end
-- the same, but open where you've walked
local function State(inst, gx, gy)
  local w = walked[inst]
  if w and w[gx * 4096 + gy] then return 0 end
  return Ground(inst, gx, gy)
end
N.State = State

-- What stands in the way between neighbouring cells: per tile, { [cell] = bits } (1 = to the next row, 2 = next column,
-- 4 = both, 8 = next row and the column before), read from the data the first time a tile is needed; false = nothing.
local edgeTiles = {}
local function EdgeBits(inst, gx, gy)
  if gx < 0 or gy < 0 or gx > 4095 or gy > 4095 then return 0 end
  local m = edgeTiles[inst]
  if not m then m = {}; edgeTiles[inst] = m end
  local key = floor(gx / 64) * 64 + floor(gy / 64)
  local t = m[key]
  if t == nil then
    local d = NS.NAV.maps[inst]
    local s = d and d.edges and d.edges[key]
    t = false
    if type(s) == "string" then
      t = {}
      local k = -1
      for gap, ch in s:gmatch("(%d*)(%u)") do
        k = k + (tonumber(gap) or 0) + 1
        t[k] = byte(ch) - 64
      end
    end
    m[key] = t
  end
  return t and t[(gx % 64) * 64 + gy % 64] or 0
end
local FWD = { [0] = { [1] = 2 }, [1] = { [0] = 1, [1] = 4, [-1] = 8 } }
-- Is the move from cell (gx, gy) to its neighbour (gx + dx, gy + dy) blocked by something standing there? Not where you've
-- walked on both sides.
local function Edge(inst, gx, gy, dx, dy)
  local f = FWD[dx]
  local bit = f and f[dy]
  local ox, oy = gx, gy
  if not bit then
    f = FWD[-dx]
    bit = f and f[-dy]
    if not bit then return false end
    ox, oy = gx + dx, gy + dy
  end
  local b = EdgeBits(inst, ox, oy)
  if b == 0 or floor(b / bit) % 2 == 0 then return false end
  local w = walked[inst]
  if w and w[gx * 4096 + gy] and w[(gx + dx) * 4096 + gy + dy] then return false end
  return true
end
N.Edge = Edge

-- world (HereBeDragons x, y) <-> cell
function N.Cell(x, y)
  local nav = NS.NAV
  return floor((nav.origin - y) / nav.cell), floor((nav.origin - x) / nav.cell)
end

function N.World(gx, gy)
  local nav = NS.NAV
  return nav.origin - (gy + 0.5) * nav.cell, nav.origin - (gx + 0.5) * nav.cell
end

-- The ways the ground data can't see (LinkData.lua): per continent, { [cell key] = { { the other end's key, cost in cells,
-- the link, from its far end }, ... } }. And the cells a bridge or a platform hangs over: having walked across up there doesn't
-- open the cliff below (that would make a way up it).
local linkCells, overCells = {}, {}
local function Links(inst)
  local L = linkCells[inst]
  if L then return L end
  L = {}
  linkCells[inst] = L
  local d = NS.LINKS and NS.LINKS.links and NS.LINKS.links[inst]
  for _, l in ipairs(type(d) == "table" and d or {}) do
    local n = #l
    if n >= 6 and type(l[2]) == "number" then
      local ax, ay = N.Cell(l[3], l[4])
      local bx, by = N.Cell(l[n - 1], l[n])
      local ka, kb = ax * 4096 + ay, bx * 4096 + by
      if ka ~= kb then
        local c = l[2] / NS.NAV.cell
        L[ka] = L[ka] or {}
        L[ka][#L[ka] + 1] = { kb, c, l, false }
        L[kb] = L[kb] or {}
        L[kb][#L[kb] + 1] = { ka, c, l, true }
      end
    end
  end
  return L
end
N.Links = Links

local function Over(inst)
  local o = overCells[inst]
  if o then return o end
  o = {}
  overCells[inst] = o
  local d = NS.LINKS and NS.LINKS.over and NS.LINKS.over[inst]
  for row, s in pairs(type(d) == "table" and d or {}) do
    if type(row) == "number" and type(s) == "string" then
      for part in s:gmatch("[^;]+") do
        local a, b = part:match("^(%d+)%-(%d+)$")
        a, b = tonumber(a or part), tonumber(b or part)
        if a and b then for c = a, b do o[row * 4096 + c] = true end end
      end
    end
  end
  return o
end

-- Where you've walked becomes open cells: Sunstone's own record, and Well Trodden's learned paths (read once per continent, a
-- little at a time). Not under a bridge or a platform: up there is the link's way, not the ground's.
local function BuildWalked(inst)
  local w, over = {}, Over(inst)
  walked[inst] = w
  if NS.Paths then NS.Paths.Each(inst, function(gx, gy) local k = gx * 4096 + gy if not over[k] then w[k] = true end end) end
  local maps = WellTroddenDB and WellTroddenDB.maps
  local m = maps and maps[inst]
  if not (m and m.nodes) then return end
  local count = 0
  local function Line(ax, ay, bx, by)
    local ga, gb = N.Cell(ax, ay)
    local ha, hb = N.Cell(bx, by)
    local steps = max(abs(ha - ga), abs(hb - gb)) * 2 + 1
    for k = 0, steps do
      local t = k / steps
      local key = floor(ga + (ha - ga) * t + 0.5) * 4096 + floor(gb + (hb - gb) * t + 0.5)
      if not over[key] then w[key] = true end
    end
  end
  for id, n in pairs(m.nodes) do
    if type(n) == "table" and n[1] and n[2] then
      Line(n[1], n[2], n[1], n[2])
      for nb in pairs(n[3] or {}) do
        local o = m.nodes[nb]
        if o and o[1] and (type(id) ~= "number" or type(nb) ~= "number" or nb > id) then
          if (o[1] - n[1]) ^ 2 + (o[2] - n[2]) ^ 2 < 60 * 60 then Line(n[1], n[2], o[1], o[2]) end
        end
      end
      count = count + 1
      if count % 1500 == 0 then yield() end
    end
  end
end

function N.Forget()
  tiles, walked, edgeTiles, linkCells, overCells = {}, {}, {}, {}, {}
end

-- Re-read the walked paths on the next plan (they grow as you walk).
function N.ForgetWalked()
  walked = {}
end

---------------------------------------------------------------------------
-- A* over the cells, then straightened to as few turns as the ground allows
---------------------------------------------------------------------------
local SQ2 = sqrt(2)
local DX = { -1, 1, 0, 0, -1, -1, 1, 1 }
local DY = { 0, 0, -1, 1, -1, 1, -1, 1 }
local STEP = { 1, 1, 1, 1, SQ2, SQ2, SQ2, SQ2 }
local COST = { [0] = 1.25, [1] = 3.75, [3] = 3.2, [4] = 8, [5] = 1.8 } -- open ground, deep water, a steep slope, a very steep one, beside a cliff
N.COST = COST
N.ODD = 12 -- once, in cells (100 yards), on to ground you've walked that the data calls blocked: a ramp or a gate it gets wrong, or a ledge you
-- once hopped down (no way back up)
local KNOWN = 1 -- ground you've walked: sure to work (the roads, mostly), and the way you're on already (see `keep`)
N.MAX_EXPAND = 250000

local function Octile(ax, ay, bx, by)
  local dx, dy = abs(ax - bx), abs(ay - by)
  return (dx > dy) and (dx + (SQ2 - 1) * dy) or (dy + (SQ2 - 1) * dx)
end

local function NearestOpen(inst, gx, gy, r)
  if State(inst, gx, gy) ~= 2 then return gx, gy end
  for d = 1, r do
    for ox = -d, d do
      for oy = -d, d do
        if (abs(ox) == d or abs(oy) == d) and State(inst, gx + ox, gy + oy) ~= 2 then return gx + ox, gy + oy end
      end
    end
  end
end

-- Is the straight line between two cells clear? Water only counts as clear when `swim` is set, and hard ground (a cliff's edge, a steep
-- slope) when it's no worse than `hard`: a cost, from the ground at the line's own ends (nil: none).
local function Clear(inst, ax, ay, bx, by, swim, hard)
  local dx, dy = bx - ax, by - ay
  local n = floor(max(abs(dx), abs(dy)) * 3) + 1
  local px, py = ax, ay
  for k = 0, n do
    local t = k / n
    local fx, fy = ax + 0.5 + dx * t, ay + 0.5 + dy * t
    local cx, cy = floor(fx), floor(fy)
    -- (exactly on a corner: the line goes corner to corner, a diagonal step, so the next cell decides)
    if not (k > 0 and k < n and abs(fx - floor(fx + 0.5)) < 1e-6 and abs(fy - floor(fy + 0.5)) < 1e-6) then
      local s = State(inst, cx, cy)
      if s == 2 or (s == 1 and not swim) or (s > 2 and COST[s] > (hard or 0)) then return false end
      if cx ~= px or cy ~= py then -- (into the next cell: not through a wall, a trunk or a fence, nor a blocked corner)
        if Edge(inst, px, py, cx - px, cy - py) then return false end
        if cx ~= px and cy ~= py and (State(inst, cx, py) == 2 or State(inst, px, cy) == 2) then return false end
        px, py = cx, cy
      end
    end
  end
  return true
end
N.Clear = Clear

-- A spot that things standing on the ground shut in all round (a door or a gap too narrow for the data to see): the
-- little patch's cells, so the search can ignore its walls and still get out (or in); nil when the way out is open, or
-- when only the ground itself shuts it in (a ledge: nothing to gain).
local POCKET = 200
local function Pocket(inst, gx, gy)
  local d = NS.NAV.maps[inst]
  if not (d and d.edges) then return nil end
  local first = gx * 4096 + gy
  local seen, q, n, walls = { [first] = true }, { first }, 0, false
  while n < #q do
    n = n + 1
    if n > POCKET then return nil end
    local k = q[n]
    local cx, cy = floor(k / 4096), k % 4096
    for d8 = 1, 8 do
      local nx, ny = cx + DX[d8], cy + DY[d8]
      local nk = nx * 4096 + ny
      if not seen[nk] and State(inst, nx, ny) ~= 2
        and (d8 <= 4 or (State(inst, cx + DX[d8], cy) ~= 2 and State(inst, cx, cy + DY[d8]) ~= 2)) then
        if Edge(inst, cx, cy, DX[d8], DY[d8]) then
          walls = true
        else
          seen[nk] = true
          q[#q + 1] = nk
        end
      end
    end
  end
  return walls and seen or nil
end
N.Pocket = Pocket

-- Lua doubles a table when it's full, copying it all: a few milliseconds from 16,384 cells on. The search's two big ones fill up one cell
-- or so apart, so it rests before and after each.
local GROWS = {}
for n = 14, 18 do for z = -3, 3 do GROWS[2 ^ n + z] = true end end

-- The search itself: the goal's cell, the cells' parents, how many were looked at and the cost (in cells); or nil, the
-- reason, how many were looked at, and the cell it got nearest the goal with the parents (for a way as near as it gets).
-- `greed` above 1 heads for the goal harder: far fewer cells looked at, a way that may be a little longer. `via` (optional):
-- filled with the link each cell was reached by, when it was (an elevator, a bridge). `keep` (optional): cells of the way you were on; they
-- count as walked, so a new plan from a few steps off it doesn't swap to another way that's hardly shorter.
local function Search(inst, sx, sy, tx, ty, cap, greed, every, via, keep)
  if not walked[inst] then BuildWalked(inst) end
  local links = Links(inst)
  local ax, ay = N.Cell(sx, sy)
  local bx, by = N.Cell(tx, ty)
  ax, ay = NearestOpen(inst, ax, ay, 4)
  bx, by = NearestOpen(inst, bx, by, 8)
  if not ax then return nil, "you're standing somewhere the ground data calls blocked" end
  if not bx then return nil, "the destination is somewhere the ground data calls blocked" end
  local goal = bx * 4096 + by
  -- shut in at either end: that patch's walls don't count
  local loose = Pocket(inst, ax, ay)
  if not (loose and loose[goal]) then
    local pg = Pocket(inst, bx, by)
    if pg then
      if loose then for k in pairs(pg) do loose[k] = true end else loose = pg end
    end
  end
  local gs, parent, closed, been, ODD = {}, {}, {}, walked[inst] or {}, N.ODD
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
  local start = ax * 4096 + ay
  gs[start] = 0
  Push(start, Octile(ax, ay, bx, by))
  local expanded, found, made = 0, false, 0
  local best, bestH = start, Octile(ax, ay, bx, by)
  while hn > 0 do
    local k = Pop()
    if k == goal then found = true break end
    if not closed[k] then
      closed[k] = true
      expanded = expanded + 1
      local cx, cy = floor(k / 4096), k % 4096
      local h = Octile(cx, cy, bx, by)
      if h < bestH then best, bestH = k, h end
      if expanded > cap then return nil, "too far around to plan", expanded, best, parent, bestH end
      if expanded % every == 0 then yield() end
      local g = gs[k]
      local onOdd = been[k] and Ground(inst, cx, cy) == 2
      for d = 1, 8 do
        local nx, ny = cx + DX[d], cy + DY[d]
        local s = State(inst, nx, ny)
        local nk = nx * 4096 + ny
        if s ~= 2 and (d <= 4 or (State(inst, cx + DX[d], cy) ~= 2 and State(inst, cx, cy + DY[d]) ~= 2))
          and (not Edge(inst, cx, cy, DX[d], DY[d]) or (loose and (loose[k] or loose[nk]))) then
          local cost, toll = COST[s], 0
          if been[nk] then
            cost = KNOWN
            if not onOdd and Ground(inst, nx, ny) == 2 then toll = ODD end
          elseif keep and keep[nk] then
            cost = s == 0 and KNOWN or s ~= 1 and cost * 0.7 or cost
          end
          local ng = g + STEP[d] * cost + toll
          local was = gs[nk]
          if not closed[nk] and (not was or ng < was) then
            if not was then
              made = made + 1
              if GROWS[made] then yield() end
            end
            gs[nk] = ng
            parent[nk] = k
            if via and via[nk] then via[nk] = nil end
            Push(nk, ng + Octile(nx, ny, bx, by) * greed)
          end
        end
      end
      local lk = links[k] -- (an elevator, a bridge: to the other end)
      if lk then
        for e = 1, #lk do
          local ln = lk[e]
          local nk = ln[1]
          local ng = g + ln[2] * COST[0] -- (as dear as walking that far)
          if not closed[nk] and (not gs[nk] or ng < gs[nk]) then
            gs[nk] = ng
            parent[nk] = k
            if via then via[nk] = ln end
            Push(nk, ng + Octile(floor(nk / 4096), nk % 4096, bx, by) * greed)
          end
        end
      end
    end
  end
  if not found then return nil, "no walkable way found", expanded, best, parent, bestH end
  return goal, parent, expanded, gs[goal]
end

-- How far it is on foot, in yards, without drawing the way (for the route's order; runs inside a coroutine).
function N.Length(inst, sx, sy, tx, ty, cap)
  if not N.Has(inst) then return nil, "no ground data for this continent", 0 end
  local goal, why, expanded, g = Search(inst, sx, sy, tx, ty, cap or 20000, 1.4, 250)
  if not goal then return nil, why, expanded or 0 end
  -- the yards themselves (the search's own cost counts steep ground and unknown ground as longer than they are); swimming counts three times
  local parent, k, cost = why, goal, 0
  local links = Links(inst)
  while parent[k] do
    local p = parent[k]
    local dx, dy = abs(floor(k / 4096) - floor(p / 4096)), abs(k % 4096 - p % 4096)
    if dx <= 1 and dy <= 1 then
      cost = cost + (dx + dy == 2 and 1.4142 or 1) * (State(inst, floor(k / 4096), k % 4096) == 1 and 3 or 1)
    else
      local ln
      for _, l in ipairs(links[p] or {}) do if l[1] == k then ln = l break end end
      cost = cost + (ln and ln[2] or max(dx, dy))
    end
    k = p
  end
  return cost * NS.NAV.cell * 0.97, nil, expanded
end

-- Runs inside a coroutine (it yields now and then). Returns a list of points { x, y, water } from the start
-- to the goal in world coordinates, plus how many cells were looked at; or nil and the reason.
-- opts (all optional): cap and greed for the search; near = true: when there's no way all the way (a lift, a pass the
-- ground data calls too steep, or too far round), the way as near as the ground allows, then a straight guess to the
-- goal (that last point has guess = true, and the list has partial = the reason). Without `near`, that's a failure.
-- keep: the way you were on (a list this gave before): the new one stays on it unless another is clearly shorter.
function N.Find(inst, sx, sy, tx, ty, opts)
  if not N.Has(inst) then return nil, "no ground data for this continent" end
  opts = opts or {}
  local via, keep = {}, nil
  if opts.keep then
    keep = {}
    for q = 1, #opts.keep - 1 do
      local a, b = opts.keep[q], opts.keep[q + 1]
      if not b.guess then
        local m = max(1, floor(sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) / 5))
        for z = 0, m do
          local gx, gy = N.Cell(a[1] + (b[1] - a[1]) * z / m, a[2] + (b[2] - a[2]) * z / m)
          keep[gx * 4096 + gy] = true
        end
      end
    end
  end
  local goal, parent, expanded, best, bparent, bestH = Search(inst, sx, sy, tx, ty, opts.cap or N.MAX_EXPAND, opts.greed or 1.1, 120, via, keep)
  local partial
  if not goal and opts.near and not opts.back
    and (parent == "no walkable way found" or parent == "you're standing somewhere the ground data calls blocked") then
    -- shut in where it starts (a rise, a tower or a ramp the ground data calls too steep, all round): plan from the other end
    -- as near to here as the ground allows and turn it round, so only the first stretch, out of here, is a straight guess
    -- (drawn straight all the way instead, that was a line over whatever lay between: mountains)
    local o = {}
    for key, v in pairs(opts) do o[key] = v end
    o.back = true
    local back, n2 = N.Find(inst, tx, ty, sx, sy, o)
    if back and back.partial and #back >= 3 then
      local pts = { partial = back.partial, startGuess = true }
      for q = #back, 1, -1 do pts[#pts + 1] = { back[q][1], back[q][2], back[q][3] } end -- (a lift's note read backwards would be wrong: left off)
      pts[1][1], pts[1][2] = sx, sy
      pts[2].guess = true -- (the stretch that ends at the second point)
      pts[#pts][1], pts[#pts][2] = tx, ty
      return pts, (expanded or 0) + (tonumber(n2) or 0)
    end
  end
  if not goal then
    if not (opts.near and best and bparent) then return nil, parent end
    -- only worth it when it got well on the way (a third nearer, and at least 10 cells)
    local gx, gy = N.Cell(tx, ty)
    local sx0, sy0 = N.Cell(sx, sy)
    local h0 = Octile(sx0, sy0, gx, gy)
    if bestH > h0 * 0.67 or h0 - bestH < 10 or not bparent[best] then return nil, parent end
    partial, goal = parent, best
    parent = bparent
  end
  -- the cell path, start to goal
  local cells, k = {}, goal
  while k do
    cells[#cells + 1] = k
    k = parent[k]
  end
  local n = #cells
  for i = 1, floor(n / 2) do cells[i], cells[n - i + 1] = cells[n - i + 1], cells[i] end
  -- keep only the turns: from each point, go straight to the farthest point still in clear view (but not past a link: an
  -- elevator or a bridge keeps its own way, its ends and the bends in between)
  local pts, i = {}, 1
  local function Add(c)
    local gx, gy = floor(c / 4096), c % 4096
    local x, y = N.World(gx, gy)
    pts[#pts + 1] = { x, y, State(inst, gx, gy) == 1 }
  end
  Add(cells[1])
  while i < n do
    local hop = via[cells[i + 1]]
    if hop then
      local l, back = hop[3], hop[4]
      local m = #l
      if l[1] == "lift" then pts[#pts].note = back and "elevator down" or "elevator up" end
      if back then
        for q = m - 3, 5, -2 do pts[#pts + 1] = { l[q], l[q + 1], false } end
      else
        for q = 5, m - 3, 2 do pts[#pts + 1] = { l[q], l[q + 1], false } end
      end
      Add(cells[i + 1])
      i = i + 1
    else
      local ix, iy = floor(cells[i] / 4096), cells[i] % 4096
      local si = State(inst, ix, iy)
      local swim, hard = si == 1, si > 2 and COST[si] or 0
      local j = i + 1
      while j < n and not via[cells[j + 1]] do
        local c = cells[j + 1]
        local sc = State(inst, floor(c / 4096), c % 4096)
        if not Clear(inst, ix, iy, floor(c / 4096), c % 4096, swim or sc == 1, max(hard, sc > 2 and COST[sc] or 0)) then break end
        j = j + 1
        yield() -- (each look can run the length of the way: on open ground that added up to a stall)
      end
      Add(cells[j])
      i = j
    end
    if #pts % 50 == 0 then yield() end
  end
  pts[1][1], pts[1][2] = sx, sy
  if partial then
    pts[#pts + 1] = { tx, ty, false, guess = true }
    pts.partial = partial
  else
    pts[#pts][1], pts[#pts][2] = tx, ty
  end
  return pts, expanded
end
