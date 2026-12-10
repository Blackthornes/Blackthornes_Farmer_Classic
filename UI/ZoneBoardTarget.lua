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
--     /cleartarget [dead]
--     /ping [@target,exists] attack        (only with Ping It ticked)
--     /tm [@target,harm,nodead] !8         (only with Mark With a Skull)
--
-- /cleartarget first, so a click that finds no such mob near (or only its
-- corpse) leaves no target, the ping and skull have nothing to point at,
-- and the chat line can say so. The skull goes on inside the macro too:
-- SetRaidTarget is protected on Forever, and called from our own Lua after
-- the click the game blocked the addon (seen in game 2026-11-29). "!8"
-- puts a skull on and never takes one off; "~8" (a party member who is
-- not the leader) only marks a mob with no mark yet, so a friend's mark
-- stays. A raid member without lead or assist gets no mark line. Nothing
-- after the click calls a protected function: the Lua that runs then only
-- reads whether there is a target, picks the row and says so in chat.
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
--
-- A click that finds the mob also plays a short sound and writes "Next
-- target:" and its name in chat ("Alert Sound:", "Alert in Chat:"; the
-- owner said build it, 2026-11-29). See ZoneTarget:Alert.

local ZoneTarget = ns.NewModule("ZoneBoardTarget")
ns.ZoneBoardTarget = ZoneTarget

ZoneTarget.BUTTON = "BlackthornesFarmerZoneTarget"
ZoneTarget.SKULL = 8
-- Registered for press and release, with useOnKeyDown false: the game
-- hands an addon's secure button no word that a click is the mouse's, so
-- the macro runs once, on the release, whatever the player's key down
-- setting. The press's PostClick is skipped.
ZoneTarget.CLICKS = { "AnyUp", "AnyDown" }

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

--- The client's own word for the target marker command ("/tm" in English).
function ZoneTarget.MarkCommand()
    local cmd = rawget(_G, "SLASH_TARGET_MARKER1")
    if type(cmd) == "string" and cmd:find("^/[^%s%c]+$") then return cmd end
    return nil
end

-- A client flag as true or false; nil when it can't be read (a secret).
local function Flag(name, ...)
    local fn = rawget(_G, name)
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(function(...)
        local v = fn(...)
        local secret = rawget(_G, "issecretvalue")
        if type(secret) == "function" and secret(v) then return nil end
        return v and true or false
    end, ...)
    if not ok then return nil end
    return value
end

--- Who may mark now: "set" alone, as party leader, or with raid lead or
--- assist; "free" for another party member (mark only a mob with none);
--- nil in a raid without lead or assist, or when the game won't say.
function ZoneTarget.MarkRight()
    local raid, group = Flag("IsInRaid"), Flag("IsInGroup")
    if raid == false and group == false then return "set" end
    if Flag("UnitIsGroupLeader", "player") then return "set" end
    if raid == false then return "free" end
    if raid == true and Flag("UnitIsGroupAssistant", "player") then return "set" end
    return nil
end

--- The skull line for the macro, or nil.
function ZoneTarget.MarkLine()
    if not ZoneTarget.SkullOn() then return nil end
    local cmd = ZoneTarget.MarkCommand()
    if not cmd then return nil end
    local right = ZoneTarget.MarkRight()
    if not right then return nil end
    return cmd .. " [@target,harm,nodead] " .. (right == "set" and "!" or "~") .. ZoneTarget.SKULL
end

--- On unless unticked: a short sound when a click targets a mob.
function ZoneTarget.SoundOn() return not (ns.db and ns.db.zoneBoardAlertSound == false) end

-- Where the "Next target:" line goes, in the order Settings shows them.
-- "me" (the first choice) is saved as nil, so nothing goes to other
-- players until the player picks it.
ZoneTarget.CHATS = { "off", "me", "group", "say" }
local CHAT_WORDS = { off = "Off", me = "Only Me", group = "My Group", say = "Say" }

--- "off", "me", "group" or "say".
function ZoneTarget.ChatMode()
    local mode = ns.db and ns.db.zoneBoardAlertChat
    if mode == "off" or mode == "group" or mode == "say" then return mode end
    return "me"
end

--- The choices' words, in the player's language.
function ZoneTarget.ChatNames()
    local names = {}
    for i, mode in ipairs(ZoneTarget.CHATS) do names[i] = L[CHAT_WORDS[mode]] end
    return names
end

--- The place of the saved choice in CHATS.
function ZoneTarget.ChatIndex()
    local mode = ZoneTarget.ChatMode()
    for i, m in ipairs(ZoneTarget.CHATS) do if m == mode then return i end end
    return 2
end

