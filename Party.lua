-- Sunstone: Path to party. One way back to your group: quests off, and the arrow, the minimap trail and one line on the
-- world map lead to where your party is (where two or more of them stand together, else the nearest one), following them
-- as they move. Your party inside a dungeon while you're outside (you died and released, say): the way to its door.
-- Inside dungeons and raids the game tells addons nobody's position, yours included, so there it says what the game does
-- tell: who is near you, who you can follow, and what they're fighting (a boss: its number on Sunstone's map of the
-- dungeon). Information only: it never moves you or follows anyone for you. Nothing is sent anywhere.

local _, NS = ...
local Pa = NS.Module("Party")
NS.Party = Pa

local floor, sqrt = math.floor, math.sqrt
local TOGETHER = 30        -- yards: closer than this to each other is "together"
local MOVED = 12           -- yards the spot has to move before the arrow and the line follow it
local WITH, AWAY = 20, 35  -- yards: you've reached them; you've wandered off again
Pa.ICON = "Interface\\Icons\\Spell_Holy_PrayerOfHealing02"

local function Data()
  local p = NS.cdb.party
  if type(p) ~= "table" then p = {}; NS.cdb.party = p end
  return p
end
function Pa.On() return NS.cdb ~= nil and type(NS.cdb.party) == "table" and NS.cdb.party.on == true end

