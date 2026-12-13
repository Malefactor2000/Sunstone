-- Sunstone: freezes. When the game stops drawing for a moment (one frame of a fifth of a second or more, or any frame
-- in which Sunstone's own work took 50 ms or more), how long it
-- stopped, how much of that was Sunstone's own work (timed in Core.lua: NS.Safe and its events) and which part, the
-- zone, and whether the game's memory cleanup ran just then. Kept in SunstoneDB.freezes (the last 40) and listed by
-- /sun freezes. Loading screens and the first seconds after one don't count.
-- Sunstone's own short hitches (50 ms or more of its work in a frame too short to be a freeze) go in a list of their own,
-- SunstoneDB.hitches (the last 20), so they can't push the real freezes out of the 40 (they did, 9 December 2026).

local ADDON, NS = ...
local F = {}
NS.Freezes = F
F.MIN = 0.2   -- seconds: a frame at least this long is a freeze
-- (up to 10 minutes: longer is the computer asleep, not a freeze)
F.OURS = 50   -- ms: a frame where Sunstone's own work took this long is noted too, however short (a hitch of its own)
F.KEEP = 40
F.KEEP_HITCHES = 20
F.SLOW_FPS, F.SLOW_SECS = 10, 2 -- a stretch this long under this many frames a second is noted too (each frame short, the game crawling)

local quietUntil, loading, lastMem = 0, false, nil
local winT, winN, winOurs, winTop, winTopMs, lastSlow = 0, 0, 0, nil, 0, -1e9

local function Mem()
  local ok, kb = pcall(collectgarbage, "count")
  return ok and type(kb) == "number" and kb or nil
end

local function Zone()
  local z = GetRealZoneText and GetRealZoneText() or nil
  local s = GetSubZoneText and GetSubZoneText() or nil
  if z == "" then z = nil end
  if z and s and s ~= "" and s ~= z then return z .. ", " .. s end
  return z
end

local function Round(v) return math.floor((v or 0) + 0.5) end

local function List(key)
  local list = NS.db[key]
  if type(list) ~= "table" then list = {}; NS.db[key] = list end
  return list
end

-- (once: hitches noted in the freeze list before they had their own move to it)
local moved = false
local function MoveHitches()
  moved = true
  local list, hitches, keep = List("freezes"), List("hitches"), {}
  for _, f in ipairs(list) do
    if type(f) == "table" and not f.slow and (f.ms or 0) < F.MIN * 1000 then hitches[#hitches + 1] = f else keep[#keep + 1] = f end
  end
  if #keep < #list then NS.db.freezes = keep end
  while #hitches > F.KEEP_HITCHES do table.remove(hitches, 1) end
end
F.MoveHitches = MoveHitches

-- Each frame: dt = seconds since the last one. Whatever Sunstone did since then is in NS.work.
function F.OnFrame(dt)
  local w, now, mem = NS.work, GetTime(), Mem()
  if NS.db and not moved then MoveHitches() end
  if type(dt) == "number" and (dt >= F.MIN or (w.ms or 0) >= F.OURS) and dt < 600 and not loading and now >= quietUntil and NS.db then
    local hitch = dt < F.MIN
    local list = List(hitch and "hitches" or "freezes")
    list[#list + 1] = {
      t = time(), ms = Round(dt * 1000), ours = Round(w.ms),
      top = w.top, topMs = Round(w.topMs), inner = w.inner, innerMs = Round(w.innerMs),
      zone = Zone(),
      freed = (lastMem and mem and lastMem - mem > 1024) and Round((lastMem - mem) / 1024) or nil, -- MB
      trail = (NS.Trail and NS.Trail.Busy and NS.Trail.Busy()) or nil,
      combat = (InCombatLockdown and InCombatLockdown()) or nil,
    }
    while #list > (hitch and F.KEEP_HITCHES or F.KEEP) do table.remove(list, 1) end
  end
  -- a slow stretch: frames each too short to be a freeze, but few of them
  if type(dt) == "number" and dt < 5 then
    winT, winN, winOurs = winT + dt, winN + 1, winOurs + (w.ms or 0)
    if w.top and (w.topMs or 0) > winTopMs then winTop, winTopMs = w.top, w.topMs end
    if winT >= F.SLOW_SECS then
      local fps = winN / winT
      local bk = tonumber(GetCVar and GetCVar("maxFPSBk") or nil) -- (in the background the game holds itself to this)
      local behind = bk and bk > 0 and fps <= bk * 1.2 and fps >= bk * 0.7
      if fps < F.SLOW_FPS and not behind and not loading and now >= quietUntil and now - lastSlow > 10 and NS.db then
        local list = List("freezes")
        list[#list + 1] = { t = time(), slow = true, ms = Round(winT * 1000), fps = math.floor(fps * 10 + 0.5) / 10, ours = Round(winOurs),
                            top = winTop, topMs = Round(winTopMs), zone = Zone(), trail = (NS.Trail and NS.Trail.Busy and NS.Trail.Busy()) or nil,
                            combat = (InCombatLockdown and InCombatLockdown()) or nil }
        while #list > F.KEEP do table.remove(list, 1) end
        lastSlow = now
      end
      winT, winN, winOurs, winTop, winTopMs = 0, 0, 0, nil, 0
    end
  else
    winT, winN, winOurs, winTop, winTopMs = 0, 0, 0, nil, 0
  end
  lastMem = mem
  w.ms, w.top, w.topMs, w.inner, w.innerMs = 0, nil, 0, nil, 0
end

local watch = CreateFrame("Frame")
watch:SetScript("OnUpdate", function(self, dt)
  local ok, err = pcall(F.OnFrame, dt)
  if not ok then
    self:SetScript("OnUpdate", nil) -- (never an error every frame)
    NS.Error("freeze watch", err)
  end
end)
NS.On("LOADING_SCREEN_ENABLED", function() loading = true end)
NS.On("LOADING_SCREEN_DISABLED", function() loading = false; quietUntil = GetTime() + 5 end)
NS.On("PLAYER_ENTERING_WORLD", function() quietUntil = GetTime() + 10 end)

local function Secs(ms) return string.format("%.2f s", (ms or 0) / 1000) end

-- One freeze in plain words.
function F.Line(f)
  local what = ""
  if f.top and (f.topMs or 0) >= 5 then
    what = ", mostly " .. f.top .. ((f.inner and (f.innerMs or 0) >= 20) and (" (inside that: " .. f.inner .. ")") or "")
  end
  if f.slow then
    return string.format("%s  %s: slow for %s (%s frames a second); Sunstone's part %s%s%s", date("%H:%M", f.t or 0), f.zone or "?", Secs(f.ms),
      tostring(f.fps), Secs(f.ours), what, f.trail and ", the trail was planning" or "")
  end
  return string.format("%s  %s: froze %s; Sunstone's part %s%s%s%s", date("%H:%M", f.t or 0), f.zone or "?", Secs(f.ms),
    Secs(f.ours), what, f.freed and (", the game's memory cleanup ran (" .. f.freed .. " MB)") or "",
    f.trail and ", the trail was planning" or "")
end

-- Was it mostly Sunstone? (half the frame or more was its own work)
function F.Mine(f) return (f.ours or 0) >= (f.ms or 0) * 0.5 end

-- Sunstone's own short hitches in one line: how many, the last, and what took longest
function F.HitchLine()
  local list = NS.db and NS.db.hitches or {}
  if #list == 0 then return nil end
  local count, worst = {}, nil
  for _, h in ipairs(list) do
    local k = h.top or "?"
    count[k] = (count[k] or 0) + 1
    if not worst or (h.ours or 0) > (worst.ours or 0) then worst = h end
  end
  local most, n = nil, 0
  for k, c in pairs(count) do if c > n or (c == n and k < most) then most, n = k, c end end
  return string.format("Sunstone's own short hitches (%d ms or more of its work, too short to see as a freeze): %d noted, the last at %s; "
    .. "mostly %s (%d of them); the longest %s.", F.OURS, #list, date("%H:%M", list[#list].t or 0), most or "?", n, Secs(worst and worst.ours))
end

NS.Command("freezes", "[clear] - the last times the game froze for a moment, and how much of it was Sunstone", function(rest)
  if rest == "clear" then
    if NS.db then NS.db.freezes, NS.db.hitches = {}, {} end
    NS.Print("freezes cleared.")
    return
  end
  if NS.db and not moved then MoveHitches() end
  local list = NS.db and NS.db.freezes or {}
  local hl = F.HitchLine()
  if #list == 0 then
    NS.Print("no freezes noted yet (a frame of " .. Secs(F.MIN * 1000) .. " or more, or " .. F.SLOW_SECS .. " s under " .. F.SLOW_FPS .. " frames a second; loading screens don't count).")
    if hl then NS.Print(hl) end
    return
  end
  NS.Print("the last freezes (a frame of " .. Secs(F.MIN * 1000) .. " or more, or a slow stretch), newest last:")
  for i = math.max(1, #list - 9), #list do DEFAULT_CHAT_FRAME:AddMessage("  " .. F.Line(list[i])) end
  local mine = 0
  for _, f in ipairs(list) do if F.Mine(f) then mine = mine + 1 end end
  NS.Print(mine == 0 and ("none of the " .. #list .. " freezes noted were mostly Sunstone's own work.")
    or (mine .. " of the " .. #list .. " freezes noted were mostly Sunstone's own work."))
  if hl then NS.Print(hl) end
end)
