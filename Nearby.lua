-- Sunstone: Nearby (the Guide's "Nearby" tab, and /sun near). The nearest of each service you're likely to want, with how long
-- it takes to walk there from where you stand: flight master, inn, bank, auction house, mailbox, repair, stable, riding, your class
-- trainer and each profession trainer you have, the general goods vendors, and who sells the ammo your weapon shoots (NS.Shops, below).
-- Map and Go on each row. Sunstone's own listed spots (TravelData) and the walk Travel already works out. Nothing is guessed.

local _, NS = ...
local Nb = {}
NS.Nearby = Nb
local I = "Interface\\Icons\\"

local function Min(s) return math.max(1, math.floor(s / 60 + 0.5)) end

-- the profession names you have (English, as the data's trainer codes are)
-- both ways the client can list them (the old skill list, and the profession book Forever also has), like Snapshot.lua
local TRADES = { alchemy = true, blacksmithing = true, cooking = true, enchanting = true, engineering = true, ["first aid"] = true,
                 fishing = true, herbalism = true, leatherworking = true, mining = true, skinning = true, tailoring = true }
local function Professions()
  local out, seen = {}, {}
  local function add(name)
    if type(name) ~= "string" then return end
    name = name:lower()
    if TRADES[name] and not seen[name] then seen[name] = true; out[#out + 1] = name end
  end
  for _, s in ipairs(NS.Snapshot and NS.Snapshot.Skills and NS.Snapshot.Skills() or {}) do add(s.name) end
  if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
    local ok, n = pcall(GetNumSkillLines)
    for i = 1, (ok and tonumber(n)) or 0 do
      local ok2, name, isHeader = pcall(GetSkillLineInfo, i)
      if ok2 and not isHeader then add(name) end
    end
  end
  if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
    local ok, a, b, c, d, e, f = pcall(GetProfessions)
    if ok then
      for _, i in ipairs({ a, b, c, d, e, f }) do
        if type(i) == "number" then
          local okn, name = pcall(GetProfessionInfo, i)
          if okn then add(name) end
        end
      end
    end
  end
  return out
end

local function Services()
  local list = {
    { "flight", "Flight master", I .. "Ability_Mount_Gryphon_01" },
    { "inn", "Inn", I .. "INV_Misc_Food_15" },
    { "bank", "Bank", I .. "INV_Misc_Coin_01" },
    { "auction", "Auction house", I .. "INV_Misc_Coin_03" },
    { "mailbox", "Mailbox", I .. "INV_Letter_15" },
    { "repair", "Repair", I .. "Trade_BlackSmithing" },
    { "stable", "Stable master", I .. "Ability_Mount_RidingHorse" },
    { "riding", "Riding trainer", I .. "Ability_Mount_RidingHorse" },
  }
  local _, token = UnitClass("player")
  if type(token) == "string" and token ~= "" then
    list[#list + 1] = { "trainer:" .. token:lower(), "Your class trainer", I .. "INV_Misc_Book_11" }
    if token == "HUNTER" then list[#list + 1] = { "trainer:pet", "Pet trainer", I .. "Ability_Hunter_BeastTraining" } end
  end
  for _, p in ipairs(Professions()) do
    local icon = NS.MapPins and NS.MapPins.ProfIcon and NS.MapPins.ProfIcon(p)
    list[#list + 1] = { "trainer:" .. p, (p:gsub("^%l", string.upper)) .. " trainer", icon or (I .. "INV_Misc_QuestionMark") }
  end
  list[#list + 1] = { "general", "General goods (food, drink, supplies)", I .. "INV_Misc_Food_16" }
  -- arrows, bullets or throwing weapons, by what you have on: the nearest who sell the best you can use
  local ok, kind, label, spots = pcall(function() if NS.Shops then return NS.Shops.Near() end end)
  if ok and kind and #spots > 0 then
    list[#list + 1] = { "shop:" .. kind .. ":" .. (UnitLevel("player") or 1), label, I .. (kind == "arrow" and "INV_Misc_Ammo_Arrow_01" or kind == "bullet" and "INV_Misc_Ammo_Bullet_01" or "INV_ThrowingKnife_02"), spots }
  end
  return list
end

function Nb.Rows()
  local T = NS.Travel
  local here = T and T.Here and T.Here()
  if not here then return { { t = "Can't see where you are right now", d = "Try again outside (no position inside dungeons)." } } end
  local rows = { { h = "The nearest of each, by walking from here" } }
  for _, s in ipairs(Services()) do
    local code, label, tex = s[1], s[2], s[3]
    local r = T.NearestWalk(code, s[4])
    if not r then
      rows[#rows + 1] = { t = label, d = "Not known yet: Sunstone has no listed spot for it for your faction.", tex = tex, key = "nb" .. code, dim = true }
    elseif r.secs then
      rows[#rows + 1] = { t = label .. ": " .. (r.n.name or "?"), d = string.format("about %d min on foot  ·  %s", Min(r.secs), T.MapName(r.n.m)) .. (r.n.what and ("  ·  " .. r.n.what) or ""),
                          tex = tex, key = "nb" .. code, m = r.n.m, x = r.n.x / 100, y = r.n.y / 100 }
    else
      rows[#rows + 1] = { t = label .. ": " .. (r.n.name or "?"), d = "No walk known from here yet (another continent, or only by boat or flight)  ·  " .. T.MapName(r.n.m) .. (r.n.what and ("  ·  " .. r.n.what) or ""),
                          tex = tex, key = "nb" .. code, m = r.n.m, x = r.n.x / 100, y = r.n.y / 100, dim = true }
    end
  end
  rows[#rows + 1] = { t = "Walking times are estimates", d = "From the map's known ground and paths, walking speed; a mount is quicker.", still = true, dim = true }
  return rows
end

NS.Command("near", "- the nearest services (flight master, inn, bank, auction house, mailbox, repair, stable, trainers, vendors) with walking time",
  function()
    if not NS.cdb then return end
    NS.cdb.guideMode = "near"
    if NS.Window and NS.Window.Open then NS.Window.Open("guide") end
  end)

---------------------------------------------------------------------------
-- Who sells it (the search box). Arrows, bullets, throwing weapons, quivers and ammo pouches by plain words ("arrows", "ammo",
-- "where can I buy bullets"): the nearest vendors of your side with the best you can use at your level, and what's next. Who sells
-- what comes from Questie's lists as they're installed, and from the vendor windows your own characters have opened. Information only.

local S = {}
NS.Shops = S
local E = NS.Engine

local function List(t) return type(t) == "table" and t or {} end

-- plain vendor wares only (no battleground or crafted ones); what each needs and who sells it is read live
S.KINDS = {
  arrow = { many = "arrows", ids = { 2512, 2515, 3030, 11285 }, per = 200 },
  bullet = { many = "bullets", ids = { 2516, 2519, 3033, 11284 }, per = 200 },
  thrown = { many = "throwing weapons", ids = { 2947, 3111, 2946, 3131, 3107, 3135, 3108, 3137, 15326, 15327 } },
  quiver = { many = "quivers", ids = { 5439, 2101, 11362, 7371 } },
  pouch = { many = "ammo pouches", ids = { 5441, 2102 } },
}
local LEVEL = { [2512] = 1, [2515] = 10, [3030] = 25, [11285] = 40, [2516] = 1, [2519] = 10, [3033] = 25, [11284] = 40 } -- (when nothing else says)
local WORDS = {
  arrow = { "arrow" }, bullet = { "bullet" }, quiver = { "quiver" }, pouch = { "pouch" }, pouches = { "pouch" }, ["ammo pouch"] = { "pouch" },
  ["ammo pouches"] = { "pouch" }, ["shot pouch"] = { "pouch" }, ["shot pouches"] = { "pouch" }, ["bullet pouch"] = { "pouch" },
  shot = { "bullet" }, shell = { "bullet" }, slug = { "bullet" }, ["gun ammo"] = { "bullet" }, ["bow ammo"] = { "arrow" }, ["crossbow ammo"] = { "arrow" }, bolt = { "arrow" },
  ammo = "ammo", ammunition = "ammo", ammos = "ammo", ["ranged ammo"] = "ammo", projectile = "ammo",
  thrown = { "thrown" }, ["throwing weapon"] = { "thrown" }, ["thrown weapon"] = { "thrown" }, ["throwing knife"] = { "thrown" }, ["throwing knives"] = { "thrown" },
  ["throwing axe"] = { "thrown" }, ["throwing dagger"] = { "thrown" }, ["throwing star"] = { "thrown" }, throwing = { "thrown" },
}

-- what your ranged weapon shoots: "arrow", "bullet" or "thrown"; nil: nothing there (or nothing to shoot)
function S.Fits()
  local link = GetInventoryItemLink and GetInventoryItemLink("player", 18)
  if type(link) ~= "string" then return nil end
  local fn = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
  local ok, _, _, _, _, _, c, sub = pcall(fn, link)
  if not ok or c ~= 2 then return nil end
  return (sub == 2 or sub == 18) and "arrow" or sub == 3 and "bullet" or sub == 16 and "thrown" or nil
end

-- the words you typed -> the kinds meant ({ "arrow" }), or nil
function S.Match(text)
  local q = (text or ""):lower():gsub("[^%a%s]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  for _, p in ipairs({ "^who sells ", "^where can i buy ", "^where do i buy ", "^where can i get ", "^where do i get ", "^where to buy ", "^buy ", "^some ", "^more " }) do q = q:gsub(p, "") end
  for _, p in ipairs({ " vendors?$", " sellers?$", " merchants?$", " shops?$", " near me$", " for sale$" }) do q = q:gsub(p, "") end
  local w = WORDS[q] or WORDS[(q:gsub("s$", ""))]
  if w == "ammo" then
    local fits = S.Fits()
    return fits and { fits } or { "arrow", "bullet" }
  end
  return w
end

local function Level(id)
  local n = E.Q("Item", id, "requiredLevel")
  if type(n) ~= "number" then n = select(5, NS.GetItemInfo(id)) end
  return type(n) == "number" and n or LEVEL[id] or 1
end

-- everyone of your side known to sell it, with a spot: { npc id = point }
local function Sellers(id)
  local out = {}
  local function Add(npc)
    if type(npc) == "number" and not out[npc] and E.Friendly(npc) then out[npc] = E.Nearest(E.Points("Npc", npc)) end
  end
  for _, npc in pairs(List(E.Q("Item", id, "vendors"))) do Add(npc) end
  for _, s in ipairs(E.SeenSellers(id)) do Add(s.npc) end
  return out
end

-- the nearest first: { { npc, name, p, yards, ids = { the best you can use that they have } } }, the level of those, the next better { id, level }
function S.Find(kind, limit)
  local K, level = S.KINDS[kind], UnitLevel("player") or 1
  if not K then return {} end
  local by, soon = {}, nil
  for _, id in ipairs(K.ids) do
    local lv = Level(id)
    if lv <= level then by[lv] = by[lv] or {} table.insert(by[lv], id)
    elseif not soon or lv < soon.level then soon = { id = id, level = lv } end
  end
  local tiers = {}
  for lv in pairs(by) do tiers[#tiers + 1] = lv end
  table.sort(tiers, function(a, b) return a > b end)
  for _, lv in ipairs(tiers) do
    local who, list = {}, {}
    for _, id in ipairs(by[lv]) do
      for npc, p in pairs(Sellers(id)) do
        if not who[npc] then
          who[npc] = { npc = npc, name = E.NpcName(npc), p = p, yards = E.Yards(nil, p) or math.huge, ids = {} }
          list[#list + 1] = who[npc]
        end
        table.insert(who[npc].ids, id)
      end
    end
    if #list > 0 then
      table.sort(list, function(a, b)
        if a.yards ~= b.yards then return a.yards < b.yards end
        return a.npc < b.npc
      end)
      while #list > (limit or 4) do table.remove(list) end
      for _, v in ipairs(list) do table.sort(v.ids) end
      return list, lv, soon
    end
  end
  return {}, nil, soon
end

local function Names(ids)
  local out = {}
  for k, id in ipairs(ids) do out[k] = E.ItemName(id) end
  return table.concat(out, ", ")
end
local function Cost(K, id, npc)
  local each = E.VendorPrice(id, npc) or E.VendorPrice(id)
  if not each or each <= 0 then return nil end
  if K.per then return NS.Money(math.floor(each * K.per + 0.5)) .. " for " .. K.per end
  return NS.Money(math.floor(each + 0.5))
end

-- the rows for the search box
function S.Rows(kinds)
  local rows, fits = {}, S.Fits()
  for _, kind in ipairs(kinds) do
    local K = S.KINDS[kind]
    local list, _, soon = S.Find(kind, 4)
    rows[#rows + 1] = { h = "Nearest vendors with " .. K.many }
    for k, v in ipairs(list) do
      local cost = #v.ids == 1 and Cost(K, v.ids[1], v.npc)
      local row = E.At({ t = v.name, d = (k == 1 and "Best for you now: " or "") .. Names(v.ids) .. "  ·  " .. E.PlaceText(v.p) .. (cost and ("\n" .. cost) or ""),
                         tex = NS.ItemIcon(v.ids[1]), key = "shop" .. kind .. v.npc }, v.p)
      row.actLabel, row.act = "Show the way", function() NS.Places.Way(v.p.m, v.p.x, v.p.y, v.name) end
      rows[#rows + 1] = row
    end
    if #list == 0 then
      rows[#rows + 1] = E.Lib() and { t = "No vendor of your side is known for these", d = "Open a vendor's window and Sunstone remembers what they sell, for all your characters.", still = true, key = "shopnone" .. kind }
        or { t = "Who sells these comes from Questie", d = "With the Questie addon on, the nearest vendors are listed here. Without it, Sunstone knows the vendors whose windows you've opened. A general goods vendor often has them.", still = true, key = "shopnone" .. kind }
    elseif list[1].yards > 1500 and list[1].yards < math.huge or list[1].yards == math.huge then -- far away: the way there too
      rows[#rows + 1] = { t = "A nearer vendor may have them too", d = "Open a vendor's window and Sunstone remembers what they sell, for all your characters.", still = true, dim = true, key = "shopfar" .. kind }
      local p = list[1].p
      for _, r in ipairs(NS.Travel.Directions({ kind = "point", m = p.m, x = p.x * 100, y = p.y * 100, name = list[1].name }) or {}) do rows[#rows + 1] = r end
    end
    if soon then rows[#rows + 1] = { t = "Next: " .. E.ItemName(soon.id), i = soon.id, d = "From level " .. soon.level .. ".", key = "shopnext" .. kind } end
    if (kind == "arrow" or kind == "bullet") and (fits == "arrow" or fits == "bullet") and fits ~= kind then
      rows[#rows + 1] = { t = "Your ranged weapon shoots " .. S.KINDS[fits].many, d = "Search \"" .. S.KINDS[fits].many .. "\" for those. Bows and crossbows take arrows, guns take bullets.", still = true, key = "shopfits" }
    end
  end
  return rows
end

-- for the Nearby page: what your own weapon shoots, the vendors as spots for Travel's walk; nil when it shoots nothing
function S.Near()
  local kind = S.Fits()
  if not kind then return nil end
  local list = S.Find(kind, 3)
  local spots = {}
  for _, v in ipairs(list) do spots[#spots + 1] = { name = v.name, m = v.p.m, x = v.p.x * 100, y = v.p.y * 100, what = Names(v.ids) } end
  return kind, (S.KINDS[kind].many:gsub("^%l", string.upper)), spots
end

-- one line for an item anywhere: "Sold by Kuruk, Thunder Bluff 45.0, 60.0, 120 yards away", and the spot; nil when no vendor of your side has it
function S.SoldBy(id)
  local best, bd, who
  for npc, p in pairs(Sellers(id)) do
    local d = E.Yards(nil, p) or math.huge
    if not best or d < bd or (d == bd and npc < who) then best, bd, who = p, d, npc end
  end
  if best then return "Sold by " .. E.NpcName(who) .. ", " .. E.PlaceText(best), best, who end
end
