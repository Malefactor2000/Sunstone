-- Sunstone: a hunter's heads-up when a beast that teaches a pet skill you haven't learned yet is close: on screen (a nameplate, your target, under
-- the mouse), or one of the spots it stands at is within about 75 yards. A rare is only mentioned once it's really on screen: it's usually not
-- up, so its spot alone says nothing (a player kept hearing about Mystmane with no bear there, 16 December 2026). Said across the top of the screen for a few seconds and once in chat, then
-- nothing more about that beast for half an hour. Only for a character playing a hunter, and it can be turned off (Settings, Hunter pets).
-- It only looks and tells: it never targets, tracks, moves or clicks anything.

local _, NS = ...
local Bw = NS.Module("BeastWatch")
NS.BeastWatch = Bw
local E = NS.Engine

local RANGE = 75        -- yards: about as far as you'd see a beast on screen
local AGAIN = 30 * 60   -- seconds before the same beast is mentioned again
local TICK = 3          -- seconds between looks around
local HOLD, FADE = 5, 1.5
local GREEN = "9bd86a"
local function List(t) return type(t) == "table" and t or {} end
local function Plain(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
local function Hunter() return select(2, UnitClass("player")) == "HUNTER" end

function Bw.On() return Hunter() and not (NS.cdb and NS.cdb.beastWatch == false) end

---------------------------------------------------------------------------
-- Who teaches what (the pet data's lists of beasts for each rank)
---------------------------------------------------------------------------
local teach, info, skillSet, rare -- teach[npc] = { { skill, rank }, ... }; info[npc] = { name, lv, lo, m, x, y }; skillSet[skill] = true; rare[npc] = true
local function Index()
  if teach then return end
  teach, info, skillSet, rare = {}, {}, {}, {}
  local P = List(_G.SunstonePets)
  for _, b in ipairs(List(P.rares)) do if tonumber(b[1]) then rare[tonumber(b[1])] = true end end
  for _, f in ipairs(List(P.families)) do
    for _, b in ipairs(List(f.tames)) do if b.rare and tonumber(b[1]) then rare[tonumber(b[1])] = true end end
  end
  for _, a in ipairs(List(_G.SunstonePets and _G.SunstonePets.abilities)) do
    for k, r in ipairs(List(a.ranks)) do
      for _, b in ipairs(List(r[4])) do
        local npc = tonumber(b[1])
        if npc and type(a.n) == "string" then
          skillSet[a.n] = true
          local t = teach[npc] or {}
          teach[npc] = t
          if b.rare then rare[npc] = true end
          t[#t + 1] = { a.n, k }
          info[npc] = info[npc] or { name = b[2], lv = b[3], lo = tonumber(tostring(b[3] or ""):match("%d+")), m = tonumber(b[5]), x = tonumber(b[6]), y = tonumber(b[7]) }
        end
      end
    end
  end
end
function Bw.Teaches(npc) Index() return List(teach[npc]) end
function Bw.Rare(npc) Index() return rare[npc] == true end -- (or hidden, or a named one others hunt: not always there)

-- each rank's spell number, from the client's own tables
local function Ids(skill)
  local s = List(_G.SunstonePetStats and _G.SunstonePetStats.skills)[skill]
  return List(s and s.r)
end

---------------------------------------------------------------------------
-- What you've learned: what Beast Training listed, what chat said you learned, what your own pet knows, what the game says you know
---------------------------------------------------------------------------
local function Known() NS.cdb.beastKnown = type(NS.cdb.beastKnown) == "table" and NS.cdb.beastKnown or {} return NS.cdb.beastKnown end
local function Fine() NS.cdb.beastFine = type(NS.cdb.beastFine) == "table" and NS.cdb.beastFine or {} return NS.cdb.beastFine end

function Bw.Learned(skill, rank)
  Index()
  rank = tonumber(rank)
  if not (type(skill) == "string" and skillSet[skill] and rank and rank >= 1) then return end
  local k = Known()
  if (k[skill] or 0) < rank then k[skill] = math.floor(rank) end
end

local function GameKnows(id, pet)
  if pet then
    if C_SpellBook and C_SpellBook.IsSpellKnown and Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet then
      local ok, v = pcall(C_SpellBook.IsSpellKnown, id, Enum.SpellBookSpellBank.Pet)
      if ok and Plain(v) and v == true then return true end
    end
    if IsSpellKnown then
      local ok, v = pcall(IsSpellKnown, id, true)
      if ok and Plain(v) and v == true then return true end
    end
    return false
  end
  if IsPlayerSpell then
    local ok, v = pcall(IsPlayerSpell, id)
    if ok and Plain(v) and v == true then return true end
  end
  return false
end

-- the best rank of a skill you've learned (0: none)
function Bw.Best(skill)
  local best = Known()[skill] or 0
  local ids = Ids(skill)
  for k = #ids, best + 1, -1 do
    local id = type(ids[k]) == "table" and ids[k][1]
    if id and GameKnows(id) then return k end
  end
  return best
end

-- your own pet's skills (a tamed pet: a charmed beast still has its wild ones)
function Bw.ReadPet()
  local g = NS.GUID("pet")
  if type(g) ~= "string" or g:sub(1, 4) ~= "Pet-" then return end
  Index()
  for skill in pairs(skillSet) do
    local ids = Ids(skill)
    for k = #ids, 1, -1 do
      local id = type(ids[k]) == "table" and ids[k][1]
      if id and GameKnows(id, true) then Bw.Learned(skill, k) break end
    end
  end
end

-- the Beast Training window: everything it lists is a skill you've learned
function Bw.ReadTraining()
  if not (GetNumCrafts and GetCraftInfo) then return end
  Index()
  local ok, n = pcall(GetNumCrafts)
  for i = 1, math.min(ok and tonumber(n) or 0, 100) do
    local ok2, name, sub, kind = pcall(GetCraftInfo, i)
    if ok2 and Plain(name) and type(name) == "string" and kind ~= "header" and skillSet[name] then
      Bw.Learned(name, tonumber(tostring(sub or ""):match("(%d+)")) or 1)
    end
  end
end

-- (No chat events, by Sunstone's own rule: a rank learned from a beast is seen the next time Beast Training opens, which is where
-- you go to teach it anyway, or once the pet knows it.)

-- what this beast would teach you that's new: ranks above your best, that you haven't waved off, and only if you could tame it now
function Bw.New(npc)
  Index()
  local out, b = {}, info[npc]
  if not b or (b.lo and b.lo > (UnitLevel("player") or 1)) then return out end
  for _, t in ipairs(List(teach[npc])) do
    if t[2] > Bw.Best(t[1]) and not Fine()[t[1] .. " " .. t[2]] then out[#out + 1] = t end
  end
  return out
end

---------------------------------------------------------------------------
-- Saying it: green across the top of the screen for a few seconds (nothing to click, nothing in the way), and once in chat
---------------------------------------------------------------------------
local flash
local function Draw(big, small)
  if not flash then
    flash = CreateFrame("Frame", "SunstoneBeastFrame", UIParent)
    flash:SetSize(900, 60)
    flash:SetPoint("TOP", UIParent, "TOP", 0, -205)
    flash:SetFrameStrata("FULLSCREEN_DIALOG")
    flash:EnableMouse(false)
    flash.big = flash:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    flash.big:SetPoint("TOP", 0, 0)
    flash.big:SetTextColor(0.61, 0.85, 0.42)
    flash.big:SetShadowOffset(2, -2)
    flash.small = flash:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    flash.small:SetPoint("TOP", flash.big, "BOTTOM", 0, -6)
    flash.small:SetTextColor(0.85, 0.95, 0.75)
    flash.small:SetShadowOffset(1, -1)
    for _, f in ipairs({ { flash.big, 24 }, { flash.small, 16 } }) do -- (a thick black outline: readable over grass, snow or sky)
      local file = f[1].GetFont and f[1]:GetFont()
      if type(file) == "string" and f[1].SetFont then pcall(f[1].SetFont, f[1], file, f[2], "THICKOUTLINE") end
    end
    flash:SetScript("OnUpdate", function(self, dt)
      self.left = (self.left or 0) - (dt or 0)
      if self.left <= 0 then self:Hide()
      elseif self.left < FADE then self:SetAlpha(self.left / FADE) end
    end)
  end
  flash.big:SetText(big)
  flash.small:SetText(small)
  flash.left = HOLD + FADE
  flash:SetAlpha(1)
  flash:Show()
end
function Bw.Flash() return flash end

local said = {}
local function Recent(npc) return said[npc] ~= nil and GetTime() - said[npc] < AGAIN end
local function Tell(npc, new, seen)
  said[npc] = GetTime()
  local b = info[npc] or {}
  local names = {}
  for _, t in ipairs(new) do names[#names + 1] = t[1] .. " " .. t[2] end
  local what = table.concat(names, ", ")
  local name = type(b.name) == "string" and b.name or E.NpcName(npc)
  Bw.last = { npc = npc, new = new, seen = seen }
  Draw(name .. " teaches " .. what, (seen and "Right here" or "One is usually within " .. RANGE .. " yards") .. ". You haven't learned it yet.")
  NS.Print("|cff" .. GREEN .. name .. (b.lv and (" (level " .. tostring(b.lv) .. ")") or "") .. (seen and " is right here" or " is usually close by")
    .. ": it teaches " .. what .. ", which you haven't learned yet.|r |Haddon:Sunstone:beastfine:" .. npc .. "|h|cff" .. NS.HEX.dim
    .. "[Don't warn about " .. (#new == 1 and what or "these") .. "]|r|h")
end

function Bw.Wave(npc) -- "don't warn about this": the ranks this beast would teach you now
  local new = Bw.New(npc)
  for _, t in ipairs(new) do Fine()[t[1] .. " " .. t[2]] = true end
  if #new > 0 then
    local names = {}
    for _, t in ipairs(new) do names[#names + 1] = t[1] .. " " .. t[2] end
    NS.Print("all right, no more heads-ups about " .. table.concat(names, ", ") .. ".")
  end
end

---------------------------------------------------------------------------
-- Looking
---------------------------------------------------------------------------
-- a beast on screen: a nameplate, your target, under the mouse
function Bw.Seen(unit)
  if not (unit and Bw.On()) then return end
  local g = NS.GUID(unit)
  if type(g) ~= "string" then return end
  local kind, _, _, _, _, id = strsplit("-", g)
  local npc = kind == "Creature" and tonumber(id) or nil
  if not npc then return end
  Index()
  if not teach[npc] or Recent(npc) then return end
  if UnitIsDead and UnitIsDead(unit) then return end
  local new = Bw.New(npc)
  if #new > 0 then Tell(npc, new, true) end
end

-- the spots each teacher on a map stands at (built once per map)
local onMap = {}
local function OnMap(m)
  if onMap[m] then return onMap[m] end
  Index()
  local t = {}
  for npc, b in pairs(info) do
    if b.m == m then
      local pts = {}
      for _, p in ipairs(List(E.Points("Npc", npc))) do if p.m == m then pts[#pts + 1] = p end end
      if #pts == 0 and b.x and b.y then pts[1] = E.Point(m, b.x / 100, b.y / 100) end
      t[npc] = pts
    end
  end
  onMap[m] = t
  return t
end

-- a spot a teacher stands at within range (not in a fight, not on a flight); never a rare's, which is usually empty
function Bw.Look()
  if not Bw.On() then return end
  if UnitAffectingCombat and UnitAffectingCombat("player") then return end
  if UnitOnTaxi and UnitOnTaxi("player") then return end
  local here = E.Here()
  if not (here and here.m) then return end
  for npc, pts in pairs(OnMap(here.m)) do
    if not rare[npc] and not Recent(npc) then
      for _, p in ipairs(pts) do
        local y = E.Yards(here, p)
        if y and y <= RANGE then
          local new = Bw.New(npc)
          if #new > 0 then Tell(npc, new, false) end
          break
        end
      end
    end
  end
end

function Bw:Init()
  if not Hunter() then return end
  local clicked = 0
  local function Link(link)
    local npc = type(link) == "string" and tonumber(link:match("^addon:Sunstone:beastfine:(%d+)$"))
    if not npc or GetTime() - clicked < 0.5 then return end
    clicked = GetTime()
    NS.Safe("beast watch", Bw.Wave, npc)
  end
  if EventRegistry and EventRegistry.RegisterCallback then pcall(EventRegistry.RegisterCallback, EventRegistry, "SetItemRef", function(_, link) Link(link) end, Bw) end
  if SetItemRef and hooksecurefunc then pcall(hooksecurefunc, "SetItemRef", Link) end
  NS.On("NAME_PLATE_UNIT_ADDED", function(unit) NS.Safe("beast watch", Bw.Seen, unit) end)
  NS.On("PLAYER_TARGET_CHANGED", function() NS.Safe("beast watch", Bw.Seen, "target") end)
  NS.On("UPDATE_MOUSEOVER_UNIT", function() NS.Safe("beast watch", Bw.Seen, "mouseover") end)
  local function Training() NS.Debounce("beast training", 0.3, Bw.ReadTraining) end
  NS.On("CRAFT_SHOW", Training)
  NS.On("CRAFT_UPDATE", Training)
  local function Pet() NS.Debounce("beast watch pet", 1, Bw.ReadPet) end
  NS.On("UNIT_PET", function(unit) if unit == "player" then Pet() end end)
  NS.On("PET_BAR_UPDATE", Pet)
  C_Timer.After(5, Pet)
  if C_Timer.NewTicker then C_Timer.NewTicker(TICK, function() NS.Safe("beast watch", Bw.Look) end) end
  NS.Setting("Hunter pets", "Heads-up near beasts that teach a new skill",
    "When a beast that teaches a pet skill you haven't learned is within about " .. RANGE .. " yards, it says so across the top of the screen and once in "
    .. "chat. A rare one only once it's on your screen, since it often isn't up. Only beasts you could tame now; each one at most every half hour. Hunters only.",
    function() return Bw.On() end, function(v) NS.cdb.beastWatch = v and true or false end)
end
