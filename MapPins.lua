-- Sunstone: more on the game's world map. Flight masters (the ones you haven't learned stand out), boats and zeppelins with where
-- they go, dungeon doors, library books you haven't handed in, spirit healers, and each zone's levels on the continent map. Click a pin for the
-- arrow. Each kind can be switched off (Guide, Settings).
-- Data: TravelData.lua and Data.lua (OneForAll's, with permission), DungeonData.lua. Information only.

local _, NS = ...
local Mp = NS.Module("MapPins")
NS.MapPins = Mp
local C = NS.C

local REF = "SunstoneMapPins"
local pool, levelPool = {}, {}
local floor = math.floor

Mp.LAYERS = {
  { "flights", "Flight masters", "Yours in gold, the ones you haven't learned yet in red.", true },
  { "boats", "Boats, zeppelins and the tram", "And where each goes.", true },
  { "doors", "Dungeon and raid doors", "With their levels.", true },
  { "books", "Library Books", "The ones you haven't picked up or handed in (gold; red in the other side's lands).", true },
  { "spirits", "Spirit healers", "The graveyards where a ghost can come back to life.", true },
  { "rares", "Rare creatures", "Silver where one is known to spawn; the mark turns purple when it's up and your game can see it.", true },
  { "levels", "Zone levels", "On the continent map.", true },
}

function Mp.On(key)
  local t = NS.db and NS.db.mapPins
  if type(t) == "table" and t[key] ~= nil then return t[key] end
  for _, l in ipairs(Mp.LAYERS) do if l[1] == key then return l[4] end end
end
function Mp.Set(key, on)
  NS.db.mapPins = type(NS.db.mapPins) == "table" and NS.db.mapPins or {}
  NS.db.mapPins[key] = on and true or false
  NS.Safe("map pins", Mp.Draw)
end

local GOLD, RED, BLUE = { 0.98, 0.78, 0.25 }, { 0.90, 0.40, 0.30 }, { 0.55, 0.75, 0.95 }

local used = 0
function Mp.NewPin()
  local p = CreateFrame("Button", nil, UIParent)
  p:SetSize(16, 16)
  p.rim = p:CreateTexture(nil, "BACKGROUND")
  p.rim:SetAllPoints()
  p.rim:SetTexture(NS.MEDIA .. "dot.png")
  p.bg = p:CreateTexture(nil, "BORDER")
  p.bg:SetPoint("TOPLEFT", 1.2, -1.2)
  p.bg:SetPoint("BOTTOMRIGHT", -1.2, 1.2)
  p.bg:SetTexture(NS.MEDIA .. "dot.png")
  p.bg:SetVertexColor(0.09, 0.065, 0.05, 1)
  p.glyph = p:CreateTexture(nil, "ARTWORK")
  p.glyph:SetPoint("TOPLEFT", 2.5, -2.5)
  p.glyph:SetPoint("BOTTOMRIGHT", -2.5, 2.5)
  p:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  p:SetScript("OnEnter", function(self)
    local d = self.data
    if not d then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.t, C.accent[1], C.accent[2], C.accent[3])
    for _, l in ipairs(d.lines or {}) do
      local text = type(l) == "function" and l(d) or l
      if type(text) == "string" then GameTooltip:AddLine(text, C.text[1], C.text[2], C.text[3], true) end
    end
    GameTooltip:AddLine("Click: point the arrow here." .. Mp.RightText(d), C.dim[1], C.dim[2], C.dim[3], true)
    GameTooltip:Show()
  end)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  p:SetScript("OnClick", function(self, button)
    local d = self.data
    if not d then return end
    if button == "RightButton" then
      Mp.Right(d)
      return
    end
    NS.Arrow.Go(d.m, d.x / 100, d.y / 100, d.t, d.hunt)
    NS.Print("arrow set to " .. d.t .. ".")
  end)
  return p
end
local function Pin()
  used = used + 1
  pool[used] = pool[used] or Mp.NewPin()
  return pool[used]
end

---------------------------------------------------------------------------
-- Pins you hide one by one (right-click), and what a right-click does
---------------------------------------------------------------------------
local function Hidden() NS.db.pinsHidden = type(NS.db.pinsHidden) == "table" and NS.db.pinsHidden or {} return NS.db.pinsHidden end
function Mp.HideKey(kind, m, x, y) return string.format("%s@%d:%d:%d", kind, m, floor(x * 10 + 0.5), floor(y * 10 + 0.5)) end
function Mp.IsHidden(key) return key ~= nil and Hidden()[key] ~= nil end
function Mp.Hide(key, title)
  Hidden()[key] = title or "a pin"
  NS.Print((title or "that pin") .. " is hidden on the map (/sun pins: Map markers, to show it again).")
  NS.Safe("map pins", Mp.Draw)
  if NS.Atlas and NS.Atlas.Redraw and NS.Atlas.Shown and NS.Atlas.Shown() then NS.Atlas.Redraw() end
