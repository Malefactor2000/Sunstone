-- Sunstone: the Collections tab. Every companion pet, mount and toy there's data for: how to get it (who sells it and for
-- what, what drops it and how often, its quest, craft, holiday), what it takes to use it, and which ones you have.
-- Data: CollectData.lua (Questie's Forever data, Classic's drop tables) and Questie live. What nobody has recorded yet is
-- listed as that: nothing here guesses.

local _, NS = ...
local C = NS.Module("Collect")
NS.Collect = C
local E = NS.Engine
local I = "Interface\\Icons\\"

C.MODES = {
  { "pets", "Pets", "Companion pets: how to get each one" },
  { "mounts", "Mounts", "Every mount: how to get each one" },
  { "toys", "Toys", "Every toy in Forever: how to get each one" },
}
C.SHOW = { { "all", "All" }, { "miss", "Missing" }, { "got", "Got" } }
function C.Mode()
  local m = NS.cdb and NS.cdb.collectMode
  for _, x in ipairs(C.MODES) do if x[1] == m then return x end end
  return C.MODES[1]
end
function C.Show()
  local m = NS.cdb and NS.cdb.collectShow
  for _, x in ipairs(C.SHOW) do if x[1] == m then return x end end
  return C.SHOW[1]
end
C.find = ""

local function Src() return type(_G.SunstoneCollect) == "table" and _G.SunstoneCollect or {} end
local function List(t) return type(t) == "table" and t or {} end
local function Lib() return NS.Quests() end
local function Side(npc) -- "Alliance" / "Horde" when an NPC only deals with one of them
  local L = Lib()
  local ok, f = false, nil
  if L and L.Npc then ok, f = pcall(L.Npc.Get, npc, "friendlyToFaction") end
  if ok and f == "A" then return "Alliance" elseif ok and f == "H" then return "Horde" end
end
local function Mine() -- "Alliance" / "Horde"; nil while a character has no side yet (then both sides show)
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return (f == "Alliance" or f == "Horde") and f or nil
end
C.Mine = Mine

