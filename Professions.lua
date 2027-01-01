-- Sunstone: the Professions tab. Every profession: your skill, what to make next to raise it, where the trainers are,
-- each recipe (materials, where to learn it, what it costs) and what your other characters can already make.
-- Recipes, trainers and ranks: Data.lua. Where materials come from: Engine.lua.

local _, NS = ...
local P = NS.Module("Professions")
NS.Professions = P
local E = NS.Engine

local I = "Interface\\Icons\\"
P.LIST = { -- name, icon, what kind, a line about it
  { "Alchemy", I .. "Trade_Alchemy", "craft", "Potions and elixirs. Herbalism gathers its herbs." },
  { "Blacksmithing", I .. "Trade_BlackSmithing", "craft", "Mail and plate armor, weapons. Mining gathers its ore." },
  { "Enchanting", I .. "Trade_Engraving", "craft", "Permanent bonuses on gear. Its materials come from disenchanting green and better items." },
  { "Engineering", I .. "Trade_Engineering", "craft", "Gadgets, explosives, guns and scopes. Mining gathers its ore." },
  { "Leatherworking", I .. "INV_Misc_ArmorKit_17", "craft", "Leather and mail armor. Skinning gathers its leather." },
  { "Tailoring", I .. "Trade_Tailoring", "craft", "Cloth armor and bags. Its cloth drops from humanoids, so it needs no gathering skill." },
  { "Herbalism", I .. "Spell_Nature_NatureTouchGrow", "gather", "Herbs for Alchemy, or to sell." },
  { "Mining", I .. "Trade_Mining", "gather", "Ore and stone for Blacksmithing and Engineering, or to sell." },
  { "Skinning", I .. "INV_Misc_Pelt_Wolf_01", "gather", "Leather from beasts, for Leatherworking or to sell." },
  { "Cooking", I .. "INV_Misc_Food_15", "second", "Food that heals and gives bonuses. Anyone can learn it besides two main professions." },
  { "First Aid", I .. "Spell_Holy_SealOfSacrifice", "second", "Bandages from cloth. Anyone can learn it besides two main professions." },
  { "Fishing", I .. "Trade_Fishing", "second", "Fish for Cooking, or to sell. Anyone can learn it besides two main professions." },
}
P.MODES = { -- key, label, what the page shows
  { "over", "Overview", "Your skill, the next rank, trainers" },
  { "forever", "Forever", "Camp objects and everything new in Forever, by skill" },
  { "skill", "Skill up", "What to make next to raise it" },
  { "gear", "Gear for you", "What it makes that you could wear" },
  { "all", "All recipes", "Every recipe by skill" },
  { "plan", "Plan", "The cheapest way up" },
  { "profit", "Profit", "What sells for more than it costs" },
  { "list", "Crafting list", "What you want to make, and what's missing" },
  { "find", "Find a recipe", "" },
}
function P.Mode()
  local m = NS.cdb and NS.cdb.profMode
  for _, x in ipairs(P.MODES) do if x[1] == m then return x end end
  return P.MODES[1]
end

-- Do you know this recipe? true, or nil when the game doesn't say (a recipe you never opened counts as unknown)
function P.Known(r)
  if IsPlayerSpell then
    local ok, v = pcall(IsPlayerSpell, r.s)
    if ok and v == true then return true end
  end
  if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, r.s)
    if ok and type(info) == "table" and info.learned == true then return true end
  end
  local seen = NS.cdb and type(NS.cdb.recipesSeen) == "table" and NS.cdb.recipesSeen
  if seen and r.n then
    for _, names in pairs(seen) do if type(names) == "table" and names[r.n] then return true end end
  end
end

-- What your profession windows list is what you know: kept by name for this character whenever one is open, in case the spell check
-- above doesn't cover recipes on this client. Added to, never cleared (a filter or a folded heading only hides some for a while).
function P.SeenWindow()
  if not NS.cdb then return end
  local function Keep(prof, n, info)
    if type(prof) ~= "string" or prof == "" or prof == "UNKNOWN" or type(n) ~= "number" then return end
    NS.cdb.recipesSeen = type(NS.cdb.recipesSeen) == "table" and NS.cdb.recipesSeen or {}
    local names = type(NS.cdb.recipesSeen[prof]) == "table" and NS.cdb.recipesSeen[prof] or {}
    for i = 1, n do
      local name, kind = info(i)
      if type(name) == "string" and name ~= "" and kind ~= "header" then names[name] = true end
    end
    if next(names) then NS.cdb.recipesSeen[prof] = names end
  end
  if GetTradeSkillLine and GetNumTradeSkills and GetTradeSkillInfo then Keep(GetTradeSkillLine(), GetNumTradeSkills(), GetTradeSkillInfo) end
  if GetCraftDisplaySkillLine and GetNumCrafts and GetCraftInfo then
    Keep(GetCraftDisplaySkillLine(), GetNumCrafts(), function(i) local name, _, kind = GetCraftInfo(i) return name, kind end)
  end
end

function P:Init()
  for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE" }) do
    NS.On(ev, function() NS.Debounce("recipes seen", 0.5, function() NS.Safe("recipes seen", P.SeenWindow) end) end)
  end
end

-- what a recipe is worth for skill right now: "orange" ... "gray", or nil when you can't make it yet
function P.Color(r, skill)
  if not skill or not r.k or skill < r.k then return nil end
  if skill < (r.y or 0) then return "orange" elseif skill < (r.g or 0) then return "yellow"
  elseif skill < (r.x or 0) then return "green" end
  return "gray"
end
local CHANCE = { orange = "always raises your skill", yellow = "usually raises it", green = "sometimes raises it", gray = "no longer raises it" }
local ORDER = { orange = 1, yellow = 2, green = 3, gray = 4 }

-- What the materials cost at a vendor or the Auction House; nil when a price isn't known
function P.Cost(r)
  local total = 0
  for k = 1, #r.r, 2 do
    local id, n = r.r[k], r.r[k + 1]
    local price = E.VendorPrice(id)
    local ah = NS.Auction and NS.Auction.Price and NS.Auction.Price(id)
    if ah and (not price or ah < price) then price = ah end
    if not price then return nil end
    total = total + price * n
  end
  return total
end

