-- Lock Panels (UI/PanelSnap.lua, the owner, 2026-12-08, from a player's ask):
-- a lock gem on Kills & Loot and the Zone Board, and a "Lock Panels:"
-- switch on the Settings General page.
--
-- What must hold:
--   1. Nothing is locked for anyone until they lock it (`lockedPanels` nil).
--   2. Each panel has its lock gem; a click locks that panel only, a second
--      click frees it, and the hover says what a click does.
--   3. A locked panel won't drag, from the panel or from a row passing its
--      drag up; a free one drags as before. The size grip still works.
--   4. The switch shows on only when both are locked; on locks both, off
--      frees both.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
_G.time = _G.time or function() return 1000000 end
local suite = env.NewSuite("panellock")
env.Click = env.Click or function(button) local f = button:GetScript("OnClick"); if f then f(button, "LeftButton") end end
local check = suite.check

local ns = env.Load({ ui = true })
local Lock, L = ns.PanelLock, ns.L

for _, module in ipairs(ns.moduleOrder) do
    if module.OnEnable then module:OnEnable() end
end

-- 1. Free by default ---------------------------------------------------------
check("the lock loads", Lock ~= nil)
check("nothing is locked by default", ns.db.lockedPanels == nil and not Lock.IsLocked("tracker")
    and not Lock.IsLocked("zoneboard"))

-- The three panels, built.
local Tracker = ns.TrackerUI
if not Tracker.frame then Tracker:Build() end
ns.ZoneBoard:SetOn(true)
ns.ZoneBoardUI:Show()

local panels = {
    { id = "tracker", name = "Kills & Loot", frame = Tracker.frame, gem = Tracker.gems and Tracker.gems.lock },
    { id = "zoneboard", name = "Zone Board", frame = ns.ZoneBoardUI.frame, gem = ns.ZoneBoardUI.lockGem },
}

-- On screen, as the client would place them.
for index, panel in ipairs(panels) do
    if panel.frame then
        panel.frame._left, panel.frame._top = 100 * index, 800
        panel.frame._width, panel.frame._height = 300, 200
        panel.frame._shown = true
    end
end

local function Dragged(frame, from)
    local moved = false
    frame.StartMoving = function() moved = true end
    from = from or frame
    local start = from:GetScript("OnDragStart")
    if start then start(from) end
    local stop = from:GetScript("OnDragStop")
    if stop then stop(from) end
    return moved
end

local tips = {}
_G.GameTooltip.SetText = function(_, text) tips[#tips + 1] = text end

-- 2 and 3. Each panel's gem --------------------------------------------------
for _, panel in ipairs(panels) do
    local gem, frame = panel.gem, panel.frame
    check(panel.name .. " has a lock gem", gem ~= nil and frame ~= nil)
    if gem and frame then
        check(panel.name .. " drags while free", Dragged(frame))
        gem:GetScript("OnEnter")(gem)
        check(panel.name .. ": the free hover says a click locks it",
            tips[#tips] == L["Click to lock it in place."], tostring(tips[#tips]))
        gem:GetScript("OnLeave")(gem)
        env.Click(gem)
        check(panel.name .. ": a click locks it", Lock.IsLocked(panel.id)
            and ns.db.lockedPanels[panel.id] == true)
        for _, other in ipairs(panels) do
            if other.id ~= panel.id then
                check(panel.name .. ": and leaves " .. other.name .. " free", not Lock.IsLocked(other.id))
            end
        end
        check(panel.name .. " won't drag while locked", not Dragged(frame))
        gem:GetScript("OnEnter")(gem)
        check(panel.name .. ": the locked hover says a click frees it",
            tips[#tips] == L["Click to let it move again."], tostring(tips[#tips]))
        gem:GetScript("OnLeave")(gem)
        env.Click(gem)
        check(panel.name .. ": a second click frees it", not Lock.IsLocked(panel.id)
            and ns.db.lockedPanels == nil)
        check(panel.name .. " drags again", Dragged(frame))
    end
end

-- The shackle is shut when locked and lifted when free.
local gem = panels[1].gem
if gem then
    local function LeftLeg() return gem.glyph.left:GetHeight() end
    local free = LeftLeg()
    Lock:Set("tracker", true)
    check("the shackle changes when locked", LeftLeg() ~= free)
    Lock:Set("tracker", false)
end

-- A drag passed up from a Kills & Loot row or the total line is held too.
Lock:Set("tracker", true)
local passers = {}
for _, line in ipairs(Tracker.lines or {}) do passers[#passers + 1] = line end
if Tracker.titleRow then passers[#passers + 1] = Tracker.titleRow end
local held = true
for _, from in ipairs(passers) do
    if from:GetScript("OnDragStart") and Dragged(Tracker.frame, from) then held = false end
end
check("a drag from the total line or a row is held while locked", held)
-- Dropping without a drag saves no new place.
ns.db.trackerX, ns.db.trackerY = 321, -54
Tracker.frame:GetScript("OnDragStop")(Tracker.frame)
check("a locked panel keeps its saved place", ns.db.trackerX == 321 and ns.db.trackerY == -54)
Lock:Set("tracker", false)

-- 4. The Settings switch -----------------------------------------------------
ns.SettingsUI:Show()
local function Switch() return ns.SettingsUI.controls.lockPanels end
check("Lock Panels sits on the General page", Switch() ~= nil)
check("it shows off while all are free", Switch() and not Switch():GetChecked())
Lock:Set("tracker", true)
check("it shows off while only some are locked", Switch() and not Switch():GetChecked())
Lock:Set("tracker", false)
env.Click(Switch())
check("on locks both", Lock.AllLocked() and Lock.IsLocked("tracker")
    and Lock.IsLocked("zoneboard"))
check("and shows on", Switch():GetChecked() == true)
local stillMoved = false
for _, panel in ipairs(panels) do
    if panel.frame and Dragged(panel.frame) then stillMoved = true end
end
check("no panel drags once all are locked", not stillMoved)
env.Click(Switch())
check("off frees both", ns.db.lockedPanels == nil and not Lock.IsLocked("zoneboard"))

suite.done()
