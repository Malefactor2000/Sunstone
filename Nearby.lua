-- Sunstone: Nearby (the Guide's "Nearby" tab, and /sun near). The nearest of each service you're likely to want, with how long
-- it takes to walk there from where you stand: flight master, inn, bank, auction house, mailbox, repair, stable, riding, your class
-- trainer and each profession trainer you have, and the general goods vendors. Map and Go on each row. Sunstone's own listed spots
-- (TravelData) and the walk Travel already works out. Nothing is guessed: a vendor's stock isn't in the data yet, so it says so.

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
  -- vendors: what each sells isn't in Sunstone's data, so these are the general goods vendors, and that's said on the row
  list[#list + 1] = { "general", "General goods (food, drink, ammo: stock not known yet)", I .. "INV_Misc_Food_16" }
  return list
end

function Nb.Rows()
  local T = NS.Travel
  local here = T and T.Here and T.Here()
  if not here then return { { t = "Can't see where you are right now", d = "Try again outside (no position inside dungeons)." } } end
  local rows = { { h = "The nearest of each, by walking from here" } }
  for _, s in ipairs(Services()) do
    local code, label, tex = s[1], s[2], s[3]
    local r = T.NearestWalk(code)
    if not r then
      rows[#rows + 1] = { t = label, d = "Not known yet: Sunstone has no listed spot for it for your faction.", tex = tex, key = "nb" .. code, dim = true }
    elseif r.secs then
      rows[#rows + 1] = { t = label .. ": " .. (r.n.name or "?"), d = string.format("about %d min on foot  ·  %s", Min(r.secs), T.MapName(r.n.m)),
                          tex = tex, key = "nb" .. code, m = r.n.m, x = r.n.x / 100, y = r.n.y / 100 }
    else
      rows[#rows + 1] = { t = label .. ": " .. (r.n.name or "?"), d = "No walk known from here yet (another continent, or only by boat or flight)  ·  " .. T.MapName(r.n.m),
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