end
function Mp.Unhide(key)
  Hidden()[key] = nil
  NS.Safe("map pins", Mp.Draw)
end
-- right-click: the pin's own action (a dungeon's page); else hide it. Shift-right-click always hides.
function Mp.RightText(d)
  if d.right and d.hide then return " Right-click: " .. (d.rightText or "more") .. ". Shift-right-click: hide this one." end
  if d.right then return " Right-click: " .. (d.rightText or "more") .. "." end
  if d.hide then return " Right-click: hide this one." end
  return ""
end
function Mp.Right(d)
  if d.right and not (d.hide and IsShiftKeyDown and IsShiftKeyDown()) then NS.Safe("map pin", d.right) return end
  if d.hide then Mp.Hide(d.hide, d.t) end
end

-- d: { m, x, y (0-100), t, lines, glyph (media pin_<glyph>.png) or tex (a texture) or icon (a game icon, with coords), color, size,
--      right, rightText, hide (its key for hiding it), least (the smooth map's zoom before it shows) }
Mp.items = {}
-- a mark without the round frame (d.bare: a dungeon's portal, a rare's skull): its picture is the whole pin
function Mp.Bare(p, bare, inset)
  if p.bare == bare then return end
  p.bare = bare
  if bare then p.rim:Hide(); p.bg:Hide() else p.rim:Show(); p.bg:Show() end
  p.glyph:ClearAllPoints()
  p.glyph:SetPoint("TOPLEFT", bare and 0 or inset, bare and 0 or -inset)
  p.glyph:SetPoint("BOTTOMRIGHT", bare and 0 or -inset, bare and 0 or inset)
end
function Mp.Dress(p, d) -- a pin's look
  p.data = d
  Mp.Bare(p, d.bare or false, 2.5)
  p:SetSize(d.size or 16, d.size or 16)
  local c = d.color or GOLD
  if d.icon then
    p.glyph:SetTexture(d.icon)
    local t = d.coords
    if t then p.glyph:SetTexCoord(t[1], t[2], t[3], t[4]) else p.glyph:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    p.glyph:SetVertexColor(1, 1, 1, 1)
  else
    p.glyph:SetTexture(d.tex or (NS.MEDIA .. "pin_" .. d.glyph .. ".png"))
    p.glyph:SetTexCoord(0, 1, 0, 1)
    p.glyph:SetVertexColor(c[1], c[2], c[3], 1)
  end
  p.rim:SetVertexColor(c[1] * 0.75, c[2] * 0.75, c[3] * 0.75, 1)
  p:Show()
end
local function Put(pins, d, flag)
  Mp.items[#Mp.items + 1] = d -- (the smooth map shows the same)
  local p = Pin()
  Mp.Dress(p, d)
  pins:AddWorldMapIconMap(REF, p, d.m, d.x / 100, d.y / 100, flag)
end
Mp.Put = Put

---------------------------------------------------------------------------
-- Kinds you switch on one by one (Map markers): each profession's trainers, each class's trainers, where each herb and vein grows
---------------------------------------------------------------------------
Mp.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
Mp.IsClass = {}
for _, c in ipairs(Mp.CLASSES) do Mp.IsClass[c] = true end
function Mp.ProfIcon(name)
  for _, p in ipairs(NS.Professions and NS.Professions.LIST or {}) do if p[1]:lower() == name then return p[2] end end
end
function Mp.ClassIcon(class) return "Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower() end
function Mp.ClassName(class)
  local n = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
  return n or (class:sub(1, 1) .. class:sub(2):lower())
end
function Mp.NodeIcon(name)
  local n = type(_G.SunstoneNodes) == "table" and _G.SunstoneNodes[name]
  local id = n and n.i
  local icon = id and (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or GetItemIcon and GetItemIcon(id))
  return icon or (n and n.k == "m" and "Interface\\Icons\\Trade_Mining" or "Interface\\Icons\\Spell_Nature_NatureTouchGrow")
end
-- the herbs and veins that grow where you're asking about: names, herbs first then veins, by name
function Mp.Nodes(kind)
  local out = {}
  for name, n in pairs(type(_G.SunstoneNodes) == "table" and _G.SunstoneNodes or {}) do
    if not kind or n.k == kind then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end
-- the spots of one herb or vein in one zone: { { x, y } (0-100) }
function Mp.Spots(name, m)
  local n = type(_G.SunstoneNodes) == "table" and _G.SunstoneNodes[name]
  local s = n and n[m]
  local out = {}
  for a, b in (type(s) == "string" and s or ""):gmatch("(%d%d%d)(%d%d%d)") do out[#out + 1] = { tonumber(a) / 10, tonumber(b) / 10 } end
  return out
end
-- every spot of one herb or vein, in the world: { m, x, y (0-100), wx, wy, inst }
function Mp.AllSpots(name)
  local hbd, out = NS.HBD(), {}
  local n = type(_G.SunstoneNodes) == "table" and _G.SunstoneNodes[name] or {}
  for m in pairs(n) do
    if type(m) == "number" then
      for _, s in ipairs(Mp.Spots(name, m)) do
        local wx, wy, inst
        if hbd then wx, wy, inst = hbd:GetWorldCoordinatesFromZone(s[1] / 100, s[2] / 100, m) end -- (not `hbd and ...`: one value)
        if wx then out[#out + 1] = { m = m, x = s[1], y = s[2], wx = wx, wy = wy, inst = inst } end
      end
    end
  end
  return out
end

-- The best places to gather one: the most spots close together. Takes the spot with the most others within `r` yards, then the
-- next best away from it, and so on. -> { { n, spot (the one in the middle), spread (yards from the middle to the furthest),
-- dist (yards from you, or nil) } }, best first
local GATHER_R = 200
function Mp.Hotspots(name, inst, most)
  local hbd = NS.HBD()
  local px, py, pinst
  if hbd then px, py, pinst = hbd:GetPlayerWorldPosition() end
  local spots = {}
  for _, s in ipairs(Mp.AllSpots(name)) do if s.inst == inst then spots[#spots + 1] = s end end
  -- in squares of GATHER_R yards, so each spot only looks at the ones around it
  local grid = {}
  for i, s in ipairs(spots) do
    s.gx, s.gy = floor(s.wx / GATHER_R), floor(s.wy / GATHER_R)
    local k = s.gx * 100000 + s.gy
    grid[k] = grid[k] or {}
    table.insert(grid[k], i)
  end
  local r2, used, out = GATHER_R * GATHER_R, {}, {}
  while #out < (most or 6) do
    local best, bestN, bestList
    for i, a in ipairs(spots) do
      if not used[i] then
        local list = {}
        for dx = -1, 1 do
          for dy = -1, 1 do
            for _, j in ipairs(grid[(a.gx + dx) * 100000 + a.gy + dy] or {}) do
              local b = spots[j]
              if not used[j] and (a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2 <= r2 then list[#list + 1] = j end
            end
          end
        end
        if not bestN or #list > bestN then best, bestN, bestList = a, #list, list end
      end
    end
    if not best or bestN < 2 then break end
    -- the middle of the group, and how far it spreads
    local cx, cy = 0, 0
    for _, j in ipairs(bestList) do cx, cy = cx + spots[j].wx, cy + spots[j].wy end
    cx, cy = cx / #bestList, cy / #bestList
    local mid, md, spread = best, nil, 0
    for _, j in ipairs(bestList) do
      local s = spots[j]
      local d = (s.wx - cx) ^ 2 + (s.wy - cy) ^ 2
      if not md or d < md then mid, md = s, d end
      spread = math.max(spread, math.sqrt(d))
      used[j] = true
    end
    out[#out + 1] = { n = bestN, spot = mid, spread = spread, dist = px and pinst == inst and math.sqrt((cx - px) ^ 2 + (cy - py) ^ 2) or nil }
  end
  return out
end

-- Show where one herb or vein grows: its pins on, and the map fitted to every spot of it on your continent
function Mp.ShowNode(name)
  Mp.Set("g:" .. name, true)
  local hbd = NS.HBD()
  local pinst
  if hbd then pinst = select(3, hbd:GetPlayerWorldPosition()) end
  local here, other = {}, 0
  for _, s in ipairs(Mp.AllSpots(name)) do
    if s.inst == pinst then here[#here + 1] = s else other = other + 1 end
  end
  if #here == 0 then
    NS.Print(name .. ": its spots are on your map, all on the other continent (" .. other .. ").")
    return
  end
  NS.Print(string.format("%s: all %d spots on this continent are on your map%s. Its page has the best places to gather.", name, #here,
    other > 0 and string.format(" (and %d on the other)", other) or ""))
  if NS.Atlas and NS.Atlas.FitSpots then NS.Atlas.FitSpots(here) end
end

-- one herb's or vein's own page: on or off, every spot on the map, the best places to gather, and how many each zone has
function Mp.NodePage(name)
  local rows = {}
  local key = "g:" .. name
  local node = type(_G.SunstoneNodes) == "table" and _G.SunstoneNodes[name]
  if not node then return { title = name, rows = { { t = "Sunstone has no spots for it yet" } } } end
  local on = Mp.On(key) and true or false
  local function Redo()
    if NS.Atlas and NS.Atlas.Shown and NS.Atlas.Shown() and NS.Atlas.Redraw then NS.Atlas.Redraw() end
    if NS.Window and NS.Window.Redo then NS.Window.Redo() end
  end
  rows[#rows + 1] = { t = "Its spots on the map", d = "Every spot it can grow. Only a few have something growing at a time; they come back in the same spots.",
                      tex = Mp.NodeIcon(name), ring = on and "good" or nil, actLabel = on and "On" or "Off", still = true,
                      act = function() Mp.Set(key, not on); Redo() end,
                      act2Label = "Show all", act2 = function() Mp.ShowNode(name); Redo() end }
  if node.g then
    rows[#rows + 1] = { t = "Gathered by you", d = "Not on Classic's spawn list: these spots are where you stood when you looted it, from your own gathering.", still = true, dim = true }
  end
  local hbd = NS.HBD()
  local pinst
  if hbd then pinst = select(3, hbd:GetPlayerWorldPosition()) end
  local function ZoneName(m)
    local ok, i = pcall(function() return C_Map.GetMapInfo(m) end)
    if ok and type(i) == "table" and i.name then return i.name end
    local ok2, n = pcall(function() return hbd:GetLocalizedMap(m) end)
    return ok2 and n or ("map " .. m)
  end
  for _, inst in ipairs({ pinst or 0, (pinst == 1) and 0 or 1 }) do
    local hot = Mp.Hotspots(name, inst, inst == pinst and 6 or 3)
    if #hot > 0 then
      rows[#rows + 1] = { h = inst == pinst and "Best places to gather (the most spots close together)" or "On the other continent" }
      for k, h in ipairs(hot) do
        local s = h.spot
        rows[#rows + 1] = { t = string.format("%d. %s: %d spots within %d yards", k, ZoneName(s.m), h.n, math.max(20, floor(h.spread / 10 + 0.5) * 10)),
                            d = string.format("Around %.1f, %.1f%s", s.x, s.y, h.dist and string.format(", %d yards from you", floor(h.dist + 0.5)) or ""),
                            m = s.m, x = s.x / 100, y = s.y / 100, ring = k == 1 and "good" or nil }
      end
    end
  end
  rows[#rows + 1] = { h = "The " .. (node.k == "m" and "ore" or "herb") .. " itself" }
  rows[#rows + 1] = { t = (NS.Engine and NS.Engine.ItemName and NS.Engine.ItemName(node.i)) or name, i = node.i, d = "What it's used for and what it's worth." }
  -- how many in each zone
  local zones = {}
  for m in pairs(node) do if type(m) == "number" then zones[#zones + 1] = { m = m, n = #Mp.Spots(name, m) } end end
  table.sort(zones, function(a, b) return a.n > b.n end)
  rows[#rows + 1] = { h = "Spots in each zone" }
  for _, z in ipairs(zones) do rows[#rows + 1] = { t = ZoneName(z.m), d = z.n .. " spot" .. (z.n == 1 and "" or "s"), still = true } end
  return { title = name .. ": where it grows", icon = Mp.NodeIcon(name), rows = rows,
           sub = (node.k == "m" and "Ore vein" or "Herb") .. ". Map on a place shows it with you; Go points the arrow." }
end

-- The Map button on a row: the place ringed on the map for a minute (nothing stays)
function Mp.Look(m, x, y, title, note)
  Mp.look = { m = m, x = x * 100, y = y * 100, t = title or "Here", note = note, til = GetTime() + 60 }
  NS.Safe("map pins", Mp.Draw)
  C_Timer.After(61, function() if Mp.look and GetTime() >= Mp.look.til then Mp.look = nil; NS.Safe("map pins", Mp.Draw) end end)
end

local function Key(f) return string.format("%d:%.1f:%.1f", f.m, f.x, f.y) end

local function Difficulty(lo, hi)
  local lvl = UnitLevel("player") or 1
  if lvl < lo - 3 then return "c46148" elseif lvl < lo then return "d9a441" elseif lvl <= hi then return "8aa666" end
  return "8f7d68"
end

local function Levels(pins)
  local T, hbd = NS.Travel, NS.HBD()
  if not (T.ZoneLevels and hbd and hbd.TranslateZoneCoordinates and C_Map and C_Map.GetMapInfo) then return end
  local n = 0
  for m, lv in pairs(T.ZoneLevels()) do
    local ok, info = pcall(C_Map.GetMapInfo, m)
    local cont = ok and type(info) == "table" and info.parentMapID
    if cont and cont > 0 then
      local x, y = hbd:TranslateZoneCoordinates(0.5, 0.56, m, cont, true)
      if x and y then
        n = n + 1
        local f = levelPool[n]
        if not f then
          f = CreateFrame("Frame", nil, UIParent)
          f:SetSize(44, 12)
          f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
          f.text:SetPoint("CENTER")
          f.text:SetShadowOffset(1, -1)
          levelPool[n] = f
        end
        f.text:SetText("|cff" .. Difficulty(lv[1], lv[2]) .. (lv[1] == lv[2] and tostring(lv[1]) or (lv[1] .. "-" .. lv[2])) .. "|r")
        f:Show()
        pins:AddWorldMapIconMap(REF, f, cont, x, y, 0) -- (0: on the continent's own map only)
      end
    end
  end
end

-- Spirit healers: Questie's (the Classic graveyards, and Forever's it knows), plus any you've come back at yourself, kept for
-- all your characters (Forever's new zones have graveyards no database lists yet). { m, x, y (0-100), mine }
local HEALERS = { 6491, 278875 } -- "Spirit Healer" in Questie's database
local function Learned()
  if not NS.db then return {} end
  if type(NS.db.healers) ~= "table" then NS.db.healers = {} end
  return NS.db.healers
end
function Mp.SpiritHealers()
  local E, out = NS.Engine, {}
  local function Near(m, x, y)
    for _, s in ipairs(out) do if s.m == m and math.abs(s.x - x) < 1.5 and math.abs(s.y - y) < 1.5 then return true end end
  end
  for _, s in ipairs(Learned()) do
    if type(s) == "table" and s[1] and not Near(s[1], s[2], s[3]) then out[#out + 1] = { m = s[1], x = s[2], y = s[3], mine = true } end
  end
  for _, id in ipairs(HEALERS) do
    local ok, pts = pcall(E.SpawnPoints, E.Q("Npc", id, "spawns"))
    for _, p in ipairs(ok and pts or {}) do
      local x, y = p.x * 100, p.y * 100
      if not Near(p.m, x, y) then out[#out + 1] = { m = p.m, x = x, y = y } end
    end
  end
  return out
end
-- Talking to a spirit healer as a ghost brings up the "come back here?" box: where you stand then is a graveyard.
local function LearnHealer()
  local p = NS.Engine and NS.Engine.Here()
  if not p or not p.m then return end
  local x, y = p.x * 100, p.y * 100
  local list = Learned()
  for _, s in ipairs(list) do if s[1] == p.m and math.abs(s[2] - x) < 1.5 and math.abs(s[3] - y) < 1.5 then return end end
  list[#list + 1] = { p.m, math.floor(x * 10 + 0.5) / 10, math.floor(y * 10 + 0.5) / 10 }
  NS.Debounce("map pins", 2, Mp.Draw)
end
Mp.LearnHealer = LearnHealer

-- Dungeon and raid doors: a swirling portal each, like the game's own (a grey door looked just like a rare's silver mark, and lay on top of the
-- portal another map add-on drew there: Shadowfang Keep, 25 December 2026). Several behind one door (the Scarlet Monastery's wings) are one portal.
local PORTAL, RAID = { 0.30, 0.88, 0.92 }, { 0.50, 0.88, 0.35 }
function Mp.Doors()
  local lvl, at, out = UnitLevel("player") or 1, {}, {}
  for _, d in ipairs(type(_G.SunstoneDungeons) == "table" and _G.SunstoneDungeons.list or {}) do
    if d.m and d.x and d.y then
      local key = string.format("%d:%.0f:%.0f", d.m, d.x, d.y)
      if not at[key] then
        at[key] = {}
        out[#out + 1] = at[key]
      end
      table.insert(at[key], d)
    end
  end
  for k, l in ipairs(out) do
    local fit, off, raids, lines, whole
    for _, d in ipairs(l) do
      if lvl >= (d.lo or 1) - 1 and lvl <= (d.hi or 60) + 2 then -- (the one whose middle is nearest your level)
        local y = math.abs(lvl - ((d.lo or 1) + (d.hi or 60)) / 2)
        if not off or y < off then fit, off = d, y end
      end
      if d.raid then raids = (raids or 0) + 1 end
      local head = d.n:match("^(.-): ")
      if whole == nil then whole = head or false elseif whole ~= head then whole = false end
    end
    lines = {}
    for _, d in ipairs(l) do
      local levels = d.lo and (d.hi and d.hi ~= d.lo and string.format(", levels %d-%d", d.lo, d.hi) or ", level " .. d.lo) or ""
      local kind = d.raid and "Raid" or "Dungeon"
      lines[#lines + 1] = #l == 1 and (kind .. levels) or ((whole and d.n:sub(#whole + 3) or d.n) .. ": " .. kind:lower() .. levels)
    end
    local d = fit or l[1]
    out[k] = { m = l[1].m, x = l[1].x, y = l[1].y, t = #l == 1 and l[1].n or whole or (#l .. " dungeons here"), glyph = "portal", bare = true,
               color = raids == #l and RAID or PORTAL, size = fit and 21 or 18, lines = lines,
               rightText = #l == 1 and "its page" or ("the page of " .. d.n), right = function() NS.Dungeons.Open(d) end }
  end
  return out
end

function Mp.Draw()
  local pins, T, E = NS.Pins(), NS.Travel, NS.Engine
  if not pins then return end
  pins:RemoveAllWorldMapIcons(REF)
  for i = 1, used do pool[i]:Hide() end
  for _, f in ipairs(levelPool) do f:Hide() end
  used = 0
  Mp.items = {}
  local PARENT = HBD_PINS_WORLDMAP_SHOW_PARENT or 1
  local CONT = HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2
  local D = T and T.Data and T.Data()
  if D and Mp.On("flights") then
    local known = T.Known and T.Known() or {}
    for _, f in ipairs(D.flight) do
      if T.Friendly(f.side) then
        local k = known[Key(f)]
        Put(pins, { m = f.m, x = f.x, y = f.y, t = f.name, glyph = "fly", color = k and GOLD or RED, size = k and 14 or 16,
                    lines = { k and (type(k) == "string" and k ~= "" and ("Flight master: " .. k) or "Flight master, learned.")
                                or "Flight master. Sunstone hasn't seen that you know this one: talk to them to learn it." } }, CONT)
      end
    end
  end
  if D and Mp.On("boats") then
    for _, t in ipairs(D.transport) do
      if T.Friendly(t.side) then
        local lines = {}
        local fer = NS.Ferry and t.kind ~= "tram" and NS.Ferry.Line(t) -- the time, from your own rides (Ferry.lua)
        if fer then lines[#lines + 1] = fer end
        for _, d in ipairs(t.dests) do lines[#lines + 1] = "To " .. d end
        Put(pins, { m = t.m, x = t.x, y = t.y, t = t.label:gsub("^%l", string.upper), glyph = (t.kind == "ship" and "boat") or (t.kind == "tram" and "tram") or "zep",
                    color = BLUE, lines = lines }, CONT)
      end
    end
  end
  if Mp.On("doors") and type(_G.SunstoneDungeons) == "table" then
    for _, d in ipairs(Mp.Doors()) do Put(pins, d, CONT) end
  end
  if Mp.On("books") and E and NS.Factions2 and NS.Factions2.MissingBooks then
    for _, b in ipairs(NS.Factions2.MissingBooks()) do
      Put(pins, { m = b.m, x = b.x, y = b.y, t = b.n, glyph = "book", color = b.enemy and RED or GOLD, size = 14,
                  lines = { "Library Book" .. (b.where ~= "" and (": " .. b.where) or ""), b.enemy and "In the other faction's territory." or nil } }, PARENT)
    end
  end
  if Mp.On("spirits") and E then
    for _, s in ipairs(Mp.SpiritHealers()) do
      Put(pins, { m = s.m, x = s.x, y = s.y, t = "Spirit Healer", icon = "Interface\\Icons\\Spell_Holy_Resurrection", size = 13, least = 3,
                  lines = { s.mine and "Spirit healer you've talked to." or "Spirit healer." } }, CONT)
    end
  end
  if Mp.On("levels") then Levels(pins) end
  -- trainers you've switched on: each profession's and each class's, with its own icon
  for _, n in ipairs(D and D.npcs or {}) do
    local what = n.code and n.code:match("^trainer:(.+)$")
    if what and T.Friendly(n.side) then
      local class = what:upper()
      local isClass = Mp.IsClass[class]
      local key = isClass and ("c:" .. what) or ("t:" .. what)
      if Mp.On(key) then
        local hk = Mp.HideKey(key, n.m, n.x, n.y)
        if not Mp.IsHidden(hk) then
          local icon = isClass and Mp.ClassIcon(class) or Mp.ProfIcon(what) or "Interface\\Icons\\INV_Misc_Note_01"
          Put(pins, { m = n.m, x = n.x, y = n.y, t = n.name, icon = icon, size = 17, hide = hk, least = 5,
                      lines = { (isClass and Mp.ClassName(class) or (what:gsub("^%l", string.upper):gsub(" %l", string.upper))) .. " trainer" } }, PARENT)
        end
      end
    end
  end
  -- where the herbs and veins you've switched on grow (zoomed into a zone; there are a lot)
  for _, name in ipairs(Mp.Nodes()) do
    if Mp.On("g:" .. name) then
      local node = _G.SunstoneNodes[name]
      local icon = Mp.NodeIcon(name)
      local what = node.k == "m" and "Ore vein" or "Herb"
      for m in pairs(node) do
        if type(m) == "number" then
          local spots = Mp.Spots(name, m)
          local line = string.format("%s spot: one of %d in this zone. Only a few have something growing at a time.", what, #spots)
          if node.g then line = string.format("Gathered here: you've looted one standing at this spot (%d such spots in this zone)", #spots) end
          for _, s in ipairs(spots) do
            local hk = Mp.HideKey("g", m, s[1], s[2])
            if not Mp.IsHidden(hk) then
              Put(pins, { m = m, x = s[1], y = s[2], t = name, icon = icon, size = 12, hide = hk, least = 2, lines = { line } }, HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2)
            end
          end
        end
      end
    end
  end
  -- the place a Map button asked for (a minute)
  local lk = Mp.look
  if lk and GetTime() < lk.til then
    Put(pins, { m = lk.m, x = lk.x, y = lk.y, t = lk.t, tex = NS.MEDIA .. "star.png", color = { 0.45, 0.85, 1 }, size = 24, least = 0,
                lines = { lk.note, "From Sunstone's window. It goes away by itself." }, right = function() Mp.look = nil; Mp.Draw() end,
                rightText = "take it away" }, HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2)
  end
  if NS.Rares then NS.Safe("rares", NS.Rares.Draw) end -- (switched on or off, or one hidden)
end

function Mp:Init()
  local function Soon() NS.Debounce("map pins", 2, Mp.Draw) end
  C_Timer.After(6, function() NS.Safe("map pins", Mp.Draw) end)
  NS.On("PLAYER_LEVEL_UP", Soon)
  NS.On("TAXIMAP_OPENED", function() C_Timer.After(2, Soon) end)
  NS.On("QUEST_TURNED_IN", Soon)
  NS.On("CONFIRM_XP_LOSS", function() NS.Safe("spirit healer", LearnHealer) end) -- (a ghost talking to a spirit healer)
end

for _, l in ipairs(Mp.LAYERS) do
  NS.Setting("On the world map", l[2], l[3], function() return Mp.On(l[1]) end, function(v) Mp.Set(l[1], v) end)
end
NS.Command("pins", "[flights|boats|doors|books|spirits|rares|levels] - one on or off; no word: the Map markers page (every kind of pin, your stars, hidden ones)", function(rest)
  rest = (rest or ""):lower()
  for _, l in ipairs(Mp.LAYERS) do
    if l[1] == rest then
      Mp.Set(rest, not Mp.On(rest))
      NS.Print(l[2] .. " on the world map: " .. (Mp.On(rest) and "on." or "off."))
      return
    end
  end
  Mp.OpenPage()
end)

---------------------------------------------------------------------------
-- The Map markers page: every kind on or off, your stars, and the pins you've hidden
---------------------------------------------------------------------------
local function Redo()
  if NS.Atlas and NS.Atlas.Shown and NS.Atlas.Shown() and NS.Atlas.Redraw then NS.Atlas.Redraw() end
  if NS.Window and NS.Window.Redo then NS.Window.Redo() end
end
local function Toggle(key, t, d, tex, extra)
  local on = Mp.On(key) and true or false
  local row = { t = t, d = d, tex = tex, ring = on and "good" or nil, actLabel = on and "On" or "Off", still = true,
                act = function() Mp.Set(key, not on); Redo() end }
  if extra then row.act2Label, row.act2 = extra[1], extra[2] end
  return row
end
local function AllRow(t, keys)
  return { t = t, still = true, actLabel = "All on", act = function() for _, k in ipairs(keys) do Mp.Set(k, true) end Redo() end,
           act2Label = "All off", act2 = function() for _, k in ipairs(keys) do Mp.Set(k, false) end Redo() end }
end
function Mp.Page()
  local rows = {}
  local hunt = NS.Hunt and NS.Hunt.Row()
  if hunt then rows[#rows + 1] = hunt end
  rows[#rows + 1] = { h = "Places" }
  for _, l in ipairs(Mp.LAYERS) do
    local r = Toggle(l[1], l[2], l[3])
    if l[1] == "rares" and NS.Rares then r.page = function() return NS.Rares.Page() end end -- (which ones, zone by zone)
    rows[#rows + 1] = r
  end
  -- trainers: your professions and class first
  local mine = {}
  for _, p in ipairs(NS.Professions and NS.Professions.LIST or {}) do
    if NS.Engine and NS.Engine.Skill and NS.Engine.Skill(p[1]) then mine[p[1]:lower()] = true end
  end
  rows[#rows + 1] = { h = "Profession trainers" }
  local keys, list = {}, {}
  for _, p in ipairs(NS.Professions and NS.Professions.LIST or {}) do
    local k = "t:" .. p[1]:lower()
    keys[#keys + 1] = k
    list[#list + 1] = Toggle(k, p[1] .. " trainers", mine[p[1]:lower()] and "You know " .. p[1] .. "." or nil, p[2])
  end
  rows[#rows + 1] = AllRow("Every profession's trainers", keys)
  for _, r in ipairs(list) do rows[#rows + 1] = r end
  rows[#rows + 1] = { h = "Class trainers" }
  local _, myClass = UnitClass("player")
  keys, list = {}, {}
  for _, c in ipairs(Mp.CLASSES) do
    local k = "c:" .. c:lower()
    keys[#keys + 1] = k
    local r = Toggle(k, Mp.ClassName(c) .. " trainers", c == myClass and "Your class." or nil, Mp.ClassIcon(c))
    if c == myClass then table.insert(list, 1, r) else list[#list + 1] = r end
  end
  rows[#rows + 1] = AllRow("Every class's trainers", keys)
  for _, r in ipairs(list) do rows[#rows + 1] = r end
  -- herbs and veins
  for _, kind in ipairs({ { "h", "Where herbs grow" }, { "m", "Where ore veins are" } }) do
    rows[#rows + 1] = { h = kind[2] }
    keys = {}
    for _, name in ipairs(Mp.Nodes(kind[1])) do keys[#keys + 1] = "g:" .. name end
    rows[#rows + 1] = AllRow(kind[1] == "h" and "Every herb" or "Every vein", keys)
    rows[#rows + 1] = { t = "Lots of pins", d = "Every spot one can grow (only a few have something at a time), shown zoomed into a zone. "
                          .. "Switch on just the ones you're after. \"Show all\" opens the map on them; click one for the best places to gather.", still = true }
    for _, name in ipairs(Mp.Nodes(kind[1])) do
      local r = Toggle("g:" .. name, name, nil, Mp.NodeIcon(name), { "Show all", function() Mp.ShowNode(name); Redo() end })
      r.page = function() return Mp.NodePage(name) end
      rows[#rows + 1] = r
    end
  end
  -- your stars
  local stars = NS.cdb and NS.cdb.markers or {}
  rows[#rows + 1] = { h = "Your stars" }
  if #stars == 0 then
    rows[#rows + 1] = { t = "No stars", d = "Shift-click a Map button for a star that stays on your map.", still = true }
  else
    rows[#rows + 1] = { t = #stars .. " star" .. (#stars == 1 and "" or "s"), still = true, actLabel = "Remove all",
                        act = function() wipe(stars); if NS.Markers then NS.Markers.Redraw() end Redo() end }
    for i, mk in ipairs(stars) do
      rows[#rows + 1] = { t = mk.title or "Marker", d = mk.note, m = mk.mapID, x = mk.x, y = mk.y, still = true, actLabel = "Remove",
                          act = function() table.remove(stars, i); if NS.Markers then NS.Markers.Redraw() end Redo() end }
    end
  end
  -- hidden ones
  local hidden = Hidden()
  local hk = {}
  for k in pairs(hidden) do hk[#hk + 1] = k end
  table.sort(hk, function(a, b) return tostring(hidden[a]) < tostring(hidden[b]) end)
  rows[#rows + 1] = { h = "Pins you've hidden" }
  if #hk == 0 then
    rows[#rows + 1] = { t = "None", d = "Right-click a trainer or an herb or vein spot on the map to hide just that one. Dungeon doors, flight masters, boats and books always stay.", still = true }
  else
    rows[#rows + 1] = { t = #hk .. " hidden", still = true, actLabel = "Show all", act = function() wipe(hidden); Mp.Draw(); Redo() end }
    for _, k in ipairs(hk) do
      rows[#rows + 1] = { t = tostring(hidden[k]), still = true, actLabel = "Show again", act = function() Mp.Unhide(k); Redo() end }
    end
  end
  return { title = "Map markers", rows = rows, sub = "What's on the world map, the smooth map and the minimap" }
end
function Mp.OpenPage()
  if not NS.Window then return end
  NS.Window.Open("guide")
  if NS.Window.OpenPage then NS.Window.OpenPage(Mp.Page) end
end
