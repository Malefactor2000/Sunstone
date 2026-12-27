-- Sunstone: the dungeon tracker. In a dungeon or raid, a small window lists its bosses and rares with their faces (the game's
-- own portraits) and ticks each one off as it dies, graying its face, with the run's time and the XP and money it has given so far. At the bottom: your account's Legacy dungeon
-- challenges (Novice, Experienced and Master Spelunker), read from the game's own achievements, so "done" there is what
-- the game says, not a guess.
-- Kills come from the game's boss-kill events, and from bosses seen dead as your target, mouseover or focus, on nameplates,
-- on boss frames and as your group's targets (the Forever client doesn't let addons read the combat log, and Sunstone
-- doesn't try). It opens by itself solo or in a group; Guide > Settings > In dungeons turns that off, and /sun tracker
-- shows or hides it. Information only: it never targets, clicks or says anything.

local _, NS = ...
local Bt = NS.Module("BossTrack")
NS.BossTrack = Bt

local RUN_BACK = 900 -- back inside within 15 minutes (a corpse run, a repair trip): still the same run
local WIDTH, ROW_H = 260, 15
local FACE, FACE_H = 24, 28 -- a boss's round face, and its row
local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" -- a boss whose face Sunstone doesn't know

local function Src() return type(_G.SunstoneDungeons) == "table" and _G.SunstoneDungeons or {} end
local function List(t) return type(t) == "table" and t or {} end
local function Secret(v) return issecretvalue and issecretvalue(v) end

-- the game's own name for a fight, where it isn't the boss's (its DungeonEncounter table against Sunstone's lists, 26 December 2026):
-- its "you won" event uses these
local FIGHT = {
  ["butcher"] = { "baron" }, -- (Ruins of Lordaeron: never ticked off, so a cleared run never counted as cleared)
  ["geilhast"] = { "gelihast" }, ["infurnus"] = { "magmatus" }, ["kirtonos"] = { "kirtonos the herald" }, ["ras frostwhisperer"] = { "ras frostwhisper" },
  ["jammalan and ogom"] = { "jammalan the prophet", "ogom the wretched" },
  ["atalai defenders"] = { "gasher", "hukku", "loro", "mijan", "zolo", "zullor" }, ["mana elemental"] = { "arcanic enigma" },
}
-- down for certain once another is: a stage of the same fight that leaves no body to see and gets no word of its own from the game
local WITH = {
  ["Sneed"] = "Sneed's Shredder", ["High Inquisitor Whitemane"] = "Scarlet Commander Mograine", ["Warchief Rend Blackhand"] = "Gyth",
  ["Chief Ukorz Sandscalp"] = "Ruuzlu",
}
-- a cleared run can do without these: skipped, summoned, hidden, or plain enemies with loot of their own
local OPTIONAL = {
  ["Fel Steed / Shadow Charger"] = true, ["Arugal's Voidwalker"] = true, ["Sergeant Bly"] = true, ["Gahz'rilla"] = true, ["Solakar Flamewreath"] = true,
  ["Primeval Elemental"] = true, ["Arcanic Enigma"] = true, ["Gordok Tribute"] = true,
}
local CHEST = { ["Gordok Tribute"] = true } -- (loot with a page of its own, nothing to kill)
-- only one of these comes out per run
local ONE_OF = { ["Blackrock Depths"] = { ["Gorosh the Dervish"] = true, ["Grizzle"] = true, ["Eviscerator"] = true, ["Ok'thor the Breaker"] = true,
                                          ["Anub'shiah"] = true, ["Hedrum the Creeper"] = true } }

-- names compared without case, a leading "the", or punctuation ("Zul'Farrak" = "zulfarrak")
local function Norm(s)
  if type(s) ~= "string" or Secret(s) then return nil end
  s = s:lower():gsub("^the ", ""):gsub("[^%w%s]", ""):gsub("%s+", " ")
  s = s:gsub("^ ", ""):gsub(" $", "")
  return s ~= "" and s or nil
end
Bt.Norm = Norm

-- what the game calls a few of them, where Sunstone's list uses another name
local ALIAS = { ["sunken temple"] = "temple of atalhakkar" }

