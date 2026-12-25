-- Sunstone: a trail of dots on the minimap (and world map) to where you're going, planned around the terrain
-- (Nav.lua). It follows whatever the arrow is set to (the route's next stop or zone crossing, or a place
-- you picked), else any TomTom waypoint you set yourself. Gold dots = walking, blue = swimming, gray = a straight line where no
-- walkable way was found. Re-plans when the destination changes or moves, when you wander off the line, once more when you get
-- near a destination you set out for from far off (what you've walked since counts), and now and then while a gray straight
-- line is all there is. While a new plan is worked out, the old line and the arrow along it stay up.
-- Information only: it draws a line to follow. It never moves the character.

local _, NS = ...
local Tr = NS.Module("Trail")
NS.Trail = Tr

local floor, sqrt, min, max = math.floor, math.sqrt, math.min, math.max
local REF = "SunstoneTrail"
local DOT_TEX = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local SPACING, MAX_DOTS = 9, 48          -- minimap: a dot every 9 yards, up to about 430 yards ahead
local WORLD_SPACING, MAX_WORLD = 30, 220 -- world map
local OFF_PATH = 30                      -- re-plan when you're this far from the line
local ARRIVED = 8
local FAR, CLOSE = 350, 150              -- a plan made from farther than FAR is made again once you're within CLOSE
local RETRY_SECS, RETRY_MOVED = 12, 150  -- a gray line is tried again (not sooner than this) once you're a quarter nearer or this far on
local MIN_GAP = 1.5                      -- seconds between new plans (a destination that keeps moving)
local BUDGET_MS = 2                      -- planning time per frame
local GOLD, BLUE, GRAY = { 0.98, 0.78, 0.25 }, { 0.35, 0.65, 1.0 }, { 0.65, 0.65, 0.65 }

local miniDots, worldDots = {}, {}
local job, path, plan       -- plan = { inst, tx, ty, title, m, down, straight, from (yards away when made), at (when), sx, sy }
Tr.status = "Off"           -- path.gray: a plain straight line (no walkable way known)

local function Enabled() return NS.db and NS.db.trail ~= false end
local function Now() return GetTime and GetTime() or 0 end

local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- Does the line drawn now lead to (tx, ty)? (so it can stay up, arrow and all, while a new plan for the same spot is made)
local function Leads(tx, ty)
  return path ~= nil and #path >= 2 and Dist(path[#path][1], path[#path][2], tx, ty) <= 3
end

local function Dot(pool, i, size)
  local d = pool[i]
  if not d then
    d = CreateFrame("Frame")
    d:SetSize(size, size)
    d.tex = d:CreateTexture(nil, "OVERLAY")
    d.tex:SetAllPoints()
    d.tex:SetTexture(DOT_TEX)
    pool[i] = d
  end
  return d
end

local function ClearDots()
  local pins = NS.Pins()
  if pins then
    if pins.RemoveAllMinimapIcons then pcall(pins.RemoveAllMinimapIcons, pins, REF) end
    if pins.RemoveAllWorldMapIcons then pcall(pins.RemoveAllWorldMapIcons, pins, REF) end
  end
  for _, d in ipairs(miniDots) do d:Hide() end
  for _, d in ipairs(worldDots) do d:Hide() end
end

function Tr.Clear(status)
  job, path, plan = nil, nil, nil
  ClearDots()
  Tr.status = status or Tr.status
end

-- Where to: the route's current target, else TomTom's closest waypoint. -> mapID, x, y (0..1), title
function Tr.Target()
  local R = NS.Route
  if NS.Arrow and NS.Arrow.Picked() then return NS.Arrow.Target() end
  if R and NS.cdb and NS.cdb.route and NS.cdb.route.enabled and R.target then
    return R.target.m, R.target.x, R.target.y, R.target.title
  end
  if TomTom and TomTom.IsCrazyArrowEmpty and not TomTom:IsCrazyArrowEmpty() and TomTom.GetClosestWaypoint then
    local ok, w = pcall(TomTom.GetClosestWaypoint, TomTom)
    if ok and type(w) == "table" and w[1] and w[2] and w[3] then return w[1], w[2], w[3], w.title end
  end
end

-- How far along the trail (from bx, by, on its stretch bi) the arrow can aim: not across a corner. Around a bend, 35 yards on is often
-- straight over the hill the trail goes round (25 December 2026: "wanting me to try and run up mountains").
local AIMS = { 1, 0.6, 0.35 } -- shares of the usual distance; none of them clear: back to the line itself, or a step on when you're on it
local seen = {}
function Tr.Seen(px, py, yards, bi, bx, by, off)
  local N = NS.Nav
  local inst = plan and plan.inst
  if not (N and N.Clear and inst and N.Has(inst)) or (NS.Layers and NS.Layers.Token()) then return yards end
  local ax, ay = N.Cell(px, py)
  if seen.x == ax and seen.y == ay and seen.path == path and seen.bi == bi then return yards * seen.by end
  local sa = N.State(inst, ax, ay)
  local share = off > 4 and 0 or 0.2
  for k = 1, #AIMS do
    local need, x, y, i = yards * AIMS[k], bx, by, bi
    while path[i + 1] do
      local ex, ey = path[i + 1][1], path[i + 1][2]
      local seg = Dist(x, y, ex, ey)
      if seg >= need and seg > 0 then x, y = x + (ex - x) * need / seg, y + (ey - y) * need / seg break end
      need, x, y, i = need - seg, ex, ey, i + 1
    end
    local cx, cy = N.Cell(x, y)
    local sc = N.State(inst, cx, cy)
    if sa == 2 or sc == 2 then share = AIMS[k] break end -- (the data knows nothing of the ground here)
    if N.Clear(inst, ax, ay, cx, cy, sa == 1 or sc == 1, max(sa > 2 and N.COST[sa] or 0, sc > 2 and N.COST[sc] or 0)) then share = AIMS[k] break end
  end
  seen = { x = ax, y = ay, path = path, bi = bi, by = share }
  return yards * share
end

-- The spot `yards` further along the trail and how far is left to walk, for the arrow (nil: no trail to tx, ty, or only a straight line)
function Tr.Ahead(px, py, yards, tx, ty)
  if not Leads(tx, ty) or path.gray then return nil end
  local best, bi, bx, by = math.huge, 1, path[1][1], path[1][2]
  for i = 1, #path - 1 do
    local ax, ay, cx, cy = path[i][1], path[i][2], path[i + 1][1], path[i + 1][2]
    local vx, vy = cx - ax, cy - ay
    local l2 = vx * vx + vy * vy
    local t = l2 > 0 and max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
    local qx, qy = ax + vx * t, ay + vy * t
    local d = Dist(px, py, qx, qy)
    if d < best then best, bi, bx, by = d, i, qx, qy end
  end
  if best > OFF_PATH * 2 then return nil end
  yards = Tr.Seen(px, py, yards, bi, bx, by, best)
  local left, need, ox, oy = best, yards, nil, nil
  local note, noteAt
  local x, y = bx, by
  for i = bi, #path - 1 do
    local ex, ey = path[i + 1][1], path[i + 1][2]
    local seg = Dist(x, y, ex, ey)
    if not ox and seg >= need and seg > 0 then ox, oy = x + (ex - x) * need / seg, y + (ey - y) * need / seg end
    need = need - seg
    left = left + seg
    x, y = ex, ey
    if not note and path[i + 1].note then note, noteAt = path[i + 1].note, left - best end
  end
  if not ox then ox, oy = x, y end
  return ox, oy, left, note, noteAt
end

-- Walk along the path from the spot closest to (px, py), calling fn(x, y, water) every `spacing` yards.
local function Walk(px, py, spacing, limit, fn)
  if not path or #path < 2 then return end
  local best, bi, bx, by = math.huge, 1, path[1][1], path[1][2]
  for i = 1, #path - 1 do
    local ax, ay, cx, cy = path[i][1], path[i][2], path[i + 1][1], path[i + 1][2]
    local vx, vy = cx - ax, cy - ay
    local l2 = vx * vx + vy * vy
    local t = l2 > 0 and max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
    local qx, qy = ax + vx * t, ay + vy * t
    local d = Dist(px, py, qx, qy)
    if d < best then best, bi, bx, by = d, i, qx, qy end
  end
  local n, carry, x, y = 0, spacing, bx, by
  for i = bi, #path - 1 do
    local ex, ey = path[i + 1][1], path[i + 1][2]
    local seg = Dist(x, y, ex, ey)
    local water, guess = path[i + 1][3], path[i + 1].guess
    while seg >= carry do
      x, y = x + (ex - x) * carry / seg, y + (ey - y) * carry / seg
      seg = seg - carry
      carry = spacing
      n = n + 1
      if n > limit then return best end
      fn(x, y, water, guess)
    end
    carry = carry - seg
    x, y = ex, ey
  end
  return best
end

local function Draw(px, py, inst)
  local pins = NS.Pins()
  if not pins or not path then return end
  local color = path.gray and GRAY
  local i = 0
  local off = Walk(px, py, SPACING, MAX_DOTS, function(x, y, water, guess)
    i = i + 1
    local d = Dot(miniDots, i, 6)
    local c = color or (guess and GRAY) or (water and BLUE or GOLD)
    d.tex:SetVertexColor(c[1], c[2], c[3], 1 - (i / MAX_DOTS) * 0.5)
    d:Show()
    pins:AddMinimapIconWorld(REF, d, inst, x, y, false)
  end)
  for k = i + 1, #miniDots do
    if miniDots[k]:IsShown() then pins:RemoveMinimapIcon(REF, miniDots[k]); miniDots[k]:Hide() end
  end
  return off
end

local function DrawWorld(px, py, inst)
  local pins = NS.Pins()
  if not pins or not path or not pins.AddWorldMapIconWorld then return end
  local color = path.gray and GRAY
  local i = 0
  Walk(px, py, WORLD_SPACING, MAX_WORLD, function(x, y, water, guess)
    i = i + 1
    local d = Dot(worldDots, i, 7)
    local c = color or (guess and GRAY) or (water and BLUE or GOLD)
    d.tex:SetVertexColor(c[1], c[2], c[3], 0.9)
    d:Show()
    pins:AddWorldMapIconWorld(REF, d, inst, x, y, HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2)
  end)
  for k = i + 1, #worldDots do
    if worldDots[k]:IsShown() then pins:RemoveWorldMapIcon(REF, worldDots[k]); worldDots[k]:Hide() end
  end
end

-- Down in Undercity (or going there), the floors' own data plans the way (Layers.lua); everywhere else the outdoor ground
local function Plan(inst, px, py, tx, ty, m, keep)
  local Ly = NS.Layers
  if Ly then
    local pts, why = Ly.Find(inst, px, py, tx, ty, m)
    if pts or why ~= "skip" then return pts, why end
  end
  return NS.Nav.Find(inst, px, py, tx, ty, { near = true, keep = keep }) -- (no way all the way: as near as the ground allows, then gray)
end

local function Start(inst, px, py, tx, ty, title, m, why)
  local keep = why and path and not path.gray and #path >= 2 and Dist(path[#path][1], path[#path][2], tx, ty) < 60 and path or nil
  plan = { inst = inst, tx = tx, ty = ty, title = title, m = m, down = NS.Layers and NS.Layers.Token(),
           from = Dist(px, py, tx, ty), at = Now(), sx = px, sy = py }
  job = coroutine.create(function() return Plan(inst, px, py, tx, ty, m, keep) end)
  Tr.status = (why and ("Re-planning (" .. why .. ") to ") or "Planning a way to ") .. (title or "your destination") .. "..."
end

local function Finish(ok, pts, info)
  job = nil
  if ok and pts then
    path = pts
    plan.straight = pts.partial and true or false -- (a way only part of the way is tried again as you go)
    local len, notes = 0, {}
    for i = 1, #pts - 1 do len = len + Dist(pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2]) end
    for i = 1, #pts do if pts[i].note then notes[#notes + 1] = pts[i].note end end
    Tr.status = string.format("Trail to %s: %d yards, %d turn%s around the terrain%s.", plan.title or "your destination",
      floor(len + 0.5), #pts - 2, #pts == 3 and "" or "s", #notes > 0 and (" (" .. table.concat(notes, ", then ") .. ")") or "")
    if pts.startGuess then
      Tr.status = Tr.status .. " The ground data doesn't see a way out of where you stand (a rise or a ramp it calls too steep), so "
        .. "the first stretch is a gray straight line. Walk it once and Sunstone knows it."
    elseif pts.partial then
      Tr.status = Tr.status .. " The ground data has no way all the way (" .. tostring(pts.partial) .. "), so the last stretch is a gray "
        .. "straight line: likely a lift, a narrow pass or a tunnel. Walk it once and Sunstone knows it."
    end
  else
    -- no way found (or an error): a plain straight line, drawn gray
    local hbd = NS.HBD()
    local px, py
    if hbd then px, py = hbd:GetPlayerWorldPosition() end -- (not `hbd and ...`: that keeps only one value)
    path = { { px or plan.tx, py or plan.ty, false }, { plan.tx, plan.ty, false }, gray = true }
    plan.straight = true
    Tr.status = "No walkable way found to " .. (plan.title or "your destination") .. " (" .. tostring(info or pts) .. "): straight line shown."
  end
  local hbd = NS.HBD()
  local px, py = hbd:GetPlayerWorldPosition()
  if px then DrawWorld(px, py, plan.inst) end
end

local function Tick()
  if not Enabled() then if path or job then Tr.Clear("Off (/sun trail on)") end return end
  -- Shortest Path Forever is guiding (Whose arrow): its own lines show the way, so ours step aside
  if NS.Arrow and NS.Arrow.Mode() == "spf" then
    if path or job then Tr.Clear("Shortest Path Forever is guiding the way (/sun arrow own for Sunstone's).") end
    return
  end
  local hbd = NS.HBD()
  if not (hbd and NS.Nav and NS.NAV) then return end
  local px, py, inst = hbd:GetPlayerWorldPosition()
  if not px or (IsInInstance and IsInInstance()) then
    if path then Tr.Clear("Not shown inside instances.") end
    return
  end
  local m, x, y, title = Tr.Target()
  if not m then if path or job then Tr.Clear("No destination: turn the route on, or set a TomTom waypoint.") end return end
  local tx, ty, tinst = hbd:GetWorldCoordinatesFromZone(x, y, m)
  if not tx or tinst ~= inst then if path or job then Tr.Clear("Your destination is on another continent.") end return end
  if not NS.Nav.Has(inst) then
    -- no ground data for this land (yet): a plain straight line, drawn gray, from where you stand
    if not (plan and plan.straight and plan.inst == inst and Dist(plan.tx, plan.ty, tx, ty) < 3) then
      ClearDots()
      job, plan = nil, { inst = inst, tx = tx, ty = ty, title = title, straight = true }
      Tr.status = "No ground data for this land: a straight line to " .. (title or "your destination") .. "."
    end
    if Dist(px, py, tx, ty) < ARRIVED then Tr.Clear("You're there.") return end
    path = { { px, py, false }, { tx, ty, false }, gray = true }
    Draw(px, py, inst)
    return
  end
  local level = not NS.Layers or NS.Layers.SameLevel(inst, px, py, tx, ty, m) -- (right over it, a floor apart, isn't there)
  local away = Dist(px, py, tx, ty)
  if level and away < ARRIVED then if path or job then Tr.Clear("You're there.") end return end
  local same = plan and plan.inst == inst and Dist(plan.tx, plan.ty, tx, ty) < 3 and plan.down == (NS.Layers and NS.Layers.Token())
  if not same then
    -- a destination that keeps moving: one new plan every MIN_GAP seconds, the old line staying up meanwhile
    if job and plan and plan.inst == inst and Now() - plan.at < MIN_GAP then
      if Leads(plan.tx, plan.ty) then Draw(px, py, inst) end
      return
    end
    local moved = plan and plan.inst == inst and plan.down == (NS.Layers and NS.Layers.Token()) and Dist(plan.tx, plan.ty, tx, ty) < 60
    Start(inst, px, py, tx, ty, title, m, moved and "the destination moved" or nil)
    if moved and path then Draw(px, py, inst) end
    return
  end
  if job then
    if Leads(tx, ty) then Draw(px, py, inst) end -- the old line until the new one's ready
    return
  end
  local off = Draw(px, py, inst)
  local since = Now() - plan.at
  if since < MIN_GAP then return end
  if off and off > OFF_PATH then
    Start(inst, px, py, tx, ty, title, m, "you left the line")
  elseif plan.straight and since > RETRY_SECS and (away < plan.from * 0.75 or Dist(px, py, plan.sx, plan.sy) > RETRY_MOVED) then
    Start(inst, px, py, tx, ty, title, m, "trying again from here") -- nearer now: a way may be found
  elseif plan.from > FAR and away < CLOSE then
    Start(inst, px, py, tx, ty, title, m, "closer now") -- from here, with what you've walked since
  end
end

-- planning runs a few milliseconds per frame until it's done
local function Step()
  if not job then return end
  local t0 = debugprofilestop()
  repeat
    local ok, pts, info = coroutine.resume(job)
    if coroutine.status(job) == "dead" then
      if not ok then NS.Error("trail planning", pts) end
      NS.Safe("trail", Finish, ok, pts, info)
      return
    end
  until debugprofilestop() - t0 > BUDGET_MS
end
Tr.Step = Step
function Tr.Busy() return job ~= nil end
function Tr.Path() return path end
local runner = CreateFrame("Frame")
runner:SetScript("OnUpdate", function() if job then NS.Safe("trail planning", Step) end end)

NS.Setting("The trail", "Dots on the minimap and map", "The way to where the arrow points, around the terrain.", function() return Enabled() end, function(v)
  NS.db.trail = v and true or false
  if v then Tr.Refresh() else Tr.Clear("Off") end
end)

Tr.Tick = Tick
function Tr.Refresh()
  plan = nil -- forces a new plan on the next tick (the old dots stay until it's ready)
  NS.Safe("trail", Tick)
end

function Tr:Init()
  if NS.db.trail == nil then NS.db.trail = true end
  C_Timer.NewTicker(0.25, function() NS.Safe("trail", Tick) end)
  C_Timer.NewTicker(300, function() if NS.Nav and not job then NS.Nav.ForgetWalked() end end) -- newly walked paths count
  -- Well Trodden draws its own trail; two trails at once are confusing, so say so once
  C_Timer.After(8, function()
    if Enabled() and WellTroddenDB and WellTroddenDB.trail and not NS.db.trailHinted then
      NS.db.trailHinted = true
      NS.Print("Sunstone now draws its own trail around the terrain (gold dots). Well Trodden's trail is on too: "
        .. "turn it off with its minimap button or /trodden if you only want one. (/sun trail off turns Sunstone's off.)")
    end
  end)
end

NS.Command("trail", "- the minimap trail around the terrain: on, off, or no word for what it's doing", function(rest)
  rest = (rest or ""):lower()
  if rest == "on" then
    NS.db.trail = true; Tr.Refresh(); NS.Print("trail on.")
  elseif rest == "off" then
    NS.db.trail = false; Tr.Clear("Off (/sun trail on)"); NS.Print("trail off.")
  else
    NS.Print("trail: " .. (Enabled() and Tr.status or "off (/sun trail on)"))
  end
end)
