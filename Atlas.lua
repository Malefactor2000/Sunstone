-- Sunstone: the smooth map. Turn the wheel or drag on the world map and the whole world is one sheet: zoom from Azeroth down to a camp and drag it
-- anywhere, in the game's own parchment style, with the land you've explored drawn in. The route, its stops, the trail, where you've been, quests,
-- flight masters, boats and dungeon doors are on it. It's Sunstone's own sheet laid over the map (the game's map underneath is never touched, so
-- it works in combat too); right-click steps out, the button at the bottom or any other map choice goes back to the game's own map.
-- A place that isn't on the world map (Zephras Isle, up in the sky) gets a sheet of its own: its map, zoomed and dragged the same way,
-- with the same pins and lines. MapUtils has no map of those, so there it works with MapUtils on too.
-- Zoomed in past a zone's size, the drawn map gives way to the real land seen from above, caves and mines included (Terrain.lua).
-- Information only.

local _, NS = ...
local At = NS.Module("Atlas")
NS.Atlas = At
local C = NS.C

local W, H = 1002, 668           -- the world sheet's own units
local WORLD, CONTS = 947, { [1414] = 1, [1415] = 0 }
local MAXZ, STEP, SPEED = 120, 1.22, 11
local ISLE_MAXZ = 14             -- on a sheet of its own the map fits at 1, so this is far closer than the game's map goes
local floor, max, min, exp, log, abs, sqrt = math.floor, math.max, math.min, math.exp, math.log, math.abs, math.sqrt
local function Num(v) return type(v) == "number" and v or nil end
local function List(v) return type(v) == "table" and v or {} end
local function Ease(v, a, b) local t = max(0, min(1, (v - a) / (b - a))) return t * t * (3 - 2 * t) end

-- nil: the world sheet; or { m = the map that is the sheet, inst = its world, name }: a place off the world map (Zephras Isle)
local isle
local function Top() return isle and ISLE_MAXZ or MAXZ end
local function Wide() return isle and 30 or nil end -- (for what shows from how close: a sheet of its own is always close)

local function MapUtils() return NS.IsAddOnLoaded and NS.IsAddOnLoaded("MapUtils") end
local function Yields() return MapUtils() and not (NS.db and NS.db.atlasOver) end -- (left to MapUtils, unless told otherwise)
function At.On() return not (NS.db and NS.db.atlas == false) and not Yields() end

---------------------------------------------------------------------------
-- Where things are on the sheet (0 to 1)
---------------------------------------------------------------------------
function At.Point(wx, wy, inst)
  local hbd = NS.HBD()
  if isle then
    if not (hbd and wx and wy and inst == isle.inst and hbd.GetZoneCoordinatesFromWorld) then return nil end
    local ok, u, v = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, wx, wy, isle.m, true)
    if ok and Num(u) and Num(v) then return u, v end
    return nil
  end
  if not (hbd and wx and wy and (inst == 0 or inst == 1) and hbd.GetAzerothWorldMapCoordinatesFromWorld) then return nil end
  local ok, u, v = pcall(hbd.GetAzerothWorldMapCoordinatesFromWorld, hbd, wx, wy, inst, true)
  if ok and Num(u) and Num(v) then return u, v end
end
function At.Spot(m, x, y) -- a place on a zone's map (0 to 1)
  local hbd = NS.HBD()
  if not (hbd and m and x and y) then return nil end
  local ok, wx, wy, inst = pcall(hbd.GetWorldCoordinatesFromZone, hbd, x, y, m)
  if ok and wx then return At.Point(wx, wy, inst) end
end
local function Answers(m) -- can the map data place this map yet? (a "no" from before it can isn't kept: asked again next time)
  local hbd = NS.HBD()
  if not (hbd and hbd.GetWorldCoordinatesFromZone and (isle and hbd.GetZoneCoordinatesFromWorld or hbd.GetAzerothWorldMapCoordinatesFromWorld)) then return false end
  local ok, wx = pcall(hbd.GetWorldCoordinatesFromZone, hbd, 0.5, 0.5, m)
  return ok and wx ~= nil
end
local rects, isleRects = {}, {} -- (the world sheet's, the one of its own's)
function At.Rect(m) -- -> left, top, right, bottom; nil: not on the sheet
  local cache = isle and isleRects or rects
  local r = cache[m]
  if r == nil then
    if (isle and m == isle.m) or (not isle and m == WORLD) then r = { 0, 0, 1, 1 }
    elseif isle and m == WORLD then r = false
    else
      local l, t = At.Spot(m, 0, 0)
      local rr, b = At.Spot(m, 1, 1)
      r = l and rr and rr > l and b > t and { l, t, rr, b } or false
      if not r and not Answers(m) then return nil end
    end
    cache[m] = r
  end
  if r then return r[1], r[2], r[3], r[4] end
end
local function OnWorld(m) -- on the world sheet, whatever sheet is shown now
  if not m then return false end
  local keep = isle
  isle = nil
  local ok, l = pcall(At.Rect, m)
  isle = keep
  return ok and l ~= nil
end
local isles = {}
local function IsleFor(m) -- a zone or continent off the world map, with a picture to show: its sheet; nil: none
  if not m or OnWorld(m) then return nil end
  if isles[m] ~= nil then return isles[m] or nil end
  local hbd = NS.HBD()
  local d = false
  local ok, wx, _, inst = pcall(hbd and hbd.GetWorldCoordinatesFromZone or error, hbd, 0.5, 0.5, m)
  if not (ok and wx) then return nil end -- (not placed yet: asked again next time)
  if Num(inst) and inst ~= 0 and inst ~= 1 then
    local good, info = pcall(C_Map and C_Map.GetMapInfo or error, m)
    local kind = good and type(info) == "table" and info.mapType
    -- a continent or a zone (2, 3): not a dungeon, a city's own floor or the whole world
    if (kind == 2 or kind == 3) and NS.ZoneMap and NS.ZoneMap.Art(m) then d = { m = m, inst = inst, name = info.name or "" } end
  end
  isles[m] = d
  return d or nil
end
At.IsleFor = IsleFor
-- the smooth map can show this map: everywhere with it on, and with MapUtils on where MapUtils has no map (Zephras Isle)
function At.Allowed(m)
  if NS.db and NS.db.atlas == false then return false end
  if not Yields() then return true end
  return m ~= nil and IsleFor(m) ~= nil
end
function At.Fit(m) -- the view that fills the window with a map -> x, y, zoom
  local l, t, r, b = At.Rect(m)
  if not l then return nil end
  return (l + r) / 2, (t + b) / 2, max(1, 1 / max(r - l, b - t))
end

---------------------------------------------------------------------------
-- The view
---------------------------------------------------------------------------
local f, plane, lay -- the window over the map, the sheet, its layers
local view = { x = 0.5, y = 0.5, z = 1, tz = 1 }
local S, vw, vh = 1, W, H
local dirty = true
At.view = view

local function Clamp() -- (the world fits at zoom 1; a continent's own map reaches past the world map's left or right edge, never past its top or bottom)
  local hw, hh = vw / (2 * W * S * view.z), vh / (2 * H * S * view.z)
  if isle then -- a sheet of its own: just its edges
    view.x = hw < 0.5 and max(hw, min(1 - hw, view.x)) or 0.5
    view.y = hh < 0.5 and max(hh, min(1 - hh, view.y)) or 0.5
    return
  end
  local free = max(0, min(1, (view.z - 1) / 0.18))
  local x0, x1 = 0.5 + (hw - 0.186 - 0.5) * free, 0.5 + (1.159 - hw - 0.5) * free
  view.x = x0 < x1 and max(x0, min(x1, view.x)) or 0.5
  view.y = hh < 0.5 and max(hh, min(1 - hh, view.y)) or 0.5
end
local function Cursor() -- the pointer, from the middle of the window (its own units; up is negative)
  local x, y = GetCursorPosition()
  local s = Num(f:GetEffectiveScale()) or 1
  local l, b = Num(f:GetLeft()) or 0, Num(f:GetBottom()) or 0
  return x / s - l - vw / 2, (b + vh / 2) - y / s
end
local function At2(ox, oy) return view.x + ox / (W * S * view.z), view.y + oy / (H * S * view.z) end -- what's under a spot of the window

function At.Zoom(delta, ox, oy)
  view.glide = nil
  view.tz = max(1, min(Top(), (view.tz or view.z) * STEP ^ delta))
  view.ox, view.oy = ox or 0, oy or 0
  view.ax, view.ay = At2(view.ox, view.oy)
end
function At.Glide(x, y, z, secs)
  z = max(1, min(Top(), z))
  view.tz = z
  view.glide = { x0 = view.x, y0 = view.y, z0 = view.z, x1 = x, y1 = y, z1 = z, t = 0, d = secs or 0.7 }
end
function At.GlideTo(m)
  local x, y, z = At.Fit(m)
  if not x then return false end
  At.Glide(x, y, z)
  return true
end

---------------------------------------------------------------------------
-- The ground: world and continent art, each zone's own map cut to its outline, the land you've explored
---------------------------------------------------------------------------
local function Sheet(parent, level, all)
  local s = CreateFrame("Frame", nil, parent)
  s:SetAllPoints(all or parent)
  s:SetFrameLevel(level)
  return s
end
local function Tiles(sheet, m, all) -- the map's own picture, without anything on it (all: with all its land, where you haven't been too)
  local art = NS.ZoneMap and NS.ZoneMap.Art(m)
  local l, t, r, b = At.Rect(m)
  if not (art and l) then return false end
  local sx, sy = (r - l) * W / art.w, (b - t) * H / art.h
  for _, p in ipairs(art.tiles) do
    if p[8] == "BACKGROUND" or all then
      local x = sheet:CreateTexture(nil, p[8] == "BORDER" and "BORDER" or "BACKGROUND")
      x:SetTexture(p[1], nil, nil, "TRILINEAR")
      -- the last column and row run over the edge of the map
      local w, h = min(p[4], art.w - p[2]), min(p[5], art.h - p[3])
      x:SetTexCoord(0, p[6] * w / p[4], 0, p[7] * h / p[5])
      x:SetPoint("TOPLEFT", sheet, "TOPLEFT", l * W + p[2] * sx, -(t * H + p[3] * sy))
      x:SetSize(w * sx, h * sy)
      if sheet.cut then pcall(x.AddMaskTexture, x, sheet.cut) end
    end
  end
  return true
