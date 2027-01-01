-- Sunstone: "how do I get to...?" and "where's the nearest...?", answered inside the game.
-- Finds the quickest way from where you stand to a zone, town, dungeon or service: walking (zone to zone
-- through their borders), flight paths (from your faction's flight masters; you need to know the route)
-- and zeppelins, boats, airships and trams. The data is TravelData.lua (written by the desktop helper from
-- OneForAll's and Questie's data); everything here is checked before use and runs offline.

local _, NS = ...
local T = NS.Module("Travel")
NS.Travel = T

local RUN, FLY = 7, 30            -- yards per second: on foot, on a flight path
local DETOUR, RIDE = 1.3, 150     -- real paths are longer than straight lines; a boat or zeppelin ride in seconds

---------------------------------------------------------------------------
-- Data (checked: only numbers and short text are used)
---------------------------------------------------------------------------
local D
local function Num(v) return type(v) == "number" and v == v end
local function Str(v, n) return type(v) == "string" and NS.Clean(v, n or 60) or nil end

local MergeLearned
local function Load()
  if D then
    if not D.learnedIn and MergeLearned then MergeLearned(D) end
    return D
  end
  local src = _G.SunstoneTravel
  D = { flight = {}, transport = {}, cross = {}, levels = {}, dungeons = {}, npcs = {} }
  if type(src) ~= "table" then return D end
  local function Rows(list) return type(list) == "table" and list or {} end
  for _, f in ipairs(Rows(src.flight)) do
    if type(f) == "table" and Num(f[1]) and Num(f[2]) and Num(f[3]) then
      D.flight[#D.flight + 1] = { m = f[1], x = f[2], y = f[3], side = Str(f[4], 3) or "", name = Str(f[5], 40) or "Flight master" }
    end
  end
  for kind, label in pairs({ zeppelin = "zeppelin", ship = "boat", air = "airship", tram = "tram" }) do
    for _, e in ipairs(Rows(src[kind])) do
      if type(e) == "table" and Num(e[1]) and Num(e[2]) and Num(e[3]) then
        local dests = {}
        for i = 5, 8 do if Str(e[i]) then dests[#dests + 1] = Str(e[i]) end end
        D.transport[#D.transport + 1] = { m = e[1], x = e[2], y = e[3], side = Str(e[4], 3) or "", kind = kind, label = label, dests = dests }
      end
    end
  end
  for _, c in ipairs(Rows(src.cross)) do
    if type(c) == "table" and Num(c[1]) and Num(c[2]) and Num(c[3]) and Num(c[4]) then
      D.cross[#D.cross + 1] = { m = c[1], x = c[2], y = c[3], to = c[4] }
    end
  end
  for _, l in ipairs(Rows(src.levels)) do
    if type(l) == "table" and Num(l[1]) and Num(l[2]) and Num(l[3]) then D.levels[l[1]] = { l[2], l[3] } end
  end
  for _, d in ipairs(Rows(src.dungeons)) do
    if type(d) == "table" and Str(d[1]) and Num(d[2]) and Num(d[3]) and Num(d[4]) then
      D.dungeons[#D.dungeons + 1] = { name = Str(d[1]), m = d[2], x = d[3], y = d[4], lvl = Num(d[5]) and d[5] or 0 }
    end
  end
  for _, n in ipairs(Rows(src.npcs)) do
    if type(n) == "table" and Str(n[1], 30) and Num(n[3]) and Num(n[4]) and Num(n[5]) then
      D.npcs[#D.npcs + 1] = { code = Str(n[1], 30), name = Str(n[2], 40) or "?", m = n[3], x = n[4], y = n[5], side = Str(n[6], 3) or "" }
    end
  end
  -- pet trainers live in the pet data (PetData.lua: { npc, name, side, map, x, y }), so "pet trainer" finds them too
  local pets = type(_G.SunstonePets) == "table" and _G.SunstonePets.trainers
  for _, t in ipairs(Rows(pets)) do
    if type(t) == "table" and Str(t[2], 40) and Num(t[4]) and Num(t[5]) and Num(t[6]) then
      D.npcs[#D.npcs + 1] = { code = "trainer:pet", npc = Num(t[1]) and t[1] or nil, name = Str(t[2], 40), m = t[4], x = t[5], y = t[6], side = Str(t[3], 3) or "" }
    end
  end
  if MergeLearned then MergeLearned(D) end
  return D
end

T.Data = Load
function T.ZoneLevels() return Load().levels end

local function Me() return (UnitFactionGroup("player") or "Horde"):sub(1, 1) end
local function Friendly(side) return side == "" or side == "AH" or side:find(Me(), 1, true) ~= nil end
T.Friendly = Friendly

local function World(m, x, y)
  local hbd = NS.HBD()
  if not hbd then return nil end
  local ok, wx, wy, inst = pcall(hbd.GetWorldCoordinatesFromZone, hbd, x / 100, y / 100, m)
  if ok and wx then return wx, wy, inst end
end

local function MapName(m)
  local hbd = NS.HBD()
  return hbd and hbd.GetLocalizedMap and hbd:GetLocalizedMap(m) or ("map " .. tostring(m))
end
T.MapName = MapName

-- Some places have two map IDs in the client (Zephras Isle: 2521 and 2665, its zone and its own continent's map):
-- the same name, on the same continent, covering the same piece of the world. Routes count them as one zone.
local canon
local function Canon(m)
  if not canon then
    canon = {}
    local hbd = NS.HBD()
    if hbd and type(hbd.mapData) == "table" then
      local ids, first = {}, {}
      for id, d in pairs(hbd.mapData) do
        if type(id) == "number" and type(d) == "table" and type(d.name) == "string" then ids[#ids + 1] = id end
      end
      table.sort(ids)
      for _, id in ipairs(ids) do
        local d = hbd.mapData[id]
        local function N(v) return type(v) == "number" and v or 0 end
        local key = string.format("%s|%s|%.0f|%.0f|%.0f|%.0f", d.name, tostring(d.instance), N(d[1]), N(d[2]), N(d[3]), N(d[4]))
        if first[key] then canon[id] = first[key] else first[key] = id end
      end
    end
  end
  return canon[m] or m
end
T.Canon = Canon

local function Where(p) return string.format("%s %.1f, %.1f", MapName(p.m), p.x, p.y) end

local function Dist(a, b)
  if not (a.wx and b.wx) or a.inst ~= b.inst then return nil end
  return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

local function Here()
  local hbd = NS.HBD()
  if not hbd then return nil end
  local x, y, m = hbd:GetPlayerZonePosition()
  local wx, wy, inst = hbd:GetPlayerWorldPosition()
  if not (x and m and wx) then return nil end
  return { m = m, x = x * 100, y = y * 100, wx = wx, wy = wy, inst = inst, label = "you" }
end
T.Here = Here

---------------------------------------------------------------------------
-- Places: zones, towns, dungeons, services
---------------------------------------------------------------------------
local zoneIndex
local function Zones()
  if zoneIndex then return zoneIndex end
  zoneIndex = {}
  local hbd = NS.HBD()
  if hbd and type(hbd.mapData) == "table" then
    for id, d in pairs(hbd.mapData) do
      if type(id) == "number" and type(d) == "table" and type(d.name) == "string" and (d.mapType == nil or d.mapType == 3) then
        zoneIndex[d.name:lower()] = zoneIndex[d.name:lower()] or id
      end
    end
  end
  return zoneIndex
end

local function FindZone(text)
  local z = Zones()
  if z[text] then return z[text] end
  local best, bestLen
  for name, id in pairs(z) do
    if (name:find(text, 1, true) == 1 or text:find(name, 1, true)) and (not bestLen or #name < bestLen) then best, bestLen = id, #name end
  end
  return best
end

-- "Town, Zone" names from the boat / zeppelin lists: the town's dock is the place
local function FindTown(text)
  for _, t in ipairs(Load().transport) do
    for _, dest in ipairs(t.dests) do
      local town, zone = dest:lower():match("^([^,]+),%s*(.+)$")
      if town and (town == text or town:find(text, 1, true) == 1) then
        local zm = FindZone(zone)
        -- the arrival is the dock or tower of that kind inside that zone
        for _, o in ipairs(D.transport) do
          if zm and Canon(o.m) == Canon(zm) and o.kind == t.kind then return { kind = "point", m = o.m, x = o.x, y = o.y, name = dest } end
        end
        if zm then return { kind = "zone", m = zm, name = dest } end
      end
    end
  end
end

local SHORT = { rfc = "ragefire", wc = "wailing", dm = "deadmines", sfk = "shadowfang", bfd = "blackfathom", rfk = "razorfen kraul",
                rfd = "razorfen downs", sm = "scarlet", zf = "zul'farrak", brd = "blackrock depths", ulda = "uldaman", mara = "maraudon" }
local function FindDungeon(text)
  text = SHORT[text] or text
  for _, d in ipairs(Load().dungeons) do
    local n = d.name:lower()
    if n:find(text, 1, true) or (#text > 5 and text:find(n, 1, true)) then return d end
  end
end

local SERVICES = {
  bank = "bank", banker = "bank", ah = "auction", auction = "auction", ["auction house"] = "auction", auctioneer = "auction",
  inn = "inn", innkeeper = "inn", hearth = "inn", hearthstone = "inn", ["flight master"] = "flight", flight = "flight",
  ["flight path"] = "flight", fly = "flight", taxi = "flight", ["wind rider"] = "flight", gryphon = "flight",
  stable = "stable", ["stable master"] = "stable", mailbox = "mailbox", mail = "mailbox", repair = "repair", armorer = "repair",
  reagents = "reagents", reagent = "reagents", ["trade supplies"] = "trade", thread = "trade", ["general goods"] = "general",
  food = "general", water = "general", ["weapon master"] = "weapon", ["weapon trainer"] = "weapon", riding = "riding",
  ["riding trainer"] = "riding", ["spirit healer"] = "spirit",
  ["pet trainer"] = "trainer:pet", ["pet trainers"] = "trainer:pet", ["pet skills"] = "trainer:pet",
}
local SERVICE_NAMES = { bank = "banker", auction = "auctioneer", inn = "innkeeper", flight = "flight master", stable = "stable master",
                        mailbox = "mailbox", repair = "repair vendor", reagents = "reagent vendor", trade = "trade supplies vendor",
                        general = "general goods vendor", weapon = "weapon master", riding = "riding trainer", spirit = "spirit healer",
                        ["trainer:pet"] = "pet trainer" }

local PROFESSION = { tailor = "tailoring", alchemist = "alchemy", leatherworker = "leatherworking", blacksmith = "blacksmithing",
                     enchanter = "enchanting", engineer = "engineering", miner = "mining", herbalist = "herbalism", herb = "herbalism",
                     skinner = "skinning", cook = "cooking", fisher = "fishing", fisherman = "fishing" }
local function FindService(text)
  local code = SERVICES[text]
  if code then return code, SERVICE_NAMES[code] end
  local what = text:match("^(.-)%s*trainer$")
  if what then
    if what == "" or what == "class" or what == "my" or what == "my class" then
      local _, class = UnitClass("player")
      what = class:lower()
    end
    what = PROFESSION[what] or what
    if what == "first aid" or what:find("^%a+$") then return "trainer:" .. what, what .. " trainer" end
  end
end

---------------------------------------------------------------------------
-- The route: Dijkstra over walking (inside a zone), borders, flights and rides
---------------------------------------------------------------------------
local graph -- static part: nodes with positions, edges between them
local function AddNode(nodes, n)
  n.wx, n.wy, n.inst = World(n.m, n.x, n.y)
  if not n.wx then return nil end
  nodes[#nodes + 1] = n
  n.id = #nodes
  n.edges = {}
  return n
end

-- The way through a crossing you've walked (a tunnel, a winding pass), learned from your own walk (Track.lua) and kept for all
-- your characters in NS.db.via[key] = { i = instance, x1, y1, x2, y2, ... } (world yards). Nothing is sent anywhere.
local function CrossKey(c) return string.format("%d:%.2f,%.2f>%d", c.m, c.x, c.y, c.to) end
local function ZoneXY(m, wx, wy)
  local ax, ay = World(m, 0, 0)
  local bx, by = World(m, 100, 100)
  if not (ax and bx) or bx == ax or by == ay then return nil end
  return (wx - ax) / (bx - ax) * 100, (wy - ay) / (by - ay) * 100
end
-- A walk that wanders (circling about, fighting on the way) is no way through: far longer than where it ends up. A tunnel or a
-- winding pass bends, but not like that. pts = { { x, y }, ... } world yards -> true when it's a wander; and its length
local function Wander(pts)
  local len = 0
  for k = 2, #pts do len = len + math.sqrt((pts[k].x - pts[k - 1].x) ^ 2 + (pts[k].y - pts[k - 1].y) ^ 2) end
  local straight = #pts > 1 and math.sqrt((pts[#pts].x - pts[1].x) ^ 2 + (pts[#pts].y - pts[1].y) ^ 2) or 0
  return len > straight * 3 + 150, len
end
T.Wander = Wander

local function Via(n)
  local all = NS.db and type(NS.db.via) == "table" and NS.db.via
  local v = all and all[n.key]
  if type(v) ~= "table" or v.i ~= n.inst then return nil end
  local out, line = {}, { { x = n.wx, y = n.wy } }
  for k = 1, #v - 1, 2 do
    local wx, wy = v[k], v[k + 1]
    if Num(wx) and Num(wy) then
      line[#line + 1] = { x = wx, y = wy }
      local x, y = ZoneXY(n.m, wx, wy)
      if x then out[#out + 1] = { m = n.m, x = x, y = y, wx = wx, wy = wy, inst = n.inst } end
    end
  end
  local bad, len = Wander(line)
  if bad then all[n.key] = nil return nil end -- (learned before this check: forgotten, the next walk through learns it again)
  return #out > 0 and out or nil, len
end

-- Crossings learned from your own walks (see LearnNew below): { m, x, y, to, i } in NS.db.xings, both directions, account-wide
local function Learned()
  return NS.db and type(NS.db.xings) == "table" and NS.db.xings or {}
end
-- a zone, or a map inside one (not a continent or the world map)
local function IsZone(m)
  local hbd = NS.HBD()
  local d = hbd and type(hbd.mapData) == "table" and hbd.mapData[m]
  local t = type(d) == "table" and d.mapType
  return type(t) ~= "number" or t >= 3
end

local function Link(a, b, cost, how)
  a.edges[#a.edges + 1] = { to = b, cost = cost, how = how }
end

local function Build()
  if graph then return graph end
  local d = Load()
  local nodes, byMap = {}, {}
  local function Index(n) if n then local k = Canon(n.m); byMap[k] = byMap[k] or {}; table.insert(byMap[k], n) end return n end
  -- zone borders: each crossing point links to the matching point on the other side
  for _, c in ipairs(d.cross) do
    local n = Index(AddNode(nodes, { m = c.m, x = c.x, y = c.y, kind = "cross", to = c.to, key = CrossKey(c) }))
    if n then n.via, n.viaLen = Via(n) end
  end
  -- ...and the ones you've walked through that no list had (LearnNew)
  for _, c in ipairs(Learned()) do
    if type(c) == "table" and Num(c.m) and Num(c.x) and Num(c.y) and Num(c.to) and IsZone(c.m) and IsZone(c.to) then
      local n = Index(AddNode(nodes, { m = c.m, x = c.x, y = c.y, kind = "cross", to = c.to, key = CrossKey(c) }))
      if n then n.via, n.viaLen = Via(n) end
    end
  end
  for _, n in ipairs(nodes) do
    if n.kind == "cross" then
      local best, bd
      for _, o in ipairs(byMap[Canon(n.to)] or {}) do
        if o.kind == "cross" and Canon(o.to) == Canon(n.m) then
          local dd = Dist(n, o)
          if dd and (not bd or dd < bd) then best, bd = o, dd end
        end
      end
      if not best then
        -- no matching crossing listed: arrive at the same spot, seen on the other zone's map
        local hbd = NS.HBD()
        local ok, x, y = pcall(hbd.TranslateZoneCoordinates, hbd, n.x / 100, n.y / 100, n.m, n.to, true)
        if ok and x then best = Index(AddNode(nodes, { m = n.to, x = x * 100, y = y * 100, kind = "arrive" })) end
      end
      -- (the walk to the other side: a learned way through's length, else how far apart the two sides are, as in Thunder Bluff)
      if best then Link(n, best, 5 + math.max(n.via and n.viaLen or 0, bd or 0) / RUN, "cross") end
    end
  end
  -- flight masters of your faction: fly between any two on the same continent
  local fms = {}
  for _, f in ipairs(d.flight) do
    if Friendly(f.side) then fms[#fms + 1] = Index(AddNode(nodes, { m = f.m, x = f.x, y = f.y, kind = "flight", name = f.name })) end
  end
  for _, a in ipairs(fms) do
    for _, b in ipairs(fms) do
      if a ~= b then
        local dd = Dist(a, b)
        local secs, none = T.FlySecs(a, b)
        if dd and not none then Link(a, b, (secs or dd * 1.1 / FLY) + 20, "fly") end
      end
    end
  end
  -- zeppelins, boats, airships, trams: to the same kind of stop nearest the named destination
  local stops = {}
  for _, t in ipairs(d.transport) do
    if Friendly(t.side) then
      local n = Index(AddNode(nodes, { m = t.m, x = t.x, y = t.y, kind = "ride", label = t.label, ride = t.kind, dests = t.dests }))
      if n then stops[#stops + 1] = n end
    end
  end
  for _, a in ipairs(stops) do
    a.destZones = {}
    for i, dest in ipairs(a.dests) do a.destZones[i] = FindZone((dest:match(",%s*(.+)$") or dest):lower()) end
  end
  for _, a in ipairs(stops) do
    for i, dest in ipairs(a.dests) do
      local zm = a.destZones[i]
      local cx, cy, ci
      if zm then cx, cy, ci = World(zm, 50, 50) end -- (all three values: "zm and World()" would keep only one)
      local best, bd
      for _, b in ipairs(stops) do
        if b ~= a and b.ride == a.ride and cx and b.inst == ci then
          local dd = math.sqrt((b.wx - cx) ^ 2 + (b.wy - cy) ^ 2)
          if Canon(b.m) == Canon(zm) then
            dd = 0
            for _, bz in pairs(b.destZones) do if Canon(bz) == Canon(a.m) then dd = -1 end end
          end
          if not bd or dd < bd then best, bd = b, dd end
        end
      end
      if best then Link(a, best, a.ride == "tram" and 60 or RIDE, "ride:" .. dest) end
    end
  end
  graph = { nodes = nodes, byMap = byMap }
  return graph
end

T.Graph, T.Canon = Build, Canon -- (the leveling guide's own searches: Leveling.lua)

-- walking inside one zone, as a list of edges from p to every node in its zone
local function Walks(p, list)
  local out = {}
  for _, o in ipairs(list or {}) do
    if o ~= p then
      local dd = Dist(p, o)
      if dd then out[#out + 1] = { to = o, cost = dd * DETOUR / RUN, how = "walk" } end
    end
  end
  return out
end

-- Zones far above your level (Western Plaguelands at 16): walking or sailing into one counts as this much longer per
-- level over, so the way round wins where there is one. Landing at a flight master doesn't count, and the times shown
-- stay the real ones.
T.DANGER_MARGIN, T.DANGER_PER_LEVEL = 5, 60
local function Level() local l = UnitLevel and UnitLevel("player"); return type(l) == "number" and l or 0 end
local function Danger(m)
  local lv, me = Load().levels[m], Level()
  if not lv or me <= 0 then return 0 end
  local over = lv[1] - (me + T.DANGER_MARGIN)
  return over > 0 and over * T.DANGER_PER_LEVEL or 0
end
T.Danger = Danger

-- opts.walk: on foot (and boats / zeppelins) only, no flights (Sunstone can't tell which flight paths you know),
-- and the target only from inside its own zone: never a straight line over a zone's mountains.
local function Route(start, target, opts)
  local g = Build()
  local walk = opts and opts.walk
  local goal = { kind = "goal" }
  local dist, prev, done, risk = { [start] = 0 }, {}, {}, { [start] = 0 }
  local function Edges(n)
    if n == goal then return {} end
    local e = {}
    for _, x in ipairs(n.edges or {}) do if not (walk and x.how == "fly") then e[#e + 1] = x end end
    for _, x in ipairs(Walks(n, g.byMap[Canon(n.m)])) do e[#e + 1] = x end
    if target.kind == "zone" and Canon(n.m) == Canon(target.m) then e[#e + 1] = { to = goal, cost = 0, how = "arrive" } end
    if target.kind == "point" then
      local dd = Dist(n, target.node)
      if dd and (Canon(n.m) == Canon(target.node.m) or (not walk and dd < 1500)) then e[#e + 1] = { to = goal, cost = dd * DETOUR / RUN, how = "walk" } end
    end
    return e
  end
  -- the start can also walk to every node in its own zone (Walks covers it); a point target in the
  -- same zone is reachable straight away
  while true do
    local cur, cd
    for n, v in pairs(dist) do if not done[n] and (not cd or v < cd) then cur, cd = n, v end end
    if not cur or cur == goal then break end
    done[cur] = true
    for _, e in ipairs(Edges(cur)) do
      local extra = (e.how ~= "fly" and e.to.m and Canon(e.to.m) ~= Canon(cur.m)) and Danger(e.to.m) or 0
      local nd = cd + e.cost + extra
      if not dist[e.to] or nd < dist[e.to] then dist[e.to], prev[e.to], risk[e.to] = nd, { from = cur, how = e.how }, risk[cur] + extra end
    end
  end
  if not dist[goal] then return nil end
  local path, n = {}, goal
  while prev[n] do table.insert(path, 1, { node = n, from = prev[n].from, how = prev[n].how }); n = prev[n].from end
  return path, dist[goal] - risk[goal], dist[goal], dist
end

-- a zone on the way that's well above you: say so (nothing when it isn't)
local function Careful(m)
  local lv = Load().levels[m]
  if not lv or Danger(m) <= 0 then return "" end
  return string.format("  ·  careful: %s is levels %d-%d", MapName(m), lv[1], lv[2])
end

-- How to get off a ride safely, by where it goes and for which side: only what a player found out there, never a guess.
local RIDE_NOTES = {
  { dest = "Dalaran, Alterac Mountains", side = "H", text = "Dalaran's guards kill Horde: jump off the airship into the moat before it docks." },
}
function T.RideNote(dest)
  for _, n in ipairs(RIDE_NOTES) do
    if n.dest == dest and n.side:find(Me(), 1, true) then return n.text end
  end
end

-- the route as a few plain steps (rows for the window: t, d, m/x/y for Map and Go)
local function Steps(path, target)
  local rows, i = {}, 1
  while i <= #path do
    local s = path[i]
    local a, b = s.from, s.node
    if s.how == "fly" then
      rows[#rows + 1] = { t = string.format("Fly from %s to %s", a.name or "the flight master", b.name or "the flight master"),
                          d = Where(a) .. " → " .. MapName(b.m) .. "  (if you know that flight path)", m = a.m, x = a.x / 100, y = a.y / 100 }
    elseif s.how:sub(1, 5) == "ride:" then
      local how = T.RideNote(s.how:sub(6))
      local fer = NS.Ferry and NS.Ferry.Line(a) -- when it next leaves, from your own sightings (Ferry.lua)
      rows[#rows + 1] = { t = string.format("Take the %s to %s", a.label or "boat", s.how:sub(6)), d = "Leaves from " .. Where(a) .. Careful(b.m)
                            .. (how and ("\nHow: " .. how) or "") .. (fer and ("\n" .. fer) or ""), m = a.m, x = a.x / 100, y = a.y / 100 }
    elseif s.how == "cross" then
      rows[#rows + 1] = { t = "Cross into " .. MapName(b.m), d = "Border at " .. Where(a) .. Careful(b.m), m = a.m, x = a.x / 100, y = a.y / 100 }
    elseif s.how == "walk" and b.kind == "goal" then
      if target.kind == "point" then
        rows[#rows + 1] = { t = "Then on to " .. target.name, d = Where(target.node), m = target.node.m, x = target.node.x / 100, y = target.node.y / 100 }
      end
    end
    i = i + 1
  end
  if target.kind == "zone" then
    local lv = Load().levels[target.m]
    rows[#rows + 1] = { t = "You're in " .. MapName(target.m), d = lv and string.format("Levels %d-%d", lv[1], lv[2]) or nil }
  end
  return rows
end

-- For the quest route's arrow: the first place to head for on the way to a spot in another zone, the next zone
-- crossing (or boat / zeppelin) along the walking route, so the arrow and trail don't cut over mountains.
-- nil when the spot is in your own zone, or no way there is known (then the arrow points straight at it).
local hopCache = {}
-- distance from p to the piece a-b, and how far along it (0-1) the nearest spot is
local function SegDist(p, a, b)
  if not (p.wx and a.wx and b.wx) then return nil end
  local dx, dy = b.wx - a.wx, b.wy - a.wy
  local len2 = dx * dx + dy * dy
  local t = len2 > 0 and ((p.wx - a.wx) * dx + (p.wy - a.wy) * dy) / len2 or 0
  t = math.max(0, math.min(1, t))
  return math.sqrt((p.wx - a.wx - t * dx) ^ 2 + (p.wy - a.wy - t * dy) ^ 2), t
end
-- A zone line can lie well past a crossing's near side (the Dun Algaz tunnel: you're still in the Wetlands halfway through).
-- How far along you are: 0 = not in it yet (head for the near side); k = head for point k of the way through (its learned
-- points, then the far side). With no learned way: past it once at the near side or closer to the far side than it is.
local function Step(here, hop)
  if not (hop and hop.far and here and here.wx) or here.inst ~= hop.inst then return 0 end
  local dn = Dist(here, hop)
  local via = hop.via
  if not via then
    local df, span = Dist(here, hop.far), Dist(hop, hop.far)
    return ((dn and dn < 30) or (df and span and df < span)) and 1 or 0
  end
  local line = { hop }
  for _, v in ipairs(via) do line[#line + 1] = v end
  line[#line + 1] = hop.far
  local best, bk, bt
  for k = 1, #line - 1 do
    local d, t = SegDist(here, line[k], line[k + 1])
    if d and (not best or d < best) then best, bk, bt = d, k, t end
  end
  -- off the way through, or still before its start: the near side first (unless you're right at it)
  if not best or best > 120 or (bk == 1 and bt <= 0) then return (dn and dn < 30) and 1 or 0 end
  -- head for the end of the piece you're on; right at it, the one after
  local nd = Dist(here, line[bk + 1])
  if nd and nd < 25 and bk < #line - 1 then bk = bk + 1 end
  return bk
end
T.Step = Step
-- the hop to aim at from here: along the way through once you're in it
local function Through(here, hop)
  local s = hop and Step(here, hop) or 0
  if s == 0 then return hop end
  local p = (hop.via and hop.via[s]) or hop.far
  return { m = p.m, x = p.x, y = p.y, label = hop.label, through = hop, step = s }
end
function T.NextHop(here, p)
  if not here or not p or not p.m then return nil end
  if here.wx and p.wx then
    local fp = T.FlightOnTheWay(here, p)
    if fp then return fp.first end
  end
  if Canon(here.m) == Canon(p.m) then return nil end
  -- where you stand matters too (a zone can have several crossings): roughly, in tenths of the map
  local key = string.format("%d:%d,%d>%d:%.0f,%.0f@%d", here.m, math.floor((here.x or 0) / 10), math.floor((here.y or 0) / 10),
                            p.m, p.x, p.y, Level()) -- (and your level: zones well above it are avoided)
  if hopCache[key] ~= nil then return Through(here, hopCache[key] or nil) end
  local node = { m = p.m, x = p.x, y = p.y }
  node.wx, node.wy, node.inst = World(p.m, p.x, p.y)
  local hop = false
  if node.wx then
    local path, _, full = Route(here, { kind = "point", node = node, name = "" }, { walk = true })
    for _, s in ipairs(path or {}) do
      if s.how == "cross" then
        local a, b = s.from, s.node
        hop = { m = a.m, x = a.x, y = a.y, wx = a.wx, wy = a.wy, inst = a.inst, label = "Cross into " .. MapName(b.m), via = a.via,
                far = { m = b.m, x = b.x, y = b.y, wx = b.wx, wy = b.wy, inst = b.inst } }
        break
      elseif s.how:sub(1, 5) == "ride:" then
        hop = { m = s.from.m, x = s.from.x, y = s.from.y, wx = s.from.wx, wy = s.from.wy, inst = s.from.inst,
                label = "Take the " .. (s.from.label or "boat") .. " to " .. s.how:sub(6) }
        break
      end
    end
    -- how long the way is from there on (see Reaim)
    local dd = hop and Dist(here, hop)
    if dd and full then hop.rest = math.max(0, full - dd * DETOUR / RUN) end
  end
  hopCache[key] = hop
  return Through(here, hop or nil)
end

-- Is the crossing the arrow aims at still the one to take? It was picked where you stood then; further on in the same zone (you
-- jumped off an airship, or came round the long way) another can be nearer, and the map's line already goes there. raw: what
-- NextHop gave; at: where that was (moved up to here once it's looked at again, so this costs nothing while you stand still).
T.REAIM_MOVED, T.REAIM_GAIN, T.REAIM_FLIGHT = 120, 20, 400 -- yards walked before it's looked at again; seconds saved to change it
function T.MovedOn(here, at) -- how far you've come since, once that's far enough to look again
  if not (here and here.wx and at and at.wx) then return nil end
  local far = here.inst == at.inst and math.sqrt((here.wx - at.wx) ^ 2 + (here.wy - at.wy) ^ 2) or math.huge
  return far >= T.REAIM_MOVED and far or nil
end
function T.Reaim(here, raw, p, at)
  local far = p and p.m and T.MovedOn(here, at)
  if not far then return false end
  local base = raw and (raw.through or raw) or nil
  if base and base.far and Step(here, base) > 0 then return false end -- (on your way through it)
  local ok, new = pcall(T.NextHop, here, p)
  local nb = ok and new and (new.through or new) or nil
  local flight = (base and base.fly) or (nb and nb.fly)
  if flight and far < T.REAIM_FLIGHT then return false end
  at.wx, at.wy, at.inst = here.wx, here.wy, here.inst
  if not nb then return false end
  if not base then return true end
  if nb.m == base.m and math.abs(nb.x - base.x) < 0.05 and math.abs(nb.y - base.y) < 0.05 then return false end
  local a, b = Dist(here, base), Dist(here, nb)
  if flight or not (a and b and base.rest and nb.rest) then return true end
  return a * DETOUR / RUN + base.rest > b * DETOUR / RUN + nb.rest + T.REAIM_GAIN
end

-- What a spot on the map is the way out of: "ride", the land its dock stands on (a boat, zeppelin or airship stop), or "cross",
-- the zone on the other side (a zone crossing); nil for any other spot. x, y: 0-100.
function T.Exit(m, x, y)
  for _, n in ipairs(Build().nodes) do
    if Canon(n.m) == Canon(m) and math.abs(n.x - x) < 0.02 and math.abs(n.y - y) < 0.02 then
      if n.kind == "ride" and n.ride ~= "tram" then return "ride", n.inst end
      if n.kind == "cross" then return "cross", n.to end
    end
  end
end

-- A spot on another continent: the boat, zeppelin or airship stop where the way there leaves this one (whether or not
-- you've been there: docks are always on the map). { m, x, y (0-100), wx, wy, inst, label }, or nil.
local dockCache = {}
function T.Dock(here, p)
  if not (here and here.m and here.wx and p and p.m) then return nil end
  local key = string.format("%d:%d,%d>%d:%.0f,%.0f@%d", here.m, math.floor((here.x or 0) / 10), math.floor((here.y or 0) / 10), p.m, p.x, p.y, Level())
  if dockCache[key] ~= nil then return dockCache[key] or nil end
  local node = { m = p.m, x = p.x, y = p.y }
  node.wx, node.wy, node.inst = World(p.m, p.x, p.y)
  local dock = false
  if node.wx then
    local path, _, all, at = Route(here, { kind = "point", node = node, name = "" }, { walk = true })
    for _, s in ipairs(path or {}) do
      -- (the ride that leaves this land: a tram between two cities doesn't count)
      if s.how:sub(1, 5) == "ride:" and s.from.inst == here.inst and s.node.inst ~= here.inst then
        local a = s.from
        dock = { m = a.m, x = a.x, y = a.y, wx = a.wx, wy = a.wy, inst = a.inst, label = "Take the " .. (a.label or "boat") .. " to " .. s.how:sub(6),
                 how = T.RideNote(s.how:sub(6)), rest = at[a] and math.max(0, all - at[a]) or nil } -- (rest: seconds from the dock on)
        break
      end
    end
  end
  dockCache[key] = dock
  return dock or nil
end

-- For the route line on the world map: every crossing point (both sides of each border, or each boat stop) on the
-- walking route from a to b, so a leg into another zone bends through the passes. {} within one zone.
local wayCache = {}
-- The whole way to a spot, zone by zone, as words ("Hillsbrad Foothills > Arathi Highlands (careful: levels 30-40) > ..."), boats and
-- zeppelins included; nil within one zone or with no way known. (The arrow and the trail aim at the next crossing only.)
function T.WayText(here, p)
  if not (here and here.m and here.wx and p and p.m) or Canon(here.m) == Canon(p.m) then return nil end
  local key = string.format("%d:%d,%d>%d:%.0f,%.0f@%d", here.m, math.floor((here.x or 0) / 10), math.floor((here.y or 0) / 10), p.m, p.x, p.y, Level())
  if wayCache[key] ~= nil then return wayCache[key] or nil end
  local node = { m = p.m, x = p.x, y = p.y }
  node.wx, node.wy, node.inst = World(p.m, p.x, p.y)
  local bits = {}
  if node.wx then
    local path = Route(here, { kind = "point", node = node, name = "" }, { walk = true })
    for _, st in ipairs(path or {}) do
      local text
      if st.how == "cross" then
        local lv = Load().levels[st.node.m]
        text = MapName(st.node.m) .. ((lv and Danger(st.node.m) > 0) and string.format(" (careful: levels %d-%d)", lv[1], lv[2]) or "")
      elseif st.how:sub(1, 5) == "ride:" then
        text = "the " .. (st.from.label or "boat") .. " to " .. st.how:sub(6)
      end
      if text and text ~= bits[#bits] then bits[#bits + 1] = text end
    end
  end
  local out = #bits > 0 and table.concat(bits, " > ") or false
  wayCache[key] = out
  return out or nil
end

local hopsCache = {}
function T.Hops(a, b)
  if not a or not b or not a.m or not b.m then return {} end
  if a.wx and b.wx then
    local fp = T.FlightOnTheWay(a, b)
    if fp then return fp.points end
  end
  if Canon(a.m) == Canon(b.m) then return {} end
  local key = string.format("%d:%.0f,%.0f>%d:%.0f,%.0f@%d", a.m, a.x, a.y, b.m, b.x, b.y, Level())
  if hopsCache[key] then return hopsCache[key] end
  local start = { m = a.m, x = a.x, y = a.y }
  start.wx, start.wy, start.inst = World(a.m, a.x, a.y)
  local node = { m = b.m, x = b.x, y = b.y }
  node.wx, node.wy, node.inst = World(b.m, b.x, b.y)
  local out = {}
  if start.wx and node.wx then
    local path = Route(start, { kind = "point", node = node, name = "" }, { walk = true })
    for _, s in ipairs(path or {}) do
      if s.how == "cross" or s.how:sub(1, 5) == "ride:" then
        local via = s.how == "cross" and s.from.via or nil
        local step = (#out == 0 and s.how == "cross") and Step(start, { wx = s.from.wx, wy = s.from.wy, inst = s.from.inst, far = s.node, via = via }) or 0
        if step == 0 then out[#out + 1] = { m = s.from.m, x = s.from.x, y = s.from.y } end
        for k = math.max(step, 1), via and #via or 0 do out[#out + 1] = { m = via[k].m, x = via[k].x, y = via[k].y } end
        out[#out + 1] = { m = s.node.m, x = s.node.x, y = s.node.y, ride = s.how ~= "cross" or nil }
      end
    end
  end
  hopsCache[key] = out
  return out
end

-- Learning the way through a crossing: called (Track.lua) when you walk from one zone into another, with the spots you walked
-- ({ x, y } world yards, oldest first, the last one in the new zone). From the last time you stood at a listed crossing's near
-- side, the walk without its dead ends, if it bends (a tunnel, a winding pass), becomes that crossing's way through.
local function Off(p, a, b) return (SegDist({ wx = p.x, wy = p.y }, { wx = a.x, wy = a.y }, { wx = b.x, wy = b.y })) or 0 end
local function Simplify(pts, i, j, out, tol)
  local far, fk = 0, nil
  for k = i + 1, j - 1 do
    local d = Off(pts[k], pts[i], pts[j])
    if d > far then far, fk = d, k end
  end
  if fk and far > tol then
    Simplify(pts, i, fk, out, tol)
    Simplify(pts, fk, j, out, tol)
  else
    out[#out + 1] = pts[j]
  end
end
-- A border you walk over with no known crossing near it (Mulgore up to Skywatcher Plateau -> Stonetalon, say): saved as a
-- crossing in both directions. Its near side is about APPROACH yards back along your walk (in the old zone); the way through is
-- that walk up to the border; the far side is where you came into the new zone. Boats, zeppelins and wandering don't count.
local APPROACH = 110 -- yards back from the border where the near side starts
local KNOWN = 150    -- yards: a listed or learned crossing this close to the border is the same crossing
local function Round2(v) return math.floor(v * 100 + 0.5) / 100 end
local function LearnNew(fromM, toM, inst, pts)
  local n = #pts
  local A, B = pts[n - 1], pts[n]
  if not (A.m == fromM and B.m == toM) then return false, "the walk doesn't match the zones" end
  local function Dd(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
  local d = Build()
  -- already known at this border, in either direction: nothing new
  for _, a in ipairs(d.byMap[Canon(fromM)] or {}) do
    if a.kind == "cross" and Canon(a.to) == Canon(toM) and a.inst == inst and a.wx and Dd(a.wx, a.wy, A.x, A.y) < KNOWN then return false, "already known here" end
  end
  for _, a in ipairs(d.byMap[Canon(toM)] or {}) do
    if a.kind == "cross" and Canon(a.to) == Canon(fromM) and a.inst == inst and a.wx and Dd(a.wx, a.wy, B.x, B.y) < KNOWN then return false, "already known here" end
  end
  -- a boat or zeppelin dock at either end: that was a ride, not a walk
  for _, t in ipairs(Load().transport) do
    local tx, ty, ti = World(t.m, t.x, t.y)
    if tx and ti == inst and (Dd(tx, ty, A.x, A.y) < 120 or Dd(tx, ty, B.x, B.y) < 120) then return false, "a boat or zeppelin dock" end
  end
  -- the near side: the walk back from the border, about APPROACH yards, staying in the old zone
  local s, len = n - 1, 0
  while s > 1 and pts[s - 1].m == fromM do
    local step = Dd(pts[s - 1].x, pts[s - 1].y, pts[s].x, pts[s].y)
    if len + step > APPROACH then break end
    len, s = len + step, s - 1
  end
  local S = pts[s]
  local walk = {}
  for k = s, n - 1 do walk[#walk + 1] = pts[k] end
  -- the walk without its dead ends (you came back out of a corner)
  local clean, i = {}, 1
  while i <= #walk do
    local j = i
    for k = #walk, i + 1, -1 do if Dd(walk[i].x, walk[i].y, walk[k].x, walk[k].y) < 30 then j = k break end end
    clean[#clean + 1] = walk[j]
    i = j + 1
  end
  local wlen = 0
  for k = 2, #clean do wlen = wlen + Dd(clean[k - 1].x, clean[k - 1].y, clean[k].x, clean[k].y) end
  if wlen > 3000 or Wander(clean) then return false, "wandered on the way" end
  local fx, fy = ZoneXY(fromM, S.x, S.y)
  local bx, by = ZoneXY(toM, B.x, B.y)
  if not (fx and bx) then return false, "no map position" end
  local fwd = { m = fromM, x = Round2(fx), y = Round2(fy), to = toM, i = inst }
  local rev = { m = toM, x = Round2(bx), y = Round2(by), to = fromM, i = inst }
  NS.db.xings = Learned()
  NS.db.xings[#NS.db.xings + 1] = fwd
  NS.db.xings[#NS.db.xings + 1] = rev
  -- the way through, forward only (the far side's own walk belongs to the far zone's map)
  NS.db.via = type(NS.db.via) == "table" and NS.db.via or {}
  local kept = {}
  Simplify(clean, 1, #clean, kept, 20)
  if #kept >= 1 then -- (the near side itself is the node, so the way starts after it)
    local v = { i = inst }
    for _, p in ipairs(kept) do v[#v + 1] = math.floor(p.x + 0.5); v[#v + 1] = math.floor(p.y + 0.5) end
    NS.db.via[CrossKey(fwd)] = v
  end
  graph, hopCache, dockCache, hopsCache, wayCache = nil, {}, {}, {}, {}
  if NS.Arrow then NS.Arrow.hopAt = nil end
  if NS.Route then NS.Route.arrowZone = nil end
  return true, "learned a new crossing"
end

-- everything worked out from the crossings, worked out again next time it's needed
function T.Forget()
  graph, hopCache, dockCache, hopsCache, wayCache = nil, {}, {}, {}, {}
  if NS.Arrow then NS.Arrow.hopAt = nil end
  if NS.Route then NS.Route.arrowZone = nil end
end

function T.LearnCrossing(fromM, toM, inst, pts)
  if not (fromM and toM and inst and type(pts) == "table" and #pts >= 3) then return false, "too short a walk" end
  if Canon(fromM) == Canon(toM) then return false, "same zone" end
  if not (IsZone(fromM) and IsZone(toM)) then return false, "not a zone" end
  local function D(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
  local best, bi
  for _, n in ipairs(Build().byMap[Canon(fromM)] or {}) do
    if n.kind == "cross" and Canon(n.to) == Canon(toM) and n.inst == inst and n.key then
      for i = #pts - 1, 1, -1 do
        if D(pts[i], { x = n.wx, y = n.wy }) < 40 then
          if not bi or i > bi then best, bi = n, i end
          break
        end
      end
    end
  end
  if not best then return LearnNew(fromM, toM, inst, pts) end
  -- the walk from there, without the loops (a dead end you came back out of)
  local walk, i = {}, bi
  while i <= #pts do
    local j = i
    for k = #pts, i + 1, -1 do if D(pts[i], pts[k]) < 30 then j = k break end end
    walk[#walk + 1] = pts[j]
    i = j + 1
  end
  if #walk < 2 then return false, "too short a walk" end
  local len = 0
  for k = 2, #walk do len = len + D(walk[k - 1], walk[k]) end
  if len > 3000 then return false, "too long a walk" end
  if Wander(walk) then return false, "wandered on the way" end -- (wandered about on the way: nothing to learn from it)
  -- a straight walk needs nothing learned
  local bend = 0
  for k = 2, #walk - 1 do bend = math.max(bend, Off(walk[k], walk[1], walk[#walk])) end
  NS.db.via = type(NS.db.via) == "table" and NS.db.via or {}
  if bend < 40 then
    if NS.db.via[best.key] == nil then return false, "known crossing, straight through" end
    NS.db.via[best.key] = nil
  else
    local kept = {}
    Simplify(walk, 1, #walk, kept, 20)
    local v = { i = inst }
    for _, p in ipairs(kept) do v[#v + 1] = math.floor(p.x + 0.5); v[#v + 1] = math.floor(p.y + 0.5) end
    NS.db.via[best.key] = v
  end
  -- everything that went the straight way: worked out again
  graph, hopCache, dockCache, hopsCache, wayCache = nil, {}, {}, {}, {}
  if NS.Arrow then NS.Arrow.hopAt = nil end
  if NS.Route then NS.Route.arrowZone = nil end
  return true, "learned the way through"
end

function T.Directions(target)
  local here = Here()
  if not here then return { { t = "Can't see where you are right now", d = "Try again outside (no position inside dungeons)." } } end
  if target.kind == "point" then
    target.node = { m = target.m, x = target.x, y = target.y }
    target.node.wx, target.node.wy, target.node.inst = World(target.m, target.x, target.y)
    local dd = Dist(here, target.node)
    if dd and dd < 400 then
      return { { t = target.name .. " is right around here", d = string.format("%s, about %d yards away", Where(target.node), dd),
                 m = target.m, x = target.x / 100, y = target.y / 100 } }
    end
  elseif Canon(here.m) == Canon(target.m) then
    local lv = Load().levels[target.m]
    return { { t = "You're already in " .. MapName(target.m), d = lv and string.format("Levels %d-%d", lv[1], lv[2]) or nil } }
  end
  if target.kind == "zone" and not (Build().byMap[Canon(target.m)]) then
    local name = target.name or MapName(target.m)
    target = { kind = "point", m = target.m, x = 50, y = 50, name = name }
    target.node = { m = target.m, x = 50, y = 50 }
    target.node.wx, target.node.wy, target.node.inst = World(target.m, 50, 50)
  end
  -- On foot first (zone crossings, boats, zeppelins): a flight only as an extra line when it saves real time,
  -- since Sunstone can't tell which flight paths you know. Only a flight that's the sole way there leads.
  local name = target.name or MapName(target.m)
  local function Min(s) return math.max(1, math.floor(s / 60 + 0.5)) end
  local path, secs = Route(here, target, { walk = true })
  local fpath, fsecs = Route(here, target)
  if not path and not fpath then
    return { { t = "No route found to " .. name,
               d = "It may need a boat or flight Sunstone doesn't know yet, or it's on the other faction's side." } }
  end
  if not path then
    local rows = Steps(fpath, target)
    table.insert(rows, 1, { h = string.format("To %s: about %d min (needs a flight)", name, Min(fsecs)) })
    return rows
  end
  local rows = Steps(path, target)
  table.insert(rows, 1, { h = string.format("To %s on foot: about %d min", name, Min(secs)) })
  if fpath and fsecs and secs - fsecs >= 180 and fsecs <= secs * 0.67 then
    for _, s in ipairs(fpath) do
      if s.how == "fly" then
        local a, b = s.from, s.node
        table.insert(rows, 2, { t = string.format("Faster if you know the flight path: about %d min", Min(fsecs)),
                                d = string.format("Fly from %s (%s) to %s, %s", a.name or "the flight master", Where(a),
                                                  b.name or "the flight master", MapName(b.m)),
                                m = a.m, x = a.x / 100, y = a.y / 100 })
        break
      end
    end
  end
  -- your Hearthstone, when it's ready and its inn is much nearer the target than you are: a suggestion only, never used
  local hs = T.HearthFor(target, secs)
  if hs then
    table.insert(rows, 2, { t = "Use your Hearthstone first", d = string.format(
      "It's set to %s: from its inn, about %d min on foot to %s, instead of about %d min from here.\nSunstone only suggests it; it never uses it.",
      hs.bind, Min(hs.secs), name, Min(secs)), m = hs.inn.m, x = hs.inn.x / 100, y = hs.inn.y / 100 })
  end
  return rows
end

-- The Hearthstone (item 6948): ready (off cooldown), in your bags, and bound to a town whose inn Sunstone knows. Returns the
-- inn's spot and the walk from it to the target (secs), when that saves five minutes or more on foot; nil otherwise. Nothing that
-- Sunstone can't check is assumed: no bind town, no cooldown reading, or no inn for that town means no suggestion.
local HEARTH = 6948
function T.HearthFor(target, walkSecs)
  if not (GetBindLocation and GetItemCount and GetItemCooldown and target and target.node and walkSecs) then return nil end
  local okB, bind = pcall(GetBindLocation)
  if not okB or type(bind) ~= "string" or bind == "" then return nil end
  local okC, count = pcall(GetItemCount, HEARTH)
  if not okC or type(count) ~= "number" or count < 1 then return nil end
  local okS, start, dur = pcall(GetItemCooldown, HEARTH)
  if not okS or type(start) ~= "number" or type(dur) ~= "number" then return nil end
  local now = GetTime and GetTime() or 0
  if start > 0 and dur > 0 and start + dur - now > 0 then return nil end
  local want = bind:lower()
  local inn
  for _, n in ipairs(Load().npcs) do
    if n.code == "inn" and Friendly(n.side) then
      local zone = MapName(n.m):lower()
      if zone == want or zone:find(want, 1, true) == 1 then inn = n break end
    end
  end
  if not inn then return nil end
  local p = { m = inn.m, x = inn.x, y = inn.y, inst = nil }
  p.wx, p.wy, p.inst = World(inn.m, inn.x, inn.y)
  if not p.wx then return nil end
  local path, secs = Route(p, target, { walk = true })
  if not (path and secs and walkSecs - secs >= 300) then return nil end
  return { inn = inn, bind = bind, secs = secs }
end

function T.All(code) -- every one your side can use (the leveling guide's trainers)
  local out = {}
  for _, n in ipairs(Load().npcs) do
    if n.code == code and Friendly(n.side) then
      local wx, wy, inst = World(n.m, n.x, n.y)
      if wx then out[#out + 1] = { m = n.m, x = n.x / 100, y = n.y / 100, wx = wx, wy = wy, inst = inst, name = n.name } end
    end
  end
  return out
end
function T.Nearest(code, label)
  local here = Here()
  local list = {}
  for _, n in ipairs(Load().npcs) do
    if n.code == code and Friendly(n.side) then
      local p = { m = n.m, x = n.x, y = n.y }
      p.wx, p.wy, p.inst = World(n.m, n.x, n.y)
      local dd = here and Dist(here, p)
      list[#list + 1] = { n = n, d = dd or math.huge }
    end
  end
  if #list == 0 then return { { t = "No " .. label .. " known for your faction" } } end
  table.sort(list, function(a, b) return a.d < b.d end)
  local rows = { { h = "Nearest " .. label .. (#list > 1 and "s" or "") } }
  for i = 1, math.min(4, #list) do
    local e = list[i]
    rows[#rows + 1] = { t = e.n.name .. ", " .. MapName(e.n.m),
                        d = string.format("%.1f, %.1f", e.n.x, e.n.y) .. (e.d < math.huge and string.format("  ·  %d yd", e.d) or "  ·  another continent"),
                        m = e.n.m, x = e.n.x / 100, y = e.n.y / 100 }
  end
  -- far away: add the way there
  if list[1].d > 1500 then
    local dir = T.Directions({ kind = "point", m = list[1].n.m, x = list[1].n.x, y = list[1].n.y, name = list[1].n.name })
    for _, r in ipairs(dir) do rows[#rows + 1] = r end
  end
  return rows
end

-- The nearest spots with this code for your faction, each with its walking time from here (the Nearby page): the three nearest
-- by line, the quickest on foot wins. secs is nil when no walk is known (another continent, a boat only). Kept a minute per spot.
local nearCache = {}
function T.NearestWalk(code, spots) -- spots: { { name, m, x, y } } of your own instead of the listed ones (NS.Shops)
  local here = Here()
  if not here then return nil end
  local key = code .. "|" .. Canon(here.m) .. "|" .. math.floor(here.x / 4) .. "|" .. math.floor(here.y / 4)
  local now = GetTime and GetTime() or 0
  local c = nearCache[key]
  if c and now - c.t < 60 then return c.r end
  local cand = {}
  for _, n in ipairs(spots or Load().npcs) do
    if spots or n.code == code and Friendly(n.side) then
      local p = { m = n.m, x = n.x, y = n.y, name = n.name }
      p.wx, p.wy, p.inst = World(n.m, n.x, n.y)
      if p.wx then cand[#cand + 1] = { n = n, p = p, d = Dist(here, p) or math.huge } end
    end
  end
  table.sort(cand, function(a, b) return a.d < b.d end)
  local best
  for i = 1, math.min(3, #cand) do
    local e = cand[i]
    if e.d < math.huge then
      local path, secs = Route(here, { kind = "point", m = e.p.m, x = e.p.x, y = e.p.y, name = e.n.name, node = e.p }, { walk = true })
      if path and secs and (not best or secs < best.secs) then best = { n = e.n, secs = secs } end
    end
  end
  if not best and cand[1] then best = { n = cand[1].n } end
  nearCache[key] = { t = now, r = best }
  return best
end

-- Services the lists don't have (Forever's new towns, like Valanaar's stable): when you open a stable, bank or auction house
-- window, the one you're talking to is kept with where you stand, and from then on it's found like a listed one (Nearby, the
-- route). Only the NPC's id (from its creature GUID, so never a player), its name from Sunstone's data, the service and the spot;
-- nothing is sent anywhere.
local LEARN = { PET_STABLE_SHOW = "stable", BANKFRAME_OPENED = "bank", AUCTION_HOUSE_SHOW = "auction" }
local function Learned()
  if not NS.db then return nil end
  if type(NS.db.learnedSpots) ~= "table" then NS.db.learnedSpots = {} end
  return NS.db.learnedSpots
end
MergeLearned = function(d)
  local L = Learned()
  if not L or d.learnedIn then return end
  d.learnedIn = true
  for _, s in ipairs(L) do
    if type(s) == "table" and Str(s.code, 30) and Num(s.m) and Num(s.x) and Num(s.y) then
      d.npcs[#d.npcs + 1] = { code = s.code, npc = Num(s.npc) and s.npc or nil, name = Str(s.name, 40) or "?", m = s.m, x = s.x, y = s.y, side = Str(s.side, 3) or "", learned = true }
    end
  end
end
local function Plain(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
function T.LearnSpot(code)
  local d, L, here = Load(), Learned(), Here()
  if not (L and here and code) then return nil end
  local g = NS.GUID("npc")
  if type(g) ~= "string" then return nil end
  local kind, _, _, _, _, id = strsplit("-", g)
  id = kind == "Creature" and tonumber(id)
  if not id then return nil end
  local E = NS.Engine
  local name = E and E.NpcName and E.NpcName(id)
  if type(name) ~= "string" or name:find("^NPC %d") then name = nil end
  for _, n in ipairs(d.npcs) do
    if n.code == code and (n.npc == id or (name and n.name == name)) then return nil end   -- listed already, or learned before
  end
  for _, n in ipairs(L) do
    if type(n) == "table" and n.code == code and n.npc == id then return nil end
  end
  if #L >= 200 then return nil end
  local f = UnitFactionGroup and UnitFactionGroup("npc")
  local side = Plain(f) and (f == "Alliance" and "A" or f == "Horde" and "H") or "AH"
  local s = { code = code, npc = id, name = name or "the one you used", m = here.m, x = math.floor(here.x * 10 + 0.5) / 10, y = math.floor(here.y * 10 + 0.5) / 10, side = side, at = time and time() or nil }
  L[#L + 1] = s
  d.npcs[#d.npcs + 1] = { code = s.code, npc = id, name = s.name, m = s.m, x = s.x, y = s.y, side = s.side, learned = true }
  for k in pairs(nearCache) do nearCache[k] = nil end
  return s
end
for event, code in pairs(LEARN) do
  NS.On(event, function() NS.Safe("learnSpot", T.LearnSpot, code) end)
end

---------------------------------------------------------------------------
-- The search box: works out what you asked for
---------------------------------------------------------------------------
function T.Search(text)
  local q = (text or ""):lower():gsub("[%?%!%.]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  for _, p in ipairs({ "^how do i get to ", "^how do you get to ", "^how to get to ", "^how can i get to ", "^directions to ",
                       "^where is the nearest ", "^where's the nearest ", "^wheres the nearest ", "^where is a ", "^where is ",
                       "^where's ", "^wheres ", "^nearest ", "^closest ", "^find ", "^take me to ", "^go to ", "^the ", "^a " }) do
    q = q:gsub(p, "")
  end
  if q == "" then return { { t = "Type a place or a service", d = "e.g. Thousand Needles, Ratchet, Wailing Caverns, bank, innkeeper, flight master, warlock trainer" } } end
  local code, label = FindService(q)
  local also = NS.Places and NS.Places.Elsewhere(q) or {}
  local sure = NS.Places and NS.Places.best or 99 -- how well the rest of Sunstone answers it (0: called just that)
  local function With(rows) -- what else goes by that name
    for _, r in ipairs(also) do rows[#rows + 1] = r end
    return rows
  end
  if code then return With(T.Nearest(code, label)) end
  local ware = NS.Shops and NS.Shops.Match(q) -- arrows, bullets, throwing weapons: who sells them, nearest first
  if ware then return With(NS.Shops.Rows(ware)) end
  local found = NS.Places and NS.Places.Find(q) or {}
  local best = found[1]
  local function Other(rows, from)
    local n = 0
    for k = from, #found do
      local f = found[k]
      if f.x and f.kind ~= "dungeon" then
        if n == 0 then rows[#rows + 1] = { h = "Places like that" } end
        n = n + 1
        local row = NS.Places.PlaceRow(f.name .. ", " .. MapName(f.m), f.m, f.x, f.y, string.format("%.1f, %.1f", f.x, f.y), "spl" .. k)
        rows[#rows + 1] = row
      end
    end
    return rows
  end
  local function Way(f)
    if f.kind == "zone" then
      local rows = T.Directions({ kind = "zone", m = f.m, name = f.name })
      local here = T.Here and T.Here()
      if not (here and Canon(here.m) == Canon(f.m)) then table.insert(rows, 1, NS.Places.PlaceRow(f.name, f.m, 50, 50, "Zone", "splz")) end
      return rows
    end
    local rows = T.Directions({ kind = "point", m = f.m, x = f.x, y = f.y, name = f.name })
    table.insert(rows, 1, NS.Places.PlaceRow(f.name, f.m, f.x, f.y, string.format("%s %.1f, %.1f", MapName(f.m), f.x, f.y), "splp"))
    return rows
  end
  if best and best.kind ~= "dungeon" and best.score <= 1 and best.score <= sure and not SHORT[q] then return With(Other(Way(best), 2)) end
  local dg = FindDungeon(q)
  if dg then
    local rows = T.Directions({ kind = "point", m = dg.m, x = dg.x, y = dg.y, name = dg.name .. " (entrance)" })
    if dg.lvl > 0 then table.insert(rows, 2, { t = dg.name .. ": recommended from about level " .. dg.lvl }) end
    return With(rows)
  end
  if best and best.score < 10 and best.kind ~= "dungeon" then
    if sure < best.score then -- something is called just that: it first, the place after
      local rows = also
      for _, r in ipairs(Other(Way(best), 2)) do rows[#rows + 1] = r end
      return rows
    end
    return With(Other(Way(best), 2))
  end
  local town = FindTown(q)
  if town then return With(T.Directions(town)) end
  local zm = FindZone(q)
  if zm then return With(T.Directions({ kind = "zone", m = zm, name = MapName(zm) })) end
  if #also > 0 and sure < 10 then return also end
  if best then -- a letter or two off
    local rows = Way(best)
    table.insert(rows, 1, { t = "Closest name: " .. best.name, d = "Nothing is spelled \"" .. NS.Clean(text, 40) .. "\".", still = true })
    return With(Other(rows, 2))
  end
  if #also > 0 then return also end
  return { { t = "Nothing found for \"" .. NS.Clean(text, 40) .. "\"",
             d = "Try a place (Gadgetzan), a zone, a dungeon, a faction, a quest, an item, a recipe, or a service (bank, inn, flight master, mailbox, warlock trainer)." } }
end

---------------------------------------------------------------------------
-- The flight paths you know: learned from the flight map whenever you open one (the world map's own "undiscovered"
-- flag isn't reliable on Forever), and from MapUtils' list for this character if that addon kept one.
-- cdb.flights["map:x:y" of the flight master] = the flight point's name
---------------------------------------------------------------------------
local function FlightKey(f) return string.format("%d:%.1f:%.1f", f.m, f.x, f.y) end
local function Flights()
  NS.cdb.flights = type(NS.cdb.flights) == "table" and NS.cdb.flights or {}
  return NS.cdb.flights
end
function T.Known() return Flights() end
T.version = 0
local function NearestMaster(wx, wy, inst, within)
  local best, bd
  for _, f in ipairs(Load().flight) do
    if Friendly(f.side) then
      local fx, fy, fi = World(f.m, f.x, f.y)
      if fx and fi == inst then
        local d = math.sqrt((fx - wx) ^ 2 + (fy - wy) ^ 2)
        if d <= within and (not bd or d < bd) then best, bd = f, d end
      end
    end
  end
  return best
end
local function Learn(f, name)
  local k = f and FlightKey(f)
  if not k or Flights()[k] then return false end
  Flights()[k] = NS.Clean(name or "", 60)
  T.version = T.version + 1
  return true
end

function T.LearnFlights() -- the flight map is open
  local hbd = NS.HBD()
  if not (hbd and NumTaxiNodes and TaxiNodeName and TaxiNodeGetType) then return end
  local kinds, new = {}, false
  for i = 1, NumTaxiNodes() do
    local name, kind = TaxiNodeName(i), TaxiNodeGetType(i)
    if type(name) == "string" and name ~= "" then kinds[name] = kind end
    if kind == "CURRENT" then
      local wx, wy, inst = hbd:GetPlayerWorldPosition()
      if wx then new = Learn(NearestMaster(wx, wy, inst, 120), name) or new end
    end
  end
  local m, seen = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"), {}
  while m and m ~= 0 and not seen[m] do
    seen[m] = true
    local ok, nodes = pcall(function() return C_TaxiMap.GetAllTaxiNodes(m) end)
    for _, n in ipairs(ok and type(nodes) == "table" and nodes or {}) do
      local kind = kinds[n.name]
      if (kind == "REACHABLE" or kind == "CURRENT") and n.position then
        local x, y = n.position.x, n.position.y
        if n.position.GetXY then x, y = n.position:GetXY() end
        local ok2, wx, wy, inst = pcall(hbd.GetWorldCoordinatesFromZone, hbd, x, y, m)
        if ok2 and wx then new = Learn(NearestMaster(wx, wy, inst, 300), n.name) or new end
      end
    end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    m = info and info.parentMapID
  end
  -- which of your flight points this map reaches: the game only flies along paths you've learned, so two of yours can be
  -- cut off from each other (Kargath and Tarren Mill, until you know Undercity)
  local at, r, rs = nil, {}, {}
  for name, kind in pairs(kinds) do
    local c = NS.Clean(name, 60)
    if kind == "CURRENT" then at = c end
    if (kind == "CURRENT" or kind == "REACHABLE") and c ~= "" and not rs[c] then rs[c] = true r[#r + 1] = c end
  end
  if at then
    local u, us = {}, {}
    for _, name in pairs(Flights()) do if type(name) == "string" and name ~= "" and not rs[name] and not us[name] then us[name] = true u[#u + 1] = name end end
    table.sort(r) table.sort(u)
    NS.cdb.reach = type(NS.cdb.reach) == "table" and NS.cdb.reach or {}
    local old = NS.cdb.reach[at]
    local was = type(old) == "table" and type(old.r) == "table" and type(old.u) == "table" and (table.concat(old.r, "|") .. "/" .. table.concat(old.u, "|"))
    if was ~= table.concat(r, "|") .. "/" .. table.concat(u, "|") then
      NS.cdb.reach[at] = { r = r, u = u }
      T.version = T.version + 1
      new = true
    end
  end
  if new and NS.Route and NS.cdb.route and NS.cdb.route.enabled then
    NS.Debounce("route flights", 0.5, function() NS.Route.Compute(true) end)
  end
end

---------------------------------------------------------------------------
-- How long a flight takes: the game's own routes, which the birds fly at 30 yards a second (25 of the user's flights, timed, all came out
-- within about a second). The user, 31 December 2026: "when choosing a flight path, it should show the time it takes to use it".
---------------------------------------------------------------------------
-- TAXI (written by tools/addon_data/taxi.py from the game's tables): the points, { name, side, continent, world position }, and the
-- seconds from each to the ones next to it
local TAXI_POINTS = {
  [2]={"Stormwind, Elwynn","A",0,479,-8833},[4]={"Sentinel Hill, Westfall","A",0,1037,-10629},[5]={"Lakeshire, Redridge","A",0,-2231,-9429},
  [6]={"Ironforge, Dun Morogh","A",0,-1155,-4822},[7]={"Menethil Harbor, Wetlands","A",0,-783,-3792},[8]={"Thelsamar, Loch Modan","A",0,-2930,-5422},
  [10]={"The Sepulcher, Silverpine Forest","H",0,1537,479},[11]={"Undercity, Tirisfal","H",0,268,1569},
  [12]={"Darkshire, Duskwood","A",0,-1262,-10515},[13]={"Tarren Mill, Hillsbrad","H",0,-860,0},[14]={"Southshore, Hillsbrad","A",0,-515,-711},
  [16]={"Refuge Pointe, Arathi","A",0,-2515,-1241},[17]={"Hammerfall, Arathi","H",0,-3497,-916},[18]={"Booty Bay, Stranglethorn","H",0,510,-14444},
  [19]={"Booty Bay, Stranglethorn","A",0,464,-14473},[20]={"Grom'gol, Stranglethorn","H",0,146,-12414},[21]={"Kargath, Badlands","H",0,-2180,-6634},
  [22]={"Thunder Bluff, Mulgore","H",1,30,-1197},[23]={"Orgrimmar, Durotar","H",1,-4316,1678},[25]={"Crossroads, The Barrens","H",1,-2596,-442},
  [26]={"Auberdine, Darkshore","A",1,558,6341},[27]={"Rut'theran Village, Teldrassil","A",1,841,8644},[28]={"Astranaar, Ashenvale","A",1,-289,2827},
  [29]={"Sun Rock Retreat, Stonetalon Mountains","H",1,1040,967},[30]={"Freewind Post, Thousand Needles","H",1,-2414,-5408},
  [31]={"Thalanaar, Feralas","A",1,-776,-4492},[32]={"Theramore, Dustwallow Marsh","A",1,-4517,-3825},
  [33]={"Stonetalon Peak, Stonetalon Mountains","A",1,1462,2681},[37]={"Nijel's Point, Desolace","A",1,1326,139},
  [38]={"Shadowprey Village, Desolace","H",1,3264,-1768},[39]={"Gadgetzan, Tanaris","A",1,-3735,-7224},[40]={"Gadgetzan, Tanaris","H",1,-3780,-7049},
  [41]={"Feathermoon, Feralas","A",1,3339,-4374},[42]={"Camp Mojache, Feralas","H",1,199,-4420},[43]={"Aerie Peak, The Hinterlands","A",0,-2003,284},
  [44]={"Valormok, Azshara","H",1,-4390,3662},[45]={"Nethergarde Keep, Blasted Lands","A",0,-3436,-11112},
  [48]={"Bloodvenom Post, Felwood","H",1,-337,5068},[49]={"Moonglade","A",1,-2487,7458},[52]={"Everlook, Winterspring","A",1,-4742,6799},
  [53]={"Everlook, Winterspring","H",1,-4611,6813},[55]={"Brackenwall Village, Dustwallow Marsh","H",1,-2842,-3147},
  [56]={"Stonard, Swamp of Sorrows","H",0,-3279,-10457},[58]={"Zoram'gar Outpost, Ashenvale","H",1,997,3375},
  [61]={"Splintertree Post, Ashenvale","H",1,-2525,2302},[64]={"Talrendis Point, Azshara","A",1,-3881,2722},
  [65]={"Talonbranch Glade, Felwood","A",1,-1950,6206},[66]={"Chillwind Camp, Western Plaguelands","A",0,-1430,931},
  [67]={"Light's Hope Chapel, Eastern Plaguelands","A",0,-5341,2271},[68]={"Light's Hope Chapel, Eastern Plaguelands","H",0,-5287,2327},
  [69]={"Moonglade","H",1,-2123,7470},[70]={"Flame Crest, Burning Steppes","H",0,-2188,-7504},
  [71]={"Morgan's Vigil, Burning Steppes","A",0,-2738,-8365},[72]={"Cenarion Hold, Silithus","H",1,837,-6811},
  [73]={"Cenarion Hold, Silithus","A",1,772,-6762},[74]={"Thorium Point, Searing Gorge","A",0,-1168,-6553},
  [75]={"Thorium Point, Searing Gorge","H",0,-1100,-6555},[76]={"Revantusk Village, The Hinterlands","H",0,-4720,-635},
  [77]={"Camp Taurajo, The Barrens","H",1,-1883,-2381},[79]={"Marshal's Refuge, Un'Goro Crater","AH",1,-1143,-6114},
  [80]={"Ratchet, The Barrens","AH",1,-3773,-895},[559]={"Summit of Eternity, Mount Hyjal","AH",1,-3307,5283},
  [3203]={"Rog'mar, Riverglades","H",0,-4783,-7924},[3242]={"Tainted Foothills, Mount Hyjal","AH",1,-2836,4394},
  [3276]={"Farholde Keep, Riverglades","A",0,-4830,-9104},
}
local TAXI_LEGS = {
  [2]={[4]=78,[5]=113,[6]=259,[12]=116,[19]=244,[45]=176,[71]=157},[4]={[2]=81,[5]=130,[12]=97,[19]=185},
  [5]={[2]=112,[4]=133,[12]=60,[71]=61,[3276]=132},[6]={[2]=210,[7]=129,[8]=101,[14]=265,[16]=253,[43]=298,[66]=294,[67]=348,[74]=86},
  [7]={[6]=89,[8]=163,[14]=107,[16]=113},[8]={[6]=109,[7]=152,[16]=163,[3276]=184},[10]={[11]=111,[13]=96},
  [11]={[10]=106,[13]=141,[17]=300,[21]=495,[68]=262,[76]=284},[12]={[2]=88,[4]=93,[5]=60,[19]=171,[45]=97},
  [13]={[10]=100,[11]=139,[17]=118,[76]=195},[14]={[6]=206,[7]=110,[16]=74,[43]=71,[66]=81},[16]={[6]=270,[7]=126,[8]=170,[14]=87,[43]=72},
  [17]={[11]=259,[13]=116,[21]=259,[76]=90,[3203]=326},[18]={[20]=102,[21]=406,[56]=266},[19]={[2]=219,[4]=181,[12]=175},
  [20]={[18]=81,[21]=327,[56]=205},[21]={[11]=497,[17]=263,[18]=416,[20]=313,[56]=281,[70]=86,[75]=56,[3203]=127},
  [22]={[23]=207,[25]=158,[29]=181,[30]=204,[38]=158,[40]=290,[42]=252,[44]=269,[55]=238,[77]=87},
  [23]={[22]=225,[25]=110,[40]=417,[44]=99,[48]=252,[53]=319,[55]=228,[61]=89},
  [25]={[22]=182,[23]=142,[29]=150,[30]=184,[40]=303,[42]=252,[44]=168,[48]=253,[55]=163,[58]=230,[61]=162,[77]=90,[80]=52},
  [26]={[27]=84,[28]=176,[32]=674,[33]=181,[37]=291,[41]=472,[49]=151,[64]=299,[65]=189},[27]={[26]=85},[28]={[26]=148,[33]=153,[64]=148},
  [29]={[22]=174,[25]=149,[38]=143},[30]={[22]=225,[25]=194,[40]=93,[42]=123,[77]=137},[31]={[32]=159,[39]=171,[41]=178},
  [32]={[26]=621,[31]=163,[37]=334,[39]=156,[64]=235,[80]=115},[33]={[26]=177,[28]=154,[37]=127},[37]={[26]=282,[32]=307,[33]=119,[41]=232},
  [38]={[22]=178,[29]=199,[42]=196},[39]={[31]=177,[32]=154,[73]=197,[79]=104},
  [40]={[22]=304,[23]=350,[25]=300,[30]=87,[42]=199,[55]=222,[72]=233,[79]=107},[41]={[26]=467,[31]=155,[37]=227,[73]=159},
  [42]={[22]=259,[25]=264,[30]=107,[38]=201,[40]=201,[72]=130},[43]={[6]=255,[14]=68,[16]=76,[66]=53,[67]=164},
  [44]={[22]=257,[23]=121,[25]=172,[48]=232,[53]=130,[61]=93},[45]={[2]=189,[12]=92,[71]=208},[48]={[23]=258,[25]=241,[44]=241,[53]=190,[69]=165},
  [49]={[26]=142,[52]=130,[65]=61},[52]={[49]=121,[64]=176,[65]=122,[3242]=135},[53]={[23]=304,[44]=136,[48]=195,[69]=134,[3242]=136},
  [55]={[22]=224,[23]=217,[25]=162,[40]=222},[56]={[18]=260,[20]=188,[21]=285,[70]=197,[3203]=170},[58]={[25]=228,[61]=167},
  [61]={[23]=96,[25]=160,[44]=96,[58]=166},[64]={[26]=301,[28]=153,[32]=241,[52]=178,[65]=283,[80]=135},[65]={[26]=187,[49]=67,[52]=120,[64]=282},
  [66]={[6]=259,[14]=85,[43]=65,[67]=146},[67]={[6]=367,[43]=162,[66]=149},[68]={[11]=261,[76]=141},[69]={[48]=157,[53]=142},
  [70]={[21]=100,[56]=213,[75]=72,[3203]=137},[71]={[2]=151,[5]=63,[45]=210,[74]=103,[3276]=131},[72]={[40]=241,[42]=130,[79]=97},
  [73]={[39]=188,[41]=175,[79]=91},[74]={[6]=93,[71]=96},[75]={[21]=70,[70]=77},[76]={[11]=285,[13]=159,[17]=93,[68]=139},
  [77]={[22]=114,[25]=79,[30]=125},[79]={[39]=103,[40]=113,[72]=100,[73]=94},[80]={[25]=68,[32]=105,[64]=132},[559]={[3242]=62},
  [3203]={[17]=328,[21]=120,[56]=154,[70]=133},[3242]={[52]=125,[53]=132,[559]=62},[3276]={[5]=131,[8]=173,[71]=123},
}
-- /TAXI
local legs, ways = nil, {}
local function Legs() -- your side's points only
  if not legs then
    legs = {}
    for a, t in pairs(TAXI_LEGS) do
      if Friendly(TAXI_POINTS[a][2]) then
        legs[a] = {}
        for b, secs in pairs(t) do if Friendly(TAXI_POINTS[b][2]) then legs[a][b] = secs end end
      end
    end
  end
  return legs
end
-- the seconds from a point to every other by the shortest way (the one the game takes); known = { [point] = true }: only by way of those
local function From(a, known)
  local L, secs, done = Legs(), { [a] = 0 }, {}
  while true do
    local i, d
    for k, v in pairs(secs) do if not done[k] and (not d or v < d) then i, d = k, v end end
    if not i then return secs end
    done[i] = true
    for b, t in pairs(L[i] or {}) do
      if (not known or known[b]) and (not secs[b] or d + t < secs[b]) then secs[b] = d + t end
    end
  end
end
-- which of the game's points a flight master stands at: the nearest of your side's
function T.FlightPoint(f)
  local wx, wy, inst = f.wx, f.wy, f.inst
  if not wx then wx, wy, inst = World(f.m, f.x, f.y) end
  if not wx then return nil end
  local best, bd
  for id, p in pairs(TAXI_POINTS) do
    if p[3] == inst and Friendly(p[2]) then
      local d = (p[4] - wx) ^ 2 + (p[5] - wy) ^ 2
      if d < 200 ^ 2 and (not bd or d < bd) then best, bd = id, d end
    end
  end
  return best
end
function T.PointName(id) return TAXI_POINTS[id] and TAXI_POINTS[id][1] end
-- seconds in the air between two flight masters with every point known; nil, true = the game has no way to fly it; nil = not in its tables
local pointOf = {}
function T.FlySecs(x, y)
  local a, b = pointOf[x], pointOf[y]
  if a == nil then a = T.FlightPoint(x) or false pointOf[x] = a end
  if b == nil then b = T.FlightPoint(y) or false pointOf[y] = b end
  if not (a and b) then return nil end
  ways[a] = ways[a] or From(a)
  return ways[a][b], ways[a][b] == nil
end

-- The open flight map: the point's number in the game's tables, by its name (or by the game's own list, in other languages)
local function PointAt(i, list)
  local name = TaxiNodeName(i)
  for id, p in pairs(TAXI_POINTS) do if p[1] == name and Friendly(p[2]) then return id end end
  for _, n in ipairs(list) do if n.slotIndex == i and TAXI_POINTS[n.nodeID] then return n.nodeID end end
end
local function MapList()
  local m, seen = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"), {}
  while m and m ~= 0 and not seen[m] do
    seen[m] = true
    local ok, nodes = pcall(function() return C_TaxiMap.GetAllTaxiNodes(m) end)
    if ok and type(nodes) == "table" and #nodes > 0 then return nodes end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    m = info and info.parentMapID
  end
  return {}
end
-- Point i on the open flight map -> seconds in the air from here, and the flight's own name (every stop it passes); nil when it can't be
-- flown to or isn't known. The game says which stops it goes by; a flight you've timed yourself wins over the tables (a patch can change them).
function T.MapFlight(i)
  if not (TaxiNodeGetType and TaxiNodeName and TaxiNodeGetType(i) == "REACHABLE") then return nil end
  local list, L, secs, names = MapList(), Legs(), 0, {}
  local hops = GetNumRoutes and TaxiGetNodeSlot and tonumber(GetNumRoutes(i)) or 0
  for k = 1, hops do
    local s, d = TaxiGetNodeSlot(i, k, true), TaxiGetNodeSlot(i, k, false)
    local a, b = s and PointAt(s, list), d and PointAt(d, list)
    secs = secs and a and b and L[a] and L[a][b] and secs + L[a][b] or nil
    if k == 1 then names[1] = s and TaxiNodeName(s) or "?" end
    names[#names + 1] = d and TaxiNodeName(d) or "?"
  end
  if hops == 0 or not secs then -- no stops told: the shortest way by the points this map reaches
    local here, known = nil, {}
    for k = 1, NumTaxiNodes() do
      local kind = TaxiNodeGetType(k)
      local id = (kind == "CURRENT" or kind == "REACHABLE") and PointAt(k, list)
      if id then known[id] = true end
      if kind == "CURRENT" then here = id names[1] = names[1] or TaxiNodeName(k) end
    end
    local to = PointAt(i, list)
    secs = here and to and From(here, known)[to] or nil
    if hops == 0 then names[2] = TaxiNodeName(i) end
  end
  local key = table.concat(names, " > ")
  local own = type(NS.db.flown) == "table" and NS.db.flown[key]
  if type(own) == "number" and own > 5 and (not secs or math.abs(own - secs) > math.max(5, secs * 0.05)) then secs = own end
  return secs, key
end
-- Your own flights are timed, from leaving the ground to standing on it again
local air
local function Watch(f)
  if air ~= f then return end
  local up, now = UnitOnTaxi and UnitOnTaxi("player"), GetTime()
  if up and not f.at then f.at = now end
  if f.at and not up then
    air = nil
    local secs = now - f.at
    if secs > 5 and secs < 3600 then
      NS.db.flown = type(NS.db.flown) == "table" and NS.db.flown or {}
      NS.db.flown[f.key] = math.floor(secs + 0.5)
    end
    return
  end
  if not f.at and now - f.asked > 10 then air = nil return end -- (it didn't take off: no money, or too far away)
  C_Timer.After(0.25, function() Watch(f) end)
end
function T.Took(i)
  local _, key = T.MapFlight(i)
  air = key and { key = key, asked = GetTime() } or nil
  if air then Watch(air) end
end

local function SeedFlights()
  local list = type(_G.MAUTTAB) == "table" and type(_G.MAUTTAB.flightKnowledge) == "table" and UnitGUID
    and _G.MAUTTAB.flightKnowledge[UnitGUID("player") or ""]
  local hbd = NS.HBD()
  if not (type(list) == "table" and hbd and C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return end
  local done = {}
  for _, f in ipairs(Load().flight) do
    if not done[f.m] then
      done[f.m] = true
      local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, f.m)
      for _, n in ipairs(ok and type(nodes) == "table" and nodes or {}) do
        if n.nodeID and list[n.nodeID] and n.position then
          local x, y = n.position.x, n.position.y
          if n.position.GetXY then x, y = n.position:GetXY() end
          local ok2, wx, wy, inst = pcall(hbd.GetWorldCoordinatesFromZone, hbd, x, y, f.m)
          if ok2 and wx then Learn(NearestMaster(wx, wy, inst, 200), n.name) end
        end
      end
    end
  end
end

-- The nearest flight master of your side whose flight path you haven't learned, within a short walk; only once at least
-- one flight map has been read (before that, nothing is known about which you have)
function T.NewFlight()
  if next(Flights()) == nil then return nil end
  local here = Here()
  if not here then return nil end
  local best, bd
  for _, f in ipairs(Load().flight) do
    if Friendly(f.side) and not Flights()[FlightKey(f)] then
      local wx, wy, inst = World(f.m, f.x, f.y)
      if wx and inst == here.inst then
        local d = math.sqrt((wx - here.wx) ^ 2 + (wy - here.wy) ^ 2)
        if d < 1500 and (not bd or d < bd) then best, bd = { name = f.name, p = { m = f.m, x = f.x / 100, y = f.y / 100, wx = wx, wy = wy, inst = inst } }, d end
      end
    end
  end
  return best
end

-- "Crossroads" from "Crossroads, The Barrens"
local function FlightName(f)
  local n = Flights()[FlightKey(f)]
  n = type(n) == "string" and n:match("^([^,]+)") or nil
  return (n and n ~= "") and n or MapName(f.m)
end

---------------------------------------------------------------------------
-- Travel time between two spots (the quest route's order is worked out with it): straight across a zone until the
-- walk has been measured around the terrain (T.Measure), through the zone crossings into another zone, or by the
-- flight paths you know when that's quicker.
---------------------------------------------------------------------------
local IN_ZONE, IN_CITY, ROUGH = 1.06, 1.3, 1.4   -- how much longer than a straight line, until it's measured (hopeful, so a
local OVER_BORDER = 1.15                         -- good way is tried and measured rather than never looked at)
local AIR, FLY_STOP = 1.5, 25                    -- flights bend too; seconds to talk, take off and land
local CITIES = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
local hubs, hubsFor = {}, nil  -- [instance] = { list, byMap, W, F, N }
local where = {}               -- [location key] = its walking times to every hub
local measured, count = {}, 0  -- [spot][spot] = how many times longer than the straight line (false = no way found)

local function Key(p) return math.floor(p.wx / 4 + 10000) * 100000 + math.floor(p.wy / 4 + 10000) end
local function Nothing() end

local function Reset()
  hubs, where, hopCache, hopsCache, wayCache = {}, {}, {}, {}, {}
  hubsFor = (graph and tostring(graph) or "") .. T.version
end

-- Can the game fly you between two of your flight points? Yes, unless a flight map you opened showed them apart (one
-- reachable, the other known but not) and no later map joined them (learning a point in between links both sides).
-- A second true = a map you opened showed it, so it isn't only a guess.
local function Linker()
  local R = type(NS.cdb.reach) == "table" and NS.cdb.reach or nil
  if not R or next(R) == nil then return function() return true end end
  local up, sets = {}, {}
  local function Find(a) while up[a] ~= a do a = up[a] end return a end
  for _, e in pairs(R) do
    if type(e) == "table" and type(e.r) == "table" then
      local rs, us, first = {}, {}, nil
      for _, n in ipairs(e.r) do
        rs[n] = true
        up[n] = up[n] or n
        if first then local x, y = Find(first), Find(n) if x ~= y then up[y] = x end else first = n end
      end
      for _, n in ipairs(type(e.u) == "table" and e.u or {}) do us[n] = true end
      sets[#sets + 1] = { r = rs, u = us }
    end
  end
  return function(x, y)
    local a, b = Flights()[FlightKey(x)], Flights()[FlightKey(y)]
    if not (a and b) or a == b then return true end
    if up[a] and up[b] and Find(a) == Find(b) then return true, true end
    for _, e in ipairs(sets) do
      if (e.r[a] and e.u[b]) or (e.r[b] and e.u[a]) then return false end
    end
    return true
  end
end
T.Linker = Linker

-- Everything walkable or flyable between zones on one continent: crossings, and your flight masters.
T.NEW_LINK = 4500 -- yards: how near one of yours a flight master you haven't used has to be to count as a way out
local function Hubs(inst, yield)
  Build()
  if hubsFor ~= tostring(graph) .. T.version then Reset() end
  if hubs[inst] then return hubs[inst] end
  if not yield then return nil end -- only worked out in the background
  local h = { list = {}, byMap = {}, flights = 0 }
  local at, new = {}, {}
  -- One you haven't learned yet can be flown FROM all the same: you learn it standing there. (Without it a quest hub like Zoram'gar was a
  -- dead end, and the route left Ashenvale before finishing it: the user, 25 December 2026.) Never flown to, and only near one you know.
  local mine = {}
  for _, n in ipairs(graph.nodes) do if n.kind == "flight" and n.inst == inst and Flights()[FlightKey(n)] ~= nil then mine[#mine + 1] = n end end
  for _, n in ipairs(graph.nodes) do
    if n.kind == "flight" and n.inst == inst and Flights()[FlightKey(n)] == nil and T.Danger(n.m) == 0 then
      for _, o in ipairs(mine) do if (Dist(n, o) or math.huge) < T.NEW_LINK then new[n] = true break end end
    end
  end
  for _, n in ipairs(graph.nodes) do
    local known = n.kind == "flight" and Flights()[FlightKey(n)] ~= nil
    if n.inst == inst and (n.kind == "cross" or n.kind == "arrive" or known or new[n]) then
      h.list[#h.list + 1] = n
      at[n] = #h.list
      h.byMap[Canon(n.m)] = h.byMap[Canon(n.m)] or {}
      table.insert(h.byMap[Canon(n.m)], #h.list)
      if known or new[n] then h.flights = h.flights + 1 end
    end
  end
  local N = #h.list
  local W = {}
  for a = 1, N do
    local row, n = {}, h.list[a]
    for b = 1, N do
      local o = h.list[b]
      row[b] = a == b and 0 or (Canon(n.m) == Canon(o.m) and Dist(n, o) * (CITIES[n.m] and IN_CITY or 1.2) / RUN) or math.huge
    end
    for _, e in ipairs(n.edges or {}) do
      if e.how == "cross" and at[e.to] then row[at[e.to]] = math.min(row[at[e.to]], 5 + (Dist(n, e.to) or 0) / RUN) end
    end
    W[a] = row
    yield()
  end
  local function Shortest(X, nxt)
    for k = 1, N do
      local rk = X[k]
      for i = 1, N do
        local ri = X[i]
        local ik = ri[k]
        if ik < math.huge and i ~= k then
          for j = 1, N do
            local v = ik + rk[j]
            if v < ri[j] - 0.01 then
              ri[j] = v
              if nxt then nxt[i][j] = nxt[i][k] end
            end
          end
        end
      end
      yield()
    end
  end
  Shortest(W)
  h.W = W
  if h.flights >= 2 then
    local F, nxt = {}, {}
    local Linked = Linker()
    local point, known, air = {}, {}, {}
    for a = 1, N do
      local n = h.list[a]
      point[a] = n.kind == "flight" and T.FlightPoint(n) or nil
      if point[a] and not new[n] then known[point[a]] = true end
    end
    for a = 1, N do if point[a] then air[a] = From(point[a], known) end end
    yield()
    for a = 1, N do
      F[a], nxt[a] = {}, {}
      for b = 1, N do
        F[a][b], nxt[a][b] = W[a][b], b
        local x, y = h.list[a], h.list[b]
        if a ~= b and x.kind == "flight" and y.kind == "flight" and not new[y] then
          local can, seen = Linked(x, y)
          local secs = air[a] and point[b] and air[a][point[b]]
          -- (the game's tables have no way to fly it by the points you know: only a flight map that showed it counts)
          if can and (secs or seen or not (point[a] and point[b])) then
            local v = (secs or Dist(x, y) * AIR / FLY) + FLY_STOP
            if v < F[a][b] then F[a][b] = v end
          end
        end
      end
    end
    h.direct = {}
    for a = 1, N do h.direct[a] = {} for b = 1, N do h.direct[a][b] = F[a][b] < W[a][b] - 0.01 end end
    Shortest(F, nxt)
    h.F, h.N = F, nxt
  end
  hubs[inst] = h
  return h
end

-- A spot's walking (and flying) time to every hub, kept for the session
local function Place(p, h)
  local key = Key(p)
  local w = where[key]
  if w then return w end
  w = { near = {}, W = {}, F = h.F and {} or nil }
  for _, i in ipairs(h.byMap[Canon(p.m)] or {}) do
    w.near[i] = math.sqrt((h.list[i].wx - p.wx) ^ 2 + (h.list[i].wy - p.wy) ^ 2) * (CITIES[p.m] and IN_CITY or 1.2) / RUN
  end
  for j = 1, #h.list do
    local bw, bf
    for i, t in pairs(w.near) do
      local v = t + h.W[i][j]
      if not bw or v < bw then bw = v end
      if h.F then
        v = t + h.F[i][j]
        if not bf or v < bf then bf = v end
      end
    end
    w.W[j] = bw or math.huge
    if w.F then w.F[j] = bf or math.huge end
  end
  where[key] = w
  return w
end

local function Measurable(a, b, line)
  local inst = b.inst or a.inst
  return line * RUN <= T.LEG_MAX and inst and NS.Nav and NS.Nav.Has and NS.Nav.Has(inst) and not CITIES[a.m or 0] and not CITIES[b.m or 0]
end
-- spots close together share a measurement: 40-yard squares for longer walks, 8-yard ones for short ones
local function Square(p, size) return (math.floor(p.wx / size) + 20000) * 100000 + math.floor(p.wy / size) + 20000 end
local function Squares(a, b, line)
  local size = line * RUN > 250 and 40 or 8
  return Square(a, size) * 2 + (size == 8 and 1 or 0), Square(b, size) * 2 + (size == 8 and 1 or 0)
end
local function Measured(a, b, line)
  local ka, kb = Squares(a, b, line)
  local m = measured[ka]
  return m and m[kb]
end
local function StraightSecs(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) / RUN end

-- -> seconds; when flying is the quicker way also true, and the seconds on foot
function T.Seconds(a, b)
  local line = StraightSecs(a, b)
  if line < 1 then return line end
  local m = Measured(a, b, line)
  local walk = m and line * m or nil
  local same = a.m ~= nil and b.m ~= nil and Canon(a.m) == Canon(b.m)
  if not walk and (same or not a.m or not b.m) then walk = line * (a.m and CITIES[a.m] and IN_CITY or a.m and IN_ZONE or ROUGH) end
  local h = hubs[a.inst or 0] or hubs[b.inst or 0]
  if not h or not a.m or not b.m then return walk or line * ROUGH end
  local pa = Place(a, h)
  local pb = Place(b, h)
  local viaW, viaF = math.huge, math.huge
  if not walk and not m and m ~= false and Measurable(a, b, line) then walk = line * OVER_BORDER end
  if not walk then
    for j, t in pairs(pb.near) do viaW = math.min(viaW, pa.W[j] + t) end
    walk = viaW < math.huge and math.max(viaW, line) or line * ROUGH
  end
  if pa.F and line > 120 then
    for j, t in pairs(pb.near) do viaF = math.min(viaF, pa.F[j] + t) end
    if viaF < walk - 45 then return viaF, true, walk end
  end
  return walk
end

-- Get ready for a set of spots (a little each frame): the crossings of this continent, and each spot's way to them
function T.Prepare(from, nodes, yield)
  local h = Hubs(from.inst, yield)
  if not h then return end
  local n = 0
  for _ in pairs(where) do n = n + 1 end
  if n > 1500 then where = {} end
  for _, nd in ipairs(nodes) do
    for _, c in ipairs(nd.cands) do
      c.inst = c.inst or from.inst
      Place(c, h)
      yield()
    end
  end
end

-- Measures one walk around the terrain (inside a background job). True when that's new.
T.LEG_MAX = 2600 -- yards: longer walks go by their zone crossings
T.effort = 0
function T.Measure(a, b)
  local Nv = NS.Nav
  local inst = b.inst or a.inst
  local line = StraightSecs(a, b) * RUN
  if line < 60 or not Measurable(a, b, line / RUN) then return false end
  local ka, kb = Squares(a, b, line / RUN)
  if measured[ka] and measured[ka][kb] ~= nil then return false end
  if count > 4000 then measured, count = {}, 0 end
  local len, why, cells = Nv.Length(inst, a.wx, a.wy, b.wx, b.wy, 1500 + math.floor(line * 6))
  T.effort = T.effort + (cells or 0)
  local ratio = len and math.max(1, len / line) or (type(why) == "string" and why:find("too far", 1, true) and 1.7) or false
  measured[ka] = measured[ka] or {}
  measured[kb] = measured[kb] or {}
  measured[ka][kb], measured[kb][ka] = ratio, ratio
  count = count + 1
  return true
end

-- The flight on the way from a to b, when flying is quicker: the place to go first, and the bends for the map line
function T.FlightOnTheWay(a, b)
  if not (a and b and a.wx and b.wx and a.m and b.m) then return nil end
  local h = hubs[a.inst or 0] or hubs[b.inst or 0]
  if not (h and h.F) then return nil end
  local _, fly = T.Seconds(a, b)
  if not fly then return nil end
  local pa, pb = Place(a, h), Place(b, h)
  local bi, bj, bd
  for i, t in pairs(pa.near) do
    for j, u in pairs(pb.near) do
      local v = t + h.F[i][j] + u
      if not bd or v < bd then bi, bj, bd = i, j, v end
    end
  end
  if not bi then return nil end
  local first, points, guard = nil, {}, 0
  local i = bi
  points[1] = { m = h.list[i].m, x = h.list[i].x, y = h.list[i].y }
  while i ~= bj and guard < 60 do
    guard = guard + 1
    local j = h.N[i][bj]
    if not j or j == i then break end
    local x, y = h.list[i], h.list[j]
    points[#points + 1] = { m = y.m, x = y.x, y = y.y, ride = (h.direct[i][j] and x.kind == "flight") or nil }
    if not first then
      if h.direct[i][j] and x.kind == "flight" then
        first = { m = x.m, x = x.x, y = x.y, label = (Flights()[FlightKey(x)] and "Fly from " .. FlightName(x) or "Learn the flight path in " .. MapName(x.m) .. ", then fly") .. " to " .. FlightName(y), fly = true,
                  to = Flights()[FlightKey(y)], short = FlightName(y) }
      elseif Canon(x.m) ~= Canon(y.m) then
        first = { m = x.m, x = x.x, y = x.y, label = "Cross into " .. MapName(y.m) }
      end
    end
    i = j
  end
  return first and { first = first, points = points } or nil
end

-- You stand at a flight master (here): the flight from this one on the way from a to b, or nil when walking is as quick or the flight on
-- the way leaves from somewhere else. { to = the flight point's own name, short, secs = the whole way, walk = the same on foot }
function T.FlyFrom(here, a, b)
  local fp = here and T.FlightOnTheWay(a, b)
  local f = fp and fp.first
  if not (f and f.fly) then return nil end
  local wx, wy, inst = World(f.m, f.x, f.y)
  if not wx or inst ~= here.inst or math.sqrt((wx - here.wx) ^ 2 + (wy - here.wy) ^ 2) > 150 then return nil end
  local secs, _, walk = T.Seconds(a, b)
  return { to = f.to, short = f.short, secs = secs, walk = walk }
end
-- are the flights worked out with every flight point you know? (a new one counts from the next time the route is planned)
function T.FlightsReady(inst) return hubs[inst or 0] ~= nil and hubsFor == tostring(graph) .. T.version end

-- where you can sell, rest and so on: every friendly service of these kinds
local points
function T.Points(codes)
  if not points then
    points = {}
    for _, n in ipairs(Load().npcs) do
      if Friendly(n.side) then
        local wx, wy, inst = World(n.m, n.x, n.y)
        if wx then points[#points + 1] = { code = n.code, name = n.name, m = n.m, x = n.x, y = n.y, wx = wx, wy = wy, inst = inst } end
      end
    end
  end
  local out = {}
  for _, p in ipairs(points) do if codes[p.code] then out[#out + 1] = p end end
  return out
end

-- the map library can change maps on zone changes; rebuild the graph when the faction data could differ
function T:Init()
  NS.On("PLAYER_ENTERING_WORLD", function()
    graph, points, legs, ways, pointOf = nil, nil, nil, {}, {}
    C_Timer.After(6, function() NS.Safe("flight paths", SeedFlights) end)
  end)
  NS.On("TAXIMAP_OPENED", function() C_Timer.After(0.3, function() NS.Safe("flight paths", T.LearnFlights) end) end)
  if hooksecurefunc then
    if type(TakeTaxiNode) == "function" then hooksecurefunc("TakeTaxiNode", function(i) NS.Safe("flight timer", T.Took, i) end) end
    -- (getting off early: that flight's time is no use)
    if type(TaxiRequestEarlyLanding) == "function" then hooksecurefunc("TaxiRequestEarlyLanding", function() air = nil end) end
  end
end