local function CanMake(r) -- how many with what's in your bags
  local least
  for k = 1, #r.r, 2 do
    local n = math.floor(E.Have(r.r[k]) / math.max(1, r.r[k + 1]))
    if not least or n < least then least = n end
  end
  return least or 0
end

local function Materials(r)
  local bits = {}
  for k = 1, #r.r, 2 do bits[#bits + 1] = string.format("%dx %s", r.r[k + 1], E.ItemName(r.r[k])) end
  return table.concat(bits, ", ")
end

---------------------------------------------------------------------------
-- A recipe's page
---------------------------------------------------------------------------
-- the recipe of the same profession that makes a material (bolts, bars, leather), so it's made rather than hunted
local makers = {}
local function MakerOf(prof, id)
  if not prof then return nil end
  if not makers[prof] then
    makers[prof] = {}
    for _, r in ipairs(E.Data().recipes[prof] or prof == "Mining" and E.Data().smelting or {}) do
      r.prof = prof
      if r.i and not makers[prof][r.i] then makers[prof][r.i] = r end
    end
  end
  return makers[prof][id]
end
P.MakerOf = MakerOf

-- what a recipe is made at when an ordinary anvil, forge or cooking fire won't do (a Tanning Rack, a Loom...) -> its name, and the camp
-- object that it is, if it's one of those
local benchOf
function P.Bench(r)
  local camp = type(_G.SunstoneCamp) == "table" and _G.SunstoneCamp or nil
  if not (camp and r and r.s) or r.sm then return nil end
  if not benchOf then
    benchOf = {}
    for name, l in pairs(type(camp.stations) == "table" and camp.stations or {}) do for _, s in ipairs(l) do benchOf[s] = name end end
  end
  local name = benchOf[r.s]
  if not name then return nil end
  for _, o in ipairs(type(camp.objects) == "table" and camp.objects or {}) do if o[4] == name then return name, o end end
  return name
end
function P.BenchText(name) return (name:find("^[AEIOU]") and "an " or "a ") .. name end
-- how to get to use a camp object without its blueprint
function P.BenchBuy(o)
  local price = NS.Auction and NS.Auction.Price and NS.Auction.Price(o[3])
  return string.format("You don't need the blueprint: ready-made ones can be traded%s, and anyone with %s %d can put one down by a campfire.",
                       price and " (" .. NS.Money(price) .. " at the last Auction House scan)" or ", so look on the Auction House", o[1], o[5])
end
local function BenchRow(r)
  local name, o = P.Bench(r)
  if not name then return nil end
  if not o then return { t = "Made at " .. P.BenchText(name), d = "An ordinary one won't do for this recipe.", still = true, ring = "warn", key = "bench" } end
  local d
  if E.Have(o[3]) > 0 then d = "You have one in your bags: put it down by a campfire and craft next to it."
  else d = P.BenchBuy(o) end
  return { t = "Made at " .. P.BenchText(name) .. " by a campfire", d = d .. " One that another player has put down works too. They don't stand for long, so have all the materials with you first.",
           i = o[3], ring = "warn", key = "bench", page = NS.QuestFind and NS.QuestFind.ObjectPage and function() return NS.QuestFind.ObjectPage(o) end or nil }
end