-- Sunstone's entries for the instance the game names: one, or the wings that share it (Scarlet Monastery, Dire Maul,
-- Blackrock Spire)
function Bt.Entries(name)
  local key = Norm(name)
  if not key then return {} end
  key = ALIAS[key] or key
  local exact, part = {}, {}
  for _, d in ipairs(List(Src().list)) do
    local n = Norm(d.n)
    if n == key then exact[#exact + 1] = d
    elseif n and n:find(key, 1, true) then part[#part + 1] = d end
  end
  return #exact > 0 and exact or part
end

-- "Fel Steed / Shadow Charger": either one counts; "Jarien and Sothos": down once both are
local function Pieces(n)
  if n:find(" / ", 1, true) then
    local out = {}
    for p in (n .. " / "):gmatch("(.-) / ") do out[#out + 1] = { Norm(p) } end
    return out
  end
  if n:find(" and ", 1, true) then
    local all = {}
    for p in (n .. " and "):gmatch("(.-) and ") do all[#all + 1] = Norm(p) end
    return { all }
  end
  return { { Norm(n) } }
end
local function Pair(hit) return #hit.pieces == 1 and #hit.pieces[1] > 1 end

local function NpcID(guid)
  if type(guid) ~= "string" or Secret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

---------------------------------------------------------------------------
-- The run: from entering to leaving (out and back within 15 minutes is the same run, unless the dungeon was reset: see Copy).
-- Kept in SunstoneCharDB.dtrack, so a /reload or a disconnect inside doesn't lose it.
---------------------------------------------------------------------------
local function State()
  local s = NS.cdb and NS.cdb.dtrack
  return type(s) == "table" and s or nil
end
Bt.State = State

local function Instance()
  if not (IsInInstance and GetInstanceInfo) then return nil end
  local ok, inside, kind = pcall(IsInInstance)
  if not ok or not inside or (kind ~= "party" and kind ~= "raid") then return nil end
  local ok2, name, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
  if ok2 and type(name) == "string" and not Secret(name) then return name, id end
end

local function Elapsed(s) return (s.t or 0) + (s.inAt and math.max(0, time() - s.inAt) or 0) end

local function NewRun(name, id)
  local now = time()
  local s = { d = name, id = id, t = 0, inAt = now, seen = now, x = 0, c = 0, kills = {}, part = {} }
  local list = Bt.Entries(name)
  if #list == 1 then s.wing = list[1].n end
  NS.cdb.dtrack = s
  return s
end

-- the entry being shown: the wing picked (by hand or by its first kill), or the only one
local function Current(s)
  if not s then return nil end
  local list = Bt.Entries(s.d)
  for _, d in ipairs(list) do if d.n == s.wing then return d, list end end
  return nil, list
end
Bt.Current = Current

local function AllDown(s, d)
  local k, one = s.kills[d.n] or {}, ONE_OF[d.n]
  local any, came = false, one == nil
  for _, b in ipairs(List(d.bosses)) do
    if one and one[b.n] then came = came or k[b.n] ~= nil
    elseif not b.rare and not OPTIONAL[b.n] then
      any = true
      if not k[b.n] then return false end
    end
  end
  return any and came
end

-- every boss of every entry that shares this instance, by creature and by name
local index
local function Index(s)
  if index and index.d == s.d then return index end
  index = { d = s.d, npc = {}, name = {} }
  for _, d in ipairs(Bt.Entries(s.d)) do
    for _, b in ipairs(List(d.bosses)) do
      local hit = { d = d, b = b, pieces = Pieces(b.n) }
      -- a pair is matched by name, so each of the two is seen to die
      if type(b.npc) == "number" and b.npc > 0 and not Pair(hit) then index.npc[b.npc] = index.npc[b.npc] or hit end
      for _, alt in ipairs(hit.pieces) do
        for _, p in ipairs(alt) do index.name[p] = index.name[p] or hit end
      end
      local whole = Norm(b.n)
      if whole then index.name[whole] = index.name[whole] or hit end
    end
  end
  return index
end

local Redraw
-- a boss (or one of a pair, `piece`) has died
local function Down(hit, piece)
  local s = State()
  if not (s and s.inAt) then return end
  local d, b = hit.d, hit.b
  s.kills[d.n] = s.kills[d.n] or {}
  local k = s.kills[d.n]
  if k[b.n] then return end
  if piece and Pair(hit) then
    local key = d.n .. "|" .. b.n
    local p = s.part[key] or {}
    s.part[key] = p
    p[piece] = true
    for _, n in ipairs(hit.pieces[1]) do if not p[n] then return Redraw() end end
  end
  k[b.n] = math.floor(Elapsed(s))
  if WITH[b.n] then k[WITH[b.n]] = k[WITH[b.n]] or k[b.n] end
  s.wing = d.n -- a kill says which wing this is
  if AllDown(s, d) then s.done = true end
  Redraw()
end
Bt.Down = Down

-- something seen dead: one of this dungeon's bosses?
local function Check(unit)
  local s = State()
  if not (s and s.inAt and UnitExists and UnitIsDead) then return end
  local ok, there = pcall(UnitExists, unit)
  if not ok or not there then return end
  local okd, dead = pcall(UnitIsDead, unit)
  if not okd or dead ~= true then return end
  if (UnitIsPlayer and UnitIsPlayer(unit)) or (UnitPlayerControlled and UnitPlayerControlled(unit)) then return end -- (players and pets)
  local ix = Index(s)
  local npc = NpcID(NS.GUID(unit))
  local hit = npc and ix.npc[npc]
  if hit then return Down(hit) end
  local okn, name = pcall(UnitName, unit) -- a creature's name (never a player's: those are left out above)
  local n = okn and Norm(name)
  hit = n and ix.name[n]
  if hit then return Down(hit, n) end
end
Bt.Check = Check

-- an enemy from another copy of this dungeon: it was reset since your last visit, so this is a new run, from when you came in
local function Copy(unit)
  local s = State()
  if not (s and s.inAt) then return end
  local c = NS.CopyOf(unit, s.id)
  if not c or c == s.copy then return end
  if s.copy then
    local since = s.inAt
    s = NewRun(s.d, s.id)
    s.inAt = since
    if not (NS.db and NS.db.dtrackOff) then Bt.Show() end
  end
  s.copy = c
end
Bt.Copy = Copy

-- the game's own word that a boss fight was won
local function Won(name)
  local s = State()
  if not (s and s.inAt) then return end
  local n = Norm(name)
  if not n then return end
  local names = Index(s).name
  if names[n] then return Down(names[n]) end
  for _, other in ipairs(FIGHT[n] or {}) do if names[other] then Down(names[other]) end end
end

---------------------------------------------------------------------------
-- XP and money while inside
---------------------------------------------------------------------------
local lastXP, lastMax, lastLevel
local function OnXP()
  local xp, max, lvl = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
  local gained
  if lastXP and lastLevel and lvl then gained = (lvl > lastLevel) and ((lastMax or 0) - lastXP + xp) or (xp - lastXP) end
  lastXP, lastMax, lastLevel = xp, max, lvl
  local s = State()
  if s and s.inAt and gained and gained > 0 then
    s.x = (s.x or 0) + gained
    Redraw()
  end
end

-- coins coming in, but not from a vendor, the mail, a trade or the auction house
local shopping = {}
local function Shopping()
  local now = GetTime()
  for k, t in pairs(shopping) do
    if now - t > 600 then shopping[k] = nil else return true end
  end
  return false
end
local lastMoney
local function OnMoney()
  local now = GetMoney()
  local old = lastMoney
  lastMoney = now
  local s = State()
  if not (s and s.inAt and old) or now <= old or Shopping() then return end
  s.c = (s.c or 0) + (now - old)
  Redraw()
end

---------------------------------------------------------------------------
-- Legacy Challenges: WoW Forever keeps them as achievements, one tick per dungeon. Found by their lists (most ticks name
-- a dungeon), so their own names don't matter; read once a session in the background, and again when one moves on.
---------------------------------------------------------------------------
local legacy -- nil = not looked yet, false = looking or none, else { achievement IDs }
local function Crit(id, i)
  local ok, text, _, done = pcall(GetAchievementCriteriaInfo, id, i)
  if ok and type(text) == "string" and not Secret(text) then return text, done == true end
end
-- does a tick name this dungeon? ("Ragefire Chasm or Hall of Thanes" names both)
local function Match(t, n)
  return t == n or t:find(n, 1, true) ~= nil or (#t >= 6 and n:find(t, 1, true) ~= nil)
end
-- other words a tick may use for Stratholme's two halves ("Stratholme - Live", "Service Entrance")
local HALF = { living = { "live", "main gate" }, undead = { "dead", "service entrance", "service gate" } }
local function Names(text, d)
  local t, n = Norm(text), Norm(d.n)
  if not (t and n) then return false end
  if Match(t, n) then return true end
  for w, alts in pairs(HALF) do
    if n:find(w, 1, true) then
      for _, a in ipairs(alts) do if Match(t, (n:gsub(w, a))) then return true end end
    end
  end
  return false
end
local function AnyDungeon(text)
  for _, d in ipairs(List(Src().list)) do if Names(text, d) then return true end end
  return false
end

function Bt.FindLegacy(again)
  if (legacy ~= nil and not again) or not (GetCategoryList and GetCategoryNumAchievements and GetAchievementInfo
    and GetAchievementNumCriteria and GetAchievementCriteriaInfo) then return end
  legacy = false
  NS.Engine.Job("legacy dungeons", function()
    local found = {}
    local okc, cats = pcall(GetCategoryList)
    for _, cat in ipairs(okc and type(cats) == "table" and cats or {}) do
      local okn, n = pcall(GetCategoryNumAchievements, cat, true)
      for i = 1, (okn and tonumber(n) or 0) do
        local ok, id = pcall(GetAchievementInfo, cat, i)
        if ok and type(id) == "number" then
          local okk, k = pcall(GetAchievementNumCriteria, id)
          k = okk and tonumber(k) or 0
          if k >= 3 and k <= 40 then
            local hits = 0
            for j = 1, k do
              local text = Crit(id, j)
              if text and AnyDungeon(text) then hits = hits + 1 end
            end
            if hits >= 3 and hits * 2 >= k then found[#found + 1] = id end
          end
        end
        NS.Engine.Yield()
      end
    end
    return found
  end, function(found)
    legacy = found
    Redraw()
  end)
end

-- the challenges this dungeon is on: { n, have, total, done, here = { ticks naming it }, ticks = { { n, done } } }
function Bt.Challenges(d)
  local out = {}
  if not d or type(legacy) ~= "table" then return out end
  for _, id in ipairs(legacy) do
    local ok, _, name, _, completed = pcall(GetAchievementInfo, id)
    local okk, k = pcall(GetAchievementNumCriteria, id)
    if ok and okk and type(name) == "string" and not Secret(name) then
      local ch = { id = id, n = name, done = completed == true, ticks = {}, here = {}, have = 0 }
      for j = 1, tonumber(k) or 0 do
        local text, done = Crit(id, j)
        if text then
          local t = { n = text, done = done }
          ch.ticks[#ch.ticks + 1] = t
          if done then ch.have = ch.have + 1 end
          if Names(text, d) then ch.here[#ch.here + 1] = t end
        end
      end
      ch.total = #ch.ticks
      if #ch.here > 0 then out[#out + 1] = ch end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local frame, rows = nil, {}
Bt.rows = rows

local function Clock(secs)
  secs = math.floor(secs or 0)
  local h, m, s = math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
Bt.Clock = Clock

local function Capped()
  local lvl = UnitLevel("player") or 1
  local max = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
  return lvl >= max or (UnitXPMax and (UnitXPMax("player") or 0) == 0)
end

local function Stats(s)
  local parts = { Clock(Elapsed(s)) }
  if not Capped() or (s.x or 0) > 0 then
    parts[#parts + 1] = (BreakUpLargeNumbers and BreakUpLargeNumbers(s.x or 0) or tostring(s.x or 0)) .. " XP"
  end
  parts[#parts + 1] = (s.c or 0) > 0 and NS.Money(s.c) or "no money yet"
  return table.concat(parts, "   ·   ")
end

local function BossTip(row)
  local b, d = row.b, row.d
  local s = State()
  GameTooltip:SetOwner(row, "ANCHOR_LEFT")
  GameTooltip:AddLine(b.n, NS.C.accent[1], NS.C.accent[2], NS.C.accent[3])
  local abilities, kind = {}, nil
  if NS.Dungeons and NS.Dungeons.Abilities then abilities, kind = NS.Dungeons.Abilities(b.npc) end
  local about = {}
  if b.lv then about[#about + 1] = "Level " .. b.lv end
  if kind then about[#about + 1] = kind end
  if #about > 0 then GameTooltip:AddLine(table.concat(about, " · "), NS.C.dim[1], NS.C.dim[2], NS.C.dim[3]) end
  if b.rare then GameTooltip:AddLine(b.desc or "Rare: it isn't always there.", NS.C.dim[1], NS.C.dim[2], NS.C.dim[3], true) end
  local at = s and s.kills[d.n] and s.kills[d.n][b.n]
  if at then
    GameTooltip:AddLine("Down at " .. Clock(at) .. " into the run.", NS.C.good[1], NS.C.good[2], NS.C.good[3])
  end
  for i, a in ipairs(List(abilities)) do
    if i > 4 then break end
    GameTooltip:AddLine(a.hint and (a.n .. ": " .. a.hint) or a.n, NS.C.text[1], NS.C.text[2], NS.C.text[3], true)
  end
  GameTooltip:AddLine("Click: its loot and the map, in Sunstone's Dungeons tab.", NS.C.dim[1], NS.C.dim[2], NS.C.dim[3], true)
  GameTooltip:Show()
end

local function LegacyTip(owner)
  local d = Current(State())
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  for i, ch in ipairs(Bt.Challenges(d)) do
    if i > 1 then GameTooltip:AddLine(" ") end
    GameTooltip:AddLine(string.format("%s: %d of %d", ch.n, ch.have, ch.total), NS.C.accent[1], NS.C.accent[2], NS.C.accent[3])
    for _, t in ipairs(ch.ticks) do
      local c = t.done and NS.C.good or NS.C.dim
      GameTooltip:AddLine((t.done and "|T" .. READY .. ":0|t " or "      ") .. t.n, c[1], c[2], c[3])
    end
  end
  GameTooltip:AddLine("As the game counts it (your account's Legacy Challenges).", NS.C.dim[1], NS.C.dim[2], NS.C.dim[3], true)
  GameTooltip:Show()
end

local function Row(i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, frame)
  r:SetHeight(ROW_H)
  r:SetPoint("LEFT", frame, "LEFT", 8, 0)
  r:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
  r.mark = r:CreateTexture(nil, "OVERLAY")
  r.mark:SetSize(12, 12)
  r.mark:SetPoint("LEFT", 2, 0)
  r.mark:SetTexture(READY)
  r.dot = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.dot:SetPoint("CENTER", r.mark, "CENTER", 0, 0)
  r.dot:SetText("·")
  r.face = r:CreateTexture(nil, "ARTWORK")
  r.face:SetSize(FACE, FACE)
  r.face:SetPoint("LEFT", 0, 0)
  r.face:Hide()
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", 18, 0)
  r.name:SetPoint("RIGHT", -40, 0)
  r.name:SetJustifyH("LEFT")
  r.when = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.when:SetPoint("RIGHT", -2, 0)
  r.when:SetJustifyH("RIGHT")
  r:SetScript("OnEnter", function(self)
    if self.b then BossTip(self) elseif self.tip then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(self.tip, NS.C.text[1], NS.C.text[2], NS.C.text[3], true)
      GameTooltip:Show()
    end
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self)
    if self.pick then
      local s = State()
      if s then s.wing = self.pick end
      return Redraw()
    end
    if self.d and NS.Dungeons and NS.Dungeons.Open then NS.Safe("dungeon page", NS.Dungeons.Open, self.d) end
  end)
  rows[i] = r
  return r
end

local function Put(i, y, text, color, when, done)
  local r = Row(i)
  r:ClearAllPoints()
  r:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
  r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, y)
  r.name:SetText(text)
  r.name:SetTextColor(color[1], color[2], color[3])
  r.when:SetText(when or "")
  r.when:SetTextColor(NS.C.dim[1], NS.C.dim[2], NS.C.dim[3])
  r:SetHeight(ROW_H)
  r.face:Hide()
  r.mark:ClearAllPoints()
  r.mark:SetSize(12, 12)
  r.mark:SetPoint("LEFT", 2, 0)
  r.name:ClearAllPoints()
  r.name:SetPoint("LEFT", 18, 0)
  r.name:SetPoint("RIGHT", -40, 0)
  r.mark:SetShown(done == true)
  r.dot:SetShown(done == false)
  r.dot:SetTextColor(NS.C.dim[1], NS.C.dim[2], NS.C.dim[3])
  r.b, r.d, r.pick, r.tip = nil, nil, nil, nil
  r:Show()
  return r
end

-- a boss's row: its face (gray, with a tick, once it's down), name and time
local function PutBoss(i, y, b, d, at)
  local label = b.n
  local color = at and NS.C.good or (b.rare and NS.C.dim or NS.C.text)
  local r = Put(i, y, label, color, at and Clock(at) or nil, at ~= nil)
  r:SetHeight(FACE_H)
  local Lk = NS.Look
  r.face:SetTexCoord(0, 1, 0, 1)
  r.face.known = Lk and Lk.Face(r.face, b.npc) or false
  if not r.face.known then r.face:SetTexture(SKULL) end
  if Lk then Lk.Try(r.face, "SetDesaturated", at ~= nil) end
  r.face:SetAlpha(at and 0.5 or ((b.rare or not r.face.known) and 0.75 or 1))
  r.face:Show()
  r.dot:Hide()
  r.mark:ClearAllPoints()
  r.mark:SetSize(14, 14)
  r.mark:SetPoint("BOTTOMRIGHT", r.face, "BOTTOMRIGHT", 4, -3)
  r.name:ClearAllPoints()
  r.name:SetPoint("LEFT", FACE + 7, 0)
  r.name:SetPoint("RIGHT", -40, 0)
  r.b, r.d = b, d
  return r
end

local function Make()
  frame = CreateFrame("Frame", "SunstoneBossTrackFrame", UIParent)
  frame:SetSize(WIDTH, 80)
  frame:SetFrameStrata("MEDIUM")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    NS.db.frames.bosstrack = { p, rp, x, y }
  end)
  local pos = NS.db.frames.bosstrack
  if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 120) end
  NS.Rounded(frame, NS.C.border, "round.png", 12, -2)
  NS.Rounded(frame, NS.C.bg, "round.png", 11, -1, 1)

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", 10, -8)
  frame.title:SetPoint("RIGHT", -86, 0) -- room for "New run" and the ×
  frame.title:SetJustifyH("LEFT")
  frame.title:SetTextColor(unpack(NS.C.accent))

  local close = CreateFrame("Button", nil, frame)
  close:SetSize(18, 18)
  close:SetPoint("TOPRIGHT", -4, -4)
  local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  x:SetPoint("CENTER")
  x:SetText("×")
  x:SetTextColor(unpack(NS.C.dim))
  close:SetScript("OnEnter", function()
    x:SetTextColor(unpack(NS.C.text))
    GameTooltip:SetOwner(close, "ANCHOR_LEFT")
    GameTooltip:AddLine("Hide it for this run (/sun tracker brings it back).", NS.C.text[1], NS.C.text[2], NS.C.text[3], true)
    GameTooltip:Show()
  end)
  close:SetScript("OnLeave", function() x:SetTextColor(unpack(NS.C.dim)); GameTooltip:Hide() end)
  close:SetScript("OnClick", function()
    local s = State()
    if s then s.closed = true end
    frame:Hide()
  end)

  frame.stats = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.stats:SetPoint("TOPLEFT", 10, -26)
  frame.stats:SetPoint("RIGHT", -10, 0)
  frame.stats:SetJustifyH("LEFT")
  frame.stats:SetTextColor(unpack(NS.C.text))

  -- the Legacy line, and "New run" for a fresh copy of the same dungeon
  frame.legacy = CreateFrame("Button", nil, frame)
  frame.legacy:SetHeight(ROW_H)
  frame.legacy.text = frame.legacy:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.legacy.text:SetPoint("TOPLEFT")
  frame.legacy.text:SetPoint("TOPRIGHT")
  frame.legacy.text:SetJustifyH("LEFT")
  frame.legacy.text:SetJustifyV("TOP")
  if frame.legacy.text.SetWordWrap then frame.legacy.text:SetWordWrap(true) end
  frame.legacy:SetScript("OnEnter", function(self) LegacyTip(self) end)
  frame.legacy:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- "New run" sits in the title line, beside the ×
  frame.new = CreateFrame("Button", nil, frame)
  frame.new:SetSize(56, ROW_H)
  frame.new:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -26, -8)
  frame.new.text = frame.new:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.new.text:SetAllPoints()
  frame.new.text:SetJustifyH("RIGHT")
  frame.new.text:SetText("New run")
  frame.new.text:SetTextColor(unpack(NS.C.dim))
  frame.new:SetScript("OnEnter", function(self)
    self.text:SetTextColor(unpack(NS.C.accent))
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Start over at 0:00 with every boss up (after a reset, or a new group).", NS.C.text[1], NS.C.text[2], NS.C.text[3], true)
    GameTooltip:Show()
  end)
  frame.new:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(NS.C.dim)); GameTooltip:Hide() end)
  frame.new:SetScript("OnClick", function()
    local name, id = Instance()
    local s = State()
    if name then NewRun(name, id) elseif s then NewRun(s.d, s.id).inAt = nil end
    Redraw()
  end)
  frame:Hide()
end

function Redraw()
  if not frame or not frame:IsShown() then return end
  local s = State()
  if not s then frame:Hide() return end
  local d, list = Current(s)
  frame.title:SetText(d and d.n or s.d or "Dungeon")
  frame.stats:SetText(Stats(s))
  local y, n = -44, 0
  local hideDown = NS.db and NS.db.dtrackCompact
  if not d and #list > 1 then
    -- a shared instance before its first kill: which wing?
    n = n + 1
    Put(n, y, "Which wing? It picks itself at the first boss.", NS.C.dim, nil, nil).tip = "Or click the wing you're in."
    y = y - ROW_H
    for _, w in ipairs(list) do
      n = n + 1
      local short = w.n:gsub("^" .. (s.d or ""):gsub("%p", "%%%0") .. ":?%s*", "")
      Put(n, y, short ~= "" and short or w.n, NS.C.text, nil, false).pick = w.n
      y = y - ROW_H
    end
  elseif not d then
    n = n + 1
    Put(n, y, "Sunstone has no boss list for this one yet.", NS.C.dim, nil, nil)
    y = y - ROW_H
  else
    local k = s.kills[d.n] or {}
    local shown = 0
    -- the bosses, then the rares under a line of their own: one that isn't up this time isn't a boss you missed
    for pass = 1, 2 do
      local said = false
      for _, b in ipairs(List(d.bosses)) do
        local at = k[b.n]
        if (b.rare and 2 or 1) == pass and not CHEST[b.n] and not (hideDown and at) then
          if pass == 2 and not said then
            said = true
            if s.done or shown == 0 then
              n = n + 1
              Put(n, y, "Every boss is down.", NS.C.good, nil, nil)
              y = y - ROW_H
            end
            n = n + 1
            Put(n, y, "Rare, often not there:", NS.C.dim, nil, nil).tip = "These only show up on some runs. The dungeon counts as cleared without them."
            y = y - ROW_H
          end
          n = n + 1
          PutBoss(n, y, b, d, at)
          y = y - FACE_H
          shown = shown + 1
        end
      end
    end
    if shown == 0 then
      n = n + 1
      Put(n, y, "Every boss is down.", NS.C.good, nil, nil)
      y = y - ROW_H
    end
  end
  for i = n + 1, #rows do rows[i]:Hide() end
  -- the Legacy line
  y = y - 4
  local ch = Bt.Challenges(d)[1]
  if ch then
    local here = true
    for _, t in ipairs(ch.here) do if not t.done then here = false end end
    frame.legacy.text:SetText(string.format("%s %d/%d%s", ch.n, ch.have, ch.total, here and "  ·  done here" or "  ·  not yet here"))
    frame.legacy.text:SetTextColor(unpack(here and NS.C.good or NS.C.dim))
    frame.legacy:ClearAllPoints()
    frame.legacy:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, y)
    frame.legacy:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, y)
    -- the whole line, on two if it needs them (it used to be cut short beside "New run")
    local h = math.max(ROW_H, math.ceil((frame.legacy.text:GetStringHeight() or 0) + 2))
    frame.legacy:SetHeight(h)
    frame.legacy:Show()
    y = y - h
  else
    frame.legacy:Hide()
  end
  frame:SetHeight(-y + 8)
end
Bt.Redraw = function() Redraw() end

function Bt.Show()
  if not frame then Make() end
  frame:Show()
  Redraw()
end
function Bt.Hide() if frame then frame:Hide() end end
function Bt.Shown() return frame ~= nil and frame:IsShown() end

---------------------------------------------------------------------------
-- Going in and out
---------------------------------------------------------------------------
local function Where(login)
  local s = State()
  local now = time()
  if s and s.inAt and login then
    -- logged back in: count the time up to the last moment seen inside, not the time away
    s.t = (s.t or 0) + math.max(0, (s.seen or s.inAt) - s.inAt)
    s.inAt, s.outAt = nil, s.seen or now
  end
  local name, id = Instance()
  if name then
    local same = s and s.d == name and s.id == id
    if not (same and (s.inAt or (not s.done and now - (s.outAt or 0) <= RUN_BACK))) then
      s = NewRun(name, id)
    elseif not s.inAt then
      s.inAt, s.outAt = now, nil
    end
    s.seen = now
    if not (NS.db and NS.db.dtrackOff) and not s.closed then Bt.Show() else Redraw() end
  elseif s and s.inAt then
    s.t = (s.t or 0) + (now - s.inAt)
    s.inAt, s.outAt = nil, now
    Bt.Hide()
  end
end
Bt.Where = Where

-- once a second inside: the clock, and the bosses your group has targeted or the boss frames show
local function Tick()
  local s = State()
  if not (s and s.inAt) then return end
  s.seen = time()
  if UnitExists then
    for i = 1, 5 do Check("boss" .. i) end
    local raid = IsInRaid and IsInRaid()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if raid then
      for i = 1, math.min(n, 40) do Check("raid" .. i .. "target") end
    else
      for i = 1, math.min(n, 4) do Check("party" .. i .. "target") end
    end
  end
  if frame and frame:IsShown() then frame.stats:SetText(Stats(s)) end
end

NS.Command("tracker", "- show or hide the dungeon tracker (bosses, time, XP, money; opens by itself in dungeons)", function()
  local s = State()
  if Bt.Shown() then
    if s then s.closed = true end
    Bt.Hide()
    return
  end
  if not s then NS.Print("the tracker opens by itself in dungeons and raids; there's no run to show yet.") return end
  s.closed = nil
  Bt.Show()
end)

NS.Setting("In dungeons", "Boss tracker", "Opens by itself in dungeons and raids, solo or in a group: bosses and rares ticked off as they die, the time, the XP and money, and your Legacy dungeon challenges. /sun tracker shows or hides it.",
  function() return not (NS.db and NS.db.dtrackOff) end,
  function(v)
    NS.db.dtrackOff = not v or nil
    if not v then Bt.Hide() elseif Instance() then local s = State(); if s then s.closed = nil end; Bt.Show() end
  end)
NS.Setting("In dungeons", "Hide bosses once they're down", "The tracker lists only the bosses still up.",
  function() return NS.db and NS.db.dtrackCompact == true end,
  function(v) NS.db.dtrackCompact = v or nil; Redraw() end)

function Bt:Init()
  lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
  lastMoney = GetMoney()
  NS.On("PLAYER_ENTERING_WORLD", function(login) NS.Safe("tracker", Where, login) end)
  NS.On("ZONE_CHANGED_NEW_AREA", function() NS.Safe("tracker", Where) end)
  NS.On("PLAYER_XP_UPDATE", OnXP)
  NS.On("PLAYER_LEVEL_UP", function() C_Timer.After(0.5, function() NS.Safe("tracker xp", OnXP) end) end)
  NS.On("PLAYER_MONEY", OnMoney)
  for _, w in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" }, { "TRADE_SHOW", "TRADE_CLOSED" },
                       { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" } }) do
    NS.On(w[1], function() shopping[w[1]] = GetTime() end)
    NS.On(w[2], function() shopping[w[1]] = nil end)
  end
  NS.On("UNIT_HEALTH", function(unit)
    if type(unit) ~= "string" then return end
    if unit == "target" or unit == "focus" or unit == "mouseover" or unit:find("^nameplate") or unit:find("^boss") then Check(unit) end
  end)
  NS.On("PLAYER_TARGET_CHANGED", function() Copy("target"); Check("target") end)
  NS.On("UPDATE_MOUSEOVER_UNIT", function() Copy("mouseover"); Check("mouseover") end)
  NS.On("NAME_PLATE_UNIT_ADDED", Copy)
  NS.On("NAME_PLATE_UNIT_REMOVED", function(unit) Check(unit) end)
  NS.On("ENCOUNTER_END", function(_, name, _, _, success) if success == 1 or success == true then Won(name) end end)
  NS.On("BOSS_KILL", function(_, name) Won(name) end)
  local function Moved() NS.Debounce("tracker legacy", 2, function() Redraw() end) end
  NS.On("CRITERIA_UPDATE", Moved)
  NS.On("CRITERIA_EARNED", Moved)
  NS.On("ACHIEVEMENT_EARNED", Moved)
  C_Timer.After(8, function() NS.Safe("legacy dungeons", Bt.FindLegacy) end)
  C_Timer.NewTicker(1, function() NS.Safe("tracker", Tick) end)
end
