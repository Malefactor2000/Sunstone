-- Sunstone: where you've been. Remembers the way you came (this character, the last hour or two of it) and draws it on the world map in violet when
-- you want to retrace your steps. Off by default; it's remembered either way, so it's there when you switch it on. This is only the picture: the
-- walking paths the trail learns from are Paths.lua's, and work whether or not this is shown. Kept in your own saved settings, sent nowhere.

local _, NS = ...
local Tk = NS.Module("Track")
NS.Track = Tk

local floor, sqrt, max, min = math.floor, math.sqrt, math.max, math.min
local STEP = 28      -- yards between two remembered spots
local BREAK = 140    -- further apart than this isn't walking: a portal, a flight, a hearthstone
local MOST = 1800    -- spots kept
local DRAWN = 450    -- lines drawn at most

function Tk.On() return NS.cdb ~= nil and NS.cdb.trackShown == true end
local function Data()
  local t = NS.cdb.track
  if type(t) ~= "table" then t = {}; NS.cdb.track = t end
  return t
end
function Tk.Count()
  local n = 0
  for _, s in ipairs(Data()) do n = n + #s / 2 end
  return n
end

local last -- { inst, x, y }
function Tk.Add(inst, x, y) -- true when it was far enough to remember
  x, y = floor(x + 0.5), floor(y + 0.5)
  local t = Data()
  local seg = t[#t]
  if last and last.inst == inst and seg and seg.i == inst then
    local d = sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2)
    if d < STEP then return false end
    if d > BREAK then seg = nil end
  else
    seg = nil
  end
  if not seg then
    if t[#t] and #t[#t] < 4 then t[#t] = nil end -- (a single spot is no way)
    seg = { i = inst }
    t[#t + 1] = seg
  end
  seg[#seg + 1] = x
  seg[#seg + 1] = y
  last = { inst = inst, x = x, y = y }
  local over = Tk.Count() - MOST
  while over > 0 and t[1] do
    if #t[1] <= 4 then over = over - #t[1] / 2; table.remove(t, 1)
    else table.remove(t[1], 1); table.remove(t[1], 1); over = over - 1 end
  end
  return true
end

-- the last stretch walked, with the zone of each spot: walking from one zone into another, Travel learns the way through
-- that crossing (a tunnel, a winding pass) so the arrow and the route line follow it next time, for all your characters
local recent = {}
-- Only a zone (or a map inside one) says where you are. Between zones the game can name just the continent (Kalimdor):
-- those spots still count as the zone you came from, so the walk on into the next zone is learned as one crossing.
local function ZoneOf(hbd, m)
  local d = m and type(hbd.mapData) == "table" and hbd.mapData[m]
  local t = type(d) == "table" and d.mapType
  if not t and m and C_Map and C_Map.GetMapInfo then local i = C_Map.GetMapInfo(m); t = i and i.mapType end
  return (type(t) == "number" and t >= 3) and m or nil
end
Tk.ZoneOf = ZoneOf
-- the last few zone changes and what came of them, kept in your own saved settings (to see why a way wasn't learned)
local function Log(e)
  if not NS.db then return end
  local l = type(NS.db.xlog) == "table" and NS.db.xlog or {}
  NS.db.xlog = l
  e.t = time and time() or 0
  l[#l + 1] = e
  while #l > 25 do table.remove(l, 1) end
end
local function Learn(hbd, inst, x, y)
  local _, _, raw = hbd:GetPlayerZonePosition()
  local m = ZoneOf(hbd, raw)
  local p = recent[#recent]
  if p and (p.i ~= inst or (x - p.x) ^ 2 + (y - p.y) ^ 2 > BREAK * BREAK) then recent, p = {}, nil end
  if not m and p and p.m then
    m = p.m
    if not p.carried then Log({ f = p.m, raw = raw, x = floor(x), y = floor(y), why = "between zones" }) end
  end
  recent[#recent + 1] = { i = inst, x = x, y = y, m = m, carried = (m ~= nil and m ~= raw) or nil }
  if #recent > 250 then table.remove(recent, 1) end
  if p and m and p.m and m ~= p.m and NS.Travel and NS.Travel.LearnCrossing then
    local ok, why = NS.Safe("learning a crossing", NS.Travel.LearnCrossing, p.m, m, inst, recent)
    Log({ f = p.m, to = m, x = floor(x), y = floor(y), ok = ok and true or false, why = why })
  end
end

-- A way nobody can walk isn't a crossing: standing on a boat or airship that moves, or a long drop or float through the air
-- (the Skyborne off an airship), three looks in a row, a second apart (so a jump or a stop doesn't count).
local off, was = 0, nil
function Tk.Afoot(x, y, inst)
  local speed = GetUnitSpeed and GetUnitSpeed("player")
  if type(speed) ~= "number" or (issecretvalue and issecretvalue(speed)) then speed = nil end
  local now = GetTime()
  local carried = false
  if speed and was and was.i == inst then
    carried = sqrt((x - was.x) ^ 2 + (y - was.y) ^ 2) > speed * max(now - was.t, 1) * 1.6 + 6
  end
  was = { x = x, y = y, i = inst, t = now }
  off = (carried or (IsFalling and IsFalling() == true)) and off + 1 or 0
  return off < 3
end

function Tk.Tick()
  local hbd = NS.HBD()
  if not hbd or (IsInInstance and IsInInstance()) then recent = {} return end
  if (UnitOnTaxi and UnitOnTaxi("player")) or (UnitIsGhost and UnitIsGhost("player")) then last = nil; recent = {} return end
  local x, y, inst = hbd:GetPlayerWorldPosition()
  if not x or not inst then return end
  local afoot = Tk.Afoot(x, y, inst)
  if not afoot then recent = {} end
  if Tk.Add(inst, x, y) then
    if afoot then Learn(hbd, inst, x, y) end
    if Tk.On() then Tk.Draw() end
  end
end

function Tk.Clear()
  NS.cdb.track, last = {}, nil
  Tk.Draw()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
-- the way on a map: { { x1, y1, x2, y2, age 0 (now) - 1 }, ... }
function Tk.Segments(mapID)
  local hbd = NS.HBD()
  local out = {}
  if not (hbd and hbd.GetZoneCoordinatesFromWorld and mapID) then return out end
  local _, _, inst = hbd:GetPlayerWorldPosition()
  local total, k = max(1, Tk.Count()), 0
  local thin = max(1, floor(total / DRAWN + 0.999))
  for _, s in ipairs(Data()) do
    local px, py
    local n = #s / 2
    for j = 1, n do
      k = k + 1
      if s.i == inst and (j % thin == 1 or thin == 1 or j == n) then
        local ok, x, y = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, s[j * 2 - 1], s[j * 2], mapID, true)
        if not (ok and type(x) == "number" and type(y) == "number" and x > -0.02 and x < 1.02 and y > -0.02 and y < 1.02) then x, y = nil, nil end
        if x and px then out[#out + 1] = { px, py, x, y, 1 - k / total } end
        px, py = x, y
      end
    end
  end
  -- the last bit, up to where you stand
  local d = out[#out]
  if d and hbd.GetPlayerZonePosition and WorldMapFrame and last then
    local wx, wy = hbd:GetPlayerWorldPosition()
    local ok, x, y = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, wx or 0, wy or 0, mapID, true)
    if ok and type(x) == "number" and type(y) == "number" and d[5] < 0.01 then out[#out + 1] = { d[3], d[4], x, y, 0 } end
  end
  return out
end

local lines = {}
function Tk.Draw()
  for _, l in ipairs(lines) do l:Hide() end
  local map, V = WorldMapFrame, NS.MapView
  if not (Tk.On() and map and map:IsShown() and V and V.Layer and map.GetMapID) then return end
  local layer, w, h, zoom = V.Layer()
  if not layer then return end
  local segs = Tk.Segments(map:GetMapID())
  local n = 0
  for pass = 1, 2 do -- a dark edge under it all, then the line
    for _, s in ipairs(segs) do
      n = n + 1
      local l = lines[n]
      if not l then
        l = layer:CreateLine(nil, "ARTWORK")
        lines[n] = l
      end
      l:SetThickness((pass == 1 and 4.5 or 2.5) / max(zoom, 0.1))
      if pass == 1 then l:SetColorTexture(0.02, 0.03, 0.05, 0.45) else l:SetColorTexture(0.80, 0.56, 0.95, 0.95 - 0.55 * min(1, s[5])) end
      if l.SetDrawLayer then l:SetDrawLayer("ARTWORK", pass) end
      l:SetStartPoint("TOPLEFT", layer, s[1] * w, -s[2] * h)
      l:SetEndPoint("TOPLEFT", layer, s[3] * w, -s[4] * h)
      l:Show()
    end
  end
end

function Tk.Set(on)
  NS.cdb.trackShown = on and true or false
  Tk.Draw()
  if NS.MapView and NS.MapView.Buttons then NS.MapView.Buttons() end
  if NS.Atlas then NS.Atlas.Redraw() end
  if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
end

function Tk:Init()
  C_Timer.NewTicker(1, function() NS.Safe("where you've been", Tk.Tick) end)
  if WorldMapFrame then
    WorldMapFrame:HookScript("OnShow", function() NS.Safe("where you've been", Tk.Draw) end)
    if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", function() NS.Safe("where you've been", Tk.Draw) end) end
  end
  NS.Setting("On the world map", "Where I've been", "The way you came, in violet, to retrace your steps. Off: it's still remembered, and the trail still learns the ground you walk.",
    function() return Tk.On() end, Tk.Set)
end

NS.Command("been", "[on|off|clear] - where you've been, in violet on the world map", function(rest)
  rest = (rest or ""):lower()
  if rest == "clear" then
    Tk.Clear()
    NS.Print("the way you came is forgotten.")
    return
  end
  Tk.Set(rest == "on" or (rest ~= "off" and not Tk.On()))
  NS.Print(Tk.On() and "where you've been is on the world map, in violet." or "where you've been is off the map.")
end)
