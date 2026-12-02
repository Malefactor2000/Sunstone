-- Sunstone: where you are inside a dungeon or raid, where the game doesn't tell addons your position. The game's own navigation
-- arrow does know: it says how far you are from the map pin it points at. Three pins in turn, three distances: one spot.
-- For now this is the test (/sun navtest) that measures how that distance behaves in Forever (straight on the map or with
-- height too, how soon it updates), so the dungeon position finder can be built on facts. The test borrows the game's map pin
-- for a moment and puts yours back. Information only: it reads distances, it never moves the character.

local _, NS = ...
local P = NS.Module("Inside")
NS.Inside = P

local sqrt = math.sqrt

local function Have()
  return C_Map and C_Map.SetUserWaypoint and C_Map.GetUserWaypoint and C_Map.ClearUserWaypoint and C_Map.GetWorldPosFromMapPos
    and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint and C_Navigation and C_Navigation.GetDistance
    and UiMapPoint and UiMapPoint.CreateFromCoordinates and CreateVector2D
end

-- map spot (0..1) -> world x, y (the game's own world axes) and instance
local function World(m, x, y)
  local ok, inst, v = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x, y))
  if not ok or not v then return nil end
  local wx, wy = v:GetXY()
  return wx, wy, inst
end

-- one spot from three distances on a flat plane: { x, y } of the three pins, and their distances
local function Solve(a, b, c, da, db, dc)
  local a11, a12 = 2 * (b[1] - a[1]), 2 * (b[2] - a[2])
  local a21, a22 = 2 * (c[1] - a[1]), 2 * (c[2] - a[2])
  local r1 = da * da - db * db + b[1] ^ 2 - a[1] ^ 2 + b[2] ^ 2 - a[2] ^ 2
  local r2 = da * da - dc * dc + c[1] ^ 2 - a[1] ^ 2 + c[2] ^ 2 - a[2] ^ 2
  local det = a11 * a22 - a12 * a21
  if math.abs(det) < 1e-6 then return nil end
  return (r1 * a22 - r2 * a12) / det, (a11 * r2 - a21 * r1) / det
end

local runner
local function Run()
  if runner then NS.Print("navtest: already running.") return end
  if not Have() then
    NS.Print("navtest: this client doesn't have the map pin and navigation functions it needs (C_Map user waypoints, C_SuperTrack, C_Navigation).")
    return
  end
  local m = C_Map.GetBestMapForUnit("player")
  if not m then NS.Print("navtest: the game doesn't say which map you're on here.") return end
  local inside = IsInInstance and IsInInstance() and true or false
  -- the true spot where the game does tell it (outside): to check the answer against
  -- (UnitPosition's first two numbers are in the same order as the map's world spot vector, x then y)
  local tx, ty, tz, tinst = nil, nil, nil, nil
  if UnitPosition then tx, ty, tz, tinst = UnitPosition("player") end
  local saved = C_Map.GetUserWaypoint()
  local tracking = C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint()
  local frame = SuperTrackedFrame
  local alpha = frame and frame.GetAlpha and frame:GetAlpha()
  if frame and frame.SetAlpha then frame:SetAlpha(0) end
  local pins = { { 0.3, 0.3 }, { 0.7, 0.3 }, { 0.5, 0.7 }, { 0.3, 0.3, 60 } }
  local reads = {}
  local k, wait, t0 = 0, 0, debugprofilestop()
  local function Finish(why)
    runner:SetScript("OnUpdate", nil)
    runner = nil
    pcall(C_Map.ClearUserWaypoint)
    if saved then pcall(C_Map.SetUserWaypoint, saved) end
    if tracking ~= nil then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, tracking) end
    if frame and frame.SetAlpha and alpha then frame:SetAlpha(alpha) end
    local out = { m = m, inside = inside, why = why, reads = reads, at = time and time() or 0 }
    -- the three flat pins: the spot they give
    local w = {}
    for i = 1, 3 do
      local wx, wy = World(m, pins[i][1], pins[i][2])
      w[i] = wx and { wx, wy }
    end
    local d = {}
    for i = 1, 3 do
      local r = reads[i]
      d[i] = r and r.last
    end
    if w[1] and w[2] and w[3] and d[1] and d[2] and d[3] then
      local sx, sy = Solve(w[1], w[2], w[3], d[1], d[2], d[3])
      out.solved = sx and { sx, sy }
      if tx and sx then
        out.trueSpot = { tx, ty, tz, tinst }
        out.off = sqrt((sx - tx) ^ 2 + (sy - ty) ^ 2)
        out.flat = {}
        for i = 1, 3 do out.flat[i] = sqrt((w[i][1] - tx) ^ 2 + (w[i][2] - ty) ^ 2) end
      end
    end
    NS.db.navtest = out
    -- what it found, short
    NS.Print(string.format("navtest on map %d (%s): %s", m, inside and "inside an instance" or "outside", why or "done"))
    for i, r in ipairs(reads) do
      NS.Print(string.format("  pin %d%s: distance %s, first changed after %s frame(s), %s",
        i, pins[i][3] and " (60 yards higher)" or "", r.last and string.format("%.1f", r.last) or "none",
        r.firstFrame or "?", r.flat and string.format("straight on the map %.1f", r.flat) or ""))
    end
    if out.solved then
      NS.Print(string.format("  worked out: %.1f, %.1f%s", out.solved[1], out.solved[2],
        out.off and string.format(" (the game's own spot is %.1f yards from it)", out.off) or ""))
    else
      NS.Print("  couldn't work out a spot from those distances.")
    end
    NS.Print("  (saved for Sunstone's notes; your own map pin is back)")
  end
  runner = CreateFrame("Frame")
  local prev
  runner:SetScript("OnUpdate", function()
    local ok, err = pcall(function()
      if k == 0 or wait >= 6 then
        k = k + 1
        if k > #pins then return Finish() end
        local p = pins[k]
        local point = UiMapPoint.CreateFromCoordinates(m, p[1], p[2], p[3] and ((tz or 0) + p[3]) or nil)
        C_Map.SetUserWaypoint(point)
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        reads[k] = { set = debugprofilestop() - t0 }
        wait, prev = 0, C_Navigation.GetDistance()
        return
      end
      wait = wait + 1
      local dist = C_Navigation.GetDistance()
      local r = reads[k]
      if dist and dist ~= prev and not r.firstFrame then r.firstFrame = wait end
      r.last = dist
      if tx then
        local wx, wy = World(m, pins[k][1], pins[k][2])
        if wx then r.flat = sqrt((wx - tx) ^ 2 + (wy - ty) ^ 2) end
      end
    end)
    if not ok then Finish("stopped: " .. tostring(err)) end
  end)
end

NS.Command("navtest", "- a short test of the game's navigation arrow, for finding your spot inside dungeons (borrows your map pin for a moment)", function()
  Run()
end)