end
local function Cut(sheet, zone, file)
  local l, t, r, b = At.Rect(zone)
  if not (sheet.CreateMaskTexture and l) then return nil end
  local ok, m = pcall(sheet.CreateMaskTexture, sheet)
  if not ok or not m then return nil end
  m:SetTexture(NS.MEDIA .. (file or "zones\\z" .. zone .. ".png"), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  m:SetPoint("TOPLEFT", sheet, "TOPLEFT", l * W, -t * H)
  m:SetSize((r - l) * W, (b - t) * H)
  sheet.cut = m
  return m
end

local zones = {} -- [zone] = { l, t, r, b, base = sheet, land = sheet, tex = {}, name, any }
local order = {}
local function Zones()
  if #order > 0 then return end
  for m in pairs(List(_G.SunstoneZoneShapes)) do
    local l, t, r, b = At.Rect(m)
    if l then
      local ok, info = pcall(C_Map and C_Map.GetMapInfo or error, m)
      local mid = _G.SunstoneZoneShapes[m]
      zones[m] = { m = m, l = l, t = t, r = r, b = b, name = ok and type(info) == "table" and info.name or "", nx = l + (r - l) * mid[1], ny = t + (b - t) * mid[2] }
      order[#order + 1] = m
    end
  end
  table.sort(order)
end
local function Land(z) -- the land you've explored in a zone
  if not z.land then
    z.land = Sheet(plane, lay.land, plane)
    Cut(z.land, z.m)
    z.tex = {}
  end
  local w, h = (z.r - z.l) * W, (z.b - z.t) * H
  local list = NS.Continent and NS.Continent.ZonePieces and NS.Continent.ZonePieces(z.m) or {}
  for k, p in ipairs(list) do
    local x = z.tex[k]
    if not x then
      x = z.land:CreateTexture(nil, "ARTWORK")
      if z.land.cut then pcall(x.AddMaskTexture, x, z.land.cut) end
      z.tex[k] = x
    end
    x:SetTexture(p[1], nil, nil, "TRILINEAR")
    x:SetTexCoord(0, p[6], 0, p[7])
    x:ClearAllPoints()
    x:SetPoint("TOPLEFT", z.land, "TOPLEFT", z.l * W + p[2] * w, -(z.t * H + p[3] * h))
    x:SetSize(p[4] * w, p[5] * h)
    x:Show()
  end
  for k = #list + 1, #z.tex do z.tex[k]:Hide() end
  z.any, z.built, z.stale = #list > 0, true, nil
end
local function Base(z) -- its own parchment
  z.base = Sheet(plane, lay.base, plane)
  Cut(z.base, z.m)
  Tiles(z.base, z.m)
end

local function InView(z)
  local hw, hh = vw / (2 * W * S * view.z), vh / (2 * H * S * view.z)
  return z.r > view.x - hw and z.l < view.x + hw and z.b > view.y - hh and z.t < view.y + hh
end
local function Ground() -- what's shown at this zoom, and how strongly
  for m, s in pairs(lay.isles) do s:SetShown(isle ~= nil and m == isle.m) end
  lay.world:SetShown(not isle)
  if isle then -- a sheet of its own: just its map
    for _, s in pairs(lay.conts) do s:Hide() end
    lay.shade:SetAlpha(0)
    for _, zn in pairs(zones) do
      if zn.land then zn.land:Hide() end
      if zn.base then zn.base:Hide() end
    end
    if lay.under then lay.under.sheet:Hide() end
    return
  end
  local z = view.z
  local near = view.x < 0.48 and 1414 or 1415
  for m, s in pairs(lay.conts) do
    local a = m == near and Ease(z, 1.02, 1.19) or 0
    s.a = s.a + (a - s.a) * 0.25
    if abs(s.a - a) < 0.01 then s.a = a else dirty = true end
    s:SetAlpha(s.a)
    s:SetShown(s.a > 0)
  end
  local close = Ease(z, 7, 12)
  lay.shade:SetAlpha(0.36 * (1 - close))
  local made = 0
  for _, m in ipairs(order) do
    local zn = zones[m]
    local seen = InView(zn)
    if seen and (not zn.built or zn.stale) and made < 2 then Land(zn); made = made + 1 end
    if zn.land then zn.land:SetShown(seen) end
    if close > 0 and seen then
      if not zn.base and made < 2 then Base(zn); made = made + 1 end
      if zn.base then zn.base:SetShown(true); zn.base:SetAlpha(close) end
    elseif zn.base then zn.base:SetShown(false) end
  end
  -- down in Undercity: zoomed in, the game's own map of the city lies over the ruins above it, so its halls and canals show
  local down = NS.Layers and NS.Layers.DownMap and NS.Layers.DownMap()
  local u = lay.under
  if down and (not u or u.m ~= down) then
    if u then u.sheet:Hide() end
    local s = Sheet(plane, lay.land + 2, plane)
    u = { m = down, sheet = s, none = not Tiles(s, down) }
    lay.under = u
    dirty = true
  end
  if u then
    local a = (down == u.m and not u.none) and Ease(z, 4, 8) or 0
    u.sheet:SetShown(a > 0)
    u.sheet:SetAlpha(a)
  end
  if made > 0 then dirty = true end
end

---------------------------------------------------------------------------
-- The real land, seen from above (Terrain.lua): over the drawn map once you're closer than a zone's own size
---------------------------------------------------------------------------
local LANDS = { near = "real up close", all = "real", off = "drawn" }
local NEXT_LAND = { near = "all", all = "off", off = "near" }
function At.LandMode() local m = NS.db and NS.db.atlasLand return LANDS[m] and m or "near" end
local real, fits, spot, about = 0, 9, nil, { worlds = {} } -- how strongly it shows; the size of the zone in the middle, where that was looked up
local function Real()
  local Te = NS.Terrain
  if not (Te and lay.real) then return end
  local mode, a = At.LandMode(), 0
  if mode == "off" then a = 0
  elseif isle then a = 1 -- (a map of its own is drawn coarsely: the real land always)
  elseif mode == "all" then a = Ease(view.z, 4.5, 5.6)
  else
    if not spot or (abs(spot[1] - view.x) + abs(spot[2] - view.y)) * view.z > 0.05 then
      spot = { view.x, view.y }
      local m = At.Under(view.x, view.y)
      local _, _, z = nil, nil, nil
      if m and m ~= WORLD and not CONTS[m] then _, _, z = At.Fit(m) end
      fits = max(4.5, min(24, z or 9))
    end
    a = Ease(view.z / fits, 1.12, 1.6)
  end
  if real ~= a then
    real = real + (a - real) * 0.3
    if abs(real - a) < 0.01 then real = a else dirty = true end
  end
  local any, more = false, false
  if real > 0 or a > 0 then
    local hw, hh = vw / (2 * W * S * view.z), vh / (2 * H * S * view.z)
    local v = about
    v.sheet, v.W, v.H, v.Point, v.key = lay.real, W, H, At.Point, isle and isle.m or 0
    v.worlds[1], v.worlds[2] = isle and isle.inst or 1, not isle and 0 or nil
    v.l, v.r, v.t, v.b = view.x - hw, view.x + hw, view.y - hh, view.y + hh
    v.bright = isle and 0.45 or 0 -- (Zephras Isle's pictures are far darker than the old world's)
    any, more = Te.Draw(v)
    if more then dirty = true end
  else
    Te.Clear()
  end
  lay.real:SetAlpha(any and real or 0)
  lay.real:SetShown(any and real > 0)
end

---------------------------------------------------------------------------
-- Lines: the route, the trail, where you've been
---------------------------------------------------------------------------
local lines, used = {}, 0
local function Line(u0, v0, u1, v1, c, thick, sub)
  used = used + 1
  local l = lines[used]
  if not l then
    local ok, made = pcall(lay.lines.CreateLine, lay.lines, nil, "ARTWORK")
    if not ok or not made then used = used - 1 return end
    l = made
    lines[used] = l
  end
  l.thick = thick
  l:SetThickness(thick / (S * view.z))
  if l.SetDrawLayer then l:SetDrawLayer("ARTWORK", sub or 0) end
  l:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
  l:SetStartPoint("TOPLEFT", plane, u0 * W, -v0 * H)
  l:SetEndPoint("TOPLEFT", plane, u1 * W, -v1 * H)
  l:Show()
end
local EDGE, NEXT, REST, BEEN, TRAIL = { 0.02, 0.02, 0.03, 0.55 }, { 1, 0.90, 0.52, 1 }, { 0.45, 0.80, 1, 0.95 }, { 0.80, 0.56, 0.95 }, { 1, 0.72, 0.25, 1 }
local function Way(pts, colour, thick, sub)
  for k = 2, #pts do
    local a, b = pts[k - 1], pts[k]
    if a[1] and b[1] then Line(a[1], a[2], b[1], b[2], EDGE, thick + 2.2, sub) end
  end
  for k = 2, #pts do
    local a, b = pts[k - 1], pts[k]
    if a[1] and b[1] then Line(a[1], a[2], b[1], b[2], type(colour) == "function" and colour(b) or colour, thick, sub + 1) end
  end
end
local function Lines()
  used = 0
  local hbd = NS.HBD()
  local px, py, inst
  if hbd then px, py, inst = hbd:GetPlayerWorldPosition() end
  -- where you've been
  local Tk = NS.Track
  if Tk and Tk.On() then
    for _, s in ipairs(List(NS.cdb.track)) do
      local n = #s / 2
      local step = max(1, floor(n / 160 + 0.99))
      local pu, pv
      for j = 1, n do
        if j % step == 0 or j == 1 or j == n then
          local u, v = At.Point(s[j * 2 - 1], s[j * 2], s.i)
          if u and pu then Line(pu, pv, u, v, { BEEN[1], BEEN[2], BEEN[3], 0.8 }, 2.6, 1) end
          pu, pv = u, v
        end
      end
    end
  end
  -- the route
  local V = NS.MapView
  if V and V.RouteWay and (V.LineMode() ~= "off" or V.trip) then
    local pts = {}
    for _, p in ipairs(V.RouteWay(V.LineMode() == "all")) do -- (around the terrain: MapView.lua)
      local u, v
      if p.you and px then u, v = At.Point(px, py, inst)
      elseif p.m then u, v = At.Spot(p.m, p.x / 100, p.y / 100)
      else u, v = At.Point(p.wx, p.wy, p.inst) end
      if u then pts[#pts + 1] = { u, v, p.leg } end
    end
    Way(pts, function(p) return (p[3] or 1) <= 1 and NEXT or REST end, 3.2, 2)
  end
  -- inside a building, cave or mine (on a floor Sunstone follows): zoomed in, the floors at your height, so its tunnels, halls
  -- and rooms show where the map has nothing
  local Ly = NS.Layers
  local fade = inst and Ly and Ly.Outline and Ease(Wide() or view.z, 3, 6) or 0
  if fade > 0 and not (Ly.DownMap and Ly.DownMap()) then
    local strokes, cell = Ly.Outline(5)
    if strokes and #strokes > 0 and #strokes < 3000 then
      local u0, v0 = At.Point(px, py, inst)
      local u1 = At.Point(px + cell, py, inst)
      if u0 and u1 then
        local thick = abs(u1 - u0) * W * S * view.z
        local c = { 0.86, 0.78, 0.60, (0.30 - 0.18 * real) * fade } -- (fainter where the caves' own pictures show)
        for _, s in ipairs(strokes) do
          local a, b = At.Point(s[1], s[2], inst)
          local a2, b2 = At.Point(s[3], s[4], inst)
          if a and a2 then Line(a, b, a2, b2, c, thick, 0) end
        end
      end
    end
  end
  -- the trail to the next stop, around the terrain
  local path = NS.Trail and NS.Trail.Path and NS.Trail.Path()
  if type(path) == "table" and inst then
    local pts = {}
    for _, p in ipairs(path) do local u, v = At.Point(p[1], p[2], inst); pts[#pts + 1] = { u, v } end
    Way(pts, TRAIL, 2.4, 4)
  end
  for k = used + 1, #lines do lines[k]:Hide() end
end

---------------------------------------------------------------------------
-- Pins (always the same size on the screen)
---------------------------------------------------------------------------
local pins, pinN = {}, 0
local function NewPin()
  local p = CreateFrame("Button", nil, lay.pins)
  p.rim = p:CreateTexture(nil, "BACKGROUND")
  p.rim:SetAllPoints()
  p.rim:SetTexture(NS.MEDIA .. "dot.png")
  p.bg = p:CreateTexture(nil, "BORDER")
  p.bg:SetPoint("TOPLEFT", 1.5, -1.5)
  p.bg:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
  p.bg:SetTexture(NS.MEDIA .. "dot.png")
  p.bg:SetVertexColor(0.07, 0.055, 0.045, 1)
  p.glyph = p:CreateTexture(nil, "ARTWORK")
  p.glyph:SetPoint("TOPLEFT", 2.5, -2.5)
  p.glyph:SetPoint("BOTTOMRIGHT", -2.5, 2.5)
  p.num = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  p.num:SetPoint("CENTER", 0, 0)
  p:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  p:SetScript("OnEnter", function(self)
    local d = self.d
    if not d then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.t or "?", C.accent[1], C.accent[2], C.accent[3])
    for _, l in ipairs(List(d.lines)) do
      local text = type(l) == "function" and l(d.src or d) or l
      if type(text) == "string" then GameTooltip:AddLine(text, C.text[1], C.text[2], C.text[3], true) end
    end
    local right = d.src and NS.MapPins and NS.MapPins.RightText(d.src) or (d.right and (" Right-click: " .. (d.rightText or "more") .. ".") or "")
    GameTooltip:AddLine("Click: point the arrow here." .. right, C.dim[1], C.dim[2], C.dim[3], true)
    GameTooltip:Show()
  end)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  p:SetScript("OnClick", function(self, button)
    local d = self.d
    if not d then return end
    if button == "RightButton" then
      if d.src and NS.MapPins then NS.MapPins.Right(d.src); At.Redraw() elseif d.right then NS.Safe("map pin", d.right) end
      return
    end
    if d.stop then
      if NS.MapView then NS.MapView.trip = nil end
    end
    NS.Arrow.Go(d.m, d.x, d.y, d.t, d.src and d.src.hunt)
    NS.Print("arrow set to " .. (d.t or "there") .. ".")
  end)
  -- the wheel and dragging go through pins to the map
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, delta) At.Wheel(delta) end)
  return p
end
local function Pin()
  pinN = pinN + 1
  pins[pinN] = pins[pinN] or NewPin()
  return pins[pinN]
end
local GOLD, GREEN, ORANGE, YELLOW, BLUE, STAR = { 1, 0.85, 0.40 }, { 0.50, 0.80, 0.38 }, { 0.92, 0.52, 0.26 }, { 0.98, 0.84, 0.20 }, { 0.45, 0.80, 1 }, { 0.95, 0.75, 0.3 }
local function Put(d, u, v, size, colour, glyph, num, least, p)
  if not u then return end
  p = p or Pin()
  p.d, p.u, p.v, p.least = d, u, v, least or 0
  p:SetSize(size, size)
  if NS.MapPins and NS.MapPins.Bare then NS.MapPins.Bare(p, d.src and d.src.bare or false, 2.5) end
  p.rim:SetVertexColor(colour[1], colour[2], colour[3], 1)
  if glyph then
    p.glyph:SetTexture(glyph)
    if d.icon then -- a game icon (a trainer's profession or class, an herb): its own colours, trimmed of its frame
      local t = d.coords
      if t then p.glyph:SetTexCoord(t[1], t[2], t[3], t[4]) else p.glyph:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
      p.glyph:SetVertexColor(1, 1, 1, 1)
    else
      p.glyph:SetTexCoord(0, 1, 0, 1)
      p.glyph:SetVertexColor(colour[1], colour[2], colour[3], 1)
    end
    p.glyph:Show()
  else
    p.glyph:Hide()
  end
  p.num:SetText(num or "")
  p.num:SetTextColor(colour[1], colour[2], colour[3])
end
-- The rare creatures' marks (Rares.lua): hundreds, so only the ones in view have a pin. Each keeps its place on this sheet.
local rarePins, RARE_LEAST = {}, 4
local function RarePins(Set)
  local n = 0
  local R = NS.Rares
  local z = Wide() or view.z
  if R and R.Marks then
    local kx, ky = W * S * view.z, H * S * view.z
    local sheet = isle and isle.m or 0
    for _, d in ipairs(R.Marks()) do
      if d.up and z >= 1.5 or z >= RARE_LEAST then
        if d.sheet ~= sheet then
          d.u, d.v = At.Spot(d.m, d.x / 100, d.y / 100)
          if d.u or Answers(d.m) then d.sheet = sheet end
        end
        if d.u and abs((d.u - view.x) * kx) < vw / 2 + 12 and abs((d.v - view.y) * ky) < vh / 2 + 12 then
          n = n + 1
          local p = rarePins[n] or NewPin()
          rarePins[n] = p
          if p.of ~= d or p.up ~= d.up then
            p.of, p.up = d, d.up
            Put({ t = d.t, lines = d.lines, m = d.m, x = d.x / 100, y = d.y / 100, src = d }, d.u, d.v, d.size + 1, d.color, NS.MEDIA .. "pin_rare.png", nil, 0, p)
            if p.SetFrameLevel and lay.pins.GetFrameLevel then p:SetFrameLevel(lay.pins:GetFrameLevel() + (d.up and 3 or 1)) end
          end
          Set(p, d.u, d.v, true, 12)
        end
      end
    end
  end
  for k = n + 1, #rarePins do rarePins[k]:Hide() end
end
local questItems, questAt
local function Pins()
  pinN = 0
  local now = GetTime()
  if NS.QuestPins and (not questAt or now - questAt > 6 or NS.QuestPins.Shown()) then
    local ok, list = pcall(NS.QuestPins.ForAtlas)
    questItems, questAt = ok and list or {}, now
  end
  -- flight masters, boats, doors, books (Settings: On the world map)
  for _, d in ipairs(List(NS.MapPins and NS.MapPins.items)) do
    local u, v = At.Spot(d.m, d.x / 100, d.y / 100)
    local c = d.color or GOLD
    Put({ t = d.t, lines = d.lines, m = d.m, x = d.x / 100, y = d.y / 100, src = d, icon = d.icon, coords = d.coords }, u, v, (d.size or 16) + 1, c,
        d.icon or d.tex or (NS.MEDIA .. "pin_" .. d.glyph .. ".png"), nil, d.least or 3)
  end
  -- quests (not where a stop of the route stands: its number would be under the mark)
  local at = {}
  for _, s in ipairs(List(NS.cdb.route and NS.cdb.route.enabled and NS.Route and NS.Route.stops)) do
    local u, v = At.Point(s.wx, s.wy, s.inst)
    if u then at[#at + 1] = { u, v } end
  end
  for _, d in ipairs(List(questItems)) do
    local u, v = At.Spot(d.m, d.x, d.y)
    for _, s in ipairs(at) do if u and abs(s[1] - u) < 0.0006 and abs(s[2] - v) < 0.0009 then u = nil end end
    Put({ t = d.t, lines = d.lines, m = d.m, x = d.x, y = d.y }, u, v, min(18, d.size), d.c or YELLOW, NS.MEDIA .. "pin_" .. d.glyph .. ".png", nil, 6)
  end
  -- a creature you're farming: all its spots (Hunt.lua)
  for _, d in ipairs(List(NS.Hunt and NS.Hunt.items)) do
    local u, v = At.Spot(d.m, d.x / 100, d.y / 100)
    Put({ t = d.t, lines = d.lines, m = d.m, x = d.x / 100, y = d.y / 100, src = d }, u, v, d.size + 1, d.color, d.tex, nil, 0)
  end
  -- your stars (right-click takes one away)
  for _, k in ipairs(List(NS.cdb.markers)) do
    if Num(k.mapID) and Num(k.x) and Num(k.y) then
      local u, v = At.Spot(k.mapID, k.x, k.y)
      Put({ t = k.title, lines = { k.note }, m = k.mapID, x = k.x, y = k.y, rightText = "remove this star", right = function()
            if NS.Markers and NS.Markers.Remove then NS.Markers.Remove(k) end
            At.Redraw()
          end }, u, v, 17, STAR, NS.MEDIA .. "star.png", nil, 0)
    end
  end
  -- the route's stops, the next one last (on top)
  local stops = List(NS.cdb.route and NS.cdb.route.enabled and NS.Route and NS.Route.stops)
  for i = #stops, 1, -1 do
    local s = stops[i]
    local u, v = At.Point(s.wx, s.wy, s.inst)
    if not u then u, v = At.Spot(s.m, s.x, s.y) end
    local k = s.node and s.node.kind
    local c = i == 1 and GOLD or k == "pickup" and YELLOW or k == "turnin" and GREEN or k == "obj" and ORANGE or BLUE
    Put({ t = i .. ". " .. (NS.XPRun and NS.XPRun.Text(s) or "stop"), lines = { k == "obj" and s.node.quest and s.node.quest.title or nil }, m = s.m, x = s.x, y = s.y, stop = true },
      u, v, i == 1 and 24 or 20, c, nil, tostring(i), 0)
  end
  for k = pinN + 1, #pins do pins[k]:Hide() end
end

---------------------------------------------------------------------------
-- Putting it all in place
---------------------------------------------------------------------------
local labels = {}
local function Place()
  local s = S * view.z
  plane:SetScale(s)
  plane:ClearAllPoints()
  plane:SetPoint("TOPLEFT", f, "CENTER", -view.x * W, view.y * H)
  if lay.zoomed ~= view.z then
    for k = 1, used do lines[k]:SetThickness(lines[k].thick / s) end
    lay.zoomed = view.z
  end
  local kx, ky = W * s, H * s
  local function Set(o, u, v, ok, margin)
    local x, y = (u - view.x) * kx, (v - view.y) * ky
    if ok and abs(x) < vw / 2 + margin and abs(y) < vh / 2 + margin then
      o:ClearAllPoints()
      o:SetPoint("CENTER", f, "CENTER", x, -y)
      o:Show()
    else
      o:Hide()
    end
  end
  for k = 1, pinN do local p = pins[k]; Set(p, p.u, p.v, (Wide() or view.z) >= p.least, 12) end
  RarePins(Set)
  local a = isle and 0 or min(Ease(view.z, 1.5, 2.3), 1 - Ease(view.z, 9, 14)) -- (the world's zone names)
  for k, m in ipairs(order) do
    local l, z = labels[k], zones[m]
    if not l then
      l = lay.labels:CreateFontString(nil, "OVERLAY")
      if not pcall(l.SetFont, l, "Fonts\\MORPHEUS.TTF", 13, "OUTLINE") and l.SetFontObject then l:SetFontObject("GameFontNormal") end
      l:SetJustifyH("CENTER")
      l:SetText(z.name)
      labels[k] = l
    end
    if z.any then l:SetTextColor(1, 0.93, 0.74, a) else l:SetTextColor(0.80, 0.70, 0.54, a * 0.85) end
    Set(l, z.nx, z.ny, a > 0.02, 60)
  end
end

local function You()
  local hbd = NS.HBD()
  local u, v
  if hbd then u, v = At.Point(hbd:GetPlayerWorldPosition()) end
  if not u then f.you:Hide() return end
  local s = S * view.z
  local x, y = (u - view.x) * W * s, (v - view.y) * H * s
  if abs(x) > vw / 2 or abs(y) > vh / 2 then f.you:Hide() return end
  f.you:ClearAllPoints()
  f.you:SetPoint("CENTER", f, "CENTER", x, -y)
  local face = GetPlayerFacing and GetPlayerFacing()
  if Num(face) and f.you.tex.SetRotation then f.you.tex:SetRotation(face) end
  f.you:Show()
end

-- the zone and the spot under the pointer
function At.Under(u, v)
  local hbd = NS.HBD()
  if isle then -- a sheet of its own: its map, or a zone on it
    if not (u and v and u >= 0 and u <= 1 and v >= 0 and v <= 1) then return nil end
    local good, info = pcall(C_Map.GetMapInfoAtPosition, isle.m, u, v)
    if good and type(info) == "table" and info.mapID and info.mapID ~= isle.m and hbd then
      local ok, wx, wy = pcall(hbd.GetWorldCoordinatesFromZone, hbd, u, v, isle.m)
      local ok2, zx, zy
      if ok and wx then ok2, zx, zy = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, wx, wy, info.mapID) end
      return info.mapID, info.name, ok2 and Num(zx) or nil, ok2 and Num(zy) or nil
    end
    return isle.m, isle.name, u, v
  end
  local w = hbd and hbd.worldMapData
  for cont, inst in pairs(CONTS) do
    local d = type(w) == "table" and w[inst]
    if d then
      local wx, wy = d[3] - u * d[1], d[4] - v * d[2]
      local ok, x, y = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, wx, wy, cont)
      if ok and Num(x) and Num(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (inst == 1) == (u < 0.48) then
        local good, info = pcall(C_Map.GetMapInfoAtPosition, cont, x, y)
        if good and type(info) == "table" and info.mapID and info.mapID ~= cont then
          local _, zx, zy = pcall(hbd.GetZoneCoordinatesFromWorld, hbd, wx, wy, info.mapID)
          return info.mapID, info.name, Num(zx), Num(zy)
        end
        return cont
      end
    end
  end
end

local slow, info = 0, 0
local function Tick(_, dt)
  dt = min(0.1, dt or 0.02)
  local g = view.glide
  if g then
    g.t = min(1, g.t + dt / g.d)
    local e = g.t * g.t * (3 - 2 * g.t)
    view.z = exp(log(g.z0) + (log(g.z1) - log(g.z0)) * e)
    local k = abs(1 / g.z0 - 1 / g.z1) > 1e-6 and (1 / view.z - 1 / g.z1) / (1 / g.z0 - 1 / g.z1) or 1 - e
    view.x, view.y = g.x1 + (g.x0 - g.x1) * k, g.y1 + (g.y0 - g.y1) * k
    if g.t >= 1 then view.glide = nil; view.x, view.y, view.z = g.x1, g.y1, g.z1 end
    dirty = true
  elseif abs(log(view.tz / view.z)) > 0.0015 then
    view.z = exp(log(view.z) + (log(view.tz) - log(view.z)) * (1 - exp(-dt * SPEED)))
    if abs(log(view.tz / view.z)) <= 0.0015 then view.z = view.tz end
    if view.ax then view.x, view.y = view.ax - (view.ox or 0) / (W * S * view.z), view.ay - (view.oy or 0) / (H * S * view.z) end
    dirty = true
  end
  if view.drag then
    local ox, oy = Cursor()
    local dx, dy = ox - view.drag.ox, oy - view.drag.oy
    if abs(dx) + abs(dy) > 4 then view.drag.moved = true end
    if view.drag.moved then
      view.x, view.y = view.drag.x - dx / (W * S * view.z), view.drag.y - dy / (H * S * view.z)
      dirty = true
    end
    if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then view.drag = nil end
  end
  slow = slow + dt
  if slow > 1.5 then
    slow = 0
    NS.Safe("map lines", Lines)
    NS.Safe("map pins", Pins)
    dirty = true
  end
  if dirty then
    dirty = false
    Clamp()
    Ground()
    Real()
    Place()
  end
  You()
  info = info + dt
  if info > 0.12 then
    info = 0
    local text = ""
    if f:IsMouseOver() then
      local u, v = At2(Cursor())
      local _, name, zx, zy = At.Under(u, v)
      if name then text = name .. (zx and zy and zx >= 0 and zx <= 1 and zy >= 0 and zy <= 1 and string.format("  %.1f, %.1f", zx * 100, zy * 100) or "") end
    end
    f.info:SetText(text)
  end
end

function At.Wheel(delta)
  local ox, oy = Cursor()
  At.Zoom(delta, ox, oy)
end

local function Click(button)
  if button == "RightButton" then
    if isle then
      if view.z > 1.06 then At.GlideTo(isle.m) else At.Hide() end
      return
    end
    if view.z > 3 then At.GlideTo(view.x < 0.48 and 1414 or 1415)
    elseif view.z > 1.06 then At.Glide(0.5, 0.5, 1)
    else At.Hide() end
    return
  end
  if view.z < 9 and not isle then -- into the zone under the pointer
    local u, v = At2(Cursor())
    local m = At.Under(u, v)
    if m and At.Rect(m) and not CONTS[m] then At.GlideTo(m) end
  end
end

local function Make()
  local map = WorldMapFrame
  local box = map and map.ScrollContainer
  if not box then return false end
  f = CreateFrame("Frame", "SunstoneAtlasFrame", map)
  f:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  f:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
  if f.SetClipsChildren then f:SetClipsChildren(true) end
  f:EnableMouse(true)
  f:EnableMouseWheel(true)
  local back = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  back:SetAllPoints()
  back:SetColorTexture(0.12, 0.08, 0.05, 1)
  plane = CreateFrame("Frame", nil, f)
  plane:SetSize(W, H)
  plane:SetPoint("TOPLEFT", f, "CENTER", 0, 0)
  lay = { conts = {}, isles = {} }
  local base = Num(f:GetFrameLevel()) or 1
  lay.level = base
  plane:SetFrameLevel(base + 1)
  local keep = isle -- (the world's own pictures go where they are on the world sheet)
  isle = nil
  lay.world = Sheet(plane, base + 2)
  Tiles(lay.world, WORLD)
  for m in pairs(CONTS) do
    lay.conts[m] = Sheet(plane, base + 3)
    lay.conts[m].a = 0
    Cut(lay.conts[m], m, m == 1414 and "softr.png" or "softl.png") -- (fading into the world's sea toward the other continent)
    Tiles(lay.conts[m], m)
  end
  isle = keep
  lay.shadeOn = Sheet(plane, base + 4)
  lay.shade = lay.shadeOn:CreateTexture(nil, "BACKGROUND")
  lay.shade:SetPoint("TOPLEFT", plane, "TOPLEFT", -W, H)
  lay.shade:SetPoint("BOTTOMRIGHT", plane, "BOTTOMRIGHT", W, -H)
  lay.shade:SetColorTexture(0.16, 0.10, 0.04, 1)
  lay.base, lay.land = base + 5, base + 6
  lay.real = Sheet(plane, base + 7, plane) -- (the game's map of a city below it goes over it: base + 8)
  local sea = lay.real:CreateTexture(nil, "BACKGROUND", nil, -8)
  sea:SetPoint("TOPLEFT", plane, "TOPLEFT", -W, H)
  sea:SetPoint("BOTTOMRIGHT", plane, "BOTTOMRIGHT", W, -H)
  sea:SetColorTexture(0.01, 0.01, 0.015, 1)
  lay.real:Hide()
  lay.lines = Sheet(plane, base + 9, plane)
  lay.labels = Sheet(f, base + 10)
  lay.pins = Sheet(f, base + 11)
  local you = CreateFrame("Frame", nil, f)
  you:SetSize(30, 30)
  you:SetFrameLevel(base + 30)
  you.tex = you:CreateTexture(nil, "OVERLAY")
  you.tex:SetAllPoints()
  you.tex:SetTexture(NS.MEDIA .. "you.png")
  f.you = you
  local top = Sheet(f, base + 40)
  f.info = top:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.info:SetPoint("BOTTOMLEFT", 12, 12)
  f.info:SetShadowOffset(1, -1)
  local function Button(text, w, x, fn)
    local b = NS.Button(top, text, w, fn)
    b:SetPoint("BOTTOMRIGHT", x, 8)
    return b
  end
  f.been = Button("", 118, -10, function() if NS.Track then NS.Track.Set(not NS.Track.On()) end end)
  f.route = Button("", 124, -133, function() if NS.MapView then NS.MapView.NextLineMode() end end)
  Button("My route", 70, -262, function() At.FitRoute() end)
  Button("Me", 36, -337, function() At.FitMe() end)
  Button("The game's map", 108, -378, function() At.Hide() end)
  if NS.Terrain then
    f.landb = Button("", 150, -10, function()
      NS.db.atlasLand = NEXT_LAND[At.LandMode()]
      dirty = true
      At.Buttons()
    end)
    f.landb:ClearAllPoints()
    f.landb:SetPoint("BOTTOMRIGHT", -10, 34)
  end
  f:SetScript("OnMouseWheel", function(_, delta) At.Wheel(delta) end)
  f:SetScript("OnMouseDown", function(_, button)
    if button == "LeftButton" then
      view.glide = nil
      view.tz = view.z
      local ox, oy = Cursor()
      view.drag = { ox = ox, oy = oy, x = view.x, y = view.y }
    end
  end)
  f:SetScript("OnMouseUp", function(_, button)
    local d = view.drag
    view.drag = nil
    if button == "LeftButton" and d and d.moved then return end
    NS.Safe("map click", Click, button)
  end)
  f:SetScript("OnUpdate", function(_, dt) NS.Safe("smooth map", Tick, f, dt) end)
  f:SetScript("OnHide", function() view.drag = nil; GameTooltip:Hide() end)
  f:SetScript("OnSizeChanged", function() At.Size() end)
  f:Hide()
  return true
end

function At.Buttons()
  if not f then return end
  local V, Tk = NS.MapView, NS.Track
  f.route:SetText("Route: " .. (V and V.LINE_NAME[V.LineMode()] or "?"))
  f.route:SetActive(V and V.LineMode() ~= "off")
  f.been:SetText(Tk and Tk.On() and "Where I've been: on" or "Where I've been: off")
  f.been:SetActive(Tk and Tk.On())
  if f.landb then
    f.landb:SetText("Land: " .. LANDS[At.LandMode()])
    f.landb:SetActive(At.LandMode() ~= "off")
  end
end
function At.Redraw()
  if not (f and f:IsShown()) then return end
  NS.Safe("map lines", Lines)
  NS.Safe("map pins", Pins)
  At.Buttons()
  dirty = true
end

function At.Size()
  vw, vh = Num(f:GetWidth()) or W, Num(f:GetHeight()) or H
  if vw < 50 or vh < 50 then vw, vh = W, H end
  S = min(vw / W, vh / H)
  lay.zoomed, dirty = nil, true
end
function At.Shown() return f ~= nil and f:IsShown() == true end
local function Frame(want) -- switch to the world sheet (nil) or one of its own; -> whether it changed
  local changed = (want and want.m) ~= (isle and isle.m)
  if changed then
    isle = want
    isleRects = {}
    dirty = true
  end
  if lay then
    if changed then lay.zoomed = nil end
    if want and not lay.isles[want.m] then
      local s = Sheet(plane, lay.level + 3)
      Tiles(s, want.m, true)
      lay.isles[want.m] = s
    end
  end
  return changed
end
-- Lays the sheet over the map, starting from just what the map shows
function At.Show(mapID)
  mapID = mapID or WORLD
  local want = not OnWorld(mapID) and IsleFor(mapID) or nil
  if not want and not OnWorld(mapID) then return false end
  if not f and not Make() then return false end
  local changed = Frame(want)
  local x, y, z = At.Fit(mapID)
  if not x then return false end
  local strata = WorldMapFrame.GetFrameStrata and WorldMapFrame:GetFrameStrata()
  if strata == "FULLSCREEN" or strata == "FULLSCREEN_DIALOG" then pcall(f.SetFrameStrata, f, "FULLSCREEN_DIALOG") else pcall(f.SetFrameStrata, f, "DIALOG") end
  At.Size()
  if not isle then Zones() end
  if changed and At.Shown() then view.x, view.y, view.z, view.tz, view.glide, view.ax = x, y, z, z, nil, nil end
  if not At.Shown() then
    view.x, view.y, view.z, view.tz, view.glide, view.ax = x, y, z, z, nil, nil
    f:Show()
    for _, zn in pairs(zones) do zn.stale = true end
  end
  lay.zoomed = nil
  At.Redraw()
  return true
end
function At.Hide() if f then f:Hide() end end

-- Pressing M: the smooth map opens with you in the middle, at the zoom that fits your zone (scroll out from there).
-- Inside a dungeon, with MapUtils, or with "Open on where you are" off, the game's own map opens as before.
local opened -- { id, t }: the map the game settled on as it opened, so that isn't taken as you picking a map
function At.OnMeOn(m) return At.Allowed(m) and not (NS.db and NS.db.atlasOnMe == false) end
function At.OpenOnMe()
  if At.Shown() then return false end
  if IsInInstance and IsInInstance() then return false end
  local hbd = NS.HBD()
  if not hbd then return false end
  local map = WorldMapFrame
  local id = map and map.GetMapID and map:GetMapID()
  local px, py, pinst = hbd:GetPlayerWorldPosition()
  local _, _, zone = hbd:GetPlayerZonePosition()
  -- off the world map (Zephras Isle): its own sheet, you in the middle, close in
  local home = pinst ~= 0 and pinst ~= 1 and IsleFor(id) or nil -- (only when the game's map opened on it)
  if pinst ~= 0 and pinst ~= 1 then
    if not home or home.inst ~= pinst or not At.OnMeOn(home.m) or not At.Show(home.m) then return false end
    local u, v = At.Point(px, py, pinst)
    if not u then At.Hide() return false end
    local z = min(Top(), 2.5)
    view.x, view.y, view.z, view.tz, view.glide, view.ax = u, v, z, z, nil, nil
    lay.zoomed, dirty = nil, true
    opened = { id = id, t = GetTime and GetTime() or 0 }
    At.Redraw()
    return true
  end
  if not At.OnMeOn(id) then return false end
  if lay then Frame(nil) end
  local u, v = At.Point(px, py, pinst)
  if not u then return false end
  local z
  for _, m in ipairs({ zone, id }) do
    if not z and m and m ~= WORLD and not CONTS[m] and At.Rect(m) then local _, _, fz = At.Fit(m); z = fz end
  end
  z = max(4, min(MAXZ, z or 22))
  if not At.Show(id and At.Rect(id) and id or WORLD) then return false end
  view.x, view.y, view.z, view.tz, view.glide, view.ax = u, v, z, z, nil, nil
  lay.zoomed, dirty = nil, true
  opened = { id = id, t = GetTime and GetTime() or 0 }
  At.Redraw()
  return true
end

function At.FitMe()
  local hbd = NS.HBD()
  local u, v
  if hbd then u, v = At.Point(hbd:GetPlayerWorldPosition()) end
  if u then At.Glide(u, v, max(isle and 2.5 or 22, view.z)) end
end
function At.FitRoute()
  local l, t, r, b
  local function Add(u, v)
    if not u then return end
    l, r, t, b = min(l or u, u), max(r or u, u), min(t or v, v), max(b or v, v)
  end
  for _, s in ipairs(List(NS.Route and NS.Route.stops)) do
    local u, v = At.Point(s.wx, s.wy, s.inst)
    Add(u, v)
  end
  local hbd = NS.HBD()
  if hbd then Add(At.Point(hbd:GetPlayerWorldPosition())) end
  if not l then return end
  At.Glide((l + r) / 2, (t + b) / 2, max(1, min(45, 0.82 / max(r - l, b - t, 0.012))))
end
-- the sheet a place is on (its own for Zephras Isle, else the world), laid over the map
local function ShowFor(m)
  if not m then return false end
  if IsleFor(m) then return At.Show(m) end
  if not OnWorld(m) then return false end
  local id = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  if id and OnWorld(id) and At.Show(id) then return true end
  return At.Show(m)
end
local function Showable(m) return m ~= nil and (OnWorld(m) or IsleFor(m) ~= nil) end
-- you and a place, both in view (the way there)
function At.FitTo(m, x, y)
  if not Showable(m) or not WorldMapFrame or not WorldMapFrame:IsShown() or not ShowFor(m) then return false end
  local u, v = At.Spot(m, x, y)
  if not u then return false end
  local hbd = NS.HBD()
  local pu, pv
  if hbd then pu, pv = At.Point(hbd:GetPlayerWorldPosition()) end
  if not pu then At.Glide(u, v, 30, 0.9) return true end
  At.Glide((u + pu) / 2, (v + pv) / 2, max(1, min(40, 0.72 / max(abs(u - pu), abs(v - pv), 0.012))), 0.9)
  return true
end
-- The Map button on a row: opens the map with you and the place both in view (the place ringed: MapPins.Look)
function At.Look(m, x, y)
  if not Showable(m) or not WorldMapFrame then return false end
  if not WorldMapFrame:IsShown() then
    if InCombatLockdown and InCombatLockdown() then
      NS.Print("the game doesn't let addons open the map in combat: press M, then try again.")
      return false
    end
    if ToggleWorldMap then pcall(ToggleWorldMap) end
  end
  return At.FitTo(m, x, y)
end
-- Opens the map fitted to a set of spots ({ m, x, y (0-100) }): every spot of an herb on your continent, say
function At.FitSpots(list)
  if not WorldMapFrame or #list == 0 then return false end
  if not WorldMapFrame:IsShown() then
    if InCombatLockdown and InCombatLockdown() then
      NS.Print("the game doesn't let addons open the map in combat: press M, then try again.")
      return false
    end
    if ToggleWorldMap then pcall(ToggleWorldMap) end
  end
  if not WorldMapFrame:IsShown() or not ShowFor(list[1].m) then return false end
  local l, t, r, b
  for _, s in ipairs(list) do
    local u, v = At.Spot(s.m, s.x / 100, s.y / 100)
    if u then l, r, t, b = min(l or u, u), max(r or u, u), min(t or v, v), max(b or v, v) end
  end
  if not l then return false end
  At.Glide((l + r) / 2, (t + b) / 2, max(1, min(45, 0.8 / max(r - l, (b - t) * H / W, 0.012))), 0.9)
  return true
end
-- Opens the map on a place and zooms into it (the route's stops, from Sunstone's window)
function At.Focus(m, x, y, zoom)
  if not Showable(m) or not WorldMapFrame then return false end
  if not WorldMapFrame:IsShown() then
    if InCombatLockdown and InCombatLockdown() then
      NS.Print("the game doesn't let addons open the map in combat: press M, then try again.")
      return false
    end
    if ToggleWorldMap then pcall(ToggleWorldMap) end
  end
  if not WorldMapFrame:IsShown() or not ShowFor(m) then return false end
  local u, v = At.Spot(m, x, y)
  if not u then return false end
  At.Glide(u, v, isle and min(Top(), 4) or zoom or 34, 0.9)
  return true
end

---------------------------------------------------------------------------
-- Taking over from the game's map: a turn of the wheel, or dragging it
---------------------------------------------------------------------------
local function CanOpen()
  local map = WorldMapFrame
  local id = map and map.GetMapID and map:GetMapID()
  if not (id and At.Allowed(id)) then return nil end
  -- zoomed into the game's own map (where it allows that): left alone
  return Showable(id) and id or nil
end
function At:Init()
  local map = WorldMapFrame
  local box = map and map.ScrollContainer
  if not box then return end
  if box.HookScript then
    pcall(box.EnableMouseWheel, box, true)
    pcall(box.HookScript, box, "OnMouseWheel", function(_, delta)
      if At.Shown() then return end
      local id = CanOpen()
      if id then NS.Safe("smooth map", function() if At.Show(id) then At.Wheel(delta) end end) end
    end)
    local from
    pcall(box.HookScript, box, "OnMouseDown", function(_, button)
      if button == "LeftButton" then local x, y = GetCursorPosition(); from = { x, y } end
    end)
    pcall(box.HookScript, box, "OnMouseUp", function() from = nil end)
    pcall(box.HookScript, box, "OnUpdate", function()
      if not from or At.Shown() then return end
      if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then from = nil return end
      local x, y = GetCursorPosition()
      if abs(x - from[1]) + abs(y - from[2]) > 14 then
        from = nil
        local id = CanOpen()
        if id then
          NS.Safe("smooth map", function()
            if At.Show(id) then
              local ox, oy = Cursor()
              view.drag = { ox = ox, oy = oy, x = view.x, y = view.y, moved = true }
            end
          end)
        end
      end
    end)
  end
  map:HookScript("OnHide", function() At.Hide() end)
  map:HookScript("OnShow", function() NS.Safe("smooth map", At.OpenOnMe) end)
  if map.OnMapChanged then
    hooksecurefunc(map, "OnMapChanged", function()
      if not At.Shown() then return end
      local id = map.GetMapID and map:GetMapID()
      -- (the game settling on your own zone as the map opens: you stay in the middle)
      if opened and id == opened.id and GetTime and GetTime() - opened.t < 0.5 then return end
      if not (id and At.Allowed(id) and Showable(id)) then At.Hide() return end
      local want = not OnWorld(id) and IsleFor(id) or nil
      if (want and want.m) ~= (isle and isle.m) then -- onto the other sheet
        if not At.Show(id) then At.Hide() end
        return
      end
      if not At.GlideTo(id) then At.Hide() end
    end)
  end
  NS.On("MAP_EXPLORATION_UPDATED", function()
    for _, z in pairs(zones) do z.stale = true end
    dirty = true
  end)
  NS.Setting("On the world map", "Smooth map", "The wheel zooms and dragging moves one seamless map of the world, in the game's own style. Zoomed in, it shows the real land from above, caves included (the Land button at the bottom of the map). With MapUtils on, only where MapUtils has no map (Zephras Isle), unless you turn on the next one.", function() return not (NS.db and NS.db.atlas == false) end,
    function(v)
      NS.db.atlas = v and true or false
      if not v then At.Hide() end
    end)
  NS.Setting("On the world map", "Smooth map with MapUtils too", "Sunstone's smooth map everywhere even with the MapUtils addon on. Off: MapUtils keeps the map wherever it has one. Nothing to do if you don't use MapUtils.", function() return NS.db ~= nil and NS.db.atlasOver == true end,
    function(v)
      NS.db.atlasOver = v and true or nil
      if not v then At.Hide() end
    end)
  NS.Setting("On the world map", "Open on where you are", "M opens the smooth map with you in the middle, at your zone's size; scroll out from there. Off: the game's own map opens, as before (a turn of the wheel still brings the smooth map).", function() return not (NS.db and (NS.db.atlas == false or NS.db.atlasOnMe == false)) end,
    function(v) NS.db.atlasOnMe = v and true or false end)
end
