-- Sunstone: breath warnings. Water breathing (a warlock's Unending Breath, a shaman's Water Breathing, an Elixir or Draught of
-- Water Breathing) runs out with only its small buff icon counting down, and the breath bar that follows is easy to miss in a
-- fight (a player drowned that way, 22 December 2026). So it's said across the top of the screen with a sound, and once in chat:
--   * yours, while you're underwater: at 1 minute and at 15 seconds left, and the moment it's gone;
--   * the water breathing YOU cast on your party or raid (a dungeon that needs it): at 1 minute, 15 seconds and when it runs out,
--     with their names (the player asked for this too). Their names are only shown, never kept;
--   * your breath bar itself: when 15 seconds of air are left.
-- Information only: it never casts, targets or moves anything. Both halves can be turned off (Settings, Underwater).

local _, NS = ...
local Br = NS.Module("Breath")
NS.Breath = Br

local TICK = 1
local MARKS = { 60, 15 }   -- seconds left when it speaks
local AIR = 15             -- seconds of air left on the breath bar
local HOLD, FADE = 5, 1.5

local function Plain(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
local function Num(v) return Plain(v) and type(v) == "number" and v or nil end
local function Str(v) return Plain(v) and type(v) == "string" and v ~= "" and v or nil end

function Br.On() return not (NS.db and NS.db.breathWarn == false) end
function Br.Party() return Br.On() and not (NS.db and NS.db.breathParty == false) end

-- Underwater, where running out matters (on the surface you can breathe); the plain "swimming" if the game can't tell
function Br.Under()
  if IsSubmerged then
    local ok, v = pcall(IsSubmerged)
    if ok and Plain(v) then return v and true or false end
  end
  return IsSwimming and IsSwimming() and true or false
end

local function IsBreath(name, id)
  id = Num(id)
  if id == 5697 or id == 131 then return true end -- Unending Breath, Water Breathing
  name = Str(name)
  return name ~= nil and (name == "Unending Breath" or name:find("Water Breathing", 1, true) ~= nil)
end

-- The water-breathing buffs on a unit: { name, exp, src }
local function Auras(unit)
  local out = {}
  local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  for i = 1, 40 do
    local name, exp, src, id
    if get then
      local ok, a = pcall(get, unit, i, "HELPFUL")
      if not (ok and type(a) == "table") then break end
      name, exp, src, id = a.name, a.expirationTime, a.sourceUnit, a.spellId
    elseif UnitBuff then
      local ok, n, _, _, _, _, e, s, _, _, sid = pcall(UnitBuff, unit, i)
      if not (ok and n) then break end
      name, exp, src, id = n, e, s, sid
    else
      break
    end
    if IsBreath(name, id) and Num(exp) and exp > 0 then out[#out + 1] = { name = Str(name) or "Water breathing", exp = exp, src = src } end
  end
  return out
end

local function Mine(src)
  src = Str(src)
  if not src then return false end
  if src == "player" then return true end
  local ok, v = pcall(UnitIsUnit, src, "player")
  return ok and Plain(v) and v and true or false
end

local function Name(unit)
  local ok, n = pcall(UnitName, unit)
  return ok and Str(n) or "a group member"
end

local function Units()
  local u = { "player" }
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do u[#u + 1] = "raid" .. i end
  else
    for i = 1, 4 do u[#u + 1] = "party" .. i end
  end
  return u
end

---------------------------------------------------------------------------
-- Saying it: across the top of the screen for a few seconds (nothing to click), a sound, and once in chat
---------------------------------------------------------------------------
local flash
local function Draw(big, small, urgent)
  if not flash then
    flash = CreateFrame("Frame", "SunstoneBreathFrame", UIParent)
    flash:SetSize(900, 60)
    flash:SetPoint("TOP", UIParent, "TOP", 0, -140) -- above the hunter's beast heads-up
    flash:SetFrameStrata("FULLSCREEN_DIALOG")
    flash:EnableMouse(false)
    flash.big = flash:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    flash.big:SetPoint("TOP", 0, 0)
    flash.big:SetShadowOffset(2, -2)
    flash.small = flash:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    flash.small:SetPoint("TOP", flash.big, "BOTTOM", 0, -6)
    flash.small:SetTextColor(0.9, 0.95, 1)
    flash.small:SetShadowOffset(1, -1)
    for _, f in ipairs({ { flash.big, 24 }, { flash.small, 16 } }) do -- (a thick black outline: readable over water)
      local file = f[1].GetFont and f[1]:GetFont()
      if type(file) == "string" and f[1].SetFont then pcall(f[1].SetFont, f[1], file, f[2], "THICKOUTLINE") end
    end
    flash:SetScript("OnUpdate", function(self, dt)
      self.left = (self.left or 0) - (dt or 0)
      if self.left <= 0 then self:Hide()
      elseif self.left < FADE then self:SetAlpha(self.left / FADE) end
    end)
  end
  if urgent then flash.big:SetTextColor(1, 0.45, 0.3) else flash.big:SetTextColor(0.5, 0.8, 1) end
  flash.big:SetText(big)
  flash.small:SetText(small)
  flash.left = HOLD + FADE
  flash:SetAlpha(1)
  flash:Show()
  local kit = SOUNDKIT and (urgent and SOUNDKIT.RAID_WARNING or SOUNDKIT.ALARM_CLOCK_WARNING_3)
  if kit and PlaySound then pcall(PlaySound, kit, "Master") end
  NS.Print(big .. ". " .. small)
  Br.last = { big = big, small = small, urgent = urgent and true or false }
end
function Br.Flash() return flash end

local function Left(s)
  if s >= 45 then return "1 minute" end
  local n = math.max(1, math.floor(s + 0.5))
  return n == 1 and "1 second" or (n .. " seconds")
end
local function Names(list)
  if #list == 1 then return list[1] end
  return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

local pending = {}
local function Queue(kind, t, left) pending[#pending + 1] = { kind = kind, t = t, left = left } end

local function Flush()
  if #pending == 0 then return end
  local lines, urgent = {}, false
  local groups, order = {}, {}
  for _, p in ipairs(pending) do
    local t = p.t
    if t.me then
      if p.kind == "gone" then
        lines[#lines + 1] = { "Your water breathing is gone!", t.aura .. " ran out. Head for the surface or recast it: you're holding your breath now." }
        urgent = true
      elseif p.kind == "air" then
        lines[#lines + 1] = { AIR .. " seconds of air left!", "Get to the surface." }
        urgent = true
      else
        lines[#lines + 1] = { "Water breathing: " .. Left(p.left) .. " left", t.aura .. " runs out in " .. Left(p.left) .. ". Recast it or head for the surface." }
        urgent = urgent or p.left <= 20
      end
    else
      local key = p.kind .. "|" .. t.aura .. "|" .. (p.kind == "gone" and "" or Left(p.left))
      if not groups[key] then groups[key] = { kind = p.kind, aura = t.aura, left = p.left, who = {} }; order[#order + 1] = key end
      local g = groups[key]
      g.who[#g.who + 1] = t.who or "a group member"
    end
  end
  for _, key in ipairs(order) do
    local g = groups[key]
    table.sort(g.who)
    if g.kind == "gone" then
      lines[#lines + 1] = { "Your " .. g.aura .. " on " .. Names(g.who) .. " has run out", "If they're underwater, they're holding their breath now." }
      urgent = true
    else
      lines[#lines + 1] = { "Your " .. g.aura .. " on " .. Names(g.who) .. ": " .. Left(g.left) .. " left", "Recast it if they're still underwater." }
      urgent = urgent or g.left <= 20
    end
  end
  pending = {}
  local big, smalls = lines[1][1], {}
  for i, l in ipairs(lines) do smalls[#smalls + 1] = i == 1 and l[2] or (l[1] .. ". " .. l[2]) end
  Draw(big, table.concat(smalls, "\n"), urgent)
end

---------------------------------------------------------------------------
-- Watching: the buffs come from UNIT_AURA; a tick each second checks the clock (and the breath bar)
---------------------------------------------------------------------------
local track = {}        -- [guid .. "|" .. buff name] = { guid, unit, who, aura, exp, me, said = {} }
local airEnds, airSaid  -- the breath bar: when the air runs out
function Br.Tracked() return track end

local function MarkSaid(t, left) for _, m in ipairs(MARKS) do if left <= m then t.said[m] = true end end end

-- It's gone from a unit: ran out (or was cancelled)
local function Gone(t, now)
  if t.me then
    if Br.On() and Br.Under() then Queue("gone", t) end
  elseif Br.Party() and now >= t.exp - 3 then
    local ok, dead = pcall(UnitIsDeadOrGhost, t.unit)
    if not (ok and Plain(dead) and dead) then Queue("gone", t) end
  end
end

function Br.Scan(unit)
  if not Br.On() then return end
  local guid = UnitGUID and UnitGUID(unit)
  if not Str(guid) then return end
  local me = unit == "player"
  if not me then
    local ok, same = pcall(UnitIsUnit, unit, "player")
    if ok and Plain(same) and same then return end
  end
  local now, seen = GetTime(), {}
  if me or Br.Party() then
    for _, a in ipairs(Auras(unit)) do
      if me or Mine(a.src) then
        local key = guid .. "|" .. a.name
        seen[key] = true
        local t = track[key]
        local left = a.exp - now
        if not t then
          t = { said = {} }
          track[key] = t
          MarkSaid(t, left)
        elseif a.exp > t.exp + 5 then -- cast again
          t.said = {}
          MarkSaid(t, left)
        end
        t.guid, t.unit, t.aura, t.exp, t.me = guid, unit, a.name, a.exp, me
        t.who = not me and Name(unit) or nil
      end
    end
  end
  for key, t in pairs(track) do
    if t.guid == guid and not seen[key] then
      track[key] = nil
      Gone(t, now)
    end
  end
  -- (said on the next tick, so group members whose buffs end together share one line)
end

-- The group changed: forget whoever left (quietly), then look at everyone
function Br.Roster()
  local here = {}
  for _, u in ipairs(Units()) do
    local g = UnitGUID and UnitGUID(u)
    if Str(g) then here[g] = u end
  end
  for key, t in pairs(track) do
    if not here[t.guid] then track[key] = nil else t.unit = here[t.guid] end
  end
  for _, u in ipairs(Units()) do Br.Scan(u) end
end

function Br.Tick()
  if not Br.On() then return end
  local now, under = GetTime(), Br.Under()
  for key, t in pairs(track) do
    local left = t.exp - now
    if left < -2 then -- ran out without a word from the game (out of range): once, then forget it
      track[key] = nil
      Gone(t, now)
    elseif left > 0 and (not t.me or under) then
      for _, m in ipairs(MARKS) do
        if left <= m and not t.said[m] then
          MarkSaid(t, left)
          Queue(m, t, left)
          break
        end
      end
    end
  end
  if airEnds and not airSaid and airEnds - now <= AIR then
    airSaid = true
    if airEnds - now > 0 then Queue("air", { me = true, aura = "" }) end
  end
  Flush()
end

-- The game's breath bar: MIRROR_TIMER_START(timer, value in ms, max, scale, paused). A negative scale is air running out.
function Br.Mirror(timer, value, _, scale, paused)
  if timer ~= "BREATH" then return end
  value, scale = Num(value), Num(scale)
  local stopped = Plain(paused) and paused and paused ~= 0
  if value and scale and scale < 0 and not stopped then
    airEnds, airSaid = GetTime() + value / 1000 / math.abs(scale), false
  else
    airEnds = nil
  end
end
function Br.Air() return airEnds, airSaid end

function Br:Init()
  NS.On("UNIT_AURA", function(unit)
    if type(unit) ~= "string" or not (unit == "player" or unit:find("^party%d") or unit:find("^raid%d")) then return end
    NS.Debounce("breath " .. unit, 0.2, function() NS.Safe("breath", Br.Scan, unit) end)
  end)
  NS.On("GROUP_ROSTER_UPDATE", function() NS.Debounce("breath roster", 1, function() NS.Safe("breath", Br.Roster) end) end)
  NS.On("PLAYER_ENTERING_WORLD", function() NS.Debounce("breath roster", 2, function() NS.Safe("breath", Br.Roster) end) end)
  NS.On("MIRROR_TIMER_START", function(...) NS.Safe("breath", Br.Mirror, ...) end)
  local function Stop(timer) if timer == "BREATH" then airEnds = nil end end
  NS.On("MIRROR_TIMER_STOP", Stop)
  NS.On("MIRROR_TIMER_PAUSE", Stop)
  if C_Timer.NewTicker then C_Timer.NewTicker(TICK, function() NS.Safe("breath", Br.Tick) end) end
end

NS.Setting("Underwater", "Breath warnings",
  "While you're underwater: your water breathing (Unending Breath, Water Breathing, an elixir or draught) at 1 minute and 15 seconds left "
  .. "and the moment it's gone, and the game's breath bar at " .. AIR .. " seconds of air. Across the top of the screen with a sound, and once in chat.",
  function() return Br.On() end, function(v) NS.db.breathWarn = v and true or false end)
NS.Setting("Underwater", "For your group too",
  "The water breathing you cast on party or raid members: at 1 minute, 15 seconds and when it runs out, with their names (shown, never kept). "
  .. "Needs Breath warnings on.",
  function() return Br.Party() end, function(v) NS.db.breathParty = v and true or false end)
