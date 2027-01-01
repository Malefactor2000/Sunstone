-- Sunstone: which of a giver's quests to take. A giver often has two or three and your round wants one of them; taking them all sends you off
-- for the rest (asked for by the user, 24 December 2026). So beside the giver's window a small note names the ones to take and the ones to
-- leave, and why; with one quest open, whether to take that one. With the leveling guide it's the guide's step; with only the XP run on, the run's.
-- At a flight master the same note says where to fly for the route's next stop, with a star over that point on the flight map (the user's
-- idea, 24 December 2026).
-- Information only: it accepts and declines nothing, and starts no flight.

local _, NS = ...
local Gv = NS.Module("Giver")
NS.Giver = Gv
local floor, max, min = math.floor, math.max, math.min

local note, open -- the frame; what it's showing for: "gossip", "quest" or "flight"
local shown -- the quests it's about

function Gv.On() return not (NS.db and NS.db.giverNote == false) end

-- true / false and a few words why, true = no hurry: take it while you're here, it waits in your log; nil and why when Sunstone can't say (yet);
-- nil alone when it has nothing to say about it
function Gv.Advice(id)
  local yes, why, later = Gv.Judge(id)
  -- the route and this note never disagree: what the route sends you here for (an event's, your goal's) is one to take
  if (not yes and (why or yes == false) or later and why ~= "for a later step") and NS.Route.Picking(id) then return true, "on your route" end
  return yes, why, later