local FORGE = { forge = "You need to stand at a forge.", black = "It needs the Black Forge. In Classic that's inside Blackrock Depths.", other = "It needs its own kind of forge, not an ordinary one." }
function P.RecipePage(r)
  local skill = E.Skill(r.prof)
  local rows = {}
  local color = P.Color(r, skill)
  local d = {}
  if skill then d[1] = string.format("You have %s %d.", r.prof, skill) end
  if color then d[#d + 1] = "It's " .. color .. " for you: " .. CHANCE[color] .. "." end
  if r.sm then
    if color then table.remove(d) end -- (what smelting gives is another matter than a craft's colors)
    d[#d + 1] = FORGE[r.sm]
  else
    d[#d + 1] = string.format("Yellow at %s, green at %s, gray at %s.", r.y or "?", r.g or "?", r.x or "?")
  end
  rows[1] = { t = string.format("%s %s%s", r.prof, r.k or "?", (r.c or 1) > 1 and string.format(", makes %d", r.c) or ""), d = table.concat(d, " ") }
  if r.cd then rows[#rows + 1] = { t = "It has a long cooldown", d = "You can only make it every so often." } end
  local spec, sid = E.Spec(r)
  if spec then rows[#rows + 1] = P.SpecRow(sid, "Needs " .. spec.n) end
  rows[#rows + 1] = BenchRow(r)
  if NS.Crafts and not r.sm then NS.Crafts.RecipeRows(rows, r) end -- (the crafting list only knows the crafting professions)
  rows[#rows + 1] = { h = P.Known(r) and "You know this recipe" or "Where to learn it" }
  local src = r.how and not P.Known(r) and { { label = r.how, still = true } } or E.RecipeSources(r)
  for k = 1, math.min(#src, P.Known(r) and 1 or 8) do
    local s = src[k]
    rows[#rows + 1] = E.At({ t = s.label, d = s.d, i = k == 1 and r.ri or nil, still = s.still }, s.place)
  end
  local said = not P.Known(r) and E.Report and E.Report(r.ri)
  if said then rows[#rows + 1] = { t = "What players say", d = said, still = true } end
  rows[#rows + 1] = { h = "Materials" }
  for k = 1, #r.r, 2 do
    local id, n = r.r[k], r.r[k + 1]
    local have = E.Have(id)
    local maker = have < n and MakerOf(r.prof, id) or nil
    if maker == r then maker = nil end
    local b = have < n and not maker and E.Best(id) or nil
    rows[#rows + 1] = maker and { t = string.format("%dx %s  (you have %d)", n, E.ItemName(id), have), i = id, page = function() return P.RecipePage(maker) end,
                                  d = string.format("You make it: %s %s. Click for its materials.", r.prof, maker.k or "?") } or E.At({ t = string.format("%dx %s  (you have %d)", n, E.ItemName(id), have), i = id,
                             d = have >= n and "In your bags." or (b and (b.label .. (b.d and b.d ~= "" and ("\n" .. (b.d:match("^[^\n]+") or "")) or ""))
                                 or "Where it comes from isn't known yet.") }, b and b.place)
  end
  local cost = P.Cost(r)
  if cost then rows[#rows + 1] = { t = "The materials cost about " .. NS.Money(cost), d = "Vendor prices, or the last Auction House scan where it's cheaper." } end
  if r.i then
    rows[#rows + 1] = { h = "The item" }
    rows[#rows + 1] = { t = E.ItemName(r.i), i = r.i, q = r.q, d = "Other ways to get it, and what it's for" }
  end
  return { title = r.n, icon = r.i and NS.ItemIcon(r.i) or nil, rows = rows, sub = r.prof .. (r.cat and (", " .. r.cat) or "") }
end

local function RecipeRow(r, d)
  local bench = P.Bench(r)
  if bench then d = (d and d ~= "" and (d .. "  ·  ") or "") .. "made at " .. P.BenchText(bench) end
  return { t = r.n, d = d, i = r.i, tex = not r.i and (I .. "Trade_Engraving") or nil, q = r.q, page = function() return P.RecipePage(r) end }
end

---------------------------------------------------------------------------
-- Specializations: Dragonscale, Elemental or Tribal; Armorsmith or Weaponsmith; Gnomish or Goblin
---------------------------------------------------------------------------
-- where you stand with one, in words, and "good" when you have it
local function SpecState(id)
  local s = E.Data().specs[id]
  if E.HasSpec(id) then return "You have it.", "good" end
  local other = E.SpecTaken(id)
  if other then return string.format("You chose %s, and its quest says that shuts out the others.", other.n) end
  if s.of and not E.HasSpec(s.of) then return string.format("You'd have to be a %s first.", E.Data().specs[s.of].n) end
  return "You don't have it."
end
function P.SpecRow(id, t, more)
  local s = E.Data().specs[id]
  local d, ring = SpecState(id)
  return { t = t or s.n, d = d .. (more and ("\n" .. more) or " Click for how you get it and everything it opens."), ring = ring, still = nil,
           tex = I .. "INV_Scroll_03", key = "spec" .. id, page = function() return P.SpecPage(id) end }
end
local function SpecRecipes(id)
  local D, out = E.Data(), {}
  for _, r in ipairs(D.recipes[D.specs[id].p] or {}) do
    if D.specOf[r.s] == id and (not r.sd or r.sd == E.Side()) then r.prof = D.specs[id].p out[#out + 1] = r end
  end
  table.sort(out, function(a, b) if (a.k or 0) ~= (b.k or 0) then return (a.k or 0) < (b.k or 0) end return (a.n or "") < (b.n or "") end)
  return out
end
-- the quest that opens it on your side: who, where, from which level, and what they ask for
local function SpecQuests(id)
  local out, seen = {}, {}
  local function Mine(q, field) -- does someone on your side give it or take it
    local l = E.Q("Quest", q, field)
    for _, n in pairs(type(l) == "table" and type(l[1]) == "table" and l[1] or {}) do if E.Friendly(n) then return true end end
  end
  for _, q in ipairs(E.Data().specs[id].q or {}) do
    if Mine(q, "startedBy") and Mine(q, "finishedBy") then
      local p, who = E.QuestStart(q)
      if who and not seen[who] then
        seen[who] = true
        local bits, count = {}, {}
        local own = NS.QuestDB.own.Quest.Get(q, "objectives")
        for _, o in pairs(type(own) == "table" and own[3] or {}) do if o[1] then count[o[1]] = tonumber(o[3]) end end
        local need = E.Q("Quest", q, "objectives")
        for _, o in pairs(type(need) == "table" and type(need[3]) == "table" and need[3] or {}) do
          local item = type(o) == "table" and o[1]
          if item then bits[#bits + 1] = string.format("%s%s (you have %d)", count[item] and (count[item] .. "x ") or "", E.ItemName(item), E.Have(item)) end
        end
        local lv = E.QuestReq(q)
        out[#out + 1] = E.At({ t = E.QuestName(q), tex = I .. "INV_Misc_Note_01", key = "specq" .. q,
                               d = string.format("From %s%s%s.%s", who, p and (", " .. E.PlaceText(p)) or "", lv and lv > 1 and (". Level " .. lv) or "",
                                                 #bits > 0 and ("\nThey want " .. table.concat(bits, ", ") .. ".") or ""),
                               page = NS.QuestFind and function() return NS.QuestFind.Page(q) end or nil }, p)
      end
    end
  end
  return out
end
function P.SpecPage(id)
  local D = E.Data()
  local s = D.specs[id]
  local skill = E.Skill(s.p)
  local rows = {}
  local d, ring = SpecState(id)
  local from = s.p == "Leatherworking" and 225 or 200
  rows[1] = { t = d, still = true, ring = ring, d = skill and string.format("Your %s is %d.", s.p, skill) or nil }
  if not E.HasSpec(id) then
    rows[#rows + 1] = { h = "How you get it" }
    if s.of then
      local t = E.SpecTrainer(id)
      rows[#rows + 1] = E.At({ t = t and t.name or s.n, d = "In Classic " .. (t and t.name or "its own trainer") .. " teaches it to a " .. D.specs[s.of].n
                               .. (t and t.p and (": " .. E.PlaceText(t.p)) or "") .. ". Nobody has told Sunstone yet whether Forever asks for more." }, t and t.p)
    else
      local q = SpecQuests(id)
      for _, r in ipairs(q) do rows[#rows + 1] = r end
      rows[#rows + 1] = { t = string.format("From %s skill %d", s.p, from), still = true,
                          d = "One choice for good: its quest says finishing it shuts out the others. The numbers are Classic's; talk to them before you gather or craft anything for it." }
    end
  end
  local list = SpecRecipes(id)
  rows[#rows + 1] = { h = string.format("What it opens (%d recipes)", #list) }
  for _, r in ipairs(list) do
    local c = P.Color(r, skill)
    rows[#rows + 1] = RecipeRow(r, string.format("Skill %s%s%s\n%s", r.k or "?", c and (", " .. c .. " for you") or "", P.Known(r) and ", you know it" or "", P.HowText(r, true)))
    rows[#rows].ring = P.Known(r) and "good" or nil
    rows[#rows].dim = skill and skill < (r.k or 0) or nil
  end
  rows[#rows + 1] = { t = "You don't need it to wear these", still = true, d = "Only to make them. Whatever doesn't bind to its maker can be bought or made for you by someone who has it." }
  for k, o in pairs(D.specs) do if o.of == id then rows[#rows + 1] = P.SpecRow(k) end end
  return { title = s.n, rows = rows, sub = s.p .. ", a specialization" }
end
-- every specialization of a profession, or nothing when it has none
function P.SpecRows(prof, rows)
  local ids = {}
  for id, s in pairs(E.Data().specs) do if s.p == prof and not s.of then ids[#ids + 1] = id end end
  if #ids == 0 then return end
  table.sort(ids, function(a, b) return E.Data().specs[a].n < E.Data().specs[b].n end)
  rows[#rows + 1] = { h = "Specializations (you can only have one)" }
  for _, id in ipairs(ids) do rows[#rows + 1] = P.SpecRow(id, nil, string.format("%d recipes need it", #SpecRecipes(id))) end
end

---------------------------------------------------------------------------
-- A profession's page, four ways
---------------------------------------------------------------------------
local RANK_NAME = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local RANK_CAP = { 75, 150, 225, 300 }
local RANK_SKILL = { 0, 50, 125, 200 }

local function NextRank(prof, max)
  local ranks = E.Data().prof[prof] and E.Data().prof[prof].ranks
  for i = 1, 4 do
    local r = ranks and ranks[i]
    local cap = r and r[2] or RANK_CAP[i]
    if cap > (max or 0) then
      return i, r and r[1] or RANK_NAME[i], cap, r and r[4] or RANK_SKILL[i], r and r[5] or nil, r and r[3] or nil
    end
  end
end

local function TrainerRows(rows, prof, mask, n)
  local list = E.Trainers(prof, mask, n)
  if #list == 0 and mask then list = E.Trainers(prof, nil, n) end
  for _, t in ipairs(list) do rows[#rows + 1] = E.At({ t = t.name, d = t.title .. ", " .. E.PlaceText(t.p) }, t.p) end
  if #list == 0 then rows[#rows + 1] = { t = "No trainer known on your side" } end
end

local function Overview(prof, info, rows)
  local rank, max = E.Skill(prof)
  if rank then
    rows[#rows + 1] = { t = string.format("%s %d / %d", prof, rank, max or 0), d = info[4] }
  else
    rows[#rows + 1] = { t = "You haven't learned " .. prof, d = info[4] }
  end
  local i, name, cap, skill, level, cost = NextRank(prof, rank and max or 0)
  if i then
    local bits = {}
    if skill and skill > 0 then bits[#bits + 1] = string.format("at skill %d%s", skill, rank and rank < skill and string.format(" (%d to go)", skill - rank) or "") end
    if level and level > 0 then bits[#bits + 1] = string.format("level %d%s", level, UnitLevel("player") < level and " (not yet)" or "") end
    if cost and cost > 0 then bits[#bits + 1] = NS.Money(cost) end
    rows[#rows + 1] = { h = rank and "Next rank" or "Start here" }
    rows[#rows + 1] = { t = string.format("%s: up to %d", name, cap), d = #bits > 0 and (table.concat(bits, ", "):gsub("^%l", string.upper)) or nil }
    TrainerRows(rows, prof, 2 ^ (i - 1), 3)
  elseif rank then
    rows[#rows + 1] = { t = "You've learned every rank" }
  end
  if P.ForeverRows then P.ForeverRows(prof, rows, true) end
  if rank then P.SpecRows(prof, rows) end
  local alts = E.AltsWith(prof)
  if #alts > 0 then
    rows[#rows + 1] = { h = "Your other characters" }
    for _, a in ipairs(alts) do rows[#rows + 1] = { t = string.format("%s: %d", a.name, a.rank), d = "As of their last logout." } end
  end
  if rank and info[3] ~= "gather" and E.Data().recipes[prof] then
    local learn = {}
    for _, r in ipairs(E.Data().recipes[prof]) do
      if not r.st and (not r.sd or r.sd == E.Side()) and (r.k or 999) <= rank and not P.Known(r) and not r.ri and E.SpecOK(r) and P.Color(r, rank) ~= "gray" then learn[#learn + 1] = r end
    end
    table.sort(learn, function(a, b) return (a.k or 0) > (b.k or 0) end)
    if #learn > 0 then
      rows[#rows + 1] = { h = "A trainer can teach you (recipes you don't know yet)" }
      for k = 1, math.min(#learn, 10) do
        local t, fee = E.Teacher(prof, learn[k].s)
        rows[#rows + 1] = RecipeRow(learn[k], string.format("Skill %s%s%s", learn[k].k or "?", fee and fee > 0 and (", " .. NS.Money(fee)) or "", t and (", " .. t.name) or ""))
      end
    end
    -- the ones no trainer teaches: patterns, plans, formulas and schematics from vendors, drops, quests and reputations
    local pats, all = {}, 0
    for _, r in ipairs(E.Data().recipes[prof]) do
      r.prof = prof
      if r.ri and not r.st and (not r.sd or r.sd == E.Side()) and not P.Known(r) then
        all = all + 1
        if (r.k or 0) <= rank then pats[#pats + 1] = r end -- every one up to your skill, however far below it
      end
    end
    table.sort(pats, function(a, b) if (a.k or 0) ~= (b.k or 0) then return (a.k or 0) > (b.k or 0) end return (a.n or "") < (b.n or "") end)
    if all > 0 then
      rows[#rows + 1] = { h = string.format("Recipes you could find, up to your skill (%d; no trainer teaches these)", #pats) }
      if #pats == 0 then rows[#rows + 1] = { t = "You have every one up to your skill", still = true } end
      for k = 1, #pats do
        local c = P.Color(pats[k], rank)
        rows[#rows + 1] = RecipeRow(pats[k], string.format("Skill %s%s\n%s", pats[k].k or "?", c and (", " .. c .. " for you") or "",
                                                          P.HowText and P.HowText(pats[k]) or ""))
      end
      rows[#rows + 1] = { t = string.format("Every one you don't have yet, above your skill too (%d)", all), d = "By where it comes from: vendors, drops, quests, reputations.",
                          page = function() return P.PatternsPage(prof) end }
    end
  end
  if rank then
    rows[#rows + 1] = { h = "Trainers near you" }
    TrainerRows(rows, prof, nil, 4)
  end
  local c = NS.Currency and NS.Currency(3402)
  local hub = E.Data().hub[E.Side()]
  if hub and rank and info[3] == "craft" then
    rows[#rows + 1] = { h = "Merchant's Favor (it buys recipes)" }
    rows[#rows + 1] = E.At({ t = c and ("You have " .. c.quantity) or "Merchant's Favor", d = table.concat(E.Data().crateSteps, "\n") },
                           hub[2] > 0 and E.Point(hub[2], hub[6] / 100, hub[7] / 100) or nil)
  end
end

local function Recipes(prof)
  local out = {}
  for _, r in ipairs(E.Data().recipes[prof] or {}) do
    r.prof = prof
    if not r.sd or r.sd == E.Side() then out[#out + 1] = r end
  end
  return out
end

local function Gathering(prof, rows)
  local rank = E.Skill(prof) or 0
  rows[#rows + 1] = { h = "What you gather, and where" }
  local n = 0
  local list = {}
  for id, e in pairs(E.Data().reagents) do
    if e.o then
      local need = NS.GATHER_SKILL[e.o:lower()]
      local isOre = need ~= nil or e.o:lower():find("vein", 1, true) or e.o:lower():find("deposit", 1, true)
      local isFish = e.o:lower():find("school", 1, true) or e.o:lower():find("wreckage", 1, true)
      local kind = isOre and "Mining" or isFish and "Fishing" or "Herbalism"
      if kind == prof then list[#list + 1] = { id = id, o = e.o, need = need and need[2] } end
    end
  end
  if prof == "Skinning" then
    for id, f in pairs(NS.MATERIAL_FAMILY) do if f[4] == "Skinning" then list[#list + 1] = { id = id, o = string.format("Beasts of about level %d-%d", f[1], f[2]), need = f[1] } end end
  end
  table.sort(list, function(a, b)
    if (a.need or 999) ~= (b.need or 999) then return (a.need or 999) < (b.need or 999) end
    return a.o < b.o
  end)
  for _, e in ipairs(list) do
    n = n + 1
    if n > 40 then break end
    local b = E.Best(e.id)
    local price = NS.Auction and NS.Auction.Price and NS.Auction.Price(e.id)
    local d = e.o .. (e.need and prof == "Mining" and string.format(" (skill %d%s)", e.need, rank < e.need and ", not yet" or "") or "")
    if b and b.place then d = d .. "\nNearest: " .. E.PlaceText(b.place) end
    if price then d = d .. "\nAuction House: " .. NS.Money(price) end
    local row = E.At({ t = E.ItemName(e.id), i = e.id, d = d }, b and b.place)
    -- every spot it grows on the map (they're always the same spots)
    local Mp = NS.MapPins
    if Mp and type(_G.SunstoneNodes) == "table" and _G.SunstoneNodes[e.o] then
      local on = Mp.On("g:" .. e.o)
      row.actLabel, row.ring = on and "Spots on" or "Spots", on and "good" or nil
      row.act = function()
        Mp.Set("g:" .. e.o, not on)
        if NS.Atlas and NS.Atlas.Shown and NS.Atlas.Shown() and NS.Atlas.Redraw then NS.Atlas.Redraw() end
        if NS.Window then NS.Window.Refresh() end
      end
      local o = e.o
      row.page = function() return Mp.NodePage(o) end
      row.d = row.d .. "\n\"Spots\" turns every place it grows on or off on your map. Click it for the best places to gather."
    end
    rows[#rows + 1] = row
  end
  if n == 0 then rows[#rows + 1] = { t = "Fish from any open water; schools on the minimap give more." } end
end

local function SkillUp(prof, info, rows)
  local rank, max = E.Skill(prof)
  if info[3] == "gather" or prof == "Fishing" then Gathering(prof, rows) return end
  local learned = rank ~= nil
  if not rank then rows[#rows + 1] = { t = "You haven't learned " .. prof, d = "The Overview page has the nearest trainer." } rank = 1 end
  local now, soon = {}, {}
  for _, r in ipairs(Recipes(prof)) do
    local c = P.Color(r, rank)
    if not E.SpecOK(r) and not P.Known(r) then -- (a specialization you don't have)
    elseif c and c ~= "gray" and not r.cd then
      local known = P.Known(r) or r.st
      now[#now + 1] = { r = r, c = c, known = known and true or false, cost = P.Cost(r), make = CanMake(r) }
    elseif not c and r.k and r.k <= rank + 15 then
      soon[#soon + 1] = r
    end
  end
  table.sort(now, function(a, b)
    if a.known ~= b.known then return a.known end
    if ORDER[a.c] ~= ORDER[b.c] then return ORDER[a.c] < ORDER[b.c] end
    if (a.make > 0) ~= (b.make > 0) then return a.make > 0 end
    if (a.cost or 1e9) ~= (b.cost or 1e9) then return (a.cost or 1e9) < (b.cost or 1e9) end
    return (a.r.k or 0) > (b.r.k or 0)
  end)
  local function Row(e)
    local d = string.format("%s: %s\n%s", e.c:gsub("^%l", string.upper), CHANCE[e.c], Materials(e.r))
    if e.make > 0 then d = d .. string.format("\nYou can make %d with what's in your bags.", e.make) end
    if e.cost then d = d .. "\nMaterials: about " .. NS.Money(e.cost) end
    return RecipeRow(e.r, d)
  end
  local known, other = {}, {}
  for _, e in ipairs(now) do local l = e.known and known or other; l[#l + 1] = e end
  if max and rank >= max then
    rows[#rows + 1] = { t = string.format("You're at your limit (%d / %d)", rank, max), d = "Learn the next rank first: the Overview page has the trainer." }
  end
  if #known > 0 then
    rows[#rows + 1] = { h = learned and string.format("Make these at skill %d (recipes you know)", rank) or "Recipes you start with" }
    for k = 1, math.min(#known, 8) do rows[#rows + 1] = Row(known[k]) end
  end
  if #other > 0 then
    rows[#rows + 1] = { h = #known > 0 and "Or learn one of these" or string.format("Recipes that raise it at skill %d", rank) }
    for k = 1, math.min(#other, 8) do rows[#rows + 1] = Row(other[k]) end
  end
  if #soon > 0 then
    table.sort(soon, function(a, b) return a.k < b.k end)
    rows[#rows + 1] = { h = "Soon" }
    for k = 1, math.min(#soon, 8) do rows[#rows + 1] = RecipeRow(soon[k], "At skill " .. soon[k].k) end
  end
  if #now + #soon == 0 then rows[#rows + 1] = { t = "Nothing left that raises it", d = "Every recipe is gray at this skill." } end
end

local function GearFor(prof, _, rows)
  local rank = E.Skill(prof)
  local byId = {}
  for _, e in ipairs(NS.Upgrades and NS.Upgrades.all or {}) do byId[e.id] = e end
  local list = {}
  for _, r in ipairs(Recipes(prof)) do
    local e = r.i and byId[r.i]
    if e then list[#list + 1] = { r = r, e = e } end
  end
  table.sort(list, function(a, b) return (a.r.k or 0) < (b.r.k or 0) end)
  rows[#rows + 1] = { h = "What it makes that would be an upgrade for you (now or within a few levels)" }
  for k = 1, math.min(#list, 24) do
    local r, e = list[k].r, list[k].e
    rows[#rows + 1] = RecipeRow(r, string.format("%s  +%.1f%s\n%s %s%s", e.slot, e.gain, (e.reqLevel or 0) > UnitLevel("player") and (", wearable at " .. e.reqLevel) or "",
                                                 prof, r.k or "?", rank and (not E.SpecOK(r) and (", needs " .. E.Spec(r).n) or rank >= (r.k or 0) and " (you can make it)" or string.format(" (you have %d)", rank)) or ""))
  end
  if #list == 0 then rows[#rows + 1] = { t = NS.Gear and NS.Gear.Status() or "Nothing it makes beats what you wear right now" } end
end

local function BandPage(prof, lo, hi)
  local rows, rank = {}, E.Skill(prof)
  for _, r in ipairs(Recipes(prof)) do
    local k = r.k or 0
    if k >= lo and k <= hi and #rows < 160 then
      local c = P.Color(r, rank)
      local src = r.st and "Known from the start" or (P.HowText and P.HowText(r)) or (r.ri and "A recipe item" or "Trainer")
      rows[#rows + 1] = RecipeRow(r, string.format("Skill %s%s%s\n%s", r.k or "?", c and (", " .. c) or "", P.Known(r) and ", you know it" or "", src))
      rows[#rows].dim = rank and rank < k or nil
    end
  end
  if #rows == 0 then rows[1] = { t = "No recipes in this range" } end
  return { title = string.format("%s %d-%d", prof, math.max(1, lo), hi), rows = rows, sub = "Click a recipe for its materials and where to learn it." }
end

local function AllRecipes(prof, info, rows)
  if not E.Data().recipes[prof] then Gathering(prof, rows) return end
  local all, rank = Recipes(prof), E.Skill(prof)
  local find = 0
  for _, r in ipairs(all) do if r.ri and not r.st and not P.Known(r) then find = find + 1 end end
  if find > 0 then
    rows[#rows + 1] = { t = string.format("Recipes no trainer teaches: %d you don't have", find), d = "Patterns, plans, formulas and schematics: from vendors, drops, quests and reputations, and where.",
                        tex = I .. "INV_Scroll_03", page = function() return P.PatternsPage(prof) end }
  end
  for lo = 0, 275, 25 do
    local hi = lo + 24
    if lo == 275 then hi = 300 end
    local n, known = 0, 0
    for _, r in ipairs(all) do if (r.k or 0) >= lo and (r.k or 0) <= hi then n = n + 1; if P.Known(r) then known = known + 1 end end end
    if n > 0 then
      rows[#rows + 1] = { t = string.format("Skill %d-%d", math.max(1, lo), hi), d = string.format("%d recipe%s%s", n, n == 1 and "" or "s", known > 0 and (", you know " .. known) or ""),
                          hot = rank and rank >= lo and rank <= hi or nil, page = function() return BandPage(prof, lo, hi) end }
    end
  end
end

---------------------------------------------------------------------------
-- What Forever added: the camp objects, and every new recipe by skill, with where its pattern comes from
---------------------------------------------------------------------------
function P.IsNew(r) return (r.s or 0) > 60000 or (r.i or 0) > 60000 end
local function NewOnes(prof)
  local out = {}
  if not E.Data().recipes[prof] then return out end
  for _, r in ipairs(Recipes(prof)) do if P.IsNew(r) and r.cat ~= "Camping" then out[#out + 1] = r end end
  table.sort(out, function(a, b) if (a.k or 0) ~= (b.k or 0) then return (a.k or 0) < (b.k or 0) end return a.n < b.n end)
  return out
end
P.NewOnes = NewOnes
-- "Pattern: sold by Xizzer, Ironforge 43.6, 29.0" / "Pattern drops from ..." / "A trainer teaches it"
local function HowText(r, plain)
  local spec = not plain and E.Spec(r)
  if spec then return "Needs " .. spec.n .. ".\n" .. P.HowText(r, true) end
  local ok, src = pcall(E.RecipeSources, r)
  local s = ok and src and src[1]
  local from = P.From(r)
  local head = r.ri and "Pattern: " or ""
  if s and s.label then
    local where = type(s.d) == "string" and s.d:match("^[^\n]+") or nil
    return head .. s.label .. (where and where ~= "" and (", " .. where) or "")
  end
  return head .. (P.FromText and P.FromText(r) or from)
end
P.HowText = HowText
local function NewRow(r, rank)
  local c = P.Color(r, rank)
  local row = RecipeRow(r, string.format("%s %s%s%s\n%s", r.prof, r.k or "?", c and (", " .. c .. " for you") or "", P.Known(r) and ", you know it" or "", HowText(r)))
  row.ring = P.Known(r) and "good" or nil
  row.dim = rank and rank < (r.k or 0) or nil
  row.key = "new" .. tostring(r.s)
  return row
end
local function NewPage(prof, title, list)
  local rows, rank = {}, E.Skill(prof)
  for k = 1, math.min(#list, 120) do rows[k] = NewRow(list[k], rank) end
  if #list > 120 then rows[#rows + 1] = { t = string.format("%d more", #list - 120), still = true, dim = true } end
  if #rows == 0 then rows[1] = { t = "None", still = true } end
  return { title = title, rows = rows, sub = "New in Forever. Click one for its materials and every way to learn it." }
end
function P.ForeverRows(prof, rows, short)
  local QF = NS.QuestFind
  local rank = E.Skill(prof)
  local camp = QF and QF.CampRows and QF.CampRows(prof) or {}
  if #camp > 0 then
    rows[#rows + 1] = { h = "For your campsite" }
    for _, r in ipairs(camp) do rows[#rows + 1] = r end
    if not short then rows[#rows + 1] = { t = "Everything for your campsite", d = "The campfire, the bedroll and every profession's objects", tex = I .. "Spell_Fire_Fire", key = "qkcamp", page = QF.CampPage } end
  end
  local list = NewOnes(prof)
  if #list == 0 then return rows end
  rows[#rows + 1] = { h = string.format("New in Forever: %d recipes", #list) }
  if short then
    rows[#rows + 1] = { t = string.format("%d recipes new in Forever", #list), d = "By skill and by kind, with where each pattern comes from", tex = I .. "INV_Scroll_03", key = "newall", page = function()
      local r = {}
      P.ForeverRows(prof, r)
      return { title = prof .. ": Forever", rows = r, sub = "Camp objects and everything new in Forever" }
    end }
    return rows
  end
  if rank then
    local near = {}
    for _, r in ipairs(list) do if not P.Known(r) and (r.k or 0) >= rank - 20 and (r.k or 0) <= rank + 30 then near[#near + 1] = r end end
    if #near > 0 then
      rows[#rows + 1] = { t = string.format("Around your skill (%d)", rank), d = string.format("%d you don't know yet", #near), hot = true, tex = I .. "INV_Scroll_03", key = "newnear", page = function() return NewPage(prof, prof .. " around " .. rank, near) end }
    end
  end
  for lo = 0, 275, 25 do
    local hi = lo == 275 and 300 or lo + 24
    local part, known = {}, 0
    for _, r in ipairs(list) do if (r.k or 0) >= lo and (r.k or 0) <= hi then part[#part + 1] = r if P.Known(r) then known = known + 1 end end end
    if #part > 0 then
      rows[#rows + 1] = { t = string.format("Skill %d-%d", math.max(1, lo), hi), d = string.format("%d new%s", #part, known > 0 and (", you know " .. known) or ""), hot = rank and rank >= lo and rank <= hi or nil, key = "newband" .. lo,
                          page = function() return NewPage(prof, string.format("%s %d-%d", prof, math.max(1, lo), hi), part) end }
    end
  end
  local kinds, order = {}, {}
  for _, r in ipairs(list) do
    local c = r.cat or "Other"
    if not kinds[c] then kinds[c] = {} order[#order + 1] = c end
    table.insert(kinds[c], r)
  end
  table.sort(order)
  rows[#rows + 1] = { h = "By kind" }
  for _, c in ipairs(order) do
    local l = kinds[c]
    rows[#rows + 1] = { t = c, d = string.format("%d, skill %s to %s", #l, l[1].k or "?", l[#l].k or "?"), i = l[1].i, key = "newkind" .. c, page = function() return NewPage(prof, prof .. ": " .. c, l) end }
  end
  return rows
end

function P.Page(info)
  local prof = info[1]
  local rows, mode = {}, P.Mode()[1]
  if mode == "skill" then SkillUp(prof, info, rows)
  elseif mode == "forever" then P.ForeverRows(prof, rows)
  elseif mode == "gear" then GearFor(prof, info, rows)
  elseif mode == "all" then AllRecipes(prof, info, rows)
  elseif mode == "plan" then NS.Crafts.PlanRows(prof, info, rows)
  elseif mode == "profit" then NS.Crafts.ProfitRows(prof, info, rows)
  else Overview(prof, info, rows) end
  local rank, max = E.Skill(prof)
  return { title = prof .. (rank and string.format("  %d / %d", rank, max or 0) or ""), icon = info[2], rows = rows, sub = P.Mode()[3] }
end

---------------------------------------------------------------------------
-- Find a recipe: by name, by what it makes or by its material, and by where it comes from
---------------------------------------------------------------------------
P.FROM = { -- key, label, test
  { "any", "anywhere" }, { "trainer", "trainers" }, { "vendor", "vendors" }, { "drop", "drops" }, { "quest", "quests" },
  { "rep", "a reputation" }, { "favor", "Merchant's Favor" }, { "none", "unknown" },
}
function P.From(r) -- the main way to get it
  if r.st or not r.ri then return "trainer" end
  if r.fav then return "favor" end
  if r.rep then return "rep" end
  if r.v and #r.v > 0 then return "vendor" end
  if r.qs and #r.qs > 0 then return "quest" end
  local C = NS.Collect
  if (r.d and #r.d > 0) or (C and #C.Drops(r.ri) > 0) then return "drop" end
  -- a vendor one of your characters saw selling it
  local seen = E.SeenSellers and E.SeenSellers(r.ri) or {}
  for _, sv in ipairs(seen) do if sv.favor then return "favor" end end
  if #seen > 0 then return "vendor" end
  return "none"
end
P.find, P.prof, P.from, P.missing = "", nil, "any", false
local function FromLabel(key) for _, f in ipairs(P.FROM) do if f[1] == key then return f[2] end end end
local FROM_WORD = { trainer = "Trainer", vendor = "Vendor", drop = "Drop", quest = "Quest", rep = "Reputation", favor = "Merchant's Favor", none = "Source unknown" }

-- Every recipe of a profession you don't know that no trainer teaches, by where it comes from (the lowest skill first)
local FROM_HEAD = { vendor = "Sold by vendors", drop = "Drops", quest = "Quest rewards", rep = "For a reputation", favor = "For Merchant's Favor",
                    none = "Nobody has recorded where these come from yet" }
function P.PatternsPage(prof)
  local by, rank = {}, E.Skill(prof)
  for _, r in ipairs(Recipes(prof)) do
    if r.ri and not r.st and not P.Known(r) then
      local k = P.From(r)
      by[k] = by[k] or {}
      table.insert(by[k], r)
    end
  end
  local rows = {}
  for _, k in ipairs({ "vendor", "drop", "quest", "rep", "favor", "none" }) do
    local list = by[k]
    if list then
      table.sort(list, function(a, b) if (a.k or 0) ~= (b.k or 0) then return (a.k or 0) < (b.k or 0) end return (a.n or "") < (b.n or "") end)
      rows[#rows + 1] = { h = string.format("%s (%d)", FROM_HEAD[k], #list) }
      for n = 1, math.min(#list, 120) do
        local r = list[n]
        local c = P.Color(r, rank)
        rows[#rows + 1] = RecipeRow(r, string.format("Skill %s%s\n%s", r.k or "?", c and (", " .. c .. " for you") or "", P.HowText and P.HowText(r) or ""))
        rows[#rows].dim = rank and rank < (r.k or 0) or nil
      end
    end
  end
  if #rows == 0 then rows[1] = { t = "You have every one Sunstone knows of" } end
  return { title = prof .. ": recipes to find", rows = rows, sub = "No trainer teaches these. Click one for its materials and where to get it." }
end
local function FromText(r)
  local k = P.From(r)
  if k == "rep" and r.rep then
    for _, f in ipairs(E.Data().factions) do if f.id == r.rep[1] then return f.n end end
  elseif k == "favor" and type(r.fav) == "number" then return string.format("%d Merchant's Favor", r.fav)
  elseif k == "drop" and NS.Collect then
    local l = NS.Collect.Drops(r.ri, r.d)
    if l[1] then return "Drop: " .. E.NpcName(l[1].npc) .. (l[1].p and ("  " .. NS.Collect.Percent(l[1].p)) or "") end
  end
  return FROM_WORD[k]
end
P.FromText = FromText
local LIMIT = 120
local function FindRows()
  local find = (P.find or ""):lower()
  local list, total = {}, 0
  for _, info in ipairs(P.LIST) do
    local prof = info[1]
    if not P.prof or P.prof == prof then
      for _, r in ipairs(E.Data().recipes[prof] and Recipes(prof) or {}) do
        local hit = find == "" or r.n:lower():find(find, 1, true) ~= nil
        if not hit and r.i then hit = E.ItemName(r.i):lower():find(find, 1, true) ~= nil end
        if not hit and find ~= "" and #find >= 4 then
          for k = 1, #r.r, 2 do if E.ItemName(r.r[k]):lower():find(find, 1, true) then hit = true break end end
        end
        if hit and (P.from == "any" or P.From(r) == P.from) and not (P.missing and P.Known(r)) then
          total = total + 1
          if #list < LIMIT then list[#list + 1] = r end
        end
      end
    end
  end
  local function Cycle(values, cur) for i, v in ipairs(values) do if v == cur then return values[i % #values + 1] end end return values[1] end
  local rows = { { t = "Profession: " .. (P.prof or "all"), tex = I .. "INV_Misc_Book_09", actLabel = "Change", key = "findprof", still = true, act = function()
      local v = { "" }
      for _, info in ipairs(P.LIST) do if E.Data().recipes[info[1]] then v[#v + 1] = info[1] end end
      local nx = Cycle(v, P.prof or "")
      P.prof = nx ~= "" and nx or nil
      NS.Window.Refresh()
    end },
    { t = "From: " .. FromLabel(P.from), tex = I .. "INV_Misc_Map_01", actLabel = "Change", key = "findfrom", still = true, act = function()
      local v = {}
      for _, f in ipairs(P.FROM) do v[#v + 1] = f[1] end
      P.from = Cycle(v, P.from)
      NS.Window.Refresh()
    end },
    { t = P.missing and "Only ones you don't know" or "Known ones too", tex = I .. "INV_Misc_Note_01", actLabel = "Change", key = "findmiss", still = true, act = function()
      P.missing = not P.missing
      NS.Window.Refresh()
    end },
    { h = string.format("%d recipe%s", total, total == 1 and "" or "s") .. (total > LIMIT and string.format(" (first %d: type to narrow it down)", LIMIT) or "") } }
  table.sort(list, function(a, b) if a.prof ~= b.prof then return a.prof < b.prof end if (a.k or 0) ~= (b.k or 0) then return (a.k or 0) < (b.k or 0) end return a.n < b.n end)
  for _, r in ipairs(list) do
    rows[#rows + 1] = { t = r.n, d = string.format("%s %s  ·  %s", r.prof, r.k or "?", FromText(r)), i = r.i, q = r.q, key = "find" .. r.s, ring = P.Known(r) and "good" or nil,
                        tex = not r.i and I .. "INV_Scroll_03" or nil, page = function() return P.RecipePage(r) end }
  end
  if total == 0 then rows[#rows + 1] = { t = "Nothing matches", d = "Try part of the recipe's name, what it makes or one of its materials.", still = true } end
  return rows
end
P.FindRows = FindRows

function P.Rows()
  if P.Mode()[1] == "find" then return FindRows() end
  if P.Mode()[1] == "list" then return NS.Crafts.ListRows() end
  local mine, other = {}, {}
  for _, info in ipairs(P.LIST) do
    local rank, max = E.Skill(info[1])
    local d
    if rank then
      local i, name, _, skill = NextRank(info[1], max or 0)
      d = (i and skill and rank >= skill and string.format("%s is ready to learn", name)) or (max and rank >= max and "At its limit") or nil
    else
      local alts = E.AltsWith(info[1])
      if alts[1] then d = string.format("%s has %d", alts[1].name, alts[1].rank) end
    end
    local row = { t = info[1] .. (rank and string.format("  %d / %d", rank, max or 0) or ""), d = d, tex = info[2], dim = not rank or nil, key = "prof" .. info[1],
                  page = function() return P.Page(info) end }
    if rank then mine[#mine + 1] = row else other[#other + 1] = row end
  end
  local rows = {}
  if #mine > 0 then rows[#rows + 1] = { h = "Yours" } end
  for _, r in ipairs(mine) do rows[#rows + 1] = r end
  rows[#rows + 1] = { h = #mine > 0 and "The others" or "Professions (you can learn two main ones)" }
  for _, r in ipairs(other) do rows[#rows + 1] = r end
  return rows
end
