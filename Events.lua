-- Sunstone: the Events tab. Holidays and the Darkmoon Faire: what's on now and what's coming, what to do there, the quests
-- and what they give. When: the game's own calendar (its holidays, with Blizzard's own words about each), and the
-- Darkmoon Faire by its monthly rule (QuestDB.lua). What to do: Classic's quest data (CMaNGOS, QuestData.lua: each
-- holiday's quests, what they ask for and give), and the quest and item pages Sunstone already has.
-- Information only: it reads the calendar and changes nothing.

local _, NS = ...
local EV = NS.Module("Events")
NS.Events = EV

local E = NS.Engine
local floor = math.floor
local TICKET = 19182 -- Darkmoon Faire Prize Ticket
local NOTE = "Interface\\Icons\\INV_Misc_Note_01"
EV.ICON_ITEM = TICKET

-- The holidays: the words the calendar's name has in it, and their quests (by quest group, or picked out of Classic's
-- "Seasonal" group by hand: Winter Veil, Hallow's End, Love is in the Air and the Harvest Festival share one there).
local HOLIDAYS = {
  { key = "dmf", n = "Darkmoon Faire", match = "Darkmoon", sort = -364 },
  { key = "veil", n = "Feast of Winter Veil", match = "Winter Veil",
    quests = { 6961, 6962, 6963, 6964, 6983, 6984, 7021, 7022, 7023, 7024, 7025, 7042, 7043, 7045, 7061, 7062, 7063, 8744, 8746, 8762,
               8763, 8767, 8768, 8769, 8788, 8799, 8803, 8827, 8828, 8860, 8861 },
    -- the days some of them start (the presents under the trees, and New Year's Eve): { month, day }
    from = { [8744] = { 12, 25 }, [8767] = { 12, 25 }, [8768] = { 12, 25 }, [8769] = { 12, 25 }, [8788] = { 12, 25 }, [8803] = { 12, 25 },
             [8827] = { 12, 25 }, [8828] = { 12, 25 }, [8860] = { 12, 31 }, [8861] = { 12, 31 } } },
  { key = "lunar", n = "Lunar Festival", match = "Lunar", sort = -366 },
  { key = "love", n = "Love is in the Air", match = "Love is in the Air",
    quests = { 8897, 8898, 8899, 8900, 8901, 8902, 8903, 8904, 8979, 8980, 8981, 8982, 8983, 8984, 8993, 9024, 9025, 9026, 9027, 9028, 9029 } },
  { key = "noble", n = "Noblegarden", match = "Noblegarden" },
  { key = "children", n = "Children's Week", match = "Children", sort = -284 },
  { key = "midsummer", n = "Midsummer Fire Festival", match = "Midsummer", sort = -369 },
  { key = "harvest", n = "Harvest Festival", match = "Harvest", quests = { 8149, 8150 } },
  { key = "hallow", n = "Hallow's End", match = "Hallow", quests = { 1657, 1658, 8311, 8312, 8322, 8353, 8354, 8355, 8356, 8357, 8358, 8359, 8360, 8373, 8409 } },
}
local BY_KEY = {}
for _, h in ipairs(HOLIDAYS) do BY_KEY[h.key] = h end
local function Match(name)
  if type(name) ~= "string" then return nil end
  for _, h in ipairs(HOLIDAYS) do if name:find(h.match, 1, true) then return h end end
end

---------------------------------------------------------------------------
-- Dates
---------------------------------------------------------------------------
local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local function DayNum(y, m, d) -- a day's number, for counting the days between two dates
  local a = floor((14 - m) / 12)
  local yy, mm = y + 4800 - a, m + 12 * a - 3
  return d + floor((153 * mm + 2) / 5) + 365 * yy + floor(yy / 4) - floor(yy / 100) + floor(yy / 400) - 32045
end
EV.DayNum = DayNum
local function DayText(n) -- "Sun Dec 13"
  local a = n + 32044
  local b = floor((4 * a + 3) / 146097)
  local c = a - floor(146097 * b / 4)
  local d = floor((4 * c + 3) / 1461)
  local e = c - floor(1461 * d / 4)
  local m = floor((5 * e + 2) / 153)
  local day = e - floor((153 * m + 2) / 5) + 1
  local month = m + 3 - 12 * floor(m / 10)
  return string.format("%s %s %d", DAYS[(n + 1) % 7 + 1], MONTHS[month], day)
end
EV.DayText = DayText
-- today, as the game's calendar has it (the server's date), else this computer's
local function Now()
  local f = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
  if f then
    local ok, c = pcall(f)
    if ok and type(c) == "table" and c.year and c.month and c.monthDay then
      local n = DayNum(c.year, c.month, c.monthDay)
      return { year = c.year, month = c.month, day = c.monthDay, wday = (n + 1) % 7 + 1 }
    end
  end
  local d = date("*t")
  return { year = d.year, month = d.month, day = d.day, wday = d.wday }
