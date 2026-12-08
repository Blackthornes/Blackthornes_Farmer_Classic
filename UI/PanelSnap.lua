--------------------------------------------------------------------------------
-- UI/PanelSnap.lua
--
-- Kills & Loot, Goals and Where to Farm snap together into one column (the
-- owner, 2026-10-29, on unless unticked). Drop the goals panel near the
-- bottom edge of Kills & Loot, or Kills & Loot so its bottom sits near the
-- goals panel's top, and the goals panel hangs under it again (GoalsUI:Dock),
-- following it when it moves. Drop Where to Farm near the goals panel's
-- bottom edge and it opens under it from then on (`goalSpotsUnder`); dragged
-- away, it opens beside it as before. Each panel still folds and closes.
-- Never in a fight. Saved, account wide, never renamed: `snapPanels` (on
-- unless false) and `goalSpotsUnder`.
--
-- Lock Panels (the owner, 2026-12-08, from a player's ask): a round gold
-- lock gem on Kills & Loot, the Zone Board and the Grind to 60 mini panel,
-- and a "Lock Panels:" switch on the Settings Windows page. A locked panel
-- won't drag; its size grip still works and Move Windows can still place
-- it. Saved, account wide, never renamed: `lockedPanels` (a table of
-- tracker and zoneboard = true; nil means free).
--------------------------------------------------------------------------------

local ADDON, ns = ...

local PanelSnap = ns.NewModule("PanelSnap")

-- How close, in screen pixels, an edge must be dropped to snap.
PanelSnap.DISTANCE = 24

function PanelSnap:IsOn()
    return not (ns.db and ns.db.snapPanels == false)
end

function PanelSnap:SetOn(on)
    if not ns.db then return end
    ns.db.snapPanels = on and true or false
end

function PanelSnap.Fighting()
    return InCombatLockdown and InCombatLockdown() and true or false
end

--- A frame's left, right, top and bottom in screen pixels, or nil when the
--- client will not say (a frame not yet placed, a secret value).
function PanelSnap.Edges(frame)
    if not frame then return nil end
    local ok, left, right, top, bottom = pcall(function()
        local scale = frame:GetEffectiveScale() or 1
        local l, t = frame:GetLeft(), frame:GetTop()
        local w, h = frame:GetWidth(), frame:GetHeight()
        if type(l) ~= "number" or type(t) ~= "number" then return nil end
        w, h = tonumber(w) or 0, tonumber(h) or 0
        return l * scale, (l + w) * scale, t * scale, (t - h) * scale
    end)
    if ok and type(left) == "number" then return left, right, top, bottom end
end

--- True when `lower` was dropped with its top near `upper`'s bottom edge
--- and the two overlap side to side.
function PanelSnap.Near(lower, upper)
    local l1, r1, t1 = PanelSnap.Edges(lower)
    local l2, r2, _, b2 = PanelSnap.Edges(upper)
    if not (l1 and l2) then return false end
    if math.abs(t1 - b2) > PanelSnap.DISTANCE then return false end
    return l1 < r2 and r1 > l2
end

local function Shown(frame)
    return frame and frame.IsShown and frame:IsShown()
end

--- The goals panel was dropped: under Kills & Loot, it hangs there again.
function PanelSnap:GoalsDropped()
    if not self:IsOn() or self.Fighting() then return false end
    local goals = ns.GoalsUI
    local tracker = ns.TrackerUI and ns.TrackerUI.frame
    if not (goals and Shown(goals.frame) and Shown(tracker)) then return false end
    if not PanelSnap.Near(goals.frame, tracker) then return false end
    goals:Dock()
    return true
end

--- Kills & Loot was dropped: with its bottom near a loose goals panel's
--- top, the goals panel hangs under it.
function PanelSnap:TrackerDropped()
    if not self:IsOn() or self.Fighting() then return false end
    local goals = ns.GoalsUI
    local tracker = ns.TrackerUI and ns.TrackerUI.frame
    if not (goals and Shown(goals.frame) and Shown(tracker) and ns.db.goalsX) then return false end
    if not PanelSnap.Near(goals.frame, tracker) then return false end
    goals:Dock()
    return true
end

--- Where to Farm was dropped: near the goals panel's bottom, it opens
--- under it from now on; anywhere else, beside it as before.
function PanelSnap:SpotsDropped(panel)
    if not ns.db or self.Fighting() then return false end
    local goals = ns.GoalsUI and ns.GoalsUI.frame
    local under = self:IsOn() and Shown(goals) and PanelSnap.Near(panel, goals) or false
    ns.db.goalSpotsUnder = under or nil
    return under
end

--- Whether Where to Farm hangs under the goals panel.
function PanelSnap:SpotsUnder()
    return self:IsOn() and ns.db and ns.db.goalSpotsUnder and true or false
end

--------------------------------------------------------------------------------
-- Lock Panels
--------------------------------------------------------------------------------

local PanelLock = {}
ns.PanelLock = PanelLock

--- The panels a lock holds, as kept in `lockedPanels`.
PanelLock.IDS = { "tracker", "zoneboard" }
--- Each panel's lock gems, so a click or the switch repaints them all.
PanelLock.gems = {}

local MEDIA = ([[Interface\AddOns\%s\Media\Frame\]]):format(ADDON or "Blackthornes_Farmer")
local INK = { 0.12, 0.08, 0.03 }
local GOLD = { 0.910, 0.784, 0.451 }

function PanelLock.IsLocked(id)
    local saved = ns.db and ns.db.lockedPanels
    return type(saved) == "table" and saved[id] == true
end

--- True only when every panel is locked: what the Settings switch shows.
function PanelLock.AllLocked()
    for _, id in ipairs(PanelLock.IDS) do
        if not PanelLock.IsLocked(id) then return false end
    end
    return true
end

local function Store(id, on)
    local saved = ns.db.lockedPanels
    if on then
        if type(saved) ~= "table" then
            saved = {}
            ns.db.lockedPanels = saved
        end
        saved[id] = true
    elseif type(saved) == "table" then
        saved[id] = nil
        if next(saved) == nil then ns.db.lockedPanels = nil end
    end
end

local function SettingsChanged()
    if ns.SettingsUI and ns.SettingsUI.Refresh then pcall(ns.SettingsUI.Refresh, ns.SettingsUI) end
end

function PanelLock:Set(id, on)
    if not ns.db then return end
    Store(id, on)
    self:PaintAll()
    SettingsChanged()
end

--- The Settings switch: on locks all three, off frees all three.
function PanelLock:SetAll(on)
    if not ns.db then return end
    for _, id in ipairs(PanelLock.IDS) do Store(id, on) end
    self:PaintAll()
    SettingsChanged()
end

--- Shut shackle when locked, open when free. No color change, no glow.
function PanelLock.Paint(button)
    local glyph = button and rawget(button, "glyph")
    if not glyph then return end
    local shut = PanelLock.IsLocked(button.lockId)
    local u = glyph.unit
    -- The shackle sits on the body when shut and lifts with one leg free
    -- when open.
    local lift = shut and 0 or 2 * u
    glyph.top:ClearAllPoints()
    glyph.top:SetPoint("CENTER", button, "CENTER", 0, 4 * u + lift)
    glyph.left:SetHeight(shut and 3 * u or 5 * u)
    glyph.left:ClearAllPoints()
    glyph.left:SetPoint("BOTTOM", glyph.body, "TOP", -2 * u, 0)
    glyph.right:SetHeight(shut and 3 * u or 2 * u)
    glyph.right:ClearAllPoints()
    glyph.right:SetPoint("BOTTOM", glyph.body, "TOP", 2 * u, shut and 0 or 3 * u)
end

function PanelLock:PaintAll()
    for _, list in pairs(self.gems) do
        for _, button in ipairs(list) do PanelLock.Paint(button) end
    end
end

local function Tip(button)
    if not GameTooltip then return end
    local L = ns.L or {}
    local key = PanelLock.IsLocked(button.lockId) and "Click to let it move again." or "Click to lock it in place."
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    GameTooltip:SetText(L[key] or key, 1, 1, 1)
    GameTooltip:Show()
end

local function Hover(button, on)
    if ns.Motion and type(ns.Motion.Blend) == "function" then
        ns.Motion:Blend(button, "hover", on and 1 or 0, on and 0.12 or 0.18, button.Light)
    else
        button.Light(on and 1 or 0)
    end
    if on then Tip(button) elseif GameTooltip then GameTooltip:Hide() end
end

--- A round gold lock gem for panel `id`, `size` across, on `parent`. The
--- caller places it.
function PanelLock:Gem(parent, id, size)
    size = tonumber(size) or 16
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.lockId = id

    local glow = button:CreateTexture(nil, "BACKGROUND")
    pcall(glow.SetTexture, glow, MEDIA .. "Glow")
    glow:SetPoint("CENTER")
    glow:SetSize(size * 2.2, size * 2.2)
    if glow.SetVertexColor then pcall(glow.SetVertexColor, glow, GOLD[1], GOLD[2], GOLD[3], 1) end
    if glow.SetBlendMode then pcall(glow.SetBlendMode, glow, "ADD") end
    local gem = button:CreateTexture(nil, "ARTWORK")
    pcall(gem.SetTexture, gem, MEDIA .. "FoldGem")
    gem:SetAllPoints(button)
    local lit = button:CreateTexture(nil, "ARTWORK", nil, 1)
    pcall(lit.SetTexture, lit, MEDIA .. "FoldGem")
    lit:SetAllPoints(button)
    if lit.SetBlendMode then pcall(lit.SetBlendMode, lit, "ADD") end
    button.Light = function(p)
        glow:SetAlpha(0.25 + 0.55 * p)
        lit:SetAlpha(0.45 * p)
    end
    button.Light(0)

    -- The padlock, drawn in the fold gem's dark ink: a body and a shackle
    -- of two legs and a top bar, on a 16 px grid.
    local u = size / 16
    local function Ink(w, h)
        local part = button:CreateTexture(nil, "OVERLAY", nil, 2)
        part:SetColorTexture(INK[1], INK[2], INK[3], 1)
        part:SetSize(w, h)
        return part
    end
    local glyph = { unit = u }
    glyph.body = Ink(8 * u, 6 * u)
    glyph.body:SetPoint("CENTER", button, "CENTER", 0, -3 * u)
    glyph.top = Ink(6 * u, 2 * u)
    glyph.left = Ink(2 * u, 3 * u)
    glyph.right = Ink(2 * u, 3 * u)
    button.glyph = glyph

    button:SetScript("OnEnter", function(self) Hover(self, true) end)
    button:SetScript("OnLeave", function(self) Hover(self, false) end)
    button:SetScript("OnClick", function(self)
        PanelLock:Set(self.lockId, not PanelLock.IsLocked(self.lockId))
        if self.IsMouseOver and self:IsMouseOver() then Tip(self) end
    end)

    local list = self.gems[id] or {}
    self.gems[id] = list
    list[#list + 1] = button
    PanelLock.Paint(button)
    return button
end
