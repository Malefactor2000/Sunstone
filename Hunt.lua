-- Sunstone: what you're out to farm, on the map. Go on a creature points the arrow at its nearest spot and marks every spot it's
-- known to spawn at, on the world map and the minimap, with a pink crosshair (your quests' marks are round and blue, rares are skulls).
-- The marks stay until you're done: right-click one, press Stop where you pressed Go, or /sun hunt off. Going for another creature
-- swaps them. Facts: the quest data's spawn spots. Information only: nothing here targets or fights.

local _, NS = ...
local Hu = NS.Module("Hunt")
NS.Hunt = Hu
local E = NS.Engine
local Mp = NS.MapPins

local REF = "SunstoneHunt"
local PINK = { 1, 0.38, 0.72 }
Hu.COLOR = PINK
local TOGETHER = 0.7      -- percent of the map: closer than this is one mark on the map (the minimap keeps them apart)
local MOST = 60           -- marks on the map at once: more than that and near ones are joined further
local SPOT = 0.06         -- a farm spot is about this much of the map each way (Engine.lua BuildCamps)
-- creatures that take turns at the same spots: kill either one and the next there can be the other (a player, 31 December 2026)
local SHARE = { [3919] = { 3834 }, [3834] = { 3919 } } -- Withered Ancient, Crazed Ancient (Ashenvale)
local abs, floor, min = math.abs, math.floor, math.min

function Hu.On() return not (NS.db and NS.db.huntMarks == false) end
local function Now() return NS.cdb and type(NS.cdb.hunt) == "table" and type(NS.cdb.hunt.ids) == "table" and NS.cdb.hunt or nil end
Hu.Now = Now

local function Ids(what)
  if type(what) == "number" then return { what } end
  local out = {}
  for _, id in ipairs(type(what) == "table" and what or {}) do if type(id) == "number" and #out < 6 then out[#out + 1] = id end end
  return out
end
local function Key(ids, near) return table.concat(ids, ",") .. (near and string.format("@%d:%.3f,%.3f", near.m, near.x, near.y) or "") end

-- is this what's marked now? (the Go button says Stop then)
function Hu.Is(what, near)
  local h = Now()
  if not h or not what or not Hu.On() then return false end
  return Key(Ids(what), near) == Key(h.ids, h.near)
end

-- every known spot of these creatures: { m, x, y (0-1), id }. One creature on its own also gets the spots of those it takes turns with.
local function Shared(ids, near) return not near and #ids == 1 and SHARE[ids[1]] or nil end
function Hu.Spots(ids, near)
  local out = {}
  for _, other in ipairs(Shared(ids, near) or {}) do
    for _, p in ipairs(E.Points("Npc", other)) do out[#out + 1] = { m = p.m, x = p.x, y = p.y, id = ids[1] } end
  end
  for _, id in ipairs(ids) do
    for _, p in ipairs(E.Points("Npc", id)) do
      if not near or (p.m == near.m and abs(p.x - near.x) <= SPOT and abs(p.y - near.y) <= SPOT) then
        out[#out + 1] = { m = p.m, x = p.x, y = p.y, id = id }
      end
    end
  end
  return out
end

-- spots closer together than r percent of the map become one: { m, x, y (0-1), n, ids }
function Hu.Join(spots, r)
  local out = {}
  for _, p in ipairs(spots) do
    local g
    for _, o in ipairs(out) do
      if o.m == p.m then
        local dx, dy = (o.sx / o.n - p.x) * 100, (o.sy / o.n - p.y) * 100
        if dx * dx + dy * dy <= r * r then g = o break end
      end
    end
    if g then g.n, g.sx, g.sy = g.n + 1, g.sx + p.x, g.sy + p.y
    else g = { m = p.m, n = 1, sx = p.x, sy = p.y, ids = {} }; out[#out + 1] = g end
    local has
    for _, id in ipairs(g.ids) do if id == p.id then has = true end end
    if not has then g.ids[#g.ids + 1] = p.id end
  end
  for _, g in ipairs(out) do g.x, g.y = g.sx / g.n, g.sy / g.n end
  return out
end

local function Upper(s) return (s:gsub("^%l", string.upper)) end
local function Mark(g, total, size, turns)
  local names, lines = {}, {}
  for i, id in ipairs(g.ids) do
    names[i] = E.NpcName(id)
    local lv = E.Creature(id)
    if #g.ids == 1 then if lv ~= "" then lines[1] = Upper(lv) end
    else lines[#lines + 1] = names[i] .. (lv ~= "" and (": " .. lv) or "") end
  end
  lines[#lines + 1] = total == 1 and "Its only known spot." or g.n > 1 and string.format("%d of the %d known spots are right here.", g.n, total)
    or string.format("One of %d known spots. It may have wandered off a little, or be dead for now.", total)
  if turns then lines[#lines + 1] = turns end
  return { m = g.m, x = g.x * 100, y = g.y * 100, t = table.concat(names, ", "), lines = lines, bare = true, tex = NS.MEDIA .. "pin_hunt.png",
           color = PINK, size = size + min(5, g.n - 1), right = Hu.Stop, rightText = "done farming, take these marks off", hunt = true }
end

-- "Crazed Ancient takes turns with it at these spots: ..."
function Hu.Turns(h)
  local others = Shared(h.ids, h.near)
  if not others then return nil end
  local names = {}
  for k, id in ipairs(others) do names[k] = E.NpcName(id) end
  return string.format("%s comes up at the same spots. Kill those too: the next one there can be a %s.", table.concat(names, " or "), E.NpcName(h.ids[1]))
end

-- What's drawn: Hu.items on the world map (the smooth map asks for the same), Hu.near on the minimap
Hu.items, Hu.near = {}, {}
local pool, mini = {}, {}
function Hu.Draw()
  Hu.items, Hu.near = {}, {}
  local h = Now()
  if h and Hu.On() and E.Lib() then
    local spots, turns = Hu.Spots(h.ids, h.near), Hu.Turns(h)
    local r, list = TOGETHER, nil
    repeat
      list = Hu.Join(spots, r)
      r = r * 1.5
    until #list <= MOST or r > 30
    for _, g in ipairs(list) do Hu.items[#Hu.items + 1] = Mark(g, #spots, 18, turns) end
    local fine = Hu.Join(spots, 0.15)
    for k = 1, min(#fine, 120) do Hu.near[k] = Mark(fine[k], #spots, 15, turns) end
  end
  local pins = NS.Pins()
  if pins then
    pins:RemoveAllWorldMapIcons(REF)
    pins:RemoveAllMinimapIcons(REF)
    for _, p in ipairs(pool) do p:Hide() end
    for _, p in ipairs(mini) do p:Hide() end
    for k, d in ipairs(Hu.items) do
      pool[k] = pool[k] or Mp.NewPin()
      Mp.Dress(pool[k], d)
      pool[k]:Hide() -- (the map library shows it when its place is on the map)
      pins:AddWorldMapIconMap(REF, pool[k], d.m, d.x / 100, d.y / 100, HBD_PINS_WORLDMAP_SHOW_PARENT or 1)
    end
    for k, d in ipairs(Hu.near) do
      mini[k] = mini[k] or Mp.NewPin()
      Mp.Dress(mini[k], d)
      mini[k]:Hide()
      pins:AddMinimapIconMap(REF, mini[k], d.m, d.x / 100, d.y / 100, true, false)
    end
  end
  if NS.Atlas and NS.Atlas.Shown and NS.Atlas.Shown() then NS.Atlas.Redraw() end
end

local function Changed()
  NS.Safe("farming marks", Hu.Draw)
  if NS.Window then -- (Go and Stop, and the route tab's line about it)
    if NS.Window.Redo then NS.Safe("farming marks", NS.Window.Redo) end
    if NS.Window.Refresh then NS.Safe("farming marks", NS.Window.Refresh) end
  end
end

-- a farm spot's creatures, for a row's hunt
function Hu.Mobs(mobs)
  local ids = {}
  for _, m in ipairs(mobs or {}) do ids[#ids + 1] = m.id end
  return Ids(ids)
end

function Hu.Title(h)
  local n = E.NpcName(h.ids[1])
  return #h.ids == 1 and n or #h.ids == 2 and (n .. " and " .. E.NpcName(h.ids[2])) or string.format("%s and %d more kinds", n, #h.ids - 1)
end

-- Go on a creature (or on a farm spot's creatures, near = the spot): marks them. -> the nearest spot, for the arrow
function Hu.Start(what, near)
  if not Hu.On() then return nil end
  local ids = Ids(what)
  near = near and { m = near.m, x = near.x, y = near.y } or nil
  local spots = #ids > 0 and Hu.Spots(ids, near) or {}
  if #spots == 0 then return nil end
  local h = { ids = ids, near = near }
  NS.cdb.hunt = h
  NS.Print(string.format("%s: %s marked on your maps with a pink crosshair. Done farming? Right-click a mark, or /sun hunt off.", Hu.Title(h),
                         #spots == 1 and "its one known spot is" or (#spots .. " known spots are")))
  local turns = Hu.Turns(h)
  if turns then NS.Print(turns) end
  Changed()
  if near or #ids > 1 then return nil end
  local pts = {}
  for _, p in ipairs(E.Points("Npc", ids[1])) do pts[#pts + 1] = p end
  for _, other in ipairs(Shared(ids) or {}) do
    for _, p in ipairs(E.Points("Npc", other)) do pts[#pts + 1] = p end
  end
  return (E.Nearest(pts))
end

function Hu.Stop()
  local h = Now()
  if not h then return false end
  local name = Hu.Title(h)
  NS.cdb.hunt = nil
  if GameTooltip then GameTooltip:Hide() end
  local A = NS.Arrow
  if A and A.manual and A.manual.hunt then A.Clear() end -- (the arrow was for it too)
  NS.Print("done with " .. name .. ": the marks are off your maps.")
  Changed()
  return true
end

function Hu.SetOn(on)
  if on then NS.db.huntMarks = nil else NS.db.huntMarks = false end
  Changed()
end

-- a line in the window while something's marked, with the way to turn it off
function Hu.Row()
  local h = Now()
  if not h or not Hu.On() then return nil end
  local n = #Hu.Spots(h.ids, h.near)
  if n == 0 then return nil end
  local turns = Hu.Turns(h)
  return { t = "Farming: " .. Hu.Title(h), key = "hunton", tex = "Interface\\Icons\\Ability_Hunter_MarkedForDeath", ring = "good", still = true, actLabel = "Stop", act = Hu.Stop,
           d = string.format("%s marked on your maps with a pink crosshair. Click one for the arrow. Stop takes them off; so does right-clicking a mark.",
                             n == 1 and "Its one known spot is" or (n .. " known spots are")) .. (turns and (" " .. turns) or "") }
end

NS.Command("hunt", "[off] - the pink marks for a creature you picked with Go: what's marked, or take them off", function(rest)
  rest = (rest or ""):lower()
  local h = Now()
  if rest == "off" or rest == "stop" or rest == "clear" or rest == "done" then
    if not Hu.Stop() then NS.Print("nothing is marked for farming.") end
  elseif h then NS.Print("marked for farming: " .. Hu.Title(h) .. ". /sun hunt off takes the marks off.")
  else NS.Print("nothing is marked for farming. Press Go on a creature (search its name, or open what drops an item) to mark every spot it's known at.") end
end)

NS.Setting("On the world map", "What you're farming", "Go on a creature marks every spot it's known at with a pink crosshair, until you press Stop or right-click a mark.",
           Hu.On, Hu.SetOn)

function Hu:Init()
  NS.QuestsReady(function() C_Timer.After(6, function() NS.Safe("farming marks", Hu.Draw) end) end)
  NS.On("PLAYER_ENTERING_WORLD", function(login)
    if login then
      C_Timer.After(12, function()
        local h = Now()
        if h and Hu.On() then NS.Print("still marked for farming: " .. Hu.Title(h) .. ". Right-click a mark or /sun hunt off when you're done.") end
      end)
    end
  end)
end
