local _, ns = ...
local L = ns.L

-- Click a mob on the Zone Board to target it (the owner said build it,
-- 2026-11-29, from a mockup whose words he approved). A left-click on a
-- row targets that mob by its exact name, puts a skull on it ("Mark With a
-- Skull:", on) and pings it ("Ping It:", off, since the party sees it),
-- and picks the row as a click always did. Double-click still goes there,
-- and right-click still opens the row's menu.
--
-- Targeting is a protected action: only the player's own click on a
-- secure action button may do it. So one invisible secure button lies over
-- the row under the mouse while the mouse is on it, set to a short macro:
--
--     /cleartarget
--     /targetexact <mob name>
--     /ping [@target,exists] attack        (only with Ping It ticked)
--
-- /cleartarget first, so a click that finds no such mob near leaves no
-- target, the ping has nothing to point at, and the chat line can say so.
-- The skull is set after the click by SetRaidTarget, only on that mob and
-- only if it has no skull yet (the game's marker toggles off when set
-- twice).
--
-- Secure frames have two rules here, the same ones Tradeskills' profession
-- opener follows:
--   * The button is parented to UIParent and placed over the row by screen
--     position, never anchored to it. A secure frame makes its parent and
--     anchor protected too, and the board could then not be shown, hidden,
--     folded or scrolled in a fight.
--   * It is only set, moved, shown or hidden out of a fight. It is put
--     away when a fight starts (PLAYER_REGEN_DISABLED comes just before the
--     lock), so in a fight a click on a row just picks it, as before. The
--     board holds still in a fight anyway (Logic/ZoneBoard.lua).
--
-- The button never covers the row's heat map eye, so the eye keeps its
-- clicks, and it passes the mouse wheel on to the board.

local ZoneTarget = ns.NewModule("ZoneBoardTarget")
ns.ZoneBoardTarget = ZoneTarget

ZoneTarget.BUTTON = "BlackthornesFarmerZoneTarget"
ZoneTarget.SKULL = 8
-- Fire on the release only, as Tradeskills found in game: registered for
-- key down, its secure button never fired and the release fell through.
ZoneTarget.CLICKS = "AnyUp"

local STRATA_ABOVE = {
    BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG",
    DIALOG = "FULLSCREEN", FULLSCREEN = "FULLSCREEN_DIALOG",
    FULLSCREEN_DIALOG = "TOOLTIP", TOOLTIP = "TOOLTIP",
}

local function Fighting()
    local fn = rawget(_G, "InCombatLockdown")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn)
    return ok and value and true or false
end

local function UI() return ns.ZoneBoardUI end

--------------------------------------------------------------------------------
-- Settings (account wide; never rename the keys)
--------------------------------------------------------------------------------

--- On unless unticked.
function ZoneTarget.IsOn() return not (ns.db and ns.db.zoneBoardTarget == false) end
--- On unless unticked.
function ZoneTarget.SkullOn() return not (ns.db and ns.db.zoneBoardSkull == false) end
--- Off unless ticked: the party sees every ping.
function ZoneTarget.PingOn() return ns.db and ns.db.zoneBoardPing == true or false end

--- Whether this client has the game's ping. Without it the macro leaves
--- the ping line out, and Settings greys the box.
function ZoneTarget.CanPing()
    return type(rawget(_G, "C_Ping")) == "table" or type(rawget(_G, "SLASH_PING1")) == "string"
end

function ZoneTarget:SetOn(on)
    if not ns.db then return end
    if on then ns.db.zoneBoardTarget = nil else ns.db.zoneBoardTarget = false end
    if not on then self:Disarm() end
end

function ZoneTarget:SetSkull(on)
    if not ns.db then return end
    if on then ns.db.zoneBoardSkull = nil else ns.db.zoneBoardSkull = false end
end

function ZoneTarget:SetPing(on)
    if not ns.db then return end
    ns.db.zoneBoardPing = on and true or nil
    -- The macro of the row under the mouse changes with it.
    if self.button and self.name then self:SetMacro(self.name) end
end

