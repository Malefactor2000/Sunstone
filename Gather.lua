-- Sunstone: the herbs and ore veins you've actually gathered, on the map. Classic's spawn list (NodeData.lua) doesn't have every
-- Forever herb or vein, so each one you loot from a gathering spot (Finds.lua) is kept with the spot where you stood (the
-- thousandths of its zone) and merged into the same list the map pins read. A herb or vein is told apart by its item's own class
-- (Trade Goods: Herb, Metal & Stone); anything else, or an item the client hasn't got a name for yet, is left out. Account-wide,
-- nothing sent. Spots from Classic's list are never changed; a gathered spot near one of them isn't added twice.

local _, NS = ...
local Ga = NS.Module("Gather")
NS.Gather = Ga

local floor = math.floor
local MOST = 80        -- spots kept per herb or vein in each zone
local NEAR = 8         -- thousandths of a zone (about 10 yards): the same spot
local NAMES = 300      -- herbs and veins kept

local function Data()
  local g = NS.db.gathered
  if type(g) ~= "table" then g = {}; NS.db.gathered = g end
  return g
end

-- Items a gathering spot gives on the side, never its own herb or vein: Swiftthistle (from Briarthorn and Mageroyal), Wildvine
-- (from Purple Lotus and others), Black Vitriol (Dark Iron), and the stones every vein gives.
local SIDE = { [2452] = true, [8153] = true, [9262] = true, [2835] = true, [2836] = true, [2838] = true, [7912] = true,
               [12365] = true }

-- the herb or vein an item comes from: Classic's own list first (a vein is "Copper Vein", not "Copper Ore"), then, for a herb or
-- ore Classic doesn't have, the item's class (Classic's data files ore as plain Trade Goods, so " Ore" in the name counts too).
-- Returns kind ("h"/"m") and the name it's kept under; nil for anything else.
local byItem
local function KindOf(id)
  if SIDE[id] then return nil end
  local nodes = _G.SunstoneNodes
  if type(nodes) == "table" then
    if not byItem then
      byItem = {}
      for name, n in pairs(nodes) do
        if type(n) == "table" and type(n.i) == "number" and not n.g then byItem[n.i] = name end
      end
    end
    local name = byItem[id]
    if name then return nodes[name].k, name end
  end
  if type(GetItemInfo) ~= "function" then return nil end
  local ok, name, _, _, _, _, class, sub = pcall(GetItemInfo, id)
  if not ok or type(name) ~= "string" or type(sub) ~= "string" or class ~= "Trade Goods" then return nil end
  if sub == "Herb" then return "h", name end
  if name:find(" Ore$") and (sub == "Metal & Stone" or sub == "Trade Goods") then return "m", name end
  return nil
end

-- merge what you've gathered into the map's herb and vein list (idempotent)
function Ga.Merge()
  local nodes = _G.SunstoneNodes
  if type(nodes) ~= "table" then return end
  for name, e in pairs(Data()) do
    if type(e) == "table" and type(e.z) == "table" then
      local n = nodes[name]
      if type(n) ~= "table" then
        n = { i = e.i, k = e.k, g = true } -- (a herb or vein Classic's list doesn't have)
        nodes[name] = n
      end
      for m, list in pairs(e.z) do
        local have = type(n[m]) == "string" and n[m] or ""
        local out = have
        for _, six in ipairs(list) do
          local a, b = tonumber(six:sub(1, 3)), tonumber(six:sub(4, 6))
          local near = false
          for x, y in have:gmatch("(%d%d%d)(%d%d%d)") do
            if math.abs(tonumber(x) - a) <= NEAR and math.abs(tonumber(y) - b) <= NEAR then near = true break end
          end
          if not near then out = out .. six end
        end
        n[m] = out
      end
    end
  end
end

-- one item looted from a gathering spot, where you stand now
function Ga.Seen(id)
  if type(id) ~= "number" or (IsInInstance and IsInInstance()) then return end
  local k, name = KindOf(id)
  if not k then return end
  local hbd = NS.HBD and NS.HBD()
  if not hbd then return end
  local x, y, m = hbd:GetPlayerZonePosition()
  if type(x) ~= "number" or type(y) ~= "number" or type(m) ~= "number" or x < 0 or y < 0 or x >= 1 or y >= 1 then return end
  local g = Data()
  local e = g[name]
  if type(e) ~= "table" then
    local n = 0
    for _ in pairs(g) do n = n + 1 end
    if n >= NAMES then return end
    e = { i = id, k = k, z = {} }
    g[name] = e
  end
  e.z[m] = type(e.z[m]) == "table" and e.z[m] or {}
  local list = e.z[m]
  local a, b = floor(x * 1000 + 0.5), floor(y * 1000 + 0.5)
  for _, six in ipairs(list) do
    local sa, sb = tonumber(six:sub(1, 3)), tonumber(six:sub(4, 6))
    if math.abs(sa - a) <= NEAR and math.abs(sb - b) <= NEAR then Ga.Merge() return end
  end
  if #list < MOST then list[#list + 1] = string.format("%03d%03d", a, b) end
  Ga.Merge()
end

function Ga:Init()
  Ga.Merge()
end
