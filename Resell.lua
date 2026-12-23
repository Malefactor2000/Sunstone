-- Sunstone: things a vendor sells for less than they're listed for on the Auction House, for the Gold tab. Mostly recipes only one or two
-- vendors carry, a few at a time. Vendors' prices come from their windows (Recorder.lua) or the game's own item table (VendorData.lua);
-- who sells what from Questie; Auction House prices from your own scans.
-- Those are asking prices: nobody can see what sold. So a thing with one lonely listing, or an everyday thing at a silly price, isn't
-- counted as money; it's shown apart, as a guess.
-- Information only: it never buys, sells or posts anything.

local _, NS = ...
local Rs = NS.Module("Resell")
NS.Resell = Rs

local floor, max, min = math.floor, math.max, math.min
local CUT = 0.95            -- what's left after the Auction House's share
local MIN_GAIN = 1000       -- copper: less than 10 silver isn't worth a walk
local MIN_TIMES = 1.25      -- and at least a quarter more than it cost
local SILLY = 10            -- an everyday thing listed at ten times the vendor's price is bait, not a market
local MARKET = 5            -- listings that make a market for an everyday thing (recipes: 2)
local LOOK, KEEP = 80, 30   -- how many get their vendors looked up / are kept
local STALE = 300           -- seconds before the list is worked out again
local OLD_DAYS = 3          -- an older price gets a "scan again"

local E = setmetatable({}, { __index = function(_, k) return NS.Engine[k] end })
local function Money(c) return NS.Money(floor(c + 0.5)) end
local function Days(n) return n <= 0 and "today" or n == 1 and "yesterday" or n .. " days ago" end

-- [item] = "copper, how many that buys[, how many at a time in Classic, minutes until another][r for a recipe]"
local parsed = {}
function Rs.Data(id)
  local d = parsed[id]
  if d ~= nil then return d or nil end
  local s = SunstoneVendorData and SunstoneVendorData[id]
  if type(s) ~= "string" then parsed[id] = false; return nil end
  local recipe = s:sub(-1) == "r"
  local c, n, stock, mins = s:gsub("r$", ""):match("^(%d+),(%d+),?(%d*),?(%d*)$")
  if not c then parsed[id] = false; return nil end
  d = { c = tonumber(c) / max(1, tonumber(n)), stock = tonumber(stock), back = tonumber(mins), recipe = recipe }
  parsed[id] = d
  return d
end

-- What a vendor asks for one of them: this vendor's own window first, then any vendor's, then the game's item table.
function Rs.Cost(id, npc)
  local seen = E.VendorPrice(id, npc) or E.VendorPrice(id)
  if seen then return seen, true end
  local d = Rs.Data(id)
  return d and d.c
end

-- How many that vendor had when one of your characters last looked (only things in limited supply have a number)
function Rs.Stock(id, npc)
  local vend = NS.db and NS.db.rec and NS.db.rec.vend
  local v = type(vend) == "table" and vend[npc]
  local n = v and type(v.a) == "table" and v.a[id]
  return type(n) == "number" and n or nil, v and v.t
end