function ZoneTarget:SetSound(on)
    if not ns.db then return end
    if on then ns.db.zoneBoardAlertSound = nil else ns.db.zoneBoardAlertSound = false end
end

--- Takes a mode or its place in CHATS.
function ZoneTarget:SetChat(mode)
    if not ns.db then return end
    if type(mode) == "number" then mode = ZoneTarget.CHATS[mode] end
    if mode == "off" or mode == "group" or mode == "say" then
        ns.db.zoneBoardAlertChat = mode
    else
        ns.db.zoneBoardAlertChat = nil
    end
end

function ZoneTarget:SetOn(on)
    if not ns.db then return end
    if on then ns.db.zoneBoardTarget = nil else ns.db.zoneBoardTarget = false end
    if not on then self:Disarm() end
end

function ZoneTarget:SetSkull(on)
    if not ns.db then return end
    if on then ns.db.zoneBoardSkull = nil else ns.db.zoneBoardSkull = false end
    -- The skull is a line of the macro of the row under the mouse.
    if self.button and self.name then self:SetMacro(self.name) end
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
-- Other names a click tries, at most (a German client's "Defias-Schurkin"
-- for the "Defias-Schurke" row): each only when nothing was found before.
ZoneTarget.OTHER_NAMES = 3

function ZoneTarget.Macro(name)
    local others = ns.Harvest and ns.Harvest.OtherNamesOf and ns.Harvest:OtherNamesOf(name) or {}
    name = tostring(name or ""):gsub("[\r\n]", " ")
    local lines = { "/cleartarget", "/targetexact " .. name, "/cleartarget [dead]" }
    for index, other in ipairs(others) do
        if index > ZoneTarget.OTHER_NAMES then break end
        lines[#lines + 1] = "/targetexact [noexists] " .. other:gsub("[\r\n]", " ")
        lines[#lines + 1] = "/cleartarget [dead]"
    end
    if ZoneTarget.PingOn() and ZoneTarget.CanPing() then
        lines[#lines + 1] = "/ping [@target,exists] attack"
    end
    local mark = ZoneTarget.MarkLine()
    if mark then lines[#lines + 1] = mark end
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

--- Whether anything is targeted now. The macro clears the target first and
--- again on a corpse, so no target means no living one was close enough.
--- A value the game will not let us read counts as "can't tell": nil.
function ZoneTarget.HasTarget()
    local exists = rawget(_G, "UnitExists")
    if type(exists) == "function" then return Flag("UnitExists", "target") end
    local fn = rawget(_G, "UnitName")
    if type(fn) ~= "function" then return nil end
    local ok, got = pcall(fn, "target")
    if not ok then return nil end
    return got ~= nil
end

-- One "not close enough" line per mob in this long, however fast the clicks.
ZoneTarget.QUIET = 2

local function Now()
    local fn = rawget(_G, "GetTime")
    if type(fn) == "function" then
        local ok, t = pcall(fn)
        if ok and type(t) == "number" then return t end
    end
    return os.time()
end

--- Says in chat that `name` was not found, once for a burst of clicks.
function ZoneTarget:SayMissed(name)
    local now = Now()
    if self.missedName == name and self.missedAt and now - self.missedAt < self.QUIET then return false end
    self.missedName, self.missedAt = name, now
    ns.Print(L.Format("No %s close enough to target.", name))
    return true
end

--------------------------------------------------------------------------------
-- The alert when a click finds the mob (the owner said build it,
-- 2026-11-29, from a mockup whose words he approved): a short sound and a
-- "Next target:" line, to the player alone, the group or /say.
--------------------------------------------------------------------------------

-- A short sound from the game's own (the map ping's).
ZoneTarget.SOUND = 3175
-- The skull as a chat tag ("{rt8}" reads as the skull on every client)
-- and as the icon for a line only the player sees.
ZoneTarget.SKULL_TAG = "{rt8}"
ZoneTarget.SKULL_ICON = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t"

--- The chat a "My Group" or "Say" line goes to now: "RAID", "PARTY" or
--- "SAY"; nil means the player's own chat ("My Group" alone, or a group
--- the game won't tell us about).
function ZoneTarget.Channel(mode)
    if mode == "say" then return "SAY" end
    if mode ~= "group" then return nil end
    if Flag("IsInRaid") then return "RAID" end
    if Flag("IsInGroup") then return "PARTY" end
    return nil
end

local function Send(text, chatType)
    local fn = rawget(_G, "SendChatMessage")
    if type(fn) ~= "function" then
        local info = rawget(_G, "C_ChatInfo")
        fn = type(info) == "table" and info.SendChatMessage or nil
    end
    if type(fn) ~= "function" then return false end
    return (pcall(fn, text, chatType))
end

--- The sound and the chat line for a mob a click just targeted. Only from
--- the click's own PostClick (the game lets a click send to /say), never
--- in a fight, and once per mob in QUIET seconds.
function ZoneTarget:Alert(name)
    if Fighting() then return false end
    local now = Now()
    if self.alertName == name and self.alertAt and now - self.alertAt < self.QUIET then return false end
    self.alertName, self.alertAt = name, now

    if self.SoundOn() and not (ns.Muted and ns.Muted()) and type(rawget(_G, "PlaySound")) == "function" then
        pcall(PlaySound, self.SOUND, "Master")
    end

    local mode = self.ChatMode()
    if mode == "off" then return true end
    -- A bar or a new line in a name would break the line the game sends.
    local clean = tostring(name or ""):gsub("[|\r\n]", "")
    local chatType = self.Channel(mode)
    if chatType then
        Send(self.SKULL_TAG .. " " .. L.Format("Next target: %s", clean), chatType)
    else
        ns.Print(self.SKULL_ICON .. " " .. L.Format("Next target: %s", clean))
    end
    return true
end

--- Runs after the secure button's own click (the macro has already run).
--- Only reads and picks: it never calls a protected function.
function ZoneTarget:OnClicked(mouse, down)
    if down then return end
    local row = self.row
    local data = row and row.data
    if not data then return end
    local board = UI()
    if mouse == "RightButton" then
        if board then board:RowMenu(data) end
        return
    end
    if board then board:Pick(data.name) end
    -- "type1" answers only a plain left click: with Shift, Ctrl or Alt held
    -- no macro ran, so there is nothing to report.
    local mod = rawget(_G, "IsModifierKeyDown")
    if type(mod) == "function" and select(2, pcall(mod)) == true then return end
    if mouse ~= "LeftButton" then return end
    local found = self.HasTarget()
    if found == false then
        self:SayMissed(data.name)
    elseif found == true then
        self:Alert(data.name)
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

-- How often the hover checks that the mouse is still on the button.
ZoneTarget.TIP_CHECK = 0.1

--- Whether the mouse is on the button now. Unreadable counts as on.
function ZoneTarget:MouseOnButton()
    local button = self.button
    if not (button and button:IsShown()) then return false end
    local over = button.IsMouseOver
    if type(over) ~= "function" then return true end
    local ok, value = pcall(over, button)
    if not ok then return true end
    return value and true or false
end

--- Takes our hover off: the tooltip, if it is still ours, and the row's
--- hover look. Fine in a fight (neither is a secure frame).
function ZoneTarget:HideTip()
    local row = self.tipRow
    self.tipRow = nil
    if self.watch then self.watch:SetScript("OnUpdate", nil) end
    if row then Hover(row, false) end
    local tip = rawget(_G, "GameTooltip")
    if not tip then return end
    local owner = type(tip.GetOwner) == "function" and select(2, pcall(tip.GetOwner, tip)) or nil
    if owner == nil or owner == self.button then tip:Hide() end
end

--- While the hover is up, check a few times a second that the mouse is
--- still on the button. In game the button can be hidden or moved with the
--- mouse on it (a fight starting, the list redrawing), and then no OnLeave
--- comes, so the tooltip stayed up (2026-12-06).
function ZoneTarget:WatchTip()
    if not self.watch then
        local fn = rawget(_G, "CreateFrame")
        if type(fn) ~= "function" then return end
        self.watch = fn("Frame")
    end
    local since = 0
    self.watch:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since < ZoneTarget.TIP_CHECK then return end
        since = 0
        if not ZoneTarget:MouseOnButton() then ZoneTarget:HideTip() end
    end)
end

function ZoneTarget:ShowTip()
    local tip, button, row = rawget(_G, "GameTooltip"), self.button, self.row
    if not (tip and button and row and row.data) then return end
    self.tipRow = row
    self:WatchTip()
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
    pcall(button.RegisterForClicks, button, unpack(self.CLICKS))
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("type1", "macro")

    button:HookScript("PostClick", function(_, mouse, down) ZoneTarget:OnClicked(mouse, down) end)
    button:SetScript("OnDoubleClick", function() ZoneTarget:OnDoubleClicked() end)
    button:SetScript("OnEnter", function()
        Hover(ZoneTarget.row, true)
        ZoneTarget:ShowTip()
    end)
    button:SetScript("OnLeave", function()
        Hover(ZoneTarget.row, false)
        ZoneTarget:HideTip()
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
    self:HideTip()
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
    if not self:Ready(row) or row.data.away then self:Disarm(); return end
    if row.data.name ~= self.name then
        self:SetMacro(row.data.name)
        if self.tipRow then self:ShowTip() end
    end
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
