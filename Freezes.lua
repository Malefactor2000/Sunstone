-- Sunstone: freezes. When the game stops drawing for a moment (one frame of a fifth of a second or more), how long it
-- stopped, how much of that was Sunstone's own work (timed in Core.lua: NS.Safe and its events) and which part, the
-- zone, and whether the game's memory cleanup ran just then. Kept in SunstoneDB.freezes (the last 40) and listed by
-- /sun freezes. Loading screens and the first seconds after one don't count.

local ADDON, NS = ...
local F = {}
NS.Freezes = F
F.MIN = 0.2   -- seconds: a frame at least this long is a freeze
F.KEEP = 40

local quietUntil, loading, lastMem = 0, false, nil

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

-- Each frame: dt = seconds since the last one. Whatever Sunstone did since then is in NS.work.
function F.OnFrame(dt)
  local w, now, mem = NS.work, GetTime(), Mem()
  if type(dt) == "number" and dt >= F.MIN and dt < 60 and not loading and now >= quietUntil and NS.db then
    local list = NS.db.freezes
    if type(list) ~= "table" then list = {}; NS.db.freezes = list end
    list[#list + 1] = {
      t = time(), ms = Round(dt * 1000), ours = Round(w.ms),
      top = w.top, topMs = Round(w.topMs), inner = w.inner, innerMs = Round(w.innerMs),
      zone = Zone(),
      freed = (lastMem and mem and lastMem - mem > 1024) and Round((lastMem - mem) / 1024) or nil, -- MB
      trail = (NS.Trail and NS.Trail.Busy and NS.Trail.Busy()) or nil,
      combat = (InCombatLockdown and InCombatLockdown()) or nil,
    }
    while #list > F.KEEP do table.remove(list, 1) end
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
  return string.format("%s  %s: froze %s; Sunstone's part %s%s%s%s", date("%H:%M", f.t or 0), f.zone or "?", Secs(f.ms),
    Secs(f.ours), what, f.freed and (", the game's memory cleanup ran (" .. f.freed .. " MB)") or "",
    f.trail and ", the trail was planning" or "")
end

-- Was it mostly Sunstone? (half the frame or more was its own work)
function F.Mine(f) return (f.ours or 0) >= (f.ms or 0) * 0.5 end

NS.Command("freezes", "[clear] - the last times the game froze for a moment, and how much of it was Sunstone", function(rest)
  if rest == "clear" then
    if NS.db then NS.db.freezes = {} end
    NS.Print("freezes cleared.")
    return
  end
  local list = NS.db and NS.db.freezes or {}
  if #list == 0 then
    NS.Print("no freezes noted yet (a frame of " .. Secs(F.MIN * 1000) .. " or more; loading screens don't count).")
    return
  end
  NS.Print("the last freezes (a frame of " .. Secs(F.MIN * 1000) .. " or more), newest last:")
  for i = math.max(1, #list - 9), #list do DEFAULT_CHAT_FRAME:AddMessage("  " .. F.Line(list[i])) end
  local mine = 0
  for _, f in ipairs(list) do if F.Mine(f) then mine = mine + 1 end end
  NS.Print(mine == 0 and ("none of the " .. #list .. " noted were mostly Sunstone's own work.")
    or (mine .. " of the " .. #list .. " noted were mostly Sunstone's own work."))
end)
