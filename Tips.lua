-- Sunstone: what gear is worth, on the game's own item tooltips (yours, vendors', quest rewards', auctions', links): how it
-- compares with what you wear by the stat weights of your talent goal, and which of your other characters it would help (things
-- that aren't bound only). And a word when an old rank of a spell sits on your bars while you know a better one.
-- Information only: it never moves, equips or replaces anything.

local _, NS = ...
local Ti = NS.Module("Tips")
NS.Tips = Ti
local U = NS.Upgrades
local HEX = NS.HEX

function Ti.On(key) return not (NS.db and type(NS.db.tips) == "table" and NS.db.tips[key] == false) end
function Ti.Set(key, on)
  NS.db.tips = type(NS.db.tips) == "table" and NS.db.tips or {}
  NS.db.tips[key] = on and true or false
end

---------------------------------------------------------------------------
-- Gear
---------------------------------------------------------------------------
local cache, cacheAt = {}, 0

local function Num(v)
  if v >= 100 then return string.format("%d", v + 0.5) end
  return (string.format("%.1f", v):gsub("%.0$", ""))
end

-- -> the lines for an item: { { left, right }, ... }
function Ti.GearLines(link, bound)
  local out = {}
  local c = U.Compare(link)
  if not c then return out end
  if not c.no then
    local bits = {}
    if c.level and c.level > (UnitLevel("player") or 1) then bits[#bits + 1] = "at level " .. c.level end
    if c.train then bits[#bits + 1] = "learn " .. c.train .. " first" end
    local after = #bits > 0 and (" |cff" .. HEX.dim .. "(" .. table.concat(bits, ", ") .. ")|r") or ""
    local see = "See Sunstone's Character page (/sun stats)."
    if c.pair and not c.worn and not (c.gain and c.gain > 0.05) then
      -- you hold a two-hander and it isn't better on its own: just whether it could be, with something in the other hand
      local word, two = c.pairWord or "something else", c.twoName or "your two-hander"
      if c.pairGain and c.pairGain > 0.05 then
        out[#out + 1] = "|cff" .. HEX.good .. "Could be an upgrade|r |cff" .. HEX.dim .. "with " .. word .. " beside it. " .. see .. "|r" .. after
      elseif c.pairGain then
        out[#out + 1] = "|cff" .. HEX.dim .. "Not an upgrade over " .. two .. ", even with " .. word .. " beside it.|r" .. after
      elseif c.twoHand then
        out[#out + 1] = "|cff" .. HEX.dim .. "Goes with a one-hander; you're using a two-hander. " .. see .. "|r" .. after
      else
        out[#out + 1] = "|cff" .. HEX.dim .. "Below " .. two .. " on its own; with " .. word .. " it could be an upgrade. " .. see .. "|r" .. after
      end
    elseif c.twoHand then
      out[#out + 1] = "|cff" .. HEX.dim .. "Goes with a one-hander; you're using a two-hander.|r"
    elseif c.worn then
      if c.score > 0.05 then out[#out + 1] = "|cff" .. HEX.dim .. "You're wearing it: worth " .. Num(c.score) .. " for " .. c.spec .. ".|r" end
    elseif c.score > 0.05 or c.old > 0.05 then
      local than = c.oldName or (c.empty and "an empty slot") or "what you wear"
      if c.gain > 0.05 then out[#out + 1] = "|cff" .. HEX.good .. "Upgrade: +" .. Num(c.gain) .. "|r over " .. than .. after
      elseif c.gain < -0.05 then out[#out + 1] = "|cff" .. HEX.dim .. Num(-c.gain) .. " below " .. than .. "|r" .. after
      else out[#out + 1] = "|cff" .. HEX.dim .. "As good as " .. than .. "|r" .. after end
      if c.setGain and c.setGain > 0 then
        out[#out + 1] = "|cff" .. HEX.dim .. "Counts +" .. Num(c.setGain) .. " for the " .. (c.setName or "set") .. " bonus it reaches.|r"
      elseif c.setGain then
        out[#out + 1] = "|cff" .. HEX.dim .. "Counts -" .. Num(-c.setGain) .. " for a set bonus you'd lose.|r"
      end
    end
  end
  if not c.no and not c.worn and not c.twoHand and not (c.pair and not (c.gain and c.gain > 0.05)) and NS.CharSheet then
    local change = NS.CharSheet.ChangeText(link, 4)
    if change then out[#out + 1] = "|cff" .. HEX.dim .. "For you: " .. change .. "|r" end
  end
  if not bound and Ti.On("alts") then
    local best = {}
    local me = NS.CharKey()
    for key, s in pairs(NS.db.snapshots or {}) do
      if key ~= me and type(s) == "table" and s.realm == GetRealmName() and s.faction == UnitFactionGroup("player") then
        local g, at = U.AltGain(s, link)
        if g and g > 0.5 then best[#best + 1] = { s.name, g, at } end
      end
    end
    table.sort(best, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(3, #best) do
      local b = best[i]
      out[#out + 1] = "|cff" .. HEX.accent .. NS.Clean(b[1] or "?", 20) .. ":|r |cff" .. HEX.good .. "+" .. Num(b[2]) .. "|r"
        .. (b[3] and (" |cff" .. HEX.dim .. "(at level " .. b[3] .. ")|r") or "")
    end
  end
  return out
end

local function Bound(data, link)
  local bind = select(14, NS.GetItemInfo(link))
  if bind == 1 or bind == 4 then return true end
  for _, l in ipairs(type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
    local t = type(l) == "table" and l.leftText
    if type(t) == "string" and not (issecretvalue and issecretvalue(t)) and (t == ITEM_SOULBOUND or t == ITEM_BIND_ON_PICKUP or t == ITEM_BIND_QUEST) then return true end
  end
  return false
end

Ti.Bound = Bound

local function Add(tip, link, data)
  if not Ti.On("gear") or type(link) ~= "string" then return end
  local now = GetTime()
  if now - cacheAt > 4 then cache, cacheAt = {}, now end
  local bound = Bound(data, link)
  local key = link .. (bound and "b" or "")
  local lines = cache[key]
  if not lines then
    lines = Ti.GearLines(link, bound)
    cache[key] = lines
  end
  for i, l in ipairs(lines) do
    tip:AddLine((i == 1 and ("|cff" .. HEX.accent .. "Sunstone:|r ") or "") .. l, 0.80, 0.72, 0.58, false)
  end
end
Ti.Add = Add

local function Hook()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
      if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
      local link = type(data) == "table" and data.hyperlink
      if not link and tip.GetItem then
        local ok, _, l = pcall(tip.GetItem, tip)
        link = ok and l or nil
      end
      if type(link) == "string" and not (issecretvalue and issecretvalue(link)) then NS.Safe("gear tooltip", Add, tip, link, data) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tip)
      local _, link = tip:GetItem()
      if link then NS.Safe("gear tooltip", Add, tip, link) end
    end)
  end
end

---------------------------------------------------------------------------
-- Old ranks on your bars
---------------------------------------------------------------------------
local function KnowsId(id)
  for _, fn in ipairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false, IsSpellKnown or false }) do
    if fn then
      local ok, v = pcall(fn, id)
      if ok and v == true then return true end
    end
  end
  return false
end

-- { { slot, name, rank, best, id } }: the first slot of each spell whose rank on the bar is below the best you know
function Ti.OldRanks()
  local out = {}
  if not GetActionInfo then return out end
  local _, class = UnitClass("player")
  local byId, ranks = {}, {}
  for _, s in ipairs(NS.Engine.Data().spells[class] or {}) do
    if type(s[4]) == "number" and s[4] > 0 then
      byId[s[2]] = s
      ranks[s[3]] = ranks[s[3]] or {}
      table.insert(ranks[s[3]], s)
    end
  end
  local seen = {}
  for slot = 1, 180 do
    local ok, kind, id = pcall(GetActionInfo, slot)
    local s = ok and kind == "spell" and type(id) == "number" and byId[id]
    if s and not seen[id] then
      seen[id] = true
      local best
      for _, r in ipairs(ranks[s[3]]) do
        if r[4] > s[4] and (not best or r[4] > best[4]) and KnowsId(r[2]) then best = r end
      end
      if best then out[#out + 1] = { slot = slot, name = s[3], rank = s[4], best = best[4], id = best[2], old = id } end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- "Action Bar 2, button 5" for a slot
function Ti.SlotName(slot)
  return "bar " .. math.ceil(slot / 12) .. ", button " .. ((slot - 1) % 12 + 1)
end

-- after training: one line in chat for each spell whose old rank is still on a bar
function Ti.WarnRanks()
  if not Ti.On("ranks") then return end
  NS.cdb.rankTold = type(NS.cdb.rankTold) == "table" and NS.cdb.rankTold or {}
  local told, new = NS.cdb.rankTold, {}
  for _, r in ipairs(Ti.OldRanks()) do
    if told[r.name] ~= r.best then
      told[r.name] = r.best
      new[#new + 1] = string.format("%s: rank %d is on your bar (%s), you know rank %d", r.name, r.rank, Ti.SlotName(r.slot), r.best)
    end
  end
  for i = 1, math.min(5, #new) do NS.Print(new[i] .. (i == #new and ". Drag the new one from your spellbook (or keep the old one to save mana)." or ".")) end
  if #new > 5 then NS.Print((#new - 5) .. " more: see Class, Rotations.") end
end

---------------------------------------------------------------------------
-- Where the tooltip and the bags open. The game puts both at the bottom right of the screen, which isn't always a place you
-- can see (asked for 13 December 2026, so OneForAll can be switched off). The tooltip can follow the mouse or sit where you
-- put it; the bags open where you last dragged them. "/sun place" shows a box for each to drag instead. Nothing moves until you
-- say so: the tooltip's place is asked once (and not at all while another addon places it), the bags stay until you drag them,
-- and what another addon moves is left to it. Only windows move: nothing here acts for you.
---------------------------------------------------------------------------
do
local SIDES = { -- where the tooltip sits at the mouse: above or below the pointer, and to which side of it
  { key = "belowright", label = "Below, right", v = "below", h = "right" },
  { key = "belowleft", label = "Below, left", v = "below", h = "left" },
  { key = "aboveleft", label = "Above, left", v = "above", h = "left" },
  { key = "above", label = "Above", v = "above", h = "mid" },
  { key = "aboveright", label = "Above, right", v = "above", h = "right" },
}
-- the tooltip's corner for that, and how far off the pointer (below: clear of the arrow) -> point, x, y
local function Beside(v, h)
  local below = v == "below"
  return (below and "TOP" or "BOTTOM") .. (h == "right" and "LEFT" or h == "left" and "RIGHT" or ""),
         h == "right" and (below and 20 or 4) or h == "left" and -4 or 0, below and -22 or h == "mid" and 12 or 8
end
local TIP_MODES = { "usual", "mouse", "spot" }
local LABEL = { usual = "Usual place", mouse = "At the mouse", spot = "Where I put it" }

local function Spots()
  local d = NS.db
  if type(d.spots) ~= "table" then d.spots = {} end
  local s = d.spots
  if type(s.tip) ~= "table" then s.tip = {} end
  if type(s.bags) ~= "table" then s.bags = {} end
  -- before 2.9.7 "at the mouse" with no side picked meant above left: it stays there for whoever chose it
  if not s.v then
    if s.tip.mode == "mouse" and not s.tip.side then s.tip.side = "aboveleft" end
    s.v = 2
  end
  return s
end
Ti.Spots = Spots
local function TipMode() return Spots().tip.mode or "usual" end
Ti.TipMode = TipMode
local function Known(v) return type(v) == "number" and not (issecretvalue and issecretvalue(v)) end
local function Side()
  local k = Spots().tip.side
  for _, s in ipairs(SIDES) do if s.key == k then return s end end
  return SIDES[1]
end
Ti.SIDES = SIDES

-- the corner of a placed box a window grows away from: the one by the nearest screen edges (a box low on the right: its bottom
-- right, so the window grows up and to the left, like the game's own) -> point, x, y in the screen's (UIParent's) units
local function Corner(r)
  local W, H = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
  local v = (r.b + r.h / 2) < H / 2 and "BOTTOM" or "TOP"
  local h = (r.l + r.w / 2) < W / 2 and "LEFT" or "RIGHT"
  return v .. h, h == "LEFT" and r.l or r.l + r.w, v == "BOTTOM" and r.b or r.b + r.h
end
Ti.Corner = Corner
local function PutAt(f, r)
  local pt, x, y = Corner(r)
  local fe = f:GetEffectiveScale() or 1
  local k = (UIParent:GetEffectiveScale() or 1) / (fe > 0 and fe or 1)
  f:ClearAllPoints()
  f:SetPoint(pt, UIParent, "BOTTOMLEFT", x * k, y * k)
end

-- The tooltip: the game calls GameTooltip_SetDefaultAnchor for every tooltip it puts at its usual place (creatures, herbs and
-- veins, things you can click, action buttons); tooltips that windows or addons place themselves stay where they are.
local following
local function AtMouse(tt)
  local x, y = GetCursorPosition()
  local sc = tt:GetEffectiveScale()
  if not (x and y and sc and sc > 0) then return end
  x, y = x / sc, y / sc
  local s = Side()
  local v, h = s.v, s.h
  local w, t = tt:GetWidth(), tt:GetHeight()
  if Known(w) and Known(t) then -- no room on that side of the pointer (your action bars, the screen's edge): the other side of it
    local ui = UIParent:GetEffectiveScale() / sc
    local W, H = UIParent:GetWidth() * ui, UIParent:GetHeight() * ui
    if h == "right" and x + 20 + w > W then h = "left" elseif h == "left" and x - 4 - w < 0 then h = "right" end
    if v == "below" and y - 22 - t < 0 then v = "above" elseif v == "above" and y + 12 + t > H then v = "below" end
  end
  local pt, dx, dy = Beside(v, h)
  tt:ClearAllPoints()
  tt:SetPoint(pt, UIParent, "BOTTOMLEFT", x + dx, y + dy)
end
-- Nobody has said where the tooltip should show: asked once, when it has just come up at the game's own place. Another addon that
-- places it (OneForAll and others can) is left to it, and there's nothing to ask.
local others = {} -- what another addon was last seen placing: tip, bags
Ti.others = others
local looking, asked
function Ti.AskTip()
  if asked or not (StaticPopupDialogs and StaticPopup_Show) then return end
  asked = true -- (once a session at most, if it goes away without an answer)
  StaticPopupDialogs.SUNSTONE_TIP = StaticPopupDialogs.SUNSTONE_TIP or {
    text = "Sunstone can show tooltips right by your pointer instead of in the corner of the screen.\n\nYou can change it any time: /sun, Settings, Tooltip and bags.",
    button1 = "By my pointer", button2 = "Leave them",
    OnAccept = function() Spots().tip.mode = "mouse" end,
    OnCancel = function(_, _, why) if why == nil or why == "clicked" then Spots().tip.mode = "usual" end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopup_Show("SUNSTONE_TIP")
end
local function Undecided(tt)
  if looking then return end
  looking = true
  C_Timer.After(0, function() -- (after every addon has had its turn at placing it)
    looking = nil
    if Spots().tip.mode or not tt:IsShown() or InCombatLockdown and InCombatLockdown() then return end
    local _, rel = tt:GetPoint(1)
    if not rel then return end
    if rel == GameTooltipDefaultContainer or rel == SharedTooltipDefaultContainer then
      others.tip = nil
      NS.Safe("tooltip place", Ti.AskTip)
    else
      others.tip = true
    end
  end)
end
function Ti.OnDefaultAnchor(tt)
  following = nil
  if tt ~= GameTooltip then return end
  local t, mode = Spots().tip, TipMode()
  if not t.mode then Undecided(tt) return end
  if mode == "mouse" then
    -- in a fight it keeps out of the way, at its usual place, unless you want it at the mouse then too
    if not t.fight and InCombatLockdown and InCombatLockdown() then return end
    following = true
    AtMouse(tt)
  elseif mode == "spot" and t.l then
    PutAt(tt, t)
  end
end

-- The bags: the game lays them out (UpdateContainerFrameAnchors) each time one opens; then they go where you put them. One
-- window for all bags (the Combined Backpack) goes there whole; separate bags move as far as the backpack did, so they keep
-- their columns. Drag any of them by its title bar or an empty part (further down).
local drag -- the bag window being dragged: { f =, pts = its places before, r = where it was, main = where the first bag was }
local function LetGo(f)
  drag = nil
  f:StopMovingOrSizing()
  f:SetClampedToScreen(false)
  if f.SetUserPlaced then f:SetUserPlaced(false) end -- (the game shouldn't save a place of its own for it)
end
local function BagFrames()
  local out = {}
  local c = ContainerFrameCombinedBags
  if c and c.IsShown and c:IsShown() then out[1] = c end
  for i = 1, tonumber(NUM_CONTAINER_FRAMES) or 13 do
    local f = _G["ContainerFrame" .. i]
    if f and f.IsShown and f:IsShown() then out[#out + 1] = f end
  end
  return out
end
local function Locked(f) return InCombatLockdown and InCombatLockdown() and f.IsProtected and f:IsProtected() end
-- the bag the others hang from (the first not hung on another bag), and what it hangs on
local function MainBag(list)
  local isBag = {}
  for _, f in ipairs(list) do isBag[f] = true end
  for _, f in ipairs(list) do
    local _, rel = f:GetPoint(1)
    if rel and not isBag[rel] then return f, rel end
  end
end
-- where a window is, in the screen's (UIParent's) units
local function RectOf(f)
  local l, b, w, h = f:GetLeft(), f:GetBottom(), f:GetWidth(), f:GetHeight()
  if not (Known(l) and Known(b) and Known(w) and Known(h)) then return nil end
  local k = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return { l = l * k, b = b * k, w = w * k, h = h * k }
end
-- OneForAll moves this window itself (it marks the ones it does): Sunstone leaves it to it and only remembers the spot, so the
-- bags stay put when OneForAll goes
local function Theirs(f)
  if not (f.ofaMovable and C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("OneForAll")) then return false end
  local o = type(OneForAllDB) == "table" and OneForAllDB.qol
  return not (type(o) == "table" and o.moveWindows == false) -- (its "Move Blizzard windows" is off: it doesn't, then)
end
local function Learn(f)
  local b = Spots().bags
  if b.mode == "usual" or not f:IsShown() then return end
  local pt, _, rp = f:GetPoint(1)
  if not pt or pt == "BOTTOMRIGHT" and rp == "BOTTOMRIGHT" then return end -- (still at the game's place)
  local r = RectOf(f)
  if r then b.mode, b.l, b.b, b.w, b.h = "spot", r.l, r.b, r.w, r.h end
end
Ti.LearnBags = Learn
-- another addon puts the bags back somewhere else right after Sunstone placed them: it has them, and Sunstone stands aside until
-- the next login instead of pulling against it
function Ti.Watch(f)
  local pt, _, _, x, y = f:GetPoint(1)
  if not (pt and Known(x) and Known(y)) then return end
  C_Timer.After(0, function()
    if drag or others.held or not f:IsShown() or Spots().bags.mode ~= "spot" then return end
    local pt2, _, _, x2, y2 = f:GetPoint(1)
    if not (pt2 and Known(x2) and Known(y2)) or pt2 == pt and math.abs(x2 - x) < 2 and math.abs(y2 - y) < 2 then
      others.moved = nil
      return
    end
    others.moved = (others.moved or 0) + 1
    if others.moved < 3 then return end -- (three times over: not a one-off)
    others.held, others.bags = true, true
    for _, g in pairs(Ti.grips) do if type(g) == "table" then g:Hide() end end
  end)
end
function Ti.PlaceBags()
  if drag then LetGo(drag.f) end -- (the game laid the bags out again while you were dragging one)
  local b = Spots().bags
  local list = BagFrames()
  others.bags = list[1] and Theirs(list[1]) or others.held or nil
  if others.held then return end
  if list[1] and Theirs(list[1]) then
    local f = list[1]
    C_Timer.After(0.1, function() NS.Safe("bags", Learn, f) end)
    return
  end
  if b.mode ~= "spot" or not b.l then return end
  local main, base = MainBag(list)
  if not main or Locked(main) then return end
  local r0, b0 = main:GetRight(), main:GetBottom()
  PutAt(main, b)
  Ti.Watch(main)
  local r1, b1 = main:GetRight(), main:GetBottom()
  if not (r0 and b0 and r1 and b1) or (r1 == r0 and b1 == b0) then return end
  -- the rest of its stack (placed on the same thing) moves as far; bags hung on another bag follow it, and ones the game puts
  -- elsewhere (by the bank) stay
  local me = main:GetEffectiveScale() or 1
  for _, f in ipairs(list) do
    if f ~= main and not Locked(f) then
      local fe = f:GetEffectiveScale() or 1
      local k = me / (fe > 0 and fe or 1)
      local pts, moved = {}, false
      for n = 1, f:GetNumPoints() or 0 do
        local p = { f:GetPoint(n) }
        if p[2] == base then p[4], p[5], moved = (p[4] or 0) + (r1 - r0) * k, (p[5] or 0) + (b1 - b0) * k, true end
        pts[n] = p
      end
      if moved then
        f:ClearAllPoints()
        for _, p in ipairs(pts) do f:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
      end
    end
  end
end

-- Dragging a bag window: where you let go of it is where the bags open from then on.
function Ti.DragBag(f)
  if drag or others.held or Locked(f) or Theirs(f) then return end
  local main = MainBag(BagFrames())
  local r, m = RectOf(f), main and RectOf(main)
  if not (r and m) then return end
  local pts = {}
  for n = 1, f:GetNumPoints() or 0 do pts[n] = { f:GetPoint(n) } end
  drag = { f = f, pts = pts, r = r, main = m }
  f:SetMovable(true)
  f:SetClampedToScreen(true) -- (only while it's dragged)
  f:StartMoving()
end
function Ti.DropBag(f)
  local d = drag
  if not d or d.f ~= f then return end
  LetGo(f)
  local r = RectOf(f)
  -- back on what it hung from, then all the bags move as far as this one was dragged
  f:ClearAllPoints()
  for _, p in ipairs(d.pts) do f:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
  if not r then return end
  local s = Spots()
  local b = s.bags
  b.mode, b.l, b.b, b.w, b.h = "spot", d.main.l + r.l - d.r.l, d.main.b + r.b - d.r.b, d.main.w, d.main.h
  Ti.PlaceBags()
  if not s.told then
    s.told = true
    NS.Print("your bags open here from now on. To put them back: Settings, Tooltip and bags.")
  end
end
local grips = {}
function Ti.Grip(f)
  if not f or grips[f] or not (f.HookScript and f.RegisterForDrag) or Theirs(f) then return end
  if f.IsForbidden and f:IsForbidden() then return end
  grips[f] = true
  local function Up() NS.Safe("bags", Ti.DragBag, f) end
  local function Down() NS.Safe("bags", Ti.DropBag, f) end
  f:RegisterForDrag("LeftButton")
  f:HookScript("OnDragStart", Up)
  f:HookScript("OnDragStop", Down)
  f:HookScript("OnHide", Down)
  -- the title bar has a button of the game's over it (a click there opens the bag menu, as the bag's round picture does): a
  -- strip of ours on top, so a drag there moves the window
  local bar = f.TitleContainer
  if bar and bar.GetFrameLevel then
    local g = CreateFrame("Frame", nil, f)
    g:SetAllPoints(bar)
    g:SetFrameLevel(math.min(9999, bar:GetFrameLevel() + 1))
    g:EnableMouse(true)
    g:RegisterForDrag("LeftButton")
    g:SetScript("OnDragStart", Up)
    g:SetScript("OnDragStop", Down)
    grips[f] = g
  end
end
Ti.grips = grips
local function GripAll()
  for _, f in ipairs(BagFrames()) do Ti.Grip(f) end
end

-- "/sun place": a box for each, to drag where you want it; Done (or right-click a box) puts them away. They start in the middle
-- of the screen, where you can see them.
local boxes
local function Save(f)
  local l, b, w, h = f:GetLeft(), f:GetBottom(), f:GetWidth(), f:GetHeight()
  if not (l and b and w and h) then return end
  local s = Spots()[f.which]
  s.l, s.b, s.w, s.h = l, b, w, h
  s.mode = "spot" -- (dragged there: that's where you want it)
  if f.which == "bags" then NS.Safe("bags", Ti.PlaceBags) end
end
local function Box(which, text, w, h, dx, dy)
  local f = CreateFrame("Frame", nil, UIParent)
  f.which = which
  f:SetFrameStrata("DIALOG")
  local s = Spots()[which]
  f:SetSize(s.w or w, s.h or h)
  if s.l and s.b then f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", s.l, s.b) else f:SetPoint("CENTER", UIParent, "CENTER", dx, dy) end
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.10, 0.30, 0.55, 0.55)
  local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t:SetPoint("TOPLEFT", 8, -8)
  t:SetPoint("BOTTOMRIGHT", -8, 8)
  t:SetText(text)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); NS.Safe("place", Save, self) end)
  f:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then Ti.Place(false) end end)
  return f
end
function Ti.Place(show)
  if show == nil then show = not (boxes and boxes[1]:IsShown()) end
  if not show then
    if boxes then for _, f in ipairs(boxes) do f:Hide() end end
    NS.Print("placed. " .. Ti.SpotsText())
    if NS.Window and NS.Window.Refresh then NS.Window.Refresh() end
    return
  end
  if not boxes then
    boxes = {
      Box("tip", "Tooltips show here\n\n(drag me; the tooltip grows away from the nearest screen edges)", 230, 110, 180, 60),
      Box("bags", "Bags open here\n\n(drag me; right-click a box or Done when you're happy)", 230, 230, -180, -40),
    }
    local done = CreateFrame("Button", nil, boxes[2], "UIPanelButtonTemplate")
    done:SetSize(80, 22)
    done:SetPoint("BOTTOM", boxes[2], "BOTTOM", 0, 10)
    done:SetText("Done")
    done:SetScript("OnClick", function() Ti.Place(false) end)
  end
  for _, f in ipairs(boxes) do f:Show() end
  NS.Print("drag the two boxes where you want the tooltip and your bags, then Done (or right-click a box).")
end
function Ti.SpotsText()
  local s = Spots()
  local mode = TipMode()
  local t = mode == "mouse" and ("tooltip at the mouse (" .. Side().label:lower() .. ")") or mode == "spot" and "tooltip where you put it"
            or "tooltip at its usual place"
  return t .. "; " .. (s.bags.mode == "spot" and "bags where you put them" or "bags at their usual place") .. "."
end

local told
local function Other()
  if told or not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("OneForAll")) then return end
  told = true
  NS.Print("OneForAll can move the tooltip and bags too: switch its own off (or OneForAll) so the two don't pull against each other.")
end
local function NextTip()
  local m = TipMode()
  for i, k in ipairs(TIP_MODES) do if k == m then m = TIP_MODES[i % #TIP_MODES + 1] break end end
  Spots().tip.mode = m
  if m ~= "usual" then Other() end
  if m == "spot" and not Spots().tip.l then Ti.Place(true) end
end
local function NextSide()
  local k = Side().key
  for i, s in ipairs(SIDES) do if s.key == k then Spots().tip.side = SIDES[i % #SIDES + 1].key break end end
end
local function NextBags()
  local b = Spots().bags
  b.mode = b.mode == "spot" and "usual" or "spot"
  if b.mode == "spot" then
    Other()
    if not b.l then Ti.Place(true) else NS.Safe("bags", Ti.PlaceBags) end
  elseif UpdateContainerFrameAnchors then
    pcall(UpdateContainerFrameAnchors) -- (back where the game puts them)
  end
end

NS.Setting("Tooltip and bags", "Where the tooltip shows", "The box that pops up for whatever you point at (creatures, herbs and veins, things "
           .. "you can click, with Questie's quest lines). At the mouse: beside your pointer. Usual place: the bottom right. Where I put it: a spot you drag "
           .. "to (/sun place).", function() return not Spots().tip.mode and others.tip and "Another addon's" or LABEL[TipMode()] or LABEL.usual end, NextTip)
NS.Setting("Tooltip and bags", "Which side of the mouse", "Where the tooltip sits when it's at the mouse (near the screen's edge it goes to the other side).", function() return Side().label end, NextSide)
NS.Setting("Tooltip and bags", "At the mouse in a fight too", "Off: while you fight, the tooltip goes to its usual place (the bottom right), out of the way.",
           function() return Spots().tip.fight == true end, function(v) Spots().tip.fight = v and true or nil end)
NS.Setting("Tooltip and bags", "Where the bags open", "Drag an open bag by its title bar (or any empty part of it) and your bags open there from then on; "
           .. "separate bags keep their columns. Usual place: the bottom right. Another addon's: one that moves the bags itself; Sunstone leaves them to it.", function() return others.bags and "Another addon's" or Spots().bags.mode == "spot" and LABEL.spot or LABEL.usual end, NextBags)
NS.Setting("Tooltip and bags", "Put them where I want them", "Shows a box for the tooltip and one for the bags in the middle of the screen: "
           .. "drag them, then Done.", function() return "Place" end, function() Ti.Place(true) end)

function Ti.SpotsInit()
  if GameTooltip_SetDefaultAnchor and hooksecurefunc then
    hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tt) NS.Safe("tooltip place", Ti.OnDefaultAnchor, tt) end)
  end
  if GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnUpdate", function(tt) if following then AtMouse(tt) end end)
    GameTooltip:HookScript("OnHide", function() following = nil end)
    -- something else takes the tooltip (a window, an addon): it stops following (the usual place sets it again right after)
    if hooksecurefunc then hooksecurefunc(GameTooltip, "SetOwner", function() following = nil end) end
    -- at the mouse it goes at once when you point at something else: fading out, it would trail behind the pointer
    if hooksecurefunc and GameTooltip.FadeOut then hooksecurefunc(GameTooltip, "FadeOut", function(tt) if following then tt:Hide() end end) end
  end
  if UpdateContainerFrameAnchors and hooksecurefunc then
    hooksecurefunc("UpdateContainerFrameAnchors", function() NS.Safe("bags", GripAll); NS.Safe("bags", Ti.PlaceBags) end)
  end
  local c = ContainerFrameCombinedBags
  if c and c.HookScript then c:HookScript("OnShow", function() C_Timer.After(0, function() NS.Safe("bags", Ti.PlaceBags) end) end) end
end
end

NS.Command("place", "- put the tooltip and your bags where you want them (drag the boxes, then Done; you can also just drag an open bag)", function() Ti.Place() end)

function Ti:Init()
  Hook()
  NS.Safe("tooltip and bags", Ti.SpotsInit)
  local function Later() NS.Debounce("old ranks", 6, Ti.WarnRanks) end
  NS.On("LEARNED_SPELL_IN_SKILL_LINE", Later)
  NS.On("LEARNED_SPELL_IN_TAB", Later)
  NS.On("TRAINER_CLOSED", Later)
  NS.On("PLAYER_ENTERING_WORLD", function() NS.Debounce("old ranks", 20, Ti.WarnRanks) end)
end

NS.Setting("Tooltips", "Gear value on item tooltips", "How an item compares with what you wear, by your talent goal's stat weights.", function() return Ti.On("gear") end, function(v) Ti.Set("gear", v) end)
NS.Setting("Tooltips", "Your other characters too", "Unbound gear: which of your other characters on this realm it would help.", function() return Ti.On("alts") end, function(v) Ti.Set("alts", v) end)
NS.Setting("Tooltips", "Can I sell this?", "Keep, sell or auction, on every item.", function() return NS.Sell.TipOn() end, function(v) NS.Sell.SetTip(v) end)
NS.Setting("Tooltips", "Auction House price", "What an item was last listed for, beside what a vendor pays, from your own scans: open the Auction "
           .. "House and press Scan on Sunstone's panel now and then. With Auctionator on, its line shows instead.", function() return Ti.On("price") end, function(v) Ti.Set("price", v) end)
NS.Setting("Tooltips", "Old spell ranks", "A line in chat when an old rank is still on your bars after training.", function() return Ti.On("ranks") end, function(v) Ti.Set("ranks", v) end)