end
function Gv.Judge(id)
  local Lg, X = NS.LevelGuide, NS.XPRun
  if Lg and (Lg.Following() or Lg.Waiting()) then return Lg.Advice(id) end
  if X and X.On() then
    if X.Never(id) then return false, "you switched it off" end
    if X.Picked(id) then return true end
    if not X.CanWait(id) then return false, "not on your round" end
    -- room for it in your log: worth taking along when it's done around where your round goes
    local E, Lv = NS.Engine, NS.Leveling
    local f, here = Lv and Lv.Info(id), E.Here()
    if not f or not here or not here.wx then return nil, "Sunstone can't tell where it takes you" end
    local way, L = { here }, UnitLevel("player") or 1
    for i, s in ipairs(NS.cdb.route and NS.cdb.route.enabled and NS.Route.stops or {}) do
      if i > 30 then break end
      if s.wx and (s.inst == nil or s.inst == here.inst) then way[#way + 1] = { wx = s.wx, wy = s.wy, m = s.m, inst = here.inst } end
    end
    local ok, far = Lg.OnTheWay(f, way, L, Lv.Usual(L))
    if ok then return true, nil, true end
    return false, far and "out of your way, " .. Lg.Where(f) or "slow for what it pays"
  end
end

local function C(hex, s) return "|cff" .. NS.HEX[hex] .. s .. "|r" end
local function Line(id, why)
  local E = NS.Engine
  return (E.QuestName(id) or "?") .. (why and C("dim", "  " .. why) or "")
end

-- The note's text for the quests on offer, or nil (nothing to say, or the one quest there is to be taken anyway is already clear)
function Gv.Text(ids)
  local take, later, leave, ask = {}, {}, {}, {}
  table.sort(ids, function(a, b) return a < b end)
  for _, id in ipairs(ids) do
    local yes, why, wait = Gv.Advice(id)
    local l = yes and (wait and later or take) or yes == false and leave or yes == nil and why and ask
    if l then l[#l + 1] = Line(id, why) end
  end
  if #take + #later + #leave + #ask == 0 then return nil end
  local out = {}
  if #take > 0 then out[#out + 1] = C("good", "Take") out[#out + 1] = table.concat(take, "\n") end
  if #later > 0 then -- (the log holds 40: taken while you're here, it saves the way back)
    if #out > 0 then out[#out + 1] = " " end
    out[#out + 1] = C("good", "Take for later") .. C("dim", "  room for " .. NS.XPRun.LogRoom() .. " more")
    out[#out + 1] = table.concat(later, "\n")
  end
  if #leave > 0 then
    if #out > 0 then out[#out + 1] = " " end
    out[#out + 1] = C("warn", "Leave for now")
    out[#out + 1] = table.concat(leave, "\n")
  end
  local waiting = NS.LevelGuide and NS.LevelGuide.Unsure()
  if #ask > 0 then
    if #out > 0 then out[#out + 1] = " " end
    out[#out + 1] = C("accent", waiting and "Not sure yet" or "Up to you")
    out[#out + 1] = table.concat(ask, "\n")
  end
  if waiting and #ask > 0 then out[#out + 1] = " " out[#out + 1] = C("dim", "The guide is still working out your plan. This note fills in by itself.") end
  return table.concat(out, "\n")
end

local function Frame()
  if note then return note end
  note = CreateFrame("Frame", "SunstoneGiverFrame", UIParent)
  note:SetSize(250, 60)
  note:SetFrameStrata("HIGH")
  note:SetClampedToScreen(true)
  note:EnableMouse(false) -- (clicks go through it)
  note.border = NS.Rounded(note, NS.C.border, "round.png", 12, -2)
  note.back = NS.Rounded(note, NS.C.bg, "round.png", 11, -1, 1)
  note.title = note:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  note.title:SetPoint("TOPLEFT", 12, -10)
  note.title:SetTextColor(unpack(NS.C.accent))
  note.text = note:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  note.text:SetPoint("TOPLEFT", 12, -26)
  note.text:SetWidth(226)
  note.text:SetJustifyH("LEFT")
  note.text:SetJustifyV("TOP")
  note.text:SetSpacing(3)
  note.text:SetTextColor(unpack(NS.C.text))
  note:Hide()
  return note
end
local function Beside(f) -- next to the giver's window, or at the top of the screen when another addon draws that window
  f:ClearAllPoints()
  for _, name in ipairs(open == "flight" and { "TaxiFrame", "FlightMapFrame" } or { "GossipFrame", "QuestFrame" }) do
    local w = _G[name]
    if type(w) == "table" and w.IsShown and w:IsShown() and (w.GetAlpha == nil or w:GetAlpha() > 0) then
      f:SetPoint("TOPLEFT", w, "TOPRIGHT", 4, -24)
      return
    end
  end
  f:SetPoint("TOP", UIParent, "TOP", 0, -90)
end

function Gv.Hide(what)
  if what and open ~= what then return end
  open, shown = nil, nil
  if note then note:Hide() end
end
local function Put(what, title, text)
  local f = Frame()
  open = what
  f.title:SetText(title)
  f.text:SetText(text)
  f:SetHeight(38 + (f.text.GetStringHeight and tonumber(f.text:GetStringHeight()) or 40))
  Beside(f)
  f:Show()
  C_Timer.After(0.05, function() if open == what then Beside(f) end end) -- (the game's window may open a moment after its event)
end
function Gv.Show(what, ids)
  local text = Gv.On() and ids and #ids > 0 and Gv.Text(ids)
  if not text then Gv.Hide() return end
  Put(what, NS.LevelGuide and (NS.LevelGuide.Following() or NS.LevelGuide.Waiting()) and "Leveling guide" or "Your round", text)
  shown = ids
end
function Gv.Refresh() if shown and (open == "gossip" or open == "quest") then Gv.Show(open, shown) end end -- (the plan is there: the note says the rest)

---------------------------------------------------------------------------
-- At a flight master: where to fly
---------------------------------------------------------------------------
local ERRAND = 90 -- seconds: something to hand in or pick up this close comes before the flight
local HERE = { turnin = true, pickup = true, sell = true }
local taxi, star -- the flight map is open; the star over the point to click

function Gv.FlyOn() return not (NS.db and NS.db.flightNote == false) end

-- What the way ahead asks of this flight master: { fly = { to, short, secs, walk }, stop, first = { stops to do here before it } }, or
-- { stop, secs } when the next stop is better on foot; nil with nowhere to go, or while the flights are still being worked out
function Gv.Flight()
  local T, R, Ar, hbd = NS.Travel, NS.Route, NS.Arrow, NS.HBD()
  local here = T and T.Here and T.Here()
  if not (here and here.wx and hbd) then return nil end
  if Ar and Ar.Picked() then -- a place you chose yourself
    local t = Ar.manual
    local wx, wy, inst = hbd:GetWorldCoordinatesFromZone(t.x, t.y, t.m)
    if not wx then return nil end
    local p = { m = t.m, x = t.x * 100, y = t.y * 100, wx = wx, wy = wy, inst = inst }
    if inst ~= here.inst then p = T.Dock(here, p) end
    if not p then return nil end
    local fly = T.FlyFrom(here, here, p)
    if fly or T.FlightsReady(here.inst) then return { fly = fly, title = t.title, first = {}, secs = T.Seconds(here, p) } end
    return nil
  end
  local stops = NS.cdb.route and NS.cdb.route.enabled and not R.paused and not R.ghost and R.stops or {}
  local at, first = here, {}
  for _, s in ipairs(stops) do
    local p = { m = s.m, x = s.x * 100, y = s.y * 100, wx = s.wx, wy = s.wy, inst = s.inst or here.inst }
    if p.inst ~= here.inst then break end
    local fly = T.FlyFrom(here, at, p)
    if fly then return { fly = fly, title = NS.StopText(s), first = first } end
    if #first >= 6 or not HERE[s.node.kind] or T.Seconds(at, p) > ERRAND then break end
    first[#first + 1] = s
    at = p
  end
  local s = stops[1]
  if not s or not T.FlightsReady(here.inst) or (s.inst and s.inst ~= here.inst) then return nil end
  return { title = NS.StopText(s), secs = T.Seconds(here, { m = s.m, x = s.x * 100, y = s.y * 100, wx = s.wx, wy = s.wy, inst = s.inst or here.inst }) }
end

-- the point's number on the open flight map; nil when the map can't take you there from here
local function Point(name)
  if not (name and NumTaxiNodes and TaxiNodeName and TaxiNodeGetType) then return nil end
  for i = 1, NumTaxiNodes() do
    if NS.Clean(TaxiNodeName(i) or "", 60) == name then return TaxiNodeGetType(i) == "REACHABLE" and i or nil end
  end
end
local function Star(i)
  local b = i and _G["TaxiButton" .. i]
  if type(b) ~= "table" or not b.CreateTexture then if star then star:Hide() end return false end
  if not star then
    star = CreateFrame("Frame", nil, b)
    star:SetSize(20, 20)
    star:EnableMouse(false)
    star.tex = star:CreateTexture(nil, "OVERLAY")
    star.tex:SetAllPoints()
    star.tex:SetTexture(NS.MEDIA .. "star.png")
  end
  star:SetParent(b)
  star:SetFrameLevel((tonumber(b.GetFrameLevel and b:GetFrameLevel()) or 1) + 5)
  star:ClearAllPoints()
  star:SetPoint("BOTTOM", b, "TOP", 0, -2)
  star:Show()
  return true
end

local function Min(s) return string.format("%d min", max(1, floor(s / 60 + 0.5))) end
function Gv.FlightText(v, starred)
  local out = {}
  if not v.fly then
    return C("warn", "No flight for this one") .. "\n" .. v.title .. "\n" .. C("dim", "Better on foot from here, about " .. Min(v.secs))
  end
  if #v.first > 0 then
    out[1] = C("warn", "Before you fly")
    for k = 1, min(3, #v.first) do out[#out + 1] = NS.StopText(v.first[k]) end
    if #v.first > 3 then out[#out + 1] = C("dim", string.format("and %d more right here", #v.first - 3)) end
    out[#out + 1] = " "
  end
  out[#out + 1] = C("good", #v.first > 0 and "Then fly to" or "Fly to")
  out[#out + 1] = (v.fly.to and v.fly.to ~= "" and v.fly.to or v.fly.short) .. (starred and C("dim", "  the star on the map") or "")
  out[#out + 1] = C("dim", string.format("For: %s\nAbout %s in all, %s on foot", v.title, Min(v.fly.secs), Min(v.fly.walk or v.fly.secs)))
  return table.concat(out, "\n")
end

function Gv.ShowFlight()
  if not taxi then return end
  local v = Gv.FlyOn() and Gv.Flight() or nil
  local i = v and v.fly and Point(v.fly.to) or nil
  -- (the map says it can't get you there: the route is planned again without that flight in a moment)
  if v and v.fly and not i and NumTaxiNodes and NumTaxiNodes() > 0 then v = nil end
  local starred = Star(i)
  if not v then Gv.Hide("flight") return end
  Put("flight", NS.Arrow and NS.Arrow.Picked() and "Your waypoint" or NS.LevelGuide and NS.LevelGuide.Following() and "Leveling guide" or "Your route",
      Gv.FlightText(v, starred))
end
function Gv.RouteChanged() if taxi then Gv.ShowFlight() end end

-- Pointing at a flight point: how long the flight is (the user, 31 December 2026)
function Gv.TimesOn() return not (NS.db and NS.db.flightTimes == false) end
function Gv.AirText(secs) -- 51 s, 3 min 41 s
  secs = floor(secs + 0.5)
  if secs < 60 then return secs .. " s" end
  return string.format("%d min %02d s", floor(secs / 60), secs % 60)
end
local function Told() -- another addon has put its own there already
  for k = 2, tonumber(GameTooltip.NumLines and GameTooltip:NumLines()) or 0 do
    local t = _G["GameTooltipTextLeft" .. k]
    t = t and t.GetText and t:GetText()
    if type(t) == "string" and t:find("Flight time", 1, true) then return true end
  end
end
function Gv.PointTip(b)
  local i = Gv.TimesOn() and b and b.GetID and b:GetID()
  local secs = i and NS.Travel.MapFlight(i)
  if not secs or Told() then return end
  GameTooltip:AddLine(C("dim", "Flight time: ") .. Gv.AirText(secs))
  GameTooltip:Show()
end
local hooked
local function HookPoints() -- (the flight map's own code may load with its first use)
  if hooked or not hooksecurefunc or type(TaxiNodeOnButtonEnter) ~= "function" then return end
  hooked = true
  hooksecurefunc("TaxiNodeOnButtonEnter", function(b) NS.Safe("flight time", Gv.PointTip, b) end)
end

local function List(greeting)
  local offered, ids = NS.QuestRec and NS.QuestRec.Offered(greeting), {}
  for id in pairs(offered or {}) do ids[#ids + 1] = id end
  return ids
end

function Gv:Init()
  NS.On("GOSSIP_SHOW", function() NS.Safe("giver note", function() Gv.Show("gossip", List()) end) end)
  NS.On("QUEST_GREETING", function() NS.Safe("giver note", function() Gv.Show("quest", List(true)) end) end)
  NS.On("QUEST_DETAIL", function()
    NS.Safe("giver note", function()
      local id = GetQuestID and GetQuestID()
      Gv.Show("quest", type(id) == "number" and id > 0 and { id } or nil)
    end)
  end)
  NS.On("GOSSIP_CLOSED", function() Gv.Hide("gossip") end)
  HookPoints()
  NS.On("TAXIMAP_OPENED", function()
    taxi = true
    HookPoints()
    NS.Safe("flight note", Gv.ShowFlight)
    C_Timer.After(0.5, function() NS.Safe("flight note", Gv.ShowFlight) end) -- (the map's points are read by then: Travel.lua)
  end)
  NS.On("TAXIMAP_CLOSED", function()
    taxi = nil
    if star then star:Hide() end
    Gv.Hide("flight")
  end)
  for _, e in ipairs({ "QUEST_FINISHED", "QUEST_PROGRESS", "QUEST_COMPLETE" }) do NS.On(e, function() Gv.Hide() end) end
end

NS.Setting("Leveling guide", "Notes at quest givers",
  "Beside a quest giver's window: which of their quests to take now, which to take for later and which to leave, and why. Needs the leveling guide or the XP run on.",
  function() return Gv.On() end, function(v) NS.db.giverNote = v and true or false if not v then Gv.Hide() end end)
NS.Setting("Leveling guide", "Where to fly, at flight masters",
  "Beside the flight map: which point to fly to for your route's next stop, with a star over it, or that walking is better.",
  function() return Gv.FlyOn() end, function(v) NS.db.flightNote = v and true or false Gv.RouteChanged() end)
NS.Setting("Leveling guide", "Flight times",
  "Point at a flight point on the flight map: how long the flight takes, stops on the way included.",
  function() return Gv.TimesOn() end, function(v) NS.db.flightTimes = v and true or false end)