end
EV.Now = Now
local function Num(t) -- a calendar time -> its day's number
  return type(t) == "table" and t.year and t.month and (t.monthDay or t.day) and DayNum(t.year, t.month, t.monthDay or t.day) or nil
end

---------------------------------------------------------------------------
-- The game's calendar: its holidays this month and next
---------------------------------------------------------------------------
local cal, calAt, calOK
local function Calendar()
  if cal and GetTime() - calAt < 60 then return cal, calOK end
  cal, calAt, calOK = {}, GetTime(), false
  local C = C_Calendar
  if not (C and C.GetNumDayEvents and C.GetMonthInfo and C.GetDayEvent) then return cal, calOK end
  local now = Now()
  local ok, mi = pcall(C.GetMonthInfo, 0)
  if not ok or type(mi) ~= "table" then return cal, calOK end
  -- (the calendar answers for the month it shows and the ones either side: show this one, unless you have it open)
  if (mi.month ~= now.month or mi.year ~= now.year) and C.SetAbsMonth and not (CalendarFrame and CalendarFrame.IsShown and CalendarFrame:IsShown()) then
    pcall(C.SetAbsMonth, now.month, now.year)
    ok, mi = pcall(C.GetMonthInfo, 0)
    if not ok or type(mi) ~= "table" then return cal, calOK end
  end
  calOK = true
  local base = (now.year * 12 + now.month) - (mi.year * 12 + mi.month)
  local byName = {}
  for off = base, base + 1 do
    if off >= -1 and off <= 1 then
      local ok2, m = pcall(C.GetMonthInfo, off)
      for day = 1, (ok2 and type(m) == "table" and m.numDays) or 0 do
        local ok3, n = pcall(C.GetNumDayEvents, off, day)
        for i = 1, (ok3 and tonumber(n)) or 0 do
          local ok4, ev = pcall(C.GetDayEvent, off, day, i)
          if ok4 and type(ev) == "table" and ev.calendarType == "HOLIDAY" and type(ev.title) == "string" and ev.title ~= "" then
            local here = DayNum(m.year, m.month, day)
            local h = byName[ev.title]
            if not h then
              h = { name = ev.title, s = Num(ev.startTime) or here, e = Num(ev.endTime) or here, tex = ev.iconTexture }
              if C.GetHolidayInfo then
                local ok5, info = pcall(C.GetHolidayInfo, off, day, i)
                if ok5 and type(info) == "table" then
                  if type(info.description) == "string" and info.description ~= "" then h.desc = info.description end
                  h.tex = h.tex or info.texture
                end
              end
              byName[ev.title] = h
              cal[#cal + 1] = h
            else -- (seen again on a later day: the span covers it)
              if not Num(ev.startTime) and here < h.s then h.s = here end
              if not Num(ev.endTime) and here > h.e then h.e = here end
            end
          end
        end
      end
    end
  end
  return cal, calOK
end

---------------------------------------------------------------------------
-- What's on, and what's coming
---------------------------------------------------------------------------
local WHERE = { [12] = "Elwynn Forest, just outside Goldshire", [215] = "Mulgore, by the lift up to Thunder Bluff" }
local function Icon(h)
  if h and h.key == "dmf" then return NS.ItemIcon(TICKET) or NOTE end
  return nil
end
-- -> list of { key, name, def, s, e (day numbers), on, desc, tex, zone }, today's number, whether the calendar answered
function EV.List()
  local now = Now()
  local today = DayNum(now.year, now.month, now.day)
  local QD = NS.QuestDB
  local fs, fe, zone = QD.FaireDates(now)
  local faire = { key = "dmf", def = BY_KEY.dmf, name = "Darkmoon Faire", s = DayNum(fs.year, fs.month, fs.day), e = DayNum(fe.year, fe.month, fe.day), zone = zone }
  local out = { faire }
  local list, ok = Calendar()
  for _, c in ipairs(list) do
    local def = Match(c.name)
    if def and def.key == "dmf" then
      faire.desc, faire.tex = faire.desc or c.desc, faire.tex or c.tex -- (the dates and the place: its monthly rule)
    elseif c.e >= today then
      out[#out + 1] = { key = def and def.key or ("cal" .. c.name), def = def, name = c.name, s = c.s, e = c.e, desc = c.desc, tex = c.tex }
    end
  end
  for _, x in ipairs(out) do
    x.on = x.s <= today and today <= x.e
    x.tex = x.tex or Icon(x.def) or NOTE
  end
  table.sort(out, function(a, b)
    if a.on ~= b.on then return a.on end
    if a.s ~= b.s then return a.s < b.s end
    return a.name < b.name
  end)
  return out, today, ok
end

local function When(x, today)
  if x.on then
    local left = x.e - today
    return string.format("On now, until %s%s", DayText(x.e), left == 0 and " (the last day)" or left == 1 and " (1 more day)" or string.format(" (%d more days)", left))
  end
  local wait = x.s - today
  return string.format("%s to %s (%s)", DayText(x.s), DayText(x.e), wait == 1 and "tomorrow" or string.format("in %d days", wait))
end
EV.When = When

---------------------------------------------------------------------------
-- The quests: each holiday's, from Classic's quest data
---------------------------------------------------------------------------
local index
local function Index()
  if index then return index end
  index = {}
  local sorts = {}
  for _, h in ipairs(HOLIDAYS) do
    index[h.key] = {}
    for _, q in ipairs(h.quests or {}) do table.insert(index[h.key], q) end
    if h.sort then sorts[h.sort] = h.key end
  end
  local Q = NS.QuestDB.own.Quest
  for _, id in ipairs(Q.GetAllIds()) do
    local k = sorts[Q.Get(id, "zoneOrSort")]
    if k then table.insert(index[k], id) end
  end
  for _, l in pairs(index) do table.sort(l) end
  return index
end
EV.Index = Index

local function Info(q)
  local Q = NS.QuestDB.own.Quest
  local obj = Q.Get(q, "objectives")
  local need = obj and obj[3] and obj[3][1]
  local sb = Q.Get(q, "startedBy")
  return { q = q, name = Q.Get(q, "name") or E.QuestName(q), lvl = Q.Get(q, "requiredLevel") or 1, need = need and need[1], count = need and need[3] or 1,
           gives = Q.Get(q, "rewardItems") or {}, choice = Q.Get(q, "rewardChoice") or {},
           npc = sb and sb[1] and sb[1][1], obj = sb and sb[2] and sb[2][1], item = sb and sb[3] and sb[3][1] }
end
EV.Info = Info

local function NpcAt(id) return E.Nearest(E.Points("Npc", id)) end
local function Level() return UnitLevel("player") or 1 end
local function QuestPage(q) return function() return NS.QuestFind.Page(q) end end
local function Plural(n, word) return n == 1 and ("1 " .. word) or (n .. " " .. word .. "s") end

---------------------------------------------------------------------------
-- Focus on an event: the route takes only its quests (the ones in your log, and the ones you can pick up now, whole) and
-- leaves your other quests off it until you go back to all of them or the event ends. Nothing leaves your quest log.
---------------------------------------------------------------------------
local function Begun(def, q, now) -- has this quest's day come? (Winter Veil's presents: from Dec 25)
  local w = def.from and def.from[q]
  if not w or now.month ~= w[1] then return true end
  return now.day >= w[2]
end

local focusCache
-- -> { key, name, has = { [quest] = true }, more = { quests to pick up now }, inLog = how many of its quests you have } or nil
function EV.Focusing()
  local cdb = NS.cdb and NS.cdb.route
  local f = type(cdb) == "table" and cdb.event
  if type(f) ~= "table" or not BY_KEY[f.key] then return nil end
  local now = Now()
  if f.e and DayNum(now.year, now.month, now.day) > f.e then -- it's over: back to all your quests
    cdb.event, focusCache = nil, nil
    return nil
  end
  if focusCache and focusCache.f == f and GetTime() - focusCache.at < 1 then return focusCache.v end
  local def, has, log, inLog = BY_KEY[f.key], {}, {}, 0
  local list = Index()[f.key] or {}
  for _, q in ipairs(list) do has[q] = true end
  for _, q in ipairs(NS.Route and NS.Route.Quests and NS.Route.Quests() or {}) do
    log[q.id] = true
    if has[q.id] then inLog = inLog + 1 end
  end
  -- to pick up: yours to take (side, class, level, its day), nothing before it left to do, and one of each name
  -- (Great-father Winter is Here! starts in three cities: the nearest one)
  local L, taken, best = Level(), {}, {}
  for _, q in ipairs(list) do
    if log[q] or E.Done(q) then taken[E.QuestName(q) or q] = true end
  end
  for _, q in ipairs(list) do
    local name = E.QuestName(q) or q
    -- (anyTime: the game's calendar says the event is on, whatever Questie's own dates say)
    if not log[q] and not taken[name] and E.QuestOK(q, true) and not E.Past(q) and Begun(def, q, now) and L >= (Info(q).lvl or 1) then
      local chain = E.Chain(q, nil, nil, true)
      if chain and #chain == 0 then
        local p = E.QuestStart(q)
        local mins = p and E.Minutes(p) or math.huge
        if not best[name] or mins < best[name].mins then best[name] = { q = q, mins = mins } end
      end
    end
  end
  local more = {}
  for _, b in pairs(best) do more[#more + 1] = b.q end
  table.sort(more)
  local v = { key = f.key, name = f.name or def.n, has = has, more = more, inLog = inLog }
  focusCache = { f = f, at = GetTime(), v = v }
  return v
end

function EV.Focus(x) -- x: a holiday from EV.List (route only its quests), or nil (back to all your quests)
  local cdb = NS.cdb.route
  cdb.event = (x and x.def) and { key = x.def.key, name = x.name, e = x.e } or nil
  focusCache = nil
  local R = NS.Route
  if R then
    if x then cdb.focus = nil end -- (one quest picked with Only this gives way to the event)
    R.sig = nil
    if x and not cdb.enabled then R.Enable(true) elseif cdb.enabled then R.Compute(true) end
    if R.UpdatePanel then R.UpdatePanel() end
  end
  if NS.Window and NS.Window.Refresh then NS.Window.Refresh() end
end

local function FocusRow(x) -- the switch at the top of an event's page
  if not (x.on and x.def and x.def.key ~= "dmf") then return nil end
  local f = EV.Focusing()
  if f and f.key == x.def.key then
    return { t = "The route: only this event's quests", hot = true, ring = "good", key = "evfocus",
             d = string.format("%d in your log and %d to pick up now. Your other quests stay in your log, off the route, until you press "
               .. "All quests or the event ends.", f.inLog, #f.more),
             actLabel = "All quests", act = function() EV.Focus(nil) end }
  end
  return { t = "Focus on this event", key = "evfocus", tex = x.tex or NOTE,
           d = "The route picks up, does and hands in only this event's quests you can do now, while it's on. Your other quests "
             .. "stay in your log, off the route, until you press All quests (here or on XP & Route) or the event ends.",
           actLabel = "Focus", act = function() EV.Focus(x) end }
end

---------------------------------------------------------------------------
-- The Darkmoon Faire's page
---------------------------------------------------------------------------
local TRADE = { -- who takes what for tickets, in this order
  { 14829, "Yebb Neblegear", "grey items from beasts: anyone can bring these" },
  { 14832, "Kerri Hicks", "blacksmithing" },
  { 14833, "Chronos", "leatherworking" },
  { 14841, "Rinling", "engineering" },
}
local SELLERS = { -- the faire's vendors, and what the game calls them
  { 14860, "Flik", "Sells frogs to keep as pets" },
  { 14846, "Lhara", "Darkmoon Faire Exotic Goods" },
  { 14847, "Professor Thaddeus Paleo", "Darkmoon Faire Cards & Exotic Goods" },
  { 14844, "Sylannia", "Darkmoon Faire Drink Vendor" },
  { 14845, "Stamp Thunderhorn", "Darkmoon Faire Food Vendor" },
}
local FROGS = { 11026, 11027 } -- Tree Frog Box, Wood Frog Box (Flik's)

local function FairePage(x, today)
  local rows, L, tickets = {}, Level(), E.Have(TICKET)
  local gelvas = NpcAt(14828)
  rows[#rows + 1] = E.At({ t = WHERE[x.zone] or "Where it is", d = When(x, today) .. (x.on and "" or ".\nIt comes back every month: Elwynn Forest in odd months, Mulgore in even ones.") }, gelvas)
  if x.desc then rows[#rows + 1] = { t = "The game's calendar says", d = x.desc } end
  rows[#rows + 1] = { t = string.format("Prize Tickets: you have %d", tickets), i = TICKET,
                      d = "The faire's money. Hand in the things below for them (as often as you like), then trade them for prizes at Gelvas Grimegate. Every hand-in also gives Darkmoon Faire reputation." }
  local earn, spend, decks, other, seen = {}, {}, {}, {}, {}
  for _, q in ipairs(Index().dmf) do
    local i = Info(q)
    if i.need == TICKET then spend[#spend + 1] = i
    elseif i.gives[1] and i.gives[1][1] == TICKET and i.npc then
      local key = i.npc .. ":" .. tostring(i.need) -- ("More Bat Eyes": the same hand-in again, one row)
      if not seen[key] then
        seen[key] = true
        earn[i.npc] = earn[i.npc] or {}
        table.insert(earn[i.npc], i)
      end
    elseif i.item and i.name:find("Deck", 1, true) then decks[#decks + 1] = i
    else other[#other + 1] = i end
  end
  local function ByLevel(a, b) if a.lvl ~= b.lvl then return a.lvl < b.lvl end return a.q < b.q end
  for _, t in ipairs(TRADE) do
    local list = earn[t[1]]
    if list then
      table.sort(list, ByLevel)
      local at = NpcAt(t[1])
      rows[#rows + 1] = { h = E.NpcName(t[1]) .. ": " .. t[3] }
      for _, i in ipairs(list) do
        local have, n = E.Have(i.need), i.gives[1][2]
        local bits = { Plural(n, "ticket"), "from level " .. i.lvl }
        if have > 0 then bits[#bits + 1] = "you have " .. have end
        rows[#rows + 1] = E.At({ t = string.format("%s x%d", E.ItemName(i.need), i.count), i = i.need, d = table.concat(bits, "  ·  "),
                                 ring = (have >= i.count and L >= i.lvl) and "good" or nil, dim = L < i.lvl or nil }, at)
      end
    end
  end
  if #spend > 0 then
    table.sort(spend, function(a, b) if a.count ~= b.count then return a.count < b.count end return a.q < b.q end)
    rows[#rows + 1] = { h = "Prizes: Gelvas Grimegate trades tickets for these" }
    for _, i in ipairs(spend) do
      local prize = i.gives[1] and i.gives[1][1]
      rows[#rows + 1] = E.At({ t = prize and E.ItemName(prize) or i.name, i = prize, d = Plural(i.count, "ticket") .. "  ·  from level " .. i.lvl,
                               ring = (tickets >= i.count and L >= i.lvl) and "good" or nil, dim = L < i.lvl or nil }, gelvas)
    end
  end
  rows[#rows + 1] = { h = "Also at the faire" }
  rows[#rows + 1] = E.At({ t = "Sayge: a fortune and a buff", tex = NOTE,
    d = "Talk to him and answer his questions: your answers decide which buff you get. He also hands you a written fortune; some of them start a quest that gives a Mysterious Lockbox (from level 10)." }, NpcAt(14822))
  for _, i in ipairs(other) do
    if i.npc and i.need then -- (Morja: a pet for a Dark Iron Ale Mug)
      local egg = i.gives[1] and i.gives[1][1]
      rows[#rows + 1] = E.At({ t = string.format("%s: %s for a %s", E.NpcName(i.npc), egg and E.ItemName(egg) or "a reward", E.ItemName(i.need)), i = i.need,
                               d = "Open it to see where to get one." .. (egg == 19462 and " The egg hatches into a pet a week later." or "") }, NpcAt(i.npc))
    end
  end
  for _, s in ipairs(SELLERS) do
    local at = NpcAt(s[1])
    if s[1] == 14860 then
      for _, f in ipairs(FROGS) do
        rows[#rows + 1] = E.At({ t = E.ItemName(f), i = f, d = "Sold by Flik  ·  a pet" }, at)
      end
    else
      rows[#rows + 1] = E.At({ t = s[2], tex = NOTE, d = s[3] }, at)
    end
  end
  if #decks > 0 then
    rows[#rows + 1] = { h = "Darkmoon card decks (high level)" }
    for _, i in ipairs(decks) do
      local card = i.gives[1] and i.gives[1][1]
      rows[#rows + 1] = { t = i.name, tex = NS.ItemIcon(i.item) or NOTE, d = "A whole deck turns into " .. (card and E.ItemName(card) or "a Darkmoon card"), page = QuestPage(i.q) }
    end
  end
  return { title = "Darkmoon Faire", icon = NS.ItemIcon(TICKET), rows = rows, sub = x.on and "On now" or "Coming up" }
end

---------------------------------------------------------------------------
-- Any other holiday's page
---------------------------------------------------------------------------
local function StartText(i, p)
  if i.npc then
    local zone = p and NS.Travel and NS.Travel.MapName and NS.Travel.MapName(p.m)
    return "from " .. E.NpcName(i.npc) .. (type(zone) == "string" and (" in " .. zone) or "")
  end
  if i.obj then
    local n = NS.QuestDB.own.Object.Get(i.obj, "name") or E.Q("Object", i.obj, "name")
    return type(n) == "string" and ("starts at " .. n) or nil
  end
  if i.item then return "starts from an item: " .. E.ItemName(i.item) end
end

---------------------------------------------------------------------------
-- The Feast of Winter Veil: what's inside its gifts, the presents under the trees, the cities and the vendors.
-- From Classic's data (CMaNGOS: what each gift holds, what comes in the mail, who sells what, the chances) and, for
-- what Forever added, the game's own item files (15 December 2026).
---------------------------------------------------------------------------
local function Collectible(id) -- this item's entry on the Collection tab (pets and toys), and whether it's a toy
  local src = type(_G.SunstoneCollect) == "table" and _G.SunstoneCollect or {}
  for _, kind in ipairs({ "pets", "toys" }) do
    for _, e in ipairs(type(src[kind]) == "table" and src[kind] or {}) do
      if e.id == id then return e, kind == "toys" end
    end
  end
end

local function Thing(id, d, lvl) -- an item: its tooltip, the level it wants, and its collection page when it has one
  local row = { t = E.ItemName(id), i = id, d = d, dim = (lvl and Level() < lvl) or nil }
  local C = NS.Collect
  local e, toy = Collectible(id)
  if C and e then
    local ok, own = pcall(C.Owned, e, false, toy)
    if ok and own then row.ring, row.d = "good", d .. "  ·  you have it" end
    row.page = function() return C.Page(e, false, toy) end
  end
  return row
end

local function Recipe(prof, ri, d) -- a recipe item, opening its page on the Professions tab
  local row = { t = E.ItemName(ri), i = ri, d = d }
  local all = E.Data().recipes
  for _, r in ipairs(type(all) == "table" and all[prof] or {}) do
    if r.ri == ri then
      r.prof = prof
      if NS.Professions and NS.Professions.RecipePage then row.page = function() return NS.Professions.RecipePage(r) end end
      break
    end
  end
  return row
end

local function NearestOf(ids) -- the closest of several NPCs
  local pts = {}
  for _, id in ipairs(ids) do
    for _, p in ipairs(E.Points("Npc", id)) do pts[#pts + 1] = p end
  end
  return E.Nearest(pts)
end

local GOODS = { 13420, 13429, 13432, 13433, 13435 } -- Smokywood Pastures: the recipes, snowballs and wrapping paper
local FOOD = { 13418, 13430, 13434, 13436 } -- Smokywood Pastures: the food and drink
local PETS = { 21301, 21305, 21308, 21309 } -- in the Gaily Wrapped Present, about 1 in 4 each
local SPECIAL = { -- in the Smokywood Pastures Special Gift: one of these, about 1 in 6 each
  { "Blacksmithing", 17706, 165 }, { "Alchemy", 17709, 190 }, { "Engineering", 17720, 190 },
  { "Leatherworking", 17722, 165 }, { "Tailoring", 17724, 155 }, { "Enchanting", 17725, 190 },
}

local function VeilRows(rows)
  rows[#rows + 1] = { h = "What's inside the gifts" }
  rows[#rows + 1] = Thing(17727, "From Treats for Greatfather Winter (level 10): one of 10 Mageroyal, 10 Light Leather, 10 Copper Bars or 4 Bolts of Linen Cloth.", 10)
  rows[#rows + 1] = Thing(17685, "Comes in the mail a day after Treats for Greatfather Winter: 2 Candy Canes, a Blended Bean Brew, a Holiday Cheesewheel, "
    .. "a Graccu's Homemade Meat Pie and a Graccu's Mince Meat Fruitcake.", 10)
  rows[#rows + 1] = Thing(17712, "Comes in the mail a day after You're a Mean One... (level 30, the Abominable Greench in the Alterac Mountains). "
    .. "Turns you into a snowman for a while.", 30)
  rows[#rows + 1] = Thing(17726, "From A Smokywood Pastures Thank You! (after the Greench): one of the six recipes below, about 1 in 6 each.", 30)
  for _, s in ipairs(SPECIAL) do
    local row = Recipe(s[1], s[2], s[1] .. " " .. s[3] .. "  ·  in the Special Gift, about 1 in 6")
    row.dim = Level() < 30 or nil
    rows[#rows + 1] = row
  end
  rows[#rows + 1] = Thing(21213, "5 from Metzen the Reindeer and 5 more from The Hero of the Day (level 40; that one costs 5 gold and a Deeprock Salt). "
    .. "Turns your mount into a reindeer for a while.", 40)
  rows[#rows + 1] = Thing(21216, "Comes in the mail 2 days after Metzen the Reindeer: 20 Graccu's Mince Meat Fruitcakes.", 40)

  rows[#rows + 1] = { h = "Presents under the trees (from Dec 25, one of each per character)" }
  rows[#rows + 1] = Thing(21191, "Any level: 5 Winter Veil Cookies.")
  rows[#rows + 1] = Thing(21270, "Any level: 5 Winter Veil Roasts or 5 Winter Veil Eggnogs.")
  rows[#rows + 1] = Thing(21363, "Level 10: a Wand of Holiday Cheer, which makes people around you laugh.", 10)
  rows[#rows + 1] = Thing(21310, "Level 20: one of the four pets below, about 1 in 4 each. One roll per character, but pets are shared by your whole account, Horde and Alliance: any alt's present counts for all of them.", 20)
  for _, id in ipairs(PETS) do
    rows[#rows + 1] = Thing(id, "Companion pet  ·  in the Gaily Wrapped Present, about 1 in 4" .. (id == 21301 and ". Broken so far (seen December 25, 2026): using it says \"This spell is not available to you\", for many players. Keep the box, don't delete it."
      or id == 21309 and ". Seen working in Forever." or ""), 20)
  end
  rows[#rows + 1] = Thing(21327, "Level 40: the Mechanical Greench below, and usually (about 9 in 10) 5 Preserved Holly too.", 40)
  rows[#rows + 1] = Thing(21325, "Fights at your side for a few minutes, 3 times. The item itself lasts 10 days.", 40)

  rows[#rows + 1] = { h = "In the cities" }
  rows[#rows + 1] = E.At({ t = "Winter Revelers: /kiss one", tex = NOTE,
    d = "They're in the inns. A kiss gets you 5 Mistletoe or 5 Fresh Holly. Use Mistletoe on someone for a Spirit buff; the holly (level 40) turns your mount into a reindeer." }, NpcAt(15760))
  rows[#rows + 1] = Thing(17202, "Piles of Holiday Snow around the cities: 5 Snowballs each. Hardpacked Snowdrifts give Hardpacked Snowballs.")
  rows[#rows + 1] = { t = "PX-238 Winter Wondervolt", tex = NOTE, d = "Walk through one to turn into a little holiday helper for a while. Looks only." }

  rows[#rows + 1] = { h = "Smokywood Pastures vendors (by Greatfather Winter)" }
  local goods = NearestOf(GOODS)
  rows[#rows + 1] = E.At(Recipe("Cooking", 17200, "Cooking 1  ·  sold by the Smokywood Pastures goods vendors"), goods)
  rows[#rows + 1] = E.At(Recipe("Cooking", 17201, "Cooking 35  ·  sold by the Smokywood Pastures goods vendors"), goods)
  rows[#rows + 1] = E.At({ t = "Also from the goods vendors", tex = NOTE,
    d = "Holiday Spices, Holiday Spirits, Snowballs, Fake Mistletoe, Candy Canes, and blue, green and purple wrapping paper to wrap gifts for friends." }, goods)
  rows[#rows + 1] = E.At({ t = "The food and drink vendors", tex = NOTE,
    d = "Greatfather's Winter Ale, Steamwheedle Fizzy Spirits, Blended Bean Brew, Green Garden Tea, Holiday Cheesewheel, Graccu's Homemade Meat Pie and Spicy Beefstick." }, NearestOf(FOOD))

  rows[#rows + 1] = { h = "New in Forever" }
  local unsold = "  ·  in Forever's files; who sells it isn't known yet"
  rows[#rows + 1] = Recipe("Tailoring", 34319, "Tailoring 250" .. unsold)
  rows[#rows + 1] = Recipe("Tailoring", 34261, "Tailoring 250" .. unsold)
  rows[#rows + 1] = Recipe("Leatherworking", 34262, "Leatherworking 285" .. unsold)
  rows[#rows + 1] = Thing(286210, "A present anyone can open (level 1), new in Forever's files. How you get it and what's inside aren't known yet. "
    .. "In later versions of the game a quest by this name showed up under the trees on Dec 25.")
end
BY_KEY.veil.extra = VeilRows

local function HolidayPage(x, today)
  local rows = {}
  rows[#rows + 1] = { t = x.on and "On now" or (x.s and "Coming up" or "Not on the calendar yet"), d = x.s and When(x, today) or "The game's calendar doesn't show it in the next few weeks." }
  if x.desc then rows[#rows + 1] = { t = "The game's calendar says", d = x.desc } end
  local fr = FocusRow(x)
  if fr then rows[#rows + 1] = fr end
  local quests, gets, seen = {}, {}, {}
  for _, q in ipairs(x.def and Index()[x.def.key] or {}) do
    if E.QuestOK(q, true) then
      local i = Info(q)
      quests[#quests + 1] = i
      for _, l in ipairs({ i.gives, i.choice }) do
        for _, r in ipairs(l) do
          if not seen[r[1]] then seen[r[1]] = true; gets[#gets + 1] = { id = r[1], from = i.name } end
        end
      end
    end
  end
  if x.def then
    if #quests == 0 then
      rows[#rows + 1] = { t = "No quests for this one", d = "Classic's quest data has none for your side." }
    else
      table.sort(quests, function(a, b) if a.lvl ~= b.lvl then return a.lvl < b.lvl end return a.q < b.q end)
      rows[#rows + 1] = { h = string.format("Quests (%d)", #quests) }
      for _, i in ipairs(quests) do
        local done = E.Done(i.q)
        local at = i.npc and NpcAt(i.npc)
        local bits = { "from level " .. i.lvl }
        bits[#bits + 1] = StartText(i, at)
        local g = {}
        for k = 1, math.min(2, #i.gives) do g[#g + 1] = E.ItemName(i.gives[k][1]) end
        if #i.choice > 0 then g[#g + 1] = "a choice of " .. #i.choice end
        if #g > 0 then bits[#bits + 1] = "gives " .. table.concat(g, ", ") end
        rows[#rows + 1] = E.At({ t = (E.QuestName(i.q) or i.name) .. (done and "  (done)" or ""), tex = NOTE, d = table.concat(bits, "  ·  "), dim = done or nil, page = QuestPage(i.q) }, at)
      end
    end
    if x.def.extra then -- (a holiday with its own list: what's inside the gifts, not only the gifts)
      x.def.extra(rows)
    elseif #gets > 0 then
      rows[#rows + 1] = { h = "What you can get" }
      for _, r in ipairs(gets) do rows[#rows + 1] = { t = E.ItemName(r.id), i = r.id, d = "From: " .. r.from } end
    end
  end
  return { title = x.name, icon = x.tex, rows = rows, sub = x.on and "On now" or "Holiday" }
end

function EV.Page(x, today)
  today = today or select(2, EV.List())
  if x.key == "dmf" then return FairePage(x, today) end
  return HolidayPage(x, today)
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------
local function Row(x, today)
  local d = When(x, today)
  if x.key == "dmf" and WHERE[x.zone] then d = d .. "\n" .. WHERE[x.zone] end
  return { t = x.name, tex = x.tex, key = "ev" .. x.key, d = d, ring = x.on and "good" or nil, page = function() return EV.Page(x, today) end }
end

-- for the Guide: what's on right now (the holidays Sunstone knows and the faire)
function EV.OnNow()
  local out = {}
  local list, today = EV.List()
  for _, x in ipairs(list) do
    if x.on and x.def then
      local r = Row(x, today)
      r.t = "On now: " .. x.name
      out[#out + 1] = r
    end
  end
  return out
end

function EV.Rows()
  local rows = {}
  local list, today, ok = EV.List()
  local on, soon, shown = {}, {}, {}
  for _, x in ipairs(list) do
    if x.on then on[#on + 1] = x else soon[#soon + 1] = x end
    if x.def then shown[x.def.key] = true end
  end
  rows[#rows + 1] = { h = #on > 0 and "On now" or "Nothing on right now" }
  for _, x in ipairs(on) do rows[#rows + 1] = Row(x, today) end
  if #soon > 0 then
    rows[#rows + 1] = { h = "Coming up" }
    for _, x in ipairs(soon) do rows[#rows + 1] = Row(x, today) end
  end
  local rest = {}
  for _, h in ipairs(HOLIDAYS) do if not shown[h.key] then rest[#rest + 1] = h end end
  if #rest > 0 then
    rows[#rows + 1] = { h = "Other holidays" }
    for _, h in ipairs(rest) do
      local x = { key = h.key, def = h, name = h.n, tex = NOTE }
      rows[#rows + 1] = { t = h.n, tex = NOTE, key = "ev" .. h.key, dim = true,
                          d = ok and "Not on the game's calendar in the next few weeks" or "The game's calendar isn't saying when",
                          page = function() return EV.Page(x, today) end }
    end
  end
  return rows
end

function EV:Init()
  -- (the calendar fills in after it's opened once; its holidays come with the game)
  NS.On("PLAYER_ENTERING_WORLD", function()
    if C_Calendar and C_Calendar.OpenCalendar then pcall(C_Calendar.OpenCalendar) end
  end)
  NS.On("CALENDAR_UPDATE_EVENT_LIST", function() cal = nil end)
end

NS.Command("events", "- the Events tab: holidays and the Darkmoon Faire, what to do and what they give", function()
  if NS.Window and NS.Window.Open then NS.Window.Open("events") end
end)
