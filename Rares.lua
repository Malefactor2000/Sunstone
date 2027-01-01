-- Sunstone: rare creatures on the map. Every spot one is known to spawn at has a silver skull; the mark turns purple while that rare is up where the
-- game shows it to you (its name bar, your target, or under the mouse), and back to silver when it's dead, not there any more, or a few minutes
-- out of sight. (Asked for 25 December 2026: "All rares get a silver mark where they're known to spawn ... they turn back to silver if they're not
-- currently up and active". Purple, not gold: every other colour on the map means something else already.)
-- An add-on only knows what the game shows around you: nothing here can tell what's up across a zone, and nothing is read or sent anywhere else.
-- Spawn spots: the quest database's. A rare met away from them is remembered, for all your characters. It only looks and tells.

local _, NS = ...
local Ra = NS.Module("Rares")
NS.Rares = Ra
local E, Mp = NS.Engine, NS.MapPins
local REF = "SunstoneRares"
local List = function(t) return type(t) == "table" and t or {} end

local APART = 150        -- yards between two silver marks of the same rare (a wanderer has dozens of spots in the database)
local NEAR = 100         -- yards: a rare you see stands at the known spot this close to you, if there's one
Ra.STAY = 5 * 60         -- seconds a mark stays purple once the rare is out of your sight
Ra.AGAIN = 10 * 60       -- seconds before the same rare is said again
local TICK, MISSED, EMPTY = 5, 3, 25 -- standing within EMPTY yards of a purple mark for MISSED looks without seeing it: not there any more
local OLD = { 200000, 244999 }       -- Season of Discovery's creatures, still in the database and not in Forever
local SILVER, PURPLE = { 0.88, 0.91, 0.97 }, { 0.84, 0.28, 1 }

function Ra.On() return Mp.On("rares") and true or false end
local function Say() return not (NS.db and NS.db.rareSay == false) end
local function Table(k) NS.db[k] = type(NS.db[k]) == "table" and NS.db[k] or {} return NS.db[k] end
local function Saw() return Table("rareSaw") end     -- [npc] = { t = last seen alive, d = seen dead, g = found gone, m, x, y (0-100), said }
local function Spots() return Table("rareSpots") end -- [npc] = { m, x, y, m, x, y ... } where you met one no spot is known for
local function NotRare() return Table("rareNot") end -- [npc] = true: the database says rare, the game says it isn't
local function Plain(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end

local function Ago(t)
  local s = time() - t
  if s < 60 then return "a moment ago" end
  local n, w
  if s < 3600 then n, w = s / 60, "minute" elseif s < 86400 then n, w = s / 3600, "hour" else n, w = s / 86400, "day" end
  n = math.floor(n + 0.5)
  return n .. " " .. w .. (n == 1 and "" or "s") .. " ago"
end

---------------------------------------------------------------------------
-- Which ones, and where
---------------------------------------------------------------------------
local info, marks -- info[npc] = { n, lo, hi, elite, marks = { its marks } }; marks = every mark, see Mark
local onScreen, plates = {}, {} -- [npc] = true; [unit] = npc

local function Side(npc) return E.Q("Npc", npc, "friendlyToFaction") == E.Side() end -- (your own side's: nothing to hunt)
local function Known(npc) -- a rare as far as the data says
  local r = E.Q("Npc", npc, "rank")
  return (r == 2 or r == 4) and not Side(npc)
end
local function Level(i)
  if not i.lo or i.lo > 63 then return "" end
  return i.lo == i.hi and (", level " .. i.lo) or (", levels " .. i.lo .. " to " .. i.hi)
end
local function Kind(i) return (i.elite and "Rare elite" or "Rare") .. Level(i) end

function Ra.State(npc) -- "up", "dead", "gone", "seen" (a while ago) or nil, and when
  local s = NS.db and Saw()[npc]
  if type(s) ~= "table" or not s.t and not s.d then return nil end
  local t = s.t or 0
  if s.d and s.d >= t then return "dead", s.d end
  if onScreen[npc] then return "up", t end
  if s.g and s.g >= t then return "gone", s.g end
  if time() - t <= Ra.STAY then return "up", t end
  return "seen", t
end
local function StateLine(npc)
  local st, t = Ra.State(npc)
  if st == "up" then return onScreen[npc] and "Up right now, close to you." or ("Up: seen " .. Ago(t) .. ".") end
  if st == "dead" then return "Dead: killed or found dead " .. Ago(t) .. "." end
  if st == "gone" then return "Gone when you looked " .. Ago(t) .. "." end
  if st == "seen" then return "Last seen up " .. Ago(t) .. "." end
end
local function Kills(npc)
  local m = NS.Recorder and NS.Recorder.DB and List(NS.Recorder.DB().mobs)[npc]
  local k = type(m) == "table" and tonumber(m.k) or 0
  if k > 0 then return "You've killed it " .. (k == 1 and "once." or k == 2 and "twice." or (k .. " times.")) end
end
-- (worked out when you point at one; shared by all of them)
local LINES = {
  function(d) return Kind(d.of) .. "." end,
  function(d) return d.up and StateLine(d.npc) or nil end,
  function(d)
    if d.mine then return "You met it here." end
    local n = #d.of.marks
    return n > 1 and ("One of " .. n .. " places it's known to spawn or walk.") or "Where it's known to spawn."
  end,
  function(d) return not d.up and StateLine(d.npc) or nil end,
  function(d) return Kills(d.npc) end,
}

local function Mark(npc, i, m, x, y, mine)
  local d = { npc = npc, of = i, m = m, x = x, y = y, x0 = x, y0 = y, m0 = m, t = i.n, lines = LINES, glyph = "rare", bare = true, color = SILVER, size = 16, mine = mine,
              hide = Mp.HideKey("r" .. npc, m, x, y) }
  i.marks[#i.marks + 1] = d
  marks[#marks + 1] = d
  return d
end
local function Info(npc, into)
  local i = into[npc]
  if i then return i end
  local r = E.Q("Npc", npc, "rank")
  local n = E.NpcName(npc)
  i = { n = n:find("^NPC %d") and "A rare creature" or n, elite = r == 2 or r == 1, marks = {},
        lo = tonumber(E.Q("Npc", npc, "minLevel")), hi = tonumber(E.Q("Npc", npc, "maxLevel")) }
  i.hi = i.hi or i.lo
  into[npc] = i
  return i
end

local function Fill()
  local L = E.Lib()
  local all, not_ = {}, NotRare()
  marks = {}
  for _, npc in ipairs(L and L.Npc.GetAllIds and L.Npc.GetAllIds() or {}) do
    E.Yield()
    if not (npc >= OLD[1] and npc <= OLD[2]) and not not_[npc] and Known(npc) then
      local i = Info(npc, all)
      for _, p in ipairs(E.SpawnPoints(E.Q("Npc", npc, "spawns"), 300)) do
        local ok = p.wx ~= nil
        for _, d in ipairs(i.marks) do if ok and d.p.inst == p.inst and (E.Yards(p, d.p) or 0) < APART then ok = false end end
        if ok then Mark(npc, i, p.m, p.x * 100, p.y * 100).p = p end
      end
    end
  end
  for npc, s in pairs(Spots()) do -- the ones you met somewhere else
    if type(npc) == "number" and type(s) == "table" and not not_[npc] then
      local i = Info(npc, all)
      for k = 1, #s - 2, 3 do Mark(npc, i, s[k], s[k + 1], s[k + 2], true).p = E.Point(s[k], s[k + 1] / 100, s[k + 2] / 100) end
    end
  end
  return all
end
function Ra.Build(done)
  if info then if done then done() end return end
  if not E.Lib() or E.Busy("rares") then return end
  E.Job("rares", Fill, function(all)
    info = all
    for npc in pairs(Saw()) do Ra.Settle(npc) end
    Ra.Draw()
    if done then done() end
  end)
end
function Ra.Info(npc) return info and info[npc] end

---------------------------------------------------------------------------
-- Purple or silver
---------------------------------------------------------------------------
local shown -- what's up, as last drawn
local function Silver(d)
  d.up, d.color, d.size, d.m, d.x, d.y, d.sheet = nil, SILVER, 16, d.m0, d.x0, d.y0, nil
end
-- the rare's mark as its state says: the one nearest to where it was seen turns purple and stands there
function Ra.Settle(npc)
  local i = info and info[npc]
  local s = Saw()[npc]
  if not i then
    if not info or Ra.State(npc) ~= "up" then return end
    i = Info(npc, info)
  end
  for _, d in ipairs(i.marks) do if d.up then Silver(d) end end
  if Ra.State(npc) ~= "up" or not (s and s.m) then return end
  local at, best, bd = E.Point(s.m, s.x / 100, s.y / 100), nil, nil
  for _, d in ipairs(i.marks) do
    local y = d.p and E.Yards(at, d.p)
    if y and y < (bd or APART + NEAR) then best, bd = d, y end
  end
  if not best then -- nowhere near a known spot: remembered
    local list = Spots()[npc] or {}
    Spots()[npc] = list
    if #list < 24 then list[#list + 1] = s.m; list[#list + 1] = s.x; list[#list + 1] = s.y end
    best = Mark(npc, i, s.m, s.x, s.y, true)
    best.p = at
  end
  Ra.live = true
  best.up, best.color, best.size, best.m, best.x, best.y, best.sheet = true, PURPLE, 20, s.m, s.x, s.y, nil
end

local function Rare(npc, unit) -- what the game calls it; where it doesn't say, the data
  if unit and UnitClassification then
    local ok, c = pcall(UnitClassification, unit)
    if ok and Plain(c) and type(c) == "string" and c ~= "" then
      if c == "rare" or c == "rareelite" then NotRare()[npc] = nil return true end
      if Known(npc) and not NotRare()[npc] then -- (Forever made it an ordinary one)
        NotRare()[npc] = true
        local i = info and info[npc]
        if i then
          for k = #marks, 1, -1 do if marks[k].npc == npc then table.remove(marks, k) end end
          info[npc] = nil
          Ra.Draw()
        end
      end
      return false
    end
  end
  return Known(npc) and not NotRare()[npc]
end

local function Dead(unit)
  local ok, d = pcall(UnitIsDead, unit)
  return ok and Plain(d) and d == true
end
local function ID(unit)
  local g = NS.GUID(unit)
  return g and NS.Recorder and NS.Recorder.NpcID(g)
end
local function Changed(npc)
  Ra.Settle(npc)
  NS.Debounce("rares", 0.2, Ra.Draw)
end

function Ra.Seen(unit)
  local npc = ID(unit)
  if not npc or not Rare(npc, unit) or Side(npc) then return nil end
  local s = Saw()[npc] or {}
  Saw()[npc] = s
  if Dead(unit) then Ra.Died(npc) return npc end
  local was, now = Ra.State(npc), time()
  s.t, s.d, s.g, s.miss = now, nil, nil, nil
  local here = E.Here()
  if here and here.wx then
    local best, bd
    for _, p in ipairs(E.SpawnPoints(E.Q("Npc", npc, "spawns"), 300)) do
      local y = E.Yards(here, p)
      if y and y < (bd or NEAR) then best, bd = p, y end
    end
    best = best or here
    local x, y = math.floor(best.x * 1000 + 0.5) / 10, math.floor(best.y * 1000 + 0.5) / 10
    -- (still in view and no known spot nearer: it stays where it was first seen, not wherever you walk)
    if was ~= "up" or not s.m or bd or E.Yards(here, E.Point(s.m, s.x / 100, s.y / 100)) == math.huge then
      if s.m ~= best.m or s.x ~= x or s.y ~= y then s.m, s.x, s.y = best.m, x, y; was = nil end
    end
  end
  if was ~= "up" then
    Changed(npc)
    if Ra.On() and Say() and now - (s.said or 0) > Ra.AGAIN then
      s.said = now
      local i = info and info[npc] or Info(npc, {})
      NS.Print("|cffd37dff" .. i.n .. "|r is up near you (" .. Kind(i):gsub("^R", "r") .. ")." .. (s.m and here and here.wx and " Its mark is purple on your map." or ""))
      local kit = SOUNDKIT and (SOUNDKIT.MAP_PING or SOUNDKIT.IG_QUEST_LIST_OPEN)
      if kit and PlaySound then pcall(PlaySound, kit, "Master") end
    end
  end
  return npc
end

function Ra.Died(npc) -- seen dead, or killed by you or your group
  if not npc or not (Saw()[npc] or info and info[npc]) then return end
  local s = Saw()[npc] or {}
  Saw()[npc] = s
  if s.d and s.d >= (s.t or 0) then return end
  s.d = time()
  onScreen[npc] = nil
  Changed(npc)
end

local function PlatesOn() local v = NS.GetCVar and NS.GetCVar("nameplateShowEnemies") return v == nil or tostring(v) == "1" end
Ra.PlatesOn = PlatesOn

-- every few seconds, while a rare is up as far as you know: still there?
function Ra.Look()
  wipe(onScreen)
  for unit, npc in pairs(plates) do
    if ID(unit) == npc then
      if Dead(unit) then Ra.Died(npc) else
        onScreen[npc] = true
        Saw()[npc].t = time()
      end
    else
      plates[unit] = nil
    end
  end
  for _, unit in ipairs({ "target", "mouseover" }) do
    local npc = ID(unit)
    if npc and not onScreen[npc] and Saw()[npc] and Ra.Seen(unit) and not Dead(unit) then onScreen[npc] = true end
  end
  if not info then return end
  local list = {}
  for npc, s in pairs(Saw()) do
    if Ra.State(npc) == "up" then
      local y = not onScreen[npc] and s.m and PlatesOn() and E.Yards(nil, E.Point(s.m, s.x / 100, s.y / 100))
      s.miss = y and y < EMPTY and (s.miss or 0) + 1 or nil
      if s.miss and s.miss >= MISSED then s.g, s.miss = time(), nil else list[#list + 1] = npc end
    end
  end
  Ra.live = #list > 0
  table.sort(list)
  local sig = table.concat(list, ",")
  if sig ~= shown then
    for _, d in ipairs(marks) do if d.up and Ra.State(d.npc) ~= "up" then Silver(d) end end
    for _, npc in ipairs(list) do Ra.Settle(npc) end
    shown = sig
    Ra.Draw()
  end
end

---------------------------------------------------------------------------
-- Drawing: the game's map and minimap (the smooth map asks for Marks itself)
---------------------------------------------------------------------------
local pool, mini = {}, {}
function Ra.Marks() -- the marks to show now
  if not marks or not info or not Ra.On() then return {} end
  if not Ra.list then
    local out = {}
    for _, d in ipairs(marks) do if d.up or not Mp.IsHidden(d.hide) then out[#out + 1] = d end end
    table.sort(out, function(a, b) return (a.up and 1 or 0) < (b.up and 1 or 0) end) -- (the ones up last: on top)
    Ra.list = out
  end
  return Ra.list
end
function Ra.Draw()
  Ra.list = nil
  local pins = NS.Pins()
  if not pins then return end
  pins:RemoveAllWorldMapIcons(REF)
  pins:RemoveAllMinimapIcons(REF)
  for _, p in ipairs(pool) do p:Hide() end
  for _, p in ipairs(mini) do p:Hide() end
  local map = WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  local n, k = 0, 0
  for _, d in ipairs(Ra.Marks()) do
    if map and (d.m == map or d.up) then -- (only the map you're looking at: there are hundreds)
      n = n + 1
      pool[n] = pool[n] or Mp.NewPin()
      Mp.Dress(pool[n], d)
      pins:AddWorldMapIconMap(REF, pool[n], d.m, d.x / 100, d.y / 100, d.up and (HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2) or nil)
    end
    if d.up then
      k = k + 1
      mini[k] = mini[k] or Mp.NewPin()
      Mp.Dress(mini[k], d)
      mini[k]:SetSize(17, 17)
      pins:AddMinimapIconMap(REF, mini[k], d.m, d.x / 100, d.y / 100, true, false)
    end
  end
  if NS.Atlas and NS.Atlas.Shown and NS.Atlas.Shown() then NS.Atlas.Redraw() end
end

---------------------------------------------------------------------------
-- The page: a zone's rares (Map markers, or /sun rares)
---------------------------------------------------------------------------
local function Zones() -- [map] = { rare numbers, lowest level first }
  local out = {}
  for npc, i in pairs(info or {}) do
    local seen = {}
    for _, d in ipairs(i.marks) do
      if not seen[d.m0] then
        seen[d.m0] = true
        out[d.m0] = out[d.m0] or {}
        table.insert(out[d.m0], npc)
      end
    end
  end
  for _, l in pairs(out) do
    table.sort(l, function(a, b)
      local x, y = info[a], info[b]
      if (x.lo or 0) ~= (y.lo or 0) then return (x.lo or 0) < (y.lo or 0) end
      return x.n < y.n
    end)
  end
  return out
end
local function MapName(m) return NS.Travel and NS.Travel.MapName and NS.Travel.MapName(m) or ("map " .. tostring(m)) end
local function Row(npc, m)
  local i, here = info[npc], E.Here()
  local n, best, bd = 0, nil, nil
  for _, d in ipairs(i.marks) do
    if d.m0 == m then
      n = n + 1
      local y = d.up and -1 or here and d.p and E.Yards(here, d.p) or math.huge
      if not best or y < bd then best, bd = d, y end
    end
  end
  local d = Kind(i) .. ". " .. (n == 1 and "One known spot." or (n .. " known places; the nearest is the one shown."))
  for _, x in ipairs({ StateLine(npc) or "", Kills(npc) or "" }) do if x ~= "" then d = d .. " " .. x end end
  return { t = i.n, d = d, m = best.m, x = best.x / 100, y = best.y / 100, ring = Ra.State(npc) == "up" and "good" or nil, still = true, hunt = npc }
end
function Ra.Page(m)
  local rows = {}
  if not info then
    if not E.Lib() then return { title = "Rare creatures", rows = { { t = "The quest data isn't loaded yet", still = true } } } end
    Ra.Build(function() if NS.Window and NS.Window.Redo then NS.Window.Redo() end end)
    return { title = "Rare creatures", rows = { { t = "Looking them up", d = "A few seconds.", still = true } } }
  end
  local zones, here = Zones(), E.Here()
  local mine = m or here and here.m
  if not Ra.On() then
    rows[#rows + 1] = { t = "Rares are off on the map", still = true, actLabel = "Turn on",
                        act = function() Mp.Set("rares", true); if NS.Window and NS.Window.Redo then NS.Window.Redo() end end }
  end
  if not PlatesOn() then
    local ok, key = pcall(function() return GetBindingKey and GetBindingKey("NAMEPLATES") end)
    rows[#rows + 1] = { t = "Enemy name bars are off", ring = "bad", still = true,
                        d = "They're how a rare you walk past is noticed. " .. (ok and type(key) == "string" and ("Your key for them: " .. key .. ". ") or "Turn them on in the game's options. ")
                          .. "Without them, only one you target or point at turns purple." }
  end
  local list = List(mine and zones[mine])
  rows[#rows + 1] = { h = mine and ("In " .. MapName(mine)) or "Where you are" }
  if #list == 0 then rows[#rows + 1] = { t = "None known here", still = true } end
  for _, npc in ipairs(list) do rows[#rows + 1] = Row(npc, mine) end
  if not m then
    local names = {}
    for z in pairs(zones) do if z ~= mine then names[#names + 1] = { z, MapName(z) } end end
    table.sort(names, function(a, b) return a[2] < b[2] end)
    rows[#rows + 1] = { h = "Other zones" }
    for _, z in ipairs(names) do
      rows[#rows + 1] = { t = z[2], d = #zones[z[1]] .. (#zones[z[1]] == 1 and " rare" or " rares"), page = function() return Ra.Page(z[1]) end }
    end
  end
  rows[#rows + 1] = { h = "How it works" }
  rows[#rows + 1] = { t = "Silver, and purple", still = true,
                      d = "Silver: it's known to spawn there. Purple: it's up, and your game showed it to you: its name bar, your target, or under your mouse. "
                        .. "Back to silver when it's dead, not there any more, or " .. math.floor(Ra.STAY / 60) .. " minutes out of your sight. "
                        .. "No add-on can see what's up across a whole zone, so silver doesn't mean it's not there." }
  return { title = m and (MapName(m) .. ": rares") or "Rare creatures", rows = rows, icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
           sub = "Click a mark on the map for the arrow" }
end

function Ra:Init()
  NS.On("NAME_PLATE_UNIT_ADDED", function(unit)
    NS.Safe("rares", function()
      local npc = Ra.Seen(unit)
      if npc and not Dead(unit) then plates[unit] = npc; onScreen[npc] = true end
    end)
  end)
  NS.On("NAME_PLATE_UNIT_REMOVED", function(unit)
    local npc = plates[unit]
    if not npc then return end
    plates[unit] = nil
    NS.Safe("rares", function()
      if ID(unit) == npc and Dead(unit) then Ra.Died(npc) end
      onScreen[npc] = nil
    end)
  end)
  NS.On("PLAYER_TARGET_CHANGED", function() NS.Safe("rares", Ra.Seen, "target") end)
  NS.On("UPDATE_MOUSEOVER_UNIT", function() NS.Safe("rares", Ra.Seen, "mouseover") end)
  C_Timer.After(12, function() NS.Safe("rares", Ra.Build) end)
  if C_Timer.NewTicker then
    C_Timer.NewTicker(TICK, function()
      if next(plates) or Ra.live then NS.Safe("rares", Ra.Look) end
    end)
  end
  if WorldMapFrame then
    local function Map() NS.Safe("rares", Ra.Draw) end
    if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", Map) end
    if WorldMapFrame.HookScript then WorldMapFrame:HookScript("OnShow", Map) end
  end
end

NS.Setting("On the world map", "Say when a rare is up near you", "One line in chat and a short sound, at most every 10 minutes for the same one.",
  function() return Say() end, function(v) NS.db.rareSay = v and true or false end)
NS.Command("rares", "- the rare creatures of your zone: where each spawns, and which you've seen up", function()
  if not NS.Window then return end
  NS.Window.Open("guide")
  if NS.Window.OpenPage then NS.Window.OpenPage(function() return Ra.Page() end) end
end)