-- Asking price to count on (the lower of today's and the usual one), how old it is, how many are listed, on how many days it was seen
local function Asking(id)
  local A = NS.Auction
  local p, age, n = A.Latest(id)
  if not p then return nil end
  local u = A.Usual(id)
  if u and u.usual then p = min(p, u.usual) end
  return p, age or 99, n or (u and u.avail) or 1, u and u.days or 1
end

local function Trust(age) return age <= 3 and 1 or age <= 7 and 0.8 or age <= 14 and 0.6 or 0.4 end

-- Everything that costs anything besides money at a vendor (Honor, marks...) stays out
local function Special()
  local out = {}
  for _, v in pairs(NS.db and NS.db.rec and NS.db.rec.vend or {}) do
    for id, e in pairs(type(v) == "table" and type(v.i) == "table" and v.i or {}) do if type(e) == "table" and e.x then out[id] = true end end
  end
  return out
end

local function RepOK(id) -- enough standing with whoever sells it?
  local list = E.RepItems and E.RepItems()[id]
  if not list then return true end
  for _, r in ipairs(list) do
    local st = NS.Standing(r.f.id)
    if st and st >= r.standing then return true end
  end
  return false
end

local function SellersOf(id)
  local ids, seen = {}, {}
  local function Add(v) if type(v) == "number" and not seen[v] then seen[v] = true; ids[#ids + 1] = v end end
  for _, v in pairs(type(E.Q("Item", id, "vendors")) == "table" and E.Q("Item", id, "vendors") or {}) do Add(v) end
  for _, s in ipairs(E.SeenSellers(id)) do if not s.x and not s.favor then Add(s.npc) end end
  local r = E.Data().reagents[id]
  for _, v in ipairs(r and r.v or {}) do Add(v) end
  return E.Vendors(ids, 3)
end

local function ZoneText(p) -- a zone too high for you, in words
  local T = NS.Travel
  local lv = p and T and T.ZoneLevels and T.ZoneLevels()[p.m]
  if type(lv) == "table" and type(lv[1]) == "number" and lv[1] > (UnitLevel("player") or 1) + 3 then
    return string.format("the zone is for levels %d-%d", lv[1], lv[2] or lv[1])
  end
end

function Rs.Build()
  local found, special = {}, Special()
  for id in pairs(SunstoneVendorData or {}) do
    E.Yield()
    local d = not special[id] and Rs.Data(id)
    if d then
      local p, age, n, days = Asking(id)
      if p and age <= 21 then
        local cost = Rs.Cost(id)
        local gain = p * CUT - cost
        if gain >= MIN_GAIN and p * CUT >= cost * MIN_TIMES then
          local rare = d.recipe or d.stock
          local guess = (rare and n < 2 and days < 2) or (not rare and (n < MARKET or p > cost * SILLY))
          found[#found + 1] = { id = id, cost = cost, p = p, age = age, n = n, days = days, gain = gain, guess = guess or nil, d = d, worth = gain * Trust(age) * (guess and 0.05 or 1) }
        end
      end
    end
  end
  table.sort(found, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.id < b.id end)
  local list, guess, far = {}, {}, {}
  for k = 1, min(#found, LOOK) do
    E.Yield()
    local f = found[k]
    local vs = RepOK(f.id) and SellersOf(f.id) or {}
    if vs[1] and vs[1].p then
      f.vs, f.mins, f.high = vs, vs[1].mins, ZoneText(vs[1].p)
      f.cost = Rs.Cost(f.id, vs[1].id)
      f.gain = f.p * CUT - f.cost
      f.score = f.gain * Trust(f.age) / (20 + f.mins) -- what it pays for the trip
      if f.gain >= MIN_GAIN then
        local to = f.guess and guess or f.high and far or list
        if #to < KEEP then to[#to + 1] = f end
      end
    end
  end
  local function By(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end
  table.sort(list, By); table.sort(guess, By); table.sort(far, By)
  return { t = GetTime(), level = UnitLevel("player"), at = NS.Auction and NS.Auction.updated, list = list, guess = guess, far = far }
end

function Rs.Get(done)
  local c = E.cache.resell
  local A = NS.Auction
  if not (A and A.Any and A.Any() and E.Lib()) then return c end
  local fresh = c and c.level == UnitLevel("player") and c.at == A.updated and GetTime() - c.t < STALE
  if not fresh and not E.Busy("resell") then
    E.Job("resell", Rs.Build, function(res) NS.Engine.cache.resell = res; if done then done() end end)
  end
  return c
end

---------------------------------------------------------------------------
-- Rows and pages
---------------------------------------------------------------------------
local function Listed(f)
  return string.format("%d listed, price from %s", f.n, Days(f.age))
end

local function Have(f) return f.cost <= (GetMoney and GetMoney() or 0) end

local function Row(f, key)
  local v = f.vs[1]
  local r = { t = string.format("%s: +%s each", E.ItemName(f.id), Money(f.gain)), i = f.id, key = (key or "resell") .. f.id, dim = not Have(f) or nil,
              d = string.format("%s from %s, %s. Listed for %s (%s).", Money(f.cost), v.name, E.PlaceText(v.p), Money(f.p), Listed(f))
                  .. (f.high and ("\nCareful: " .. f.high .. ".") or "") .. (Have(f) and "" or "\nMore than you're carrying."),
              page = function() return Rs.Page(f) end }
  return E.At(r, v.p)
end

function Rs.Page(f)
  local rows = { { t = E.ItemName(f.id), i = f.id, still = true, d = string.format("Buy for %s, listed for %s", Money(f.cost), Money(f.p)) },
                 { t = string.format("About %s each if it sells", Money(f.gain)), tex = "Interface\\Icons\\INV_Misc_Coin_01", still = true,
                   d = "After the Auction House's 5% cut. The deposit comes back when it sells, and is lost when it doesn't." } }
  rows[#rows + 1] = { h = "Buy it from" }
  for _, v in ipairs(f.vs) do
    local c, seen = Rs.Cost(f.id, v.id)
    local n, t = Rs.Stock(f.id, v.id)
    local high = ZoneText(v.p)
    local d = (v.p and (E.PlaceText(v.p) .. "\n") or "") .. Money(c or f.cost) .. (seen and "" or " (from the game's item table; a good standing can make it cheaper)")
    if n then d = d .. string.format("\n%s when one of your characters last looked%s.", n == 0 and "Sold out" or n .. " in stock", t and (", " .. Days(floor((time() - t) / 86400))) or "") end
    if high then d = d .. "\nCareful: " .. high .. "." end
    rows[#rows + 1] = E.At({ t = v.name, d = d, tex = "Interface\\Icons\\INV_Misc_Bag_10", key = "resellv" .. v.id }, v.p)
  end
  if f.d.stock then
    local b = f.d.back or 0
    local back = b >= 90 and string.format("about %d hours", floor(b / 60 + 0.5)) or b >= 45 and "about an hour" or string.format("%d minutes", max(1, b))
    rows[#rows + 1] = { t = f.d.stock == 1 and "One at a time" or string.format("Only %d at a time", f.d.stock), still = true, dim = true,
                        d = string.format("In Classic, another came %s after one sold. It may be gone when you get there.", back) }
  end
  rows[#rows + 1] = { h = "Sell it" }
  rows[#rows + 1] = { t = string.format("%d listed, from %s", f.n, Money(NS.Auction.Price(f.id) or f.p)), still = true,
                      d = string.format("Seen %s%s. That's what sellers ask: what really sold can't be seen, so try one before you buy a pile.", Days(f.age),
                                        f.days > 1 and string.format(", usually %s over %d days", Money(NS.Auction.Usual(f.id).usual), f.days) or "") }
  if f.guess then
    rows[#rows + 1] = { t = "This price is a guess", still = true, dim = true, d = f.n < 2 and "Only one was listed, so it's one seller's hope." or "It's an everyday thing listed for far more than a vendor charges." }
  elseif f.n >= 15 then
    rows[#rows + 1] = { t = "A lot of sellers", still = true, dim = true, d = "It may take a while to sell, and the price may drop." }
  end
  -- more from the same vendor
  local c, more = E.cache.resell, {}
  for _, l in ipairs({ c and c.list or {}, c and c.far or {} }) do
    for _, o in ipairs(l) do
      if o.id ~= f.id then
        for _, v in ipairs(o.vs) do if v.id == f.vs[1].id then more[#more + 1] = o break end end
      end
    end
  end
  if #more > 0 then
    rows[#rows + 1] = { h = "Also worth buying from " .. f.vs[1].name }
    for k = 1, min(#more, 6) do rows[#rows + 1] = Row(more[k], "resellm") end
  end
  return { title = E.ItemName(f.id), icon = NS.ItemIcon(f.id), rows = rows, sub = "Buy from a vendor, sell on the Auction House" }
end

local function OldRow(c, n) -- are any of the first n on show from an old scan?
  local old = 0
  for _, l in ipairs(#c.list > 0 and { c.list } or { c.far, c.guess }) do for k = 1, min(#l, n) do old = max(old, l[k].age) end end
  if old > OLD_DAYS then
    return { t = string.format("Some of these prices are %d days old", old), dim = true, still = true, key = "resellold", d = "Press Scan beside the Auction House for today's before you spend anything." }
  end
end

function Rs.AllPage()
  local c = E.cache.resell or { list = {}, guess = {}, far = {} }
  local rows = {}
  rows[#rows + 1] = OldRow(c, KEEP)
  if #c.list > 0 then
    rows[#rows + 1] = { h = "Best for the trip first" }
    for _, f in ipairs(c.list) do rows[#rows + 1] = Row(f) end
  end
  if #c.far > 0 then
    rows[#rows + 1] = { h = "In zones above your level" }
    for _, f in ipairs(c.far) do rows[#rows + 1] = Row(f) end
  end
  if #c.guess > 0 then
    rows[#rows + 1] = { h = "Guesses: hardly anyone sells these" }
    for k = 1, min(#c.guess, 10) do rows[#rows + 1] = Row(c.guess[k]) end
  end
  if #rows == 0 then rows[1] = { t = "Nothing right now", still = true, d = "Scan the Auction House and look again." } end
  return { title = "Buy and resell", icon = "Interface\\Icons\\INV_Misc_Coin_02", rows = rows, sub = "From a vendor to the Auction House, by your own scans" }
end

-- For the Gold tab: the best few, then a way to all of them
function Rs.Rows(rows)
  local c = Rs.Get(function() if NS.Window and NS.Window.DataChanged then NS.Window.DataChanged() end end)
  if not c then return end
  local total = #c.list + #c.far + #c.guess
  if total == 0 then return end
  rows[#rows + 1] = { h = "Buy from a vendor, sell on the Auction House" }
  rows[#rows + 1] = OldRow(c, 5)
  for k = 1, min(#c.list, 5) do rows[#rows + 1] = Row(c.list[k]) end
  if total > min(#c.list, 5) then
    rows[#rows + 1] = { t = string.format("All %d finds", total), tex = "Interface\\Icons\\INV_Misc_Coin_02", key = "resellall",
                        d = (#c.far > 0 and "Also in zones above your level, and " or "Also ") .. "things hardly anyone sells.", page = Rs.AllPage }
  end
end