--------------------------------------------------------------------------------
-- The macro
--------------------------------------------------------------------------------

--- The macro a click on `name`'s row runs. A name never holds a new line;
--- any is cut, so it can never add a line of its own.
function ZoneTarget.Macro(name)
    name = tostring(name or ""):gsub("[\r\n]", " ")
    local lines = { "/cleartarget", "/targetexact " .. name }
    if ZoneTarget.PingOn() and ZoneTarget.CanPing() then
        lines[#lines + 1] = "/ping [@target,exists] attack"
    end
    return table.concat(lines, "\n")
end

function ZoneTarget:SetMacro(name)
    local button = self.button
    if not button or Fighting() then return false end
    local text = ZoneTarget.Macro(name)
    if button:GetAttribute("macrotext1") ~= text then
        button:SetAttribute("type1", "macro")
        button:SetAttribute("macrotext1", text)
    end
    self.name = name
    return true
end

--------------------------------------------------------------------------------
-- After the click
--------------------------------------------------------------------------------

--- Whether the target now is `name`. A value the game will not let us
--- read (a dungeon's secret name) counts as "can't tell": nil.
function ZoneTarget.Targeted(name)
    local fn = rawget(_G, "UnitName")
    if type(fn) ~= "function" then return nil end
    local ok, same = pcall(function()
        local got = fn("target")
        if got == nil then return false end
        local secret = rawget(_G, "issecretvalue")
        if type(secret) == "function" and secret(got) then return nil end
        return got == name
    end)
    if not ok then return nil end
    return same
end

--- Put a skull on the target, unless it has one, is dead, or this player
--- may not mark here (a raid needs lead or assist).
function ZoneTarget:Skull()
    local set, get = rawget(_G, "SetRaidTarget"), rawget(_G, "GetRaidTargetIndex")
    if type(set) ~= "function" then return false end
    if type(get) == "function" then
        local ok, index = pcall(get, "target")
        if ok and index == self.SKULL then return false end
    end
    local dead = rawget(_G, "UnitIsDead")
    if type(dead) == "function" then
        local ok, isDead = pcall(dead, "target")
        if ok and isDead == true then return false end
    end
    local inRaid = rawget(_G, "IsInRaid")
    if type(inRaid) == "function" and select(2, pcall(inRaid)) == true then
        local lead, assist = rawget(_G, "UnitIsGroupLeader"), rawget(_G, "UnitIsGroupAssistant")
        local okL, isLead = pcall(lead or function() return false end, "player")
        local okA, isAssist = pcall(assist or function() return false end, "player")
        if not ((okL and isLead) or (okA and isAssist)) then return false end
    end
    return pcall(set, "target", self.SKULL) and true or false
end

--- Runs after the secure button's own click (the macro has already run).
function ZoneTarget:OnClicked(mouse)
    local row = self.row
    local data = row and row.data
    if not data then return end
    local board = UI()
    if mouse == "RightButton" then
        if board then board:RowMenu(data) end
        return
    end
    if board then board:Pick(data.name) end
    local got = ZoneTarget.Targeted(data.name)
    if got == false then
        ns.Print(L.Format("No %s close enough to target.", data.name))
    elseif got and self.SkullOn() then
        self:Skull()
    end
end

function ZoneTarget:OnDoubleClicked()
    local row = self.row
    local data = row and row.data
    local board = UI()
    if data and board then
        board:Pick(data.name)
        board:Go()
    end
end

--------------------------------------------------------------------------------
-- The button
--------------------------------------------------------------------------------

local function Hover(row, on)
    if not row then return end
    row.hover = on or nil
    local board = UI()
    if board and board.Stripe then board.Stripe(row) end
end

function ZoneTarget:ShowTip()
    local tip, button, row = rawget(_G, "GameTooltip"), self.button, self.row
    if not (tip and button and row and row.data) then return end
    tip:SetOwner(button, "ANCHOR_RIGHT")
    tip:AddLine(row.data.name, 1, 1, 1)
    tip:AddLine(L["Click to target it."], 1, 1, 1, true)
    tip:AddLine(L["Double-click to go there. Right-click for more."], 1, 0.82, 0, true)
    tip:Show()
end

function ZoneTarget:MakeButton()
    if self.button then return self.button end
    if Fighting() then return nil end
    local button = CreateFrame("Button", self.BUTTON, UIParent, "SecureActionButtonTemplate")
    button:Hide()
    button:EnableMouse(true)
    pcall(button.RegisterForClicks, button, self.CLICKS)
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("type1", "macro")

    button:SetScript("PostClick", function(_, mouse) ZoneTarget:OnClicked(mouse) end)
    button:SetScript("OnDoubleClick", function() ZoneTarget:OnDoubleClicked() end)
    button:SetScript("OnEnter", function()
        Hover(ZoneTarget.row, true)
        ZoneTarget:ShowTip()
    end)
    button:SetScript("OnLeave", function()
        Hover(ZoneTarget.row, false)
        local tip = rawget(_G, "GameTooltip")
        if tip then tip:Hide() end
        ZoneTarget:Disarm()
    end)
    pcall(button.EnableMouseWheel, button, true)
    button:SetScript("OnMouseWheel", function(_, delta)
        local board = UI()
        local frame = board and board.frame
        local wheel = frame and frame:GetScript("OnMouseWheel")
        if wheel then wheel(frame, delta) end
    end)

    self.button = button
    return button
end

--- Lay the button exactly over `row`, leaving its eye uncovered.
function ZoneTarget:Place(row)
    local button = self.button
    if not button or Fighting() then return false end
    local left, bottom = row:GetLeft(), row:GetBottom()
    local width, height = row:GetWidth(), row:GetHeight()
    if not (left and bottom and width and height) then return false end
    local eye = row.eye
    if eye and eye:IsShown() and eye:GetLeft() then
        width = math.max(0, eye:GetLeft() - 2 - left)
    end
    local scale = row:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local strata = STRATA_ABOVE[row:GetFrameStrata()] or "DIALOG"
    if button:GetFrameStrata() ~= strata then button:SetFrameStrata(strata) end
    button:ClearAllPoints()
    button:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
    button:SetSize(width * scale, height * scale)
    return true
end

--- Whether a row can take the button now.
function ZoneTarget:Ready(row)
    if not (row and row.data and row:IsShown()) then return false end
    if not self.IsOn() or Fighting() then return false end
    local board = UI()
    local frame = board and board.frame
    if not (frame and frame:IsShown()) then return false end
    if ns.FoldWindow and ns.FoldWindow.IsFolded and ns.FoldWindow:IsFolded(frame) then return false end
    return true
end

--- The mouse came onto `row`: lay the button over it, set to its mob.
function ZoneTarget:Arm(row)
    if not self:Ready(row) then return false end
    local button = self:MakeButton()
    if not button then return false end
    self.row = row
    if not self:Place(row) then self.row = nil; return false end
    self:SetMacro(row.data.name)
    button:Show()
    return true
end

--- Put the button away (never in a fight; it was put away as it began).
function ZoneTarget:Disarm()
    if Fighting() then return false end
    if self.button then self.button:Hide() end
    self.row, self.name = nil, nil
    return true
end

--- After the board redraws: the row under the button may show another mob
--- now (a scroll, a re-sort), or be gone.
function ZoneTarget:Follow()
    local button, row = self.button, self.row
    if not (button and button:IsShown() and row) then return end
    if not self:Ready(row) then self:Disarm(); return end
    if row.data.name ~= self.name then self:SetMacro(row.data.name) end
    self:Place(row)
end

--------------------------------------------------------------------------------
-- Hooks into the board
--------------------------------------------------------------------------------

--- Called by the board for each row it makes.
function ZoneTarget:Watch(row)
    row:HookScript("OnEnter", function(self) ZoneTarget:Arm(self) end)
end

function ZoneTarget:OnEnable()
    ns.RegisterEvent(self, "PLAYER_REGEN_DISABLED", function() ZoneTarget:Disarm() end)
end
