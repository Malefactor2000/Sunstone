-- Sunstone: boat and zeppelin times, learned from your own rides. Standing at a dock and then leaving it is a departure; reaching
-- another dock in another zone at ride speed is an arrival. Both are kept per dock, account-wide (NS.db.ferry), and nothing is
-- sent anywhere. A time is only shown once two departures are seen at a dock: "next one in about N min" is the shortest gap
-- between two sightings, counted on from the last one; it's shown only while the last sighting is less than two hours old.
-- Until then the map says "no sighting yet" or "seen leaving once", never a made-up time.

local _, NS = ...
local Fy = NS.Module("Ferry")
NS.Ferry = Fy

local sqrt, floor, ceil = math.sqrt, math.floor, math.ceil
local DOCK = 45        -- yards: this close to a dock, you're at it
local AWAY = 80        -- yards: this far from the dock you stood at, you've left it
local MIN_RIDE = 400   -- yards between the two docks: shorter isn't a ride
local MIN_SECS = 25    -- a ride takes at least this long
local MAX_RIDE = 1500  -- seconds: longer than this isn't a ride
local SPEED = 12       -- yards a second, at least, over the water
local MOST = 12        -- departures kept per dock
local FRESH = 7200     -- seconds: a sighting older than this doesn't make a time
local KINDS = { ship = true, zeppelin = true, air = true }

local function Now() return (GetServerTime and GetServerTime()) or (time and time()) or 0 end
local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- the boat and zeppelin docks, with their world positions: built once (the Travel data is fixed)
local docks
local function Docks()
  if docks then return docks end
  docks = {}
  local T = NS.Travel
  local hbd = NS.HBD and NS.HBD()
  if not (T and hbd) then return docks end
  for _, t in ipairs(T.Data().transport) do
    if KINDS[t.kind] then
      local ok, wx, wy, inst = pcall(hbd.GetWorldCoordinatesFromZone, hbd, t.x / 100, t.y / 100, t.m)
      if ok and wx then
        docks[#docks + 1] = { key = Fy.Key(t), kind = t.kind, label = t.label, m = t.m, x = t.x, y = t.y, wx = wx, wy = wy,
                              inst = inst, canon = T.Canon(t.m) }
      end
    end
  end
  return docks
end

-- the key of a dock, from its map and spot (the same numbers the route's stops carry)
function Fy.Key(p) return string.format("%d:%.1f,%.1f", p.m, p.x, p.y) end

local function Data()
  local f = NS.db.ferry
  if type(f) ~= "table" then f = {}; NS.db.ferry = f end
  return f
end
local function Rec(key)
  local f = Data()
  f[key] = type(f[key]) == "table" and f[key] or { deps = {}, arr = {} }
  return f[key]
end
local function Push(list, v)
  list[#list + 1] = v
  while #list > MOST do table.remove(list, 1) end
end

-- where the ride is, between two ticks: state carried over
local st = {}
function Fy.Tick()
  local hbd = NS.HBD and NS.HBD()
  if not hbd or (IsInInstance and IsInInstance()) or (UnitOnTaxi and UnitOnTaxi("player")) or (UnitIsGhost and UnitIsGhost("player")) then
    st = {}
    return
  end
  local x, y, inst = hbd:GetPlayerWorldPosition()
  if not x or not inst then return end
  local now = Now()
  local near, nd = nil, math.huge
  for _, d in ipairs(Docks()) do
    if d.inst == inst then
      local dd = Dist(d.wx, d.wy, x, y)
      if dd < nd then near, nd = d, dd end
    end
  end
  if near and nd <= DOCK then
    local s = st.sail
    if s and s.from ~= near then
      -- a dock on the way: a ride if it's far enough away, in another zone, at ride speed. A boat passing a dock in its own
      -- zone keeps sailing; a walk (too slow for a boat) to any dock ends the sailing
      local straight = Dist(s.from.wx, s.from.wy, near.wx, near.wy)
      local secs = now - s.t0
      local ride = near.inst == s.from.inst and straight >= MIN_RIDE and secs >= MIN_SECS and secs <= MAX_RIDE
                   and straight / secs >= SPEED and near.canon ~= s.from.canon
      if ride then
        Push(Rec(s.from.key).deps, s.t0)
        Push(Rec(near.key).arr, now)
        st.sail = nil
        if NS.Route then NS.Route.arrowZone = nil end
      elseif secs > 0 and straight / secs < SPEED then
        st.sail = nil
      end
    end
    st.dock = near
    if st.sail and st.sail.from == near then st.sail = nil end -- back where you started: no ride
  elseif st.dock and Dist(st.dock.wx, st.dock.wy, x, y) > AWAY then
    -- you've left the dock you stood at: a departure, if you're not walking off into the land
    if not st.sail then st.sail = { from = st.dock, t0 = now } end
    st.dock = nil
  end
  if st.sail and now - st.sail.t0 > MAX_RIDE then st.sail = nil end
end

-- What's known about a dock's next departure: { mins = n } | { once = t } | { stale = t } | nil (no sighting yet)
function Fy.Next(key, now)
  local rec = NS.db and type(NS.db.ferry) == "table" and NS.db.ferry[key]
  local deps = rec and rec.deps
  if not deps or #deps == 0 then return nil end
  now = now or Now()
  local last = deps[#deps]
  local gap
  for i = 2, #deps do
    local g = deps[i] - deps[i - 1]
    if g >= 60 and g <= 7200 and (not gap or g < gap) then gap = g end
  end
  if not gap then return { once = last } end
  if now - last > FRESH then return { stale = last } end
  local k = ceil((now - last) / gap)
  if k < 1 then k = 1 end
  return { mins = (last + k * gap - now) / 60, last = last }
end

-- one line for a dock: the next time, or what's known
function Fy.Line(p)
  if not p or not p.m then return nil end
  local n = Fy.Next(Fy.Key(p))
  if n and n.mins then return string.format("Next one in about %d min", math.max(1, floor(n.mins + 0.5))) end
  if n and n.once then return "Seen leaving once; a second sighting gives a time" end
  if n and n.stale then return "Last seen leaving a while ago; no time until a new sighting" end
  return "No sighting yet"
end

function Fy:Init()
  C_Timer.NewTicker(2, function() NS.Safe("boat and zeppelin times", Fy.Tick) end)
end