---------------------------------------------------------------------------
-- Your group, as the game tells it
---------------------------------------------------------------------------
local function Units()
  local out = {}
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  if n == 0 then return out end
  if IsInRaid and IsInRaid() then
    for i = 1, n do
      local u = "raid" .. i
      if UnitExists(u) and not (UnitIsUnit and UnitIsUnit(u, "player")) then out[#out + 1] = u end
    end
  else
    for i = 1, 4 do
      local u = "party" .. i
      if UnitExists(u) then out[#out + 1] = u end
    end
  end
  return out
end
function Pa.InGroup() return #Units() > 0 end

local function Inside()
  if not IsInInstance then return false end
  local ok, inside, kind = pcall(IsInInstance)
  return ok and inside == true and (kind == "party" or kind == "raid"), kind
end

local function InstanceName()
  if not GetInstanceInfo then return nil end
  local ok, name = pcall(GetInstanceInfo)
  return ok and type(name) == "string" and name or nil
end

-- where someone is, as the game says (nil inside dungeons and raids, where it never says)
local function Where(u)
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
  local ok, m = pcall(C_Map.GetBestMapForUnit, u)
  if not ok or type(m) ~= "number" then return nil end
  local ok2, v = pcall(C_Map.GetPlayerMapPosition, m, u)
  if not ok2 or type(v) ~= "table" then return nil end
  local x, y
  if v.GetXY then x, y = v:GetXY() else x, y = v.x, v.y end
  if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return nil end
  return NS.Engine.Point(m, x, y)
end

local function Dist(a, b)
  if a and b and a.wx and b.wx and a.inst == b.inst then return sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
end

local function Me()
  local hbd = NS.HBD()
  if not hbd then return nil end
  local wx, wy, inst = hbd:GetPlayerWorldPosition()
  if wx then return { wx = wx, wy = wy, inst = inst } end
end

local function Yes(f, ...)
  if not f then return nil end
  local ok, a, b = pcall(f, ...)
  if ok then return a, b end
end

local function Read()
  local me, list = Me(), {}
  local fight = not (InCombatLockdown and InCombatLockdown())
  for _, u in ipairs(Units()) do
    local _, cls = Yes(UnitClass, u)
    local m = { u = u, name = Yes(UnitName, u) or "?", cls = cls }
    m.on = Yes(UnitIsConnected, u) ~= false
    m.ghost = Yes(UnitIsGhost, u) == true
    m.dead = m.ghost or Yes(UnitIsDeadOrGhost, u) == true
    if m.on then
      m.p = Where(u)
      m.dist = Dist(me, m.p)
      m.seen = Yes(UnitIsVisible, u) == true
      local inr, checked = Yes(UnitInRange, u)
      if checked == nil then m.near = inr == true else m.near = checked == true and inr == true end
      if fight then m.follow = Yes(CheckInteractDistance, u, 4) == true end -- (the game's follow distance)
      m.combat = Yes(UnitAffectingCombat, u) == true
      local t = u .. "target"
      if Yes(UnitExists, t) and Yes(UnitCanAttack, "player", t) and not Yes(UnitIsDead, t) then m.target = Yes(UnitName, t) end
    end
    list[#list + 1] = m
  end
  return list, me
end

local function Names(group)
  local n = {}
  for _, m in ipairs(group) do n[#n + 1] = m.name end
  if #n <= 1 then return n[1] or "" end
  return table.concat(n, ", ", 1, #n - 1) .. " and " .. n[#n]
end

-- The spot to lead you to: the most of them standing together (the nearer group on a tie), else the nearest one;
-- someone you picked, while the game says where they are.
local function Spot(list)
  local pos, living = {}, false
  for _, m in ipairs(list) do
    if m.p and m.p.wx then pos[#pos + 1] = m; if not m.ghost then living = true end end
  end
  if living then -- ghosts running back don't pull you to the graveyard
    local keep = {}
    for _, m in ipairs(pos) do if not m.ghost then keep[#keep + 1] = m end end
    pos = keep
  end
  if #pos == 0 then return nil end
  local group
  local pick = Data().pick
  if pick then for _, m in ipairs(pos) do if m.name == pick then group = { m } end end end
  if not group then
    local bestN, bestD = 0, nil
    for _, a in ipairs(pos) do
      local g = {}
      for _, b in ipairs(pos) do
        local d = Dist(a.p, b.p)
        if b == a or (d and d <= TOGETHER) then g[#g + 1] = b end
      end
      local d = a.dist or 1e9
      if #g > bestN or (#g == bestN and d < bestD) then group, bestN, bestD = g, #g, d end
    end
  end
  local m0 = group[1].p.m
  local x, y, wx, wy, n = 0, 0, 0, 0, 0
  for _, m in ipairs(group) do
    if m.p.m == m0 then x, y, wx, wy, n = x + m.p.x, y + m.p.y, wx + m.p.wx, wy + m.p.wy, n + 1 end
  end
  return { m = m0, x = x / n, y = y / n, wx = wx / n, wy = wy / n, inst = group[1].p.inst, group = group,
           title = (#group > 1 and "Your party: " or "") .. Names(group) }
end

-- Outside with your party hidden from the game: they're inside somewhere. The dungeon you were last in leads to its door.
local function Door(list)
  local hidden = 0
  for _, m in ipairs(list) do if m.on and not m.p then hidden = hidden + 1 end end
  if hidden == 0 then return nil end
  local r = NS.cdb and NS.cdb.run
  local Dg = NS.Dungeons
  local d = type(r) == "table" and type(r.d) == "string" and Dg and Dg.Get and Dg.Get(r.d)
  if not (d and d.m and d.x) then return nil, hidden end
  local p = NS.Engine.Point(d.m, d.x / 100, d.y / 100)
  if not p then return nil, hidden end
  p.title, p.door, p.hidden = d.n .. " (its door)", d, hidden
  return p, hidden
end

---------------------------------------------------------------------------
-- The arrow, the trail and the map line
---------------------------------------------------------------------------
local cur, with -- the spot they lead to now; true while you're with your party
Pa.status = nil

local function Lead(spot)
  local Ar, V = NS.Arrow, NS.MapView
  if not Ar then return end
  if Ar.manual and not Ar.manual.party then -- you picked another place to go since
    Pa.SetOn(false)
    NS.Print("Path to party is off: you picked another place to go.")
    return
  end
  if not spot then
    if Ar.manual then Ar.Clear() end
    cur = nil
    return
  end
  local me = Me()
  local d = Dist(me, spot)
  if d and (d < WITH or (with and d < AWAY)) and not spot.door then
    if not with then with = true end
    if Ar.manual then Ar.Clear() end
    cur = nil
    return
  end
  with = false
  local moved = not cur or cur.inst ~= spot.inst or (Dist(cur, spot) or 1e9) >= MOVED or cur.title ~= spot.title
  if not moved and Ar.manual then return end
  Ar.Go(spot.m, spot.x, spot.y, spot.title)
  if Ar.manual then Ar.manual.party = true end
  if V then
    V.trip = { m = spot.m, x = spot.x, y = spot.y, wx = spot.wx, wy = spot.wy, inst = spot.inst, name = spot.title, party = true }
    if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then NS.Safe("map line", V.DrawRoute) end
  end
  cur = spot
end

local function QuestMarks()
  local Q = NS.QuestPins
  if Q and Q.Refresh then NS.Safe("quest marks", Q.Refresh) end
end

function Pa.SetOn(on, quiet)
  local d = Data()
  if on then
    if Pa.On() then return end
    if not Pa.InGroup() then
      NS.Print("Path to party works once you're in a party or raid.")
      return
    end
    d.on, d.pick = true, nil
    d.route = NS.cdb.route and NS.cdb.route.enabled == true or nil
    if d.route and NS.Route then NS.Route.Enable(false) end
    if NS.Arrow then NS.Arrow.Clear() end
    cur, with = nil, false
    QuestMarks()
    Pa.Tick()
    if not quiet then NS.Print("Path to party is on: quests are off, and the arrow and the map line lead to your party.") end
  else
    if not Pa.On() then return end
    local route = d.route
    d.on, d.pick, d.route = nil, nil, nil
    local Ar, V = NS.Arrow, NS.MapView
    if Ar and Ar.manual and Ar.manual.party then Ar.Clear() end
    if V and V.trip and V.trip.party then
      V.trip = nil
      NS.Safe("map line", V.DrawRoute)
    end
    cur, with = nil, false
    QuestMarks()
    if route and quiet ~= "route" and NS.Route then NS.Route.Enable(true) end
    if not quiet then NS.Print("Path to party is off" .. (route and ": your quest route is back." or ".")) end
  end
  if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
end

function Pa.Pick(name)
  Data().pick = name
  cur = nil
  Pa.Tick()
  if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end
end

---------------------------------------------------------------------------
-- Inside: what your party is fighting, and which boss that is
---------------------------------------------------------------------------
local function Bosses()
  local Dg = NS.Dungeons
  local name = InstanceName()
  local d = name and Dg and Dg.Get and Dg.Get(name)
  local num = {}
  if d then for k, b in ipairs(type(d.bosses) == "table" and d.bosses or {}) do num[b.n] = k end end
  return d, num
end

-- { [boss name] = "Kragg and Mira" } for the dungeon you're in (d), from who they have targeted
function Pa.AtBoss(d)
  local out = {}
  if not (d and Inside() and InstanceName() == d.n) then return out end
  local _, num = Bosses()
  local by = {}
  for _, m in ipairs((Read())) do
    if m.target and num[m.target] then
      by[m.target] = by[m.target] or {}
      table.insert(by[m.target], m)
    end
  end
  for n, g in pairs(by) do out[n] = Names(g) end
  return out
end

---------------------------------------------------------------------------
-- The Party tab
---------------------------------------------------------------------------
local function Colored(m)
  local c = m.cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.cls]
  if c and c.colorStr then return "|c" .. c.colorStr .. m.name .. "|r" end
  return m.name
end

local function Yards(d) return string.format("%d yards", floor(d + 0.5)) end

local function ZoneName(m)
  local hbd = NS.HBD()
  return hbd and hbd.GetLocalizedMap and hbd:GetLocalizedMap(m) or ("map " .. m)
end

local function InsideBits(m, num)
  local bits = {}
  if not m.on then return { "offline" } end
  if m.ghost then bits[#bits + 1] = "released: running back as a ghost"
  elseif m.dead then bits[#bits + 1] = "dead" end
  if m.target then
    local k = num[m.target]
    bits[#bits + 1] = "fighting " .. m.target .. (k and string.format(" (boss %d on the map)", k) or "")
  elseif m.combat then
    bits[#bits + 1] = "in a fight"
  end
  if m.p then -- (the game does say where someone is out in the world)
    bits[#bits + 1] = string.format("outside, in %s %.1f, %.1f", ZoneName(m.p.m), m.p.x * 100, m.p.y * 100)
    return bits
  end
  if m.follow then bits[#bits + 1] = "close enough to follow"
  elseif m.near then bits[#bits + 1] = "within 40 yards"
  elseif m.seen then bits[#bits + 1] = "further off, but in sight"
  else bits[#bits + 1] = "not near you" end
  return bits
end

local function InsideRows(rows, list)
  local d, num = Bosses()
  local name = InstanceName() or "this dungeon"
  rows[#rows + 1] = { h = "Inside " .. name }
  rows[#rows + 1] = { t = "No line in here", still = true, dim = true,
                      d = "Inside dungeons and raids the game doesn't tell addons where anyone is (you included), so the arrow and the "
                        .. "map line stop at the door. The game's own map (M) and minimap still show your party's dots: it draws those "
                        .. "itself and doesn't share them. Below is what it does tell addons." }
  -- two or more on the same creature are together; a boss has its number on the map
  local by, order = {}, {}
  for _, m in ipairs(list) do
    if m.target then
      if not by[m.target] then by[m.target] = {}; order[#order + 1] = m.target end
      table.insert(by[m.target], m)
    end
  end
  for _, t in ipairs(order) do
    local g, k = by[t], num[t]
    if #g >= 2 or k then
      local row = { t = Names(g) .. (#g > 1 and " are fighting " or " is fighting ") .. t, tex = Pa.ICON, still = true,
                    d = k and string.format("Boss %d on Sunstone's map of %s: that's where they are.", k, d.n)
                       or "The same creature, so they're together. (It's not one of the bosses, so it has no spot on the map.)" }
      if k and NS.Dungeons.Map(d) then
        row.still, row.actLabel = nil, "Map"
        row.act = function() NS.Dungeons.Open(d); NS.Dungeons.ShowMap(d) end
      end
      rows[#rows + 1] = row
    end
  end
  rows[#rows + 1] = { h = "Your party" }
  local follow
  for _, m in ipairs(list) do
    if m.follow then follow = true end
    rows[#rows + 1] = { t = Colored(m), d = table.concat(InsideBits(m, num), "  ·  "), still = true, dim = not m.on or nil }
  end
  if follow then
    rows[#rows + 1] = { t = "To follow someone", still = true, dim = true,
                        d = "Right-click their portrait and choose Follow (or target them and type /follow). Moving stops it." }
  end
  if d and NS.Dungeons.Map(d) then
    rows[#rows + 1] = { t = "Map of " .. d.n, tex = d.icon ~= "" and d.icon or nil, actLabel = "Show",
                        d = "The bosses by number, with the entrance. A boss your party is fighting is marked.",
                        act = function() NS.Dungeons.Open(d); NS.Dungeons.ShowMap(d) end }
  end
end

local function OutsideRows(rows, list, me)
  local pick = Data().pick
  rows[#rows + 1] = { h = "Your party" }
  local hidden = 0
  for _, m in ipairs(list) do
    local bits = {}
    if not m.on then bits[#bits + 1] = "offline"
    elseif m.p then
      if m.ghost then bits[#bits + 1] = "released: a ghost" elseif m.dead then bits[#bits + 1] = "dead" end
      if m.dist then bits[#bits + 1] = Yards(m.dist) else bits[#bits + 1] = "on another continent" end
      bits[#bits + 1] = string.format("%s %.1f, %.1f", ZoneName(m.p.m), m.p.x * 100, m.p.y * 100)
      if m.target then bits[#bits + 1] = "fighting " .. m.target elseif m.combat then bits[#bits + 1] = "in a fight" end
    else
      hidden = hidden + 1
      bits[#bits + 1] = hidden == 1 and "the game isn't saying where: it doesn't while someone is inside a dungeon or raid" or "the game isn't saying where"
    end
    local row = { t = Colored(m) .. (pick == m.name and "  |cff8f7d68(you picked them)|r" or ""), d = table.concat(bits, "  ·  "), still = true, dim = not m.on or nil }
    if m.on and m.p and Pa.On() then
      row.still = nil
      if pick == m.name then row.actLabel, row.act = "Anyone", function() Pa.Pick(nil) end
      else row.actLabel, row.act = "Go to them", function() Pa.Pick(m.name) end end
    end
    rows[#rows + 1] = row
  end
  if hidden > 0 and not (Door(list)) then
    rows[#rows + 1] = { t = "Inside somewhere", still = true, dim = true,
                        d = "Sunstone leads you to a dungeon's door when it's the one you were last in. Otherwise the Dungeons tab's "
                          .. "Show the way takes you to any dungeon's door." }
  end
  if not me then
    rows[#rows + 1] = { t = "Can't see where you are right now", still = true, dim = true, d = "The way shows again once the game says where you are." }
  end
end

local function Status(list)
  if not Pa.On() then return nil end
  if Inside() then return "On. In here the game doesn't say where anyone is: below is what it does say." end
  local spot = Spot(list) or (Door(list))
  if not spot then return "Nobody to lead you to: the game isn't saying where any of them are." end
  if with and not spot.door then return "You're with " .. Names(spot.group) .. "." end
  local d = Dist(Me(), spot)
  local where = d and Yards(d) or "on another continent"
  if spot.door then
    return string.format("Leading you to the door of %s, the dungeon you were last in: the game is hiding where %s, as it does inside dungeons. %s.",
                         spot.door.n, spot.hidden == 1 and "one of your party is" or "your party is", where)
  end
  return string.format("Leading you to %s, %s.", Names(spot.group), where)
end

function Pa.Rows()
  local rows = {}
  local list, me = Read()
  local on = Pa.On()
  local inside = Inside()
  local d
  if on then d = Status(list) or ""
  else
    d = "Turns your quests off and leads you back to your party: the arrow, the minimap trail and one line on the world map go "
      .. "to where two or more of them are together (else the nearest one), and follow them as they move. Switching it off "
      .. "brings your quests back."
  end
  rows[1] = { t = "Path to party", key = "partyonoff", tex = Pa.ICON, d = d, ring = on and "good" or "warn",
              actLabel = on and "On" or "Off", act = function() Pa.SetOn(not on) end }
  if #list == 0 then
    rows[1].ring, rows[1].act, rows[1].actLabel, rows[1].still = nil, nil, nil, true
    rows[#rows + 1] = { t = "You're not in a group", still = true, d = "Path to party works once you're in a party or raid." }
    return rows
  end
  if inside then InsideRows(rows, list) else OutsideRows(rows, list, me) end
  return rows
end

---------------------------------------------------------------------------
-- Every second: follow them, and keep the tab and the dungeon map up to date
---------------------------------------------------------------------------
local lastSig, started
function Pa.Tick()
  if not NS.cdb then return end
  local W = NS.Window
  local tab = W and W.tab == "party"
  local view = NS.Dungeons and NS.Dungeons.View and NS.Dungeons.View()
  local mapShown = view and view.IsShown and view:IsShown()
  if not (Pa.On() or tab or mapShown) then return end
  local list = Read()
  if Pa.On() then
    if #list == 0 then
      -- (after a log in the group comes a moment later: give it time before deciding you're on your own)
      if GetTime() - (started or 0) > 15 then
        Pa.SetOn(false, true)
        NS.Print("Path to party is off: you're not in a group.")
      end
      return
    end
    if Inside() then
      if NS.Arrow and NS.Arrow.manual and NS.Arrow.manual.party then NS.Arrow.Clear() end
      cur = nil
    else
      Lead(Spot(list) or (Door(list)))
    end
  end
  -- redraw only when something you'd see has changed
  local bits = { Pa.On() and "1" or "0", tostring(with), Data().pick or "" }
  for _, m in ipairs(list) do
    bits[#bits + 1] = table.concat({ m.name, tostring(m.on), tostring(m.dead), tostring(m.near), tostring(m.follow), tostring(m.seen),
                                     m.target or "", tostring(m.combat), m.dist and floor(m.dist / 10) or "", m.p and "p" or "" }, ":")
  end
  local sig = table.concat(bits, "|")
  if sig == lastSig then return end
  lastSig = sig
  if tab and W.DataChanged then W.DataChanged() end
  if mapShown and NS.Dungeons.MarkParty then NS.Safe("party on the map", NS.Dungeons.MarkParty) end
end

function Pa:Init()
  started = GetTime()
  C_Timer.NewTicker(1, function() NS.Safe("path to party", Pa.Tick) end)
  NS.On("GROUP_ROSTER_UPDATE", function() NS.Debounce("partyRoster", 1, function() lastSig = nil; NS.Safe("path to party", Pa.Tick) end) end)
end

NS.Command("party", "- Path to party: on, off, or no word to switch it", function(rest)
  rest = (rest or ""):lower()
  if rest == "on" then Pa.SetOn(true)
  elseif rest == "off" then Pa.SetOn(false)
  else Pa.SetOn(not Pa.On()) end
end)