---------------------------------------------------------------------------
-- Drop chances (recipes use these too)
---------------------------------------------------------------------------
-- Every creature worth killing for an item: { npc, chance (0-1 or nil), from }, best first; and how many can drop it in all
function C.Drops(item, extra)
  local r = List(Src().rate)[item]
  local out, seen = {}, {}
  local Fm = NS.Farm
  local shared = {}
  for _, s in ipairs(NS.Community and NS.Community.Sources(item) or {}) do if s.kind == 1 then shared[s.id] = s end end
  local function Add(npc, base)
    if seen[npc] then return end
    seen[npc] = true
    local p, from = base, base and "Classic's tables" or nil
    if Fm and Fm.Chance then
      local ok, v, f = pcall(Fm.Chance, item, npc)
      -- your own corpses, weighed against Classic's number, when there are enough of them
      if ok and type(v) == "number" and v > 0 and not base then p, from = v, f end
      local rec = NS.db and NS.db.rec and NS.db.rec.mobs and NS.db.rec.mobs[npc]
      local corpses = rec and rec.l or 0
      if base and corpses >= 20 then
        local mine = (List(rec.i)[item] or 0)
        if mine > 0 then
          p = (mine + 20 * base) / (corpses + 20)
          from = string.format("Classic's tables and your %d corpses", corpses)
        end
      end
    end
    out[#out + 1] = { npc = npc, p = p, from = from }
  end
  if r then for k = 4, #r, 2 do Add(r[k], r[k + 1]) end end
  for _, id in ipairs(List(extra)) do Add(id) end
  for id, s in pairs(shared) do
    Add(id)
    for _, e in ipairs(out) do
      if e.npc == id and not e.p and s.of >= 20 and s.n > 0 then e.p, e.from = s.n / s.of, string.format("%d of %d corpses of %d players", s.n, s.of, s.players) end
    end
  end
  local said = List(Src().said)[item] -- what a player on Forever reported, only where nothing better is known
  for k = 1, #List(said), 2 do
    Add(said[k])
    for _, e in ipairs(out) do
      if e.npc == said[k] and not e.p and type(said[k + 1]) == "number" then e.p, e.from = said[k + 1], "what a player on Forever reported" end
    end
  end
  table.sort(out, function(a, b) return (a.p or 0) > (b.p or 0) end)
  return out, r and r[1] or #out, r and r[2], r and r[3]
end

function C.Percent(p)
  local v = p * 100
  if v >= 10 then return string.format("%d%%", v + 0.5) elseif v >= 1 then return string.format("%.1f%%", v) end
  return string.format(v >= 0.1 and "%.2f%%" or "%.3f%%", v)
end
local function Kills(p)
  local n = math.floor(1 / p + 0.5)
  return n <= 1 and "every time" or string.format("about %s kills on average", BreakUpLargeNumbers and BreakUpLargeNumbers(n) or n)
end

-- The dungeon a creature lives in, or nil: the database files a dungeon's creatures under the dungeon's own area (one with
-- no map of its own), while a creature out in the world has map spots instead.
function C.Inside(npc)
  local s = E.Q and E.Q("Npc", npc, "spawns")
  if type(s) ~= "table" or not (C_Map and C_Map.GetAreaInfo) then return nil end
  for area in pairs(s) do
    if type(area) == "number" and area > 0 then
      local ok, n = pcall(C_Map.GetAreaInfo, area)
      if ok and type(n) == "string" and n ~= "" then return n end
    end
  end
end

-- Rows for an item's drops: the best for you first (chance, the time a kill takes, how far), a note for world drops
function C.DropRows(item, extra, max)
  local list, total, lo, hi = C.Drops(item, extra)
  local rows, L = {}, UnitLevel("player")
  local Fm = NS.Farm
  for _, d in ipairs(list) do
    local p, mins = E.Nearest(E.Points("Npc", d.npc))
    local kill = 60
    if Fm and Fm.KillTime then local ok, t = pcall(Fm.KillTime, d.npc); if ok and type(t) == "number" then kill = t end end
    d.place, d.mins = p, (mins or 60) + (d.p and kill / d.p / 60 or 600)
    if not p then -- no spot on a map: maybe it lives in a dungeon, which beats a spot nobody knows
      d.inside = C.Inside(d.npc)
      if d.inside then d.mins = 90 + (d.p and kill / d.p / 60 or 400) end
    end
    local _, a = pcall(function() return Lib().Npc.Get(d.npc, "minLevel") end)
    d.lvl = type(a) == "number" and a or nil
    if d.lvl and d.lvl > L + 4 then d.mins = d.mins + 5000 end
  end
  table.sort(list, function(a, b) return a.mins < b.mins end)
  local top = 0
  for _, d in ipairs(list) do top = math.max(top, d.p or 0) end
  for k = 1, math.min(max or 5, #list) do
    local d = list[k]
    local c = E.Creature(d.npc)
    local bits = {}
    if c ~= "" then bits[1] = c:gsub("^%l", string.upper) .. (d.lvl and d.lvl > L + 4 and " (too high for you yet)" or "") end
    if d.p then bits[#bits + 1] = Kills(d.p):gsub("^%l", string.upper) .. (d.from and (", by " .. d.from) or "")
    else bits[#bits + 1] = "How often isn't known yet" end
    if d.place then bits[#bits + 1] = E.PlaceText(d.place)
    elseif d.inside then bits[#bits + 1] = "Lives in " .. d.inside
    else bits[#bits + 1] = "Where it lives isn't recorded (often inside a dungeon)" end
    rows[#rows + 1] = E.At({ t = "Drops from " .. E.NpcName(d.npc) .. (d.p and ("  " .. C.Percent(d.p)) or ""), d = table.concat(bits, ".\n") }, d.place)
    rows[#rows].mins = d.mins
  end
  if total > #rows then
    rows[#rows + 1] = { t = string.format("%d creatures can drop it in all", total),
                        d = (lo and string.format("Level %d to %d. ", lo, hi) or "") .. (total > 40 and top < 0.005
                          and "A world drop: don't hunt it on purpose, watch the Auction House and keep your eyes open." or "The best ones for you are above."),
                        still = true, mins = 9000 }
  end
  for _, s in ipairs(NS.Community and NS.Community.Sources(item) or {}) do -- what players found
    if s.kind ~= 1 then
      local p = (s.kind == 5 or s.kind == 2) and E.Nearest(E.Points(s.kind == 5 and "Npc" or "Object", s.id)) or nil
      local name = NS.Finds.SourceName(s.kind, s.id)
      rows[#rows + 1] = E.At({ t = NS.Finds.KIND[s.kind]:gsub("^%l", string.upper) .. " " .. name .. (s.of >= 20 and s.n > 0 and ("  " .. C.Percent(s.n / s.of)) or ""),
                               d = string.format("Found by %d player%s%s.", s.players, s.players == 1 and "" or "s", s.players < 3 and " (not confirmed by many yet)" or "") .. (p and ("\n" .. E.PlaceText(p)) or ""),
                               i = s.kind == 3 and s.id or nil }, p)
    end
  end
  for _, e in ipairs({ List(Src().chest)[item] or {} }) do
    for k = 1, #e, 3 do
      local p = E.Nearest(E.Points("Object", e[k]))
      rows[#rows + 1] = E.At({ t = "In " .. e[k + 2] .. "  " .. C.Percent(e[k + 1]), d = p and E.PlaceText(p) or "Where it stands isn't recorded (often inside a dungeon)." }, p)
    end
  end
  local ins = List(Src().inside)[item]
  if ins then
    for k = 1, #ins, 2 do rows[#rows + 1] = { t = "Inside " .. E.ItemName(ins[k]) .. "  " .. C.Percent(ins[k + 1]), i = ins[k], d = "Open it to see." } end
  end
  return rows, top, total
end

-- an item's price at the Auction House, when one has been seen
function C.AuctionRow(item)
  local Fm = NS.Farm
  if not (Fm and Fm.Price) then return nil end
  local ok, p = pcall(Fm.Price, item)
  local ok2, vendor = pcall(E.VendorPrice, item)
  local text = ok and type(p) == "number" and p > 0 and Fm.PriceText and select(2, pcall(Fm.PriceText, item)) or nil
  if not (type(text) == "string" and text:find("uction", 1, true)) then return nil end
  return { t = "On the Auction House: " .. NS.Money(p), d = text, still = true, vendor = ok2 and vendor or nil }
end

---------------------------------------------------------------------------
-- What you have
---------------------------------------------------------------------------
-- The game's own journals when it has them, your bags, else what you marked yourself
local names, namesAt
local function Companions()
  if names and GetTime() - namesAt < 10 then return names end
  names, namesAt = {}, GetTime()
  if GetNumCompanions and GetCompanionInfo then
    for _, kind in ipairs({ "CRITTER", "MOUNT" }) do
      local ok, n = pcall(GetNumCompanions, kind)
      for k = 1, ok and tonumber(n) or 0 do
        local ok2, _, name = pcall(GetCompanionInfo, kind, k)
        if ok2 and type(name) == "string" then names[name:lower()] = true end
      end
    end
  end
  return names
end
local function Plain(n) -- "Cat Carrier (Bombay)" -> "bombay", "Reins of the Pack Kodo" -> "pack kodo"
  local inner = n:match("%((.-)%)")
  n = inner or n
  for _, p in ipairs({ "^Reins of the ", "^Horn of the ", "^Whistle of the ", "^Scroll of " }) do n = n:gsub(p, "") end
  return n:lower()
end
function C.Owned(e, mount, toy)
  local got = NS.cdb.got
  if type(got) == "table" and got[e.id] ~= nil then return got[e.id], "marked" end
  if E.Have(e.id) > 0 then return true, "bags" end
  if mount and C_MountJournal and C_MountJournal.GetMountFromItem then
    local ok, mid = pcall(C_MountJournal.GetMountFromItem, e.id)
    if ok and type(mid) == "number" then
      local r = { pcall(C_MountJournal.GetMountInfoByID, mid) }
      if r[1] and r[12] ~= nil then return r[12] == true, "journal" end
    end
  elseif not mount and C_PetJournal and C_PetJournal.GetPetInfoByItemID then
    local r = { pcall(C_PetJournal.GetPetInfoByItemID, e.id) }
    local species = r[1] and r[14]
    if type(species) == "number" and C_PetJournal.GetNumCollectedInfo then
      local ok, n = pcall(C_PetJournal.GetNumCollectedInfo, species)
      if ok and type(n) == "number" then return n > 0, "journal" end
    end
  end
  if toy and PlayerHasToy then -- (only its "yes" counts: a "no" from a client without toys proves nothing)
    local ok, has = pcall(PlayerHasToy, e.id)
    if ok and has == true then return true, "journal" end
  end
  if not toy and Companions()[Plain(e.n)] then return true, "journal" end
  return false
end
-- What the game's own Pet or Mount Journal says about where it comes from (Blizzard's source line, the one Retail's journal shows),
-- or nil when the client has none. Read from the game itself, so it covers pets nobody has written up yet.
local function Clean(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", "\n"):gsub("|T.-|t", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return s ~= "" and s or nil
end
function C.GameSource(e, mount)
  if mount then
    if not (C_MountJournal and C_MountJournal.GetMountFromItem and C_MountJournal.GetMountInfoExtraByID) then return nil end
    local ok, mid = pcall(C_MountJournal.GetMountFromItem, e.id)
    if not ok or type(mid) ~= "number" then return nil end
    local r = { pcall(C_MountJournal.GetMountInfoExtraByID, mid) }
    return r[1] and Clean(r[4]) or nil, r[1] and Clean(r[3]) or nil
  end
  if not (C_PetJournal and C_PetJournal.GetPetInfoByItemID) then return nil end
  local r = { pcall(C_PetJournal.GetPetInfoByItemID, e.id) }
  if not r[1] then return nil end
  return Clean(r[6]), Clean(r[7]) -- (its source line, then its description)
end
-- Keeps what the journal says about every pet and mount in the saved file, so new ones can be worked out between sessions.
function C.SaveGameSources()
  if not NS.db then return end
  local out, n = {}, 0
  for _, key in ipairs({ "pets", "mounts" }) do
    for _, e in ipairs(List(Src()[key])) do
      local src, desc = C.GameSource(e, key == "mounts")
      if src or desc then out[e.id] = { src, desc }; n = n + 1 end
    end
  end
  NS.db.gameSources = out
  return n
end
function C:Init()
  C_Timer.After(15, function() NS.Safe("journal sources", C.SaveGameSources) end)
end

function C.Mark(e, on)
  NS.cdb.got = type(NS.cdb.got) == "table" and NS.cdb.got or {}
  NS.cdb.got[e.id] = on
  if NS.Window then NS.Window.Refresh() end
end

---------------------------------------------------------------------------
-- Rows and pages
---------------------------------------------------------------------------
local HORDE, ALLIANCE = 2 + 16 + 32 + 128, 1 + 4 + 8 + 64
local function Bits(mask, want) -- does the mask share a bit with `want`? (both small)
  local b = 1
  while b <= 1024 do
    if mask % (2 * b) >= b and want % (2 * b) >= b then return true end
    b = b * 2
  end
  return false
end
-- which side it's for, when it's only for one
function C.Faction(e)
  if e.race then
    local h, a = Bits(e.race, HORDE), Bits(e.race, ALLIANCE)
    if h and not a then return "Horde" elseif a and not h then return "Alliance" end
  end
  if e.v and not e.d and not e.q then
    local side
    for _, id in ipairs(e.v) do
      local s = Side(id)
      if not s then return nil end
      if side and side ~= s then return nil end
      side = s
    end
    return side
  end
end

-- is it for this character's side? (the other side's version is listed for that side's characters instead)
function C.ForMe(e)
  local side, mine = C.Faction(e), Mine()
  return not (side and mine and side ~= mine)
end
-- the other side's version of it, when there's one: its name
local function TwinName(e)
  if not e.twin then return nil end
  for _, key in ipairs({ "toys", "mounts", "pets" }) do
    for _, o in ipairs(List(Src()[key])) do if o.id == e.twin then return o.n end end
  end
  return E.ItemName(e.twin)
end

local GROUPS = { "Sold by vendors", "Drops", "Quests", "Made with a profession", "Holidays, promotions and the store", "Something you do in the world",
                 "Class skills", "Nobody has recorded where it comes from yet" }
local function Group(e)
  if e.nf then return 8 end -- (a note, but nobody has found it yet: the Snowy Wolf Pup's look-alike)
  if e.cs then return 7 end -- (the mages' familiars)
  if e.w then return 6 end -- (like singing to the gustjumpers on Zephras Isle)
  if e.v then return 1 end -- (a vendor's, even with a line of its own: the Prairie Wolf Pup's roaming seller)
  if e.short and not e.d then return 3 end -- (a "Said: ..." line on a drop stays with the drops)
  if (e.d or List(Src().rate)[e.id]) and not (e.note and e.q) then return 2 end
  if e.q then return 3 end
  if e.craft then return 4 end
  if e.note then return 5 end
  if List(Src().chest)[e.id] or List(Src().inside)[e.id] then return 2 end
  local s = NS.Community and NS.Community.Sources(e.id)[1]
  if s then return s.kind == 5 and 1 or s.kind == 6 and 3 or 2 end
  return 8
end
local function Short(e)
  if e.short then return e.short end
  local g = Group(e)
  local found = NS.Community and NS.Community.Sources(e.id)[1]
  if found and not (e.v or e.d or e.q or e.craft or e.note or List(Src().rate)[e.id]) then
    return NS.Finds.KIND[found.kind]:gsub("^%l", string.upper) .. " " .. NS.Finds.SourceName(found.kind, found.id)
  end
  if g == 1 then
    local id = e.v[1]
    local best, bm
    for _, v in ipairs(e.v) do
      local s = Side(v)
      local p, m = E.Nearest(E.Points("Npc", v))
      if (not s or s == Mine()) and p and (not bm or m < bm) then best, bm, id = p, m, v end
    end
    return E.NpcName(id) .. (best and (", " .. (E.Where(best):gsub(" [%d%.]+, [%d%.]+$", ""))) or "")
  elseif g == 2 then
    local l = C.Drops(e.id, e.d)
    return l[1] and (E.NpcName(l[1].npc) .. (l[1].p and ("  " .. C.Percent(l[1].p)) or "")) or "Found"
  elseif g == 3 then return "Quest: " .. E.QuestName(e.q[1])
  elseif g == 4 then return string.format("%s %d", e.craft[1], e.craft[2])
  elseif (g == 5 or g == 7) and e.note then return (e.note:match("^[^%.]+") or ""):sub(1, 70) end
  return nil
end

local function What(mount, toy) return toy and "Toy" or mount and "Mount" or "Companion pet" end

function C.Page(e, mount, toy)
  local rows = {}
  local own, how = C.Owned(e, mount, toy)
  local need = {}
  if e.lv then need[#need + 1] = "level " .. e.lv end
  if e.ride then need[#need + 1] = e.ride >= 150 and "epic riding (150)" or "riding (75)" end
  local side = C.Faction(e)
  rows[1] = { t = own and "You have it" or "You don't have it yet", ring = own and "good" or nil, i = e.id,
              d = (how == "journal" and "The game says so." or how == "bags" and "It's in your bags." or how == "marked" and "You marked it."
                or "If that's wrong, mark it with the button.") .. (#need > 0 and ("\nNeeds " .. table.concat(need, ", ") .. ".") or "") .. (side and ("\n" .. side .. " only.") or "")
                .. (TwinName(e) and ("\n" .. (side == "Horde" and "Alliance" or "Horde") .. " characters get the " .. TwinName(e) .. " instead.") or "")
                .. (e.new and "\nNew in Forever." or ""),
              actLabel = own and "Not mine" or "Got it", act = function() C.Mark(e, not own) end }
  if not C.ForMe(e) then -- the other side's (found in the big search): say so first, and no Got it for a character that can't have it
    rows[1] = { t = "|cff" .. NS.HEX.warn .. side .. " only|r", i = e.id,
                d = "This character is " .. (Mine() or "?") .. ", so this one is for a " .. side .. " character."
                  .. (TwinName(e) and ("\nYour side gets the " .. TwinName(e) .. " instead.") or "")
                  .. (#need > 0 and ("\nNeeds " .. table.concat(need, ", ") .. ".") or "") .. (e.new and "\nNew in Forever." or "") }
  end
  local looks = type(_G.SunstoneLooks) == "table" and type(_G.SunstoneLooks.item) == "table" and _G.SunstoneLooks.item[e.id]
  if looks and NS.Look then
    table.insert(rows, 1, NS.Look.PicturePanel("collect", { npc = looks[1], display = looks[2] ~= 0 and looks[2] or nil, icon = NS.ItemIcon(e.id), title = e.n,
      sub = What(mount, toy) .. (e.new and ", new in Forever" or ""), lines = { own and "|cff" .. NS.HEX.good .. "Yours|r" or Short(e) or "" },
      art = mount and "Interface\\TalentFrame\\WarriorArms-" or "Interface\\TalentFrame\\DruidRestoration-" }))
  end
  rows[#rows + 1] = { h = "How to get it" }
  local n0 = #rows
  if e.note then rows[#rows + 1] = { t = e.note, still = true } end
  local gsrc, gdesc = C.GameSource(e, mount)
  if gsrc then rows[#rows + 1] = { t = "The game's own journal says", d = gsrc .. (gdesc and ("\n\"" .. gdesc .. "\"") or ""), still = true } end
  local said = E.Report and E.Report(e.id)
  if said then rows[#rows + 1] = { t = "What players say", d = said, still = true } end
  -- the spots the note names (Map shows it with you, Go points the arrow): { map, x, y (0-100), what }
  for _, a in ipairs(List(e.at)) do
    local p = E.Point(a[1], a[2] / 100, a[3] / 100)
    if p then rows[#rows + 1] = E.At({ t = a[4] or "Here", d = string.format("%.1f, %.1f", a[2], a[3]) }, p) end
  end
  for _, id in ipairs(e.v or {}) do
    local p = E.Nearest(E.Points("Npc", id))
    local s = Side(id)
    local bits = {}
    if p then bits[1] = E.PlaceText(p) end
    local price = e.p or E.VendorPrice(e.id, id)
    if price and price > 0 then bits[#bits + 1] = NS.Money(price) .. (s and s ~= Mine() and "" or " (less with a good reputation)") end
    local lim = E.Limited and E.Limited(e.id, id)
    if lim then bits[#bits + 1] = lim end
    if e.rep then
      for _, f in ipairs(E.Data().factions) do
        if f.id == e.rep[1] then
          bits[#bits + 1] = "Needs " .. (E.STANDING[(e.rep[2] or -1) + 1] or "standing") .. " with " .. f.n .. " (" .. E.StandingText(f.id) .. ")"
        end
      end
    end
    rows[#rows + 1] = E.At({ t = "Sold by " .. E.NpcName(id) .. (s and ("  (" .. s .. ")") or ""), d = table.concat(bits, "\n"), dim = s and s ~= Mine() or nil }, p)
  end
  for _, qid in ipairs(e.q or {}) do
    local qr = E.QuestRoute(qid)
    rows[#rows + 1] = E.At({ t = "Quest: " .. E.QuestName(qid), d = qr and qr.d or nil, q = nil }, qr and qr.place)
  end
  if e.craft then
    local rank = E.Skill and E.Skill(e.craft[1])
    rows[#rows + 1] = { t = string.format("Made with %s %d", e.craft[1], e.craft[2]),
                        d = rank and string.format("You have %s %d.", e.craft[1], rank) or "See Professions, Find a recipe." }
    -- the recipe it takes, and its best source (click it for every way to get it)
    for _, r in ipairs(E.Made and E.Made(e.id) or {}) do
      if r.prof == e.craft[1] and r.ri and not r.st then
        local P = NS.Professions
        if P and P.Known and P.Known(r) then
          rows[#rows + 1] = { t = "Recipe: " .. (r.rn or E.ItemName(r.ri)), i = r.ri, d = "You know it.", good = true }
        else
          local ok, src = pcall(E.RecipeSources, r)
          local s = ok and src and src[1]
          local first = s and s.d and s.d:match("^[^\n]+")
          local inside = s and s.d and s.d:match("\n(Lives in [^\n]+)") -- the dungeon it drops in, when that's how
          rows[#rows + 1] = E.At({ t = "Recipe: " .. (r.rn or E.ItemName(r.ri)), i = r.ri,
                                   d = (s and (s.label .. (first and first ~= "" and ("\n" .. first) or "") .. (inside and ("\n" .. inside) or "") .. "\n") or "")
                                     .. "Click it for every way to get it." }, s and s.place)
        end
        break
      end
    end
  end
  if e.d or List(Src().rate)[e.id] or List(Src().chest)[e.id] or List(Src().inside)[e.id] or (NS.Community and NS.Community.Sources(e.id)[1]) then
    for _, r in ipairs((C.DropRows(e.id, e.d, 6))) do rows[#rows + 1] = r end
  end
  local ah = C.AuctionRow(e.id)
  if ah then rows[#rows + 1] = ah end
  if #rows == n0 then
    rows[#rows + 1] = { t = "Nobody has recorded where it comes from yet",
                        d = "The game's data has it, but neither Questie nor the guides know how to get it on Forever so far.", still = true }
  end
  return { title = e.n, icon = NS.ItemIcon(e.id), rows = rows, sub = What(mount, toy) .. (e.new and ", new in Forever" or "") }
end

local function Icon(kind)
  if kind == "toys" then return NS.ItemIcon(21540) or I .. "INV_Misc_Bag_10" end -- (Elune's Lantern)
  return I .. (kind == "mounts" and "Ability_Mount_RidingHorse" or "INV_Box_PetCarrier_01")
end

function C.Rows()
  local kind = C.Mode()[1]
  local mount, toy = kind == "mounts", kind == "toys"
  local list = List(Src()[kind])
  local show, find = C.Show()[1], (C.find or ""):lower()
  local rows, groups, got, total = {}, {}, 0, 0
  for _, e in ipairs(list) do
    if C.ForMe(e) then -- (the other side's versions are for that side's characters)
      local own = C.Owned(e, mount, toy)
      total = total + 1
      if own then got = got + 1 end
      local short
      local hit = find == "" or e.n:lower():find(find, 1, true)
      if not hit then
        short = Short(e)
        hit = (short and short:lower():find(find, 1, true)) or (e.note and e.note:lower():find(find, 1, true)) or (find == "new" and e.new)
      end
      if hit and (show == "all" or (show == "got") == own) then
        local g = Group(e)
        groups[g] = groups[g] or {}
        local side = C.Faction(e)
        table.insert(groups[g], { t = e.n, d = short or Short(e), i = e.id, ring = own and "good" or nil, dim = (side and side ~= Mine()) or nil, key = "col" .. e.id,
                                  other = (side and side ~= Mine()) and 1 or 0, page = function() return C.Page(e, mount, toy) end })
      end
    end
  end
  local mine = Mine()
  rows[1] = { t = string.format("%d of %d %s", got, total, kind), tex = Icon(kind),
              d = "Showing " .. (show == "all" and "all of them" or show == "miss" and "the ones you're missing" or "the ones you have")
                .. (mine and (" for the " .. mine) or ""), key = "colall",
              page = function() return C.About(kind) end }
  for g, name in ipairs(GROUPS) do
    local l = groups[g]
    if l then
      table.sort(l, function(a, b) if a.other ~= b.other then return a.other < b.other end return a.t < b.t end)
      rows[#rows + 1] = { h = string.format("%s (%d)", name, #l) }
      for _, r in ipairs(l) do rows[#rows + 1] = r end
    end
  end
  if #rows == 1 then rows[2] = { t = "Nothing matches", d = find ~= "" and "Clear the search box, or try part of a name, a zone or a vendor." or nil } end
  return rows
end

local TITLE = { pets = "Companion pets", mounts = "Mounts", toys = "Toys" }
function C.About(kind)
  kind = TITLE[kind] and kind or "pets"
  local mount = kind == "mounts"
  local rows = {
    { t = TITLE[kind],
      d = kind == "toys" and "Toys are just for fun: use one and it does something (a disguise, a sign, a swarm of bugs, a new look for your "
        .. "campfire). The list is every toy in Forever's own files." or mount and "From level 40 you can ride (60% faster) after learning Riding from your race's riding trainer; epic mounts (100% faster) come at 60. Paladins and "
        .. "warlocks learn a mount as a class spell." or "Companions follow you around and do nothing else: they're for fun and for collecting. They're shared by your whole account, Horde and Alliance: get one on any character and they all have it." },
    { t = "Search box above", d = "Type part of a name, a zone, a vendor or \"new\" (new in Forever). All / Missing / Got narrows the list.", still = true },
    { t = "Green ring: you have it", d = "From the game's own list when it has one, from your bags, or marked by you (Got it on its page).", still = true },
    { t = "Your side's only", d = "What only the other side can get isn't listed here, but the big search still finds it, marked Alliance only or Horde only. "
        .. "Where both sides have a version (like the Tradeskill Signposts), its page names the other one.", still = true },
  }
  local found = List(Src()[kind .. "Found"])
  if #found > 0 then
    rows[#rows + 1] = { h = "Found by players, not in the list yet" }
    for _, e in ipairs(found) do rows[#rows + 1] = { t = e[1], d = e[2], still = true } end
  end
  local list = List(Src()[kind .. "Unknown"])
  if #list > 0 then
    rows[#rows + 1] = { h = "Seen in Forever's data, source unknown" }
    for _, n in ipairs(list) do rows[#rows + 1] = { t = n, still = true } end
    rows[#rows + 1] = { t = "Nobody has found these in the game yet", d = "They're in the game's files. Some may never be released.", still = true }
  end
  return { title = TITLE[kind], icon = Icon(kind), rows = rows }
end
