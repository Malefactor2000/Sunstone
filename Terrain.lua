-- Sunstone: the real land on the smooth map (Atlas.lua). Zoomed in, the drawn map gives way to the game's own pictures of the
-- world from above: every road, bridge, tent and rooftop, and the caves and mines inside the hills. The pictures are the game's
-- (loaded by number; none are shipped); which one belongs where is in MapTiles.lua. Only what's in view is loaded.
-- Information only.

local _, NS = ...
local Te = NS.Module("Terrain")
NS.Terrain = Te

local TILE = 1600 / 3 -- yards along one picture's side
local EACH = 30       -- pictures put up in one frame at most (the nearest to the middle first)
local floor, max, min, abs, sin, cos = math.floor, math.max, math.min, math.abs, math.sin, math.cos

local data = {} -- [world] = { land = { [cell] = picture }, under = { { picture, x, y, half width, half height, texture corners..., order } } }
local function Data(inst)
  local d = data[inst]
  if d ~= nil then return d end
  local s = type(_G.SunstoneMapTiles) == "table" and _G.SunstoneMapTiles[inst]
  if not s then data[inst] = false return false end
  d = { land = {}, under = {} }
  local cell, pic = 0, 0
  for a, b in s.land:gmatch("(%-?%d+):(%-?%d+)") do
    cell, pic = cell + a, pic + b
    d.land[cell] = pic
  end
  for p, x, y, w, h, t, k in s.under:gmatch("([^,;]+),([^,;]+),([^,;]+),([^,;]+),([^,;]+),([^,;]+),([^,;]+)") do
    p, x, y, w, h, t, k = tonumber(p), tonumber(x), tonumber(y), tonumber(w), tonumber(h), tonumber(t), tonumber(k)
    -- the building stands turned, a picture on the screen doesn't: a box around the turned picture, and where in the picture each
    -- of the box's corners falls (outside the picture there's nothing)
    local sn, cs = sin(t), cos(t)
    local hx, hy = (w * abs(sn) + h * abs(cs)) / 2, (w * abs(cs) + h * abs(sn)) / 2
    local e = { p, x, y, hx, hy }
    for _, c in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do -- upper left, lower left, upper right, lower right (west is left)
      local dw, dn = c[1] * hx, c[2] * hy
      e[#e + 1] = 0.5 + (dn * cs + dw * sn) / w
      e[#e + 1] = 0.5 - (dw * cs - dn * sn) / h
    end
    e.k = k
    d.under[#d.under + 1] = e
  end
  data[inst] = d
  return d
end
Te.Data = Data

local free, up, turn = {}, {}, 0 -- textures to use again; [name] = { its textures, turn = when last in view }
local function Texture(sheet, layer, sub)
  local x = table.remove(free)
  if not x then
    x = sheet:CreateTexture(nil, "BACKGROUND")
    if x.SetSnapToPixelGrid then x:SetSnapToPixelGrid(false) x:SetTexelSnappingBias(0) end
  end
  x:SetDrawLayer(layer, sub)
  x:SetBlendMode("BLEND")
  x:SetAlpha(1)
  x:SetTexCoord(0, 1, 0, 1)
  x:ClearAllPoints()
  return x
end
local function Drop(name)
  for _, x in ipairs(up[name]) do
    x:Hide()
    x:SetTexture(nil)
    free[#free + 1] = x
  end
  up[name] = nil
end
function Te.Clear()
  for name in pairs(up) do Drop(name) end
end
function Te.Count() local n = 0 for _ in pairs(up) do n = n + 1 end return n end

local want = {}
-- v = { sheet, W, H (its size), key (which sheet), worlds = { ... }, Point = world place -> 0 to 1 on the sheet, l, t, r, b = what's in view
-- (0 to 1), bright = lighten the land by this much } -> any land here, more to come next frame
function Te.Draw(v)
  if Te.key ~= v.key then Te.Clear() Te.key = v.key end
  turn = turn + 1
  local any, n = false, 0
  local mu, mv = (v.l + v.r) / 2, (v.t + v.b) / 2
  for _, inst in ipairs(v.worlds) do
    local d = Data(inst)
    -- the sheet is flat: two places give the whole grid
    local u0, v0 = v.Point(32 * TILE, 32 * TILE, inst)
    local u1, v1 = v.Point(-32 * TILE, -32 * TILE, inst)
    if d and u0 and u1 and u1 > u0 and v1 > v0 then
      any = true
      local du, dv = (u1 - u0) / 64, (v1 - v0) / 64
      for r = max(0, floor((v.t - v0) / dv)), min(63, floor((v.b - v0) / dv)) do
        for c = max(0, floor((v.l - u0) / du)), min(63, floor((v.r - u0) / du)) do
          local pic = d.land[r * 64 + c]
          if pic then
            local name = inst * 4096 + r * 64 + c
            if up[name] then up[name].turn = turn
            else
              local u, w = u0 + c * du, v0 + r * dv
              n = n + 1
              want[n] = { name = name, pic = pic, u = u, v = w, w = du, h = dv, far = abs(u + du / 2 - mu) * 1.5 + abs(w + dv / 2 - mv) }
            end
          end
        end
      end
      local yu, yv = du / TILE, dv / TILE
      for i, e in ipairs(d.under) do
        local u, w = u0 + (32 * TILE - e[2]) * yu, v0 + (32 * TILE - e[3]) * yv
        local hu, hv = e[4] * yu, e[5] * yv
        if u + hu > v.l and u - hu < v.r and w + hv > v.t and w - hv < v.b then
          local name = -(inst * 10000 + i)
          if up[name] then up[name].turn = turn
          else
            n = n + 1
            want[n] = { name = name, pic = e[1], under = e, u = u - hu, v = w - hv, w = 2 * hu, h = 2 * hv, far = abs(u - mu) * 1.5 + abs(w - mv) }
          end
        end
      end
    end
  end
  for name, x in pairs(up) do if x.turn ~= turn then Drop(name) end end
  for k = #want, n + 1, -1 do want[k] = nil end
  if n > EACH then table.sort(want, function(a, b) return a.far < b.far end) end
  for k = 1, min(n, EACH) do
    local q = want[k]
    local e = q.under
    local set = { turn = turn }
    for pass = 1, (not e and (v.bright or 0) > 0) and 2 or 1 do
      local x = Texture(v.sheet, e and "BORDER" or "BACKGROUND", e and e.k - 8 or pass - 1)
      if e then
        x:SetTexture(q.pic, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        x:SetTexCoord(e[6], e[7], e[8], e[9], e[10], e[11], e[12], e[13])
      else
        x:SetTexture(q.pic, "CLAMP", "CLAMP", "TRILINEAR")
        if pass == 2 then x:SetBlendMode("ADD") x:SetAlpha(v.bright) end
      end
      local more = (e or pass == 2) and 1 or 1.0015 -- (a hair over its neighbour, so no line shows between two; not the lightening, which would add up there)
      x:SetPoint("TOPLEFT", v.sheet, "TOPLEFT", q.u * v.W, -q.v * v.H)
      x:SetSize(q.w * v.W * more, q.h * v.H * more)
      x:Show()
      set[pass] = x
    end
    up[q.name] = set
  end
  return any, n > EACH
end
