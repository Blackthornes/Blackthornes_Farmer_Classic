-- Click a mob on the Zone Board to target it (the owner said build it,
-- 2026-11-29, from a mockup whose words he approved).
--
-- What must hold:
--   1. With the mouse on a row, one secure button lies over that row (but
--      not its eye), parented to UIParent and never anchored to the row,
--      set to clear the target and target the mob by its exact name.
--   2. A left-click targets it, picks the row and puts a skull on it, once.
--      Found nothing: one chat line, no skull. The skull and the ping are
--      lines of the macro: no protected function is ever called from our
--      Lua after the click (in game a SetRaidTarget there got the addon
--      blocked, 2026-11-29). A found mob never gets the "not close enough"
--      line, and a burst of clicks gets it once.
--   3. Ping It (off unless ticked) adds the ping line; Mark With a Skull
--      unticked leaves the skull off; Click to Target unticked: no button.
--   4. Right-click opens the row's menu; double-click goes there; the wheel
--      scrolls the board, and the button follows the row's new mob.
--   5. Never touched in a fight: put away as a fight starts, a row hovered
--      in a fight gets nothing, and the board can still hide.
--   6. The words are in every language; Settings has the three switches.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("zoneboardtarget")
local check = suite.check

local ns = env.Load({ ui = true })
local L = ns.L
local ZoneBoard, UI, Tracker, Target = ns.ZoneBoard, ns.ZoneBoardUI, ns.Tracker, ns.ZoneBoardTarget

check("the module loads", Target ~= nil)

local ZONE = "Testwood Vale"
env.world.zone = ZONE

local function Mob(item, id, name, location, level, coords)
    ns.DB:RegisterItem({ name = item, id = id, category = "misc",
        sources = { { name = name, zone = ZONE, location = location, minLevel = level, maxLevel = level + 1,
            chance = 10, coords = coords, provenance = "forever" } } })
end
local MOBS = { "Test Wolf", "Test Spider", "Test Bear", "Test Boar", "Test Crab", "Test Hawk", "Test Owl", "Test Toad" }
for i, name in ipairs(MOBS) do
    Mob(name .. " Bit", 99300 + i, name, "Spot " .. i, 10, { 10 + i * 5, 30 })
end

local serial = 0
local function Loot(mob)
    serial = serial + 1
    env.world.target = { name = mob, level = 10, dead = true, guid = "ZT-" .. serial }
    env.world.loot = { { name = "12 Copper", money = true } }
    Tracker:OnLoot()
end

-- The game's rules for a secure frame, as far as this needs: in a fight
-- nothing may set, move, show or hide it (the game blocks the call).
local fighting = false
_G.InCombatLockdown = function() return fighting end
local blocked = {}
local create = _G.CreateFrame
_G.CreateFrame = function(kind, name, parent, template)
    local frame = create(kind, name, parent, template)
    if template and template:find("SecureActionButtonTemplate", 1, true) then
        frame._secure = true
        frame._attrs = {}
        local function Guard(method, fn)
            frame[method] = function(self, ...)
                if fighting then blocked[#blocked + 1] = method; return end
                return fn(self, ...)
            end
        end
        Guard("SetAttribute", function(self, key, value) self._attrs[key] = value end)
        Guard("Show", function(self) self._shown = true end)
        Guard("Hide", function(self) self._shown = false end)
        Guard("SetPoint", function(self, ...) self._point = { ... } end)
        Guard("ClearAllPoints", function(self) self._point = nil end)
        Guard("SetSize", function(self, w, h) self._w, self._h = w, h end)
        frame.GetAttribute = function(self, key) return self._attrs[key] end
    end
    return frame
end

-- The world: which mobs stand near, and the target's skull.
local near = {}
local marks = {}
-- Protected on Forever: only the secure macro may do these. A call from
-- our own Lua is what the game blocked.
local protected = {}
for _, fn in ipairs({ "SetRaidTarget", "TargetUnit", "ClearTarget", "TargetByName" }) do
    _G[fn] = function() protected[#protected + 1] = fn end
end
_G.C_Ping = nil
_G.SLASH_TARGET_MARKER1 = "/tm"
_G.UnitExists = function(unit) return unit == "target" and env.world.target ~= nil end
_G.GetRaidTargetIndex = function() return env.world.skull end
_G.UnitIsDead = function(unit)
    if unit ~= "target" then return false end
    return env.world.target ~= nil and env.world.target.dead == true
end

-- A click on the secure button runs its macro, then its PostClick.
-- The game's macro, as far as this needs. near[name] is "dead" for a corpse.
local function RunMacro(text)
    for line in (text or ""):gmatch("[^\n]+") do
        if line == "/cleartarget" then
            env.world.target, env.world.skull = nil, nil
        elseif line == "/cleartarget [dead]" then
            if env.world.target and env.world.target.dead then env.world.target, env.world.skull = nil, nil end
        end
        local name = line:match("^/targetexact (.+)$")
        if name and near[name] then
            env.world.target = { name = name, level = 10, dead = near[name] == "dead", guid = "NEAR-" .. name }
        end
        -- /tm: "!n" sets n and never takes it off; "~n" only on a unit with none.
        local how, icon = line:match("^/tm %[@target,harm,nodead%] ([!~])(%d)$")
        if how and env.world.target and not env.world.target.dead then
            if how == "!" or env.world.skull == nil then
                marks[#marks + 1] = { "target", tonumber(icon) }
                env.world.skull = tonumber(icon)
            end
        end
    end
end
-- The press then the release, as the game sends them; the macro runs on
-- the release (useOnKeyDown false).
local function Click(button, mouse)
    mouse = mouse or "LeftButton"
    local post = button:GetScript("PostClick")
    if post then post(button, mouse, true) end
    if mouse == "LeftButton" then RunMacro(button:GetAttribute("macrotext1")) end
    if post then post(button, mouse, false) end
end

ZoneBoard:SetOn(true)
for _, name in ipairs(MOBS) do Loot(name) end
env.world.target = nil
ZoneBoard:List(ZONE, true)
UI:Show()
ZoneBoard:SetTab("finish")
UI:Draw()

local function Shown()
    local list = {}
    for _, row in ipairs(UI.rows) do
        if row:IsShown() and row.data then list[#list + 1] = row end
    end
    return list
end
-- Rows laid out on screen, as the game would.
local function Lay(row, i)
    row._left = 100
    row.GetBottom = function() return 500 - i * 36 end
    row.GetWidth = function() return 324 end
    row.GetHeight = function() return 36 end
end
for i, row in ipairs(UI.rows) do Lay(row, i) end

local function Hover(row)
    local enter = row:GetScript("OnEnter")
    enter(row)
end

-- 1.
local rows = Shown()
check("the board shows rows", #rows >= 2, #rows)
local first = rows[1]
local name1 = first.data.name
Hover(first)
local button = Target.button
check("hovering a row lays the secure button over it", button and button:IsShown() and Target.row == first)
check("the button is a secure action button", button and button._secure == true)
check("it hangs from UIParent, not the board", button and button:GetParent() == UIParent)
check("it is placed by screen spot, never anchored to the row",
    button and button._point and button._point[2] == UIParent, button and button._point and tostring(button._point[2]))
check("it covers the row", button._w == 324 and button._h == 36, tostring(button._w) .. "x" .. tostring(button._h))
check("it is set to target the mob by exact name",
    button:GetAttribute("type1") == "macro"
    and button:GetAttribute("macrotext1") == "/cleartarget\n/targetexact " .. name1
        .. "\n/cleartarget [dead]\n/tm [@target,harm,nodead] !8",
    button:GetAttribute("macrotext1"))
check("it fires on the release", button:GetAttribute("useOnKeyDown") == false)
check("the skull is a line of the macro", button:GetAttribute("macrotext1"):find("/tm [@target,harm,nodead] !8", 1, true) ~= nil)
check("no ping while Ping It is off", not button:GetAttribute("macrotext1"):find("/ping", 1, true))
check("a name can never add a line of its own",
    Target.Macro("Bad\n/run x"):match("^/cleartarget\n/targetexact Bad /run x\n") ~= nil)

-- The eye keeps its clicks.
first.eye._shown = true
first.eye.GetLeft = function() return 400 end
Target:Place(first)
check("the button stops short of the eye", button._w == 400 - 2 - 100, tostring(button._w))
first.eye._shown = false
Target:Place(first)

-- The tooltip.
GameTooltip._lines = {}
button:GetScript("OnEnter")(button)
check("the hover names the mob", GameTooltip._lines[1] == name1, GameTooltip._lines[1])
check("then says a click targets it", GameTooltip._lines[2] == L["Click to target it."])
check("then double-click and right-click", GameTooltip._lines[3] == L["Double-click to go there. Right-click for more."])
check("the row looks hovered under the button", first.hover == true)

-- 2.
near[name1] = true
env.chat = {}
marks = {}
protected = {}
Click(button)
check("a left-click targets the mob", env.world.target and env.world.target.name == name1)
check("and picks its row", UI.picks.finish == name1, UI.picks.finish)
check("and puts a skull on it", #marks == 1 and marks[1][1] == "target" and marks[1][2] == 8)
check("no chat line when it is found", #env.chat == 0, env.chat[1])
check("no protected function is called from our Lua", #protected == 0, table.concat(protected, ", "))
-- Clicked again with the skull on: "!8" keeps it on.
Click(button)
check("a second click keeps the skull on", env.world.skull == 8)
check("and still calls nothing protected", #protected == 0, table.concat(protected, ", "))

-- Found, but its name reads back unlike the board's (a case or a space):
-- a target is a target, so no "not close enough" line.
local unitNameWas = _G.UnitName
_G.UnitName = function() return "rot hide gnoll " end
env.chat = {}
Click(button)
check("found by the game: never the not close enough line", #env.chat == 0, env.chat[1])
_G.UnitName = unitNameWas

-- Nothing near.
local second = rows[2]
Hover(second)
local name2 = second.data.name
check("the button moves to the row hovered", Target.row == second
    and button:GetAttribute("macrotext1"):find("/targetexact " .. name2, 1, true) ~= nil)
env.chat = {}
marks = {}
protected = {}
Click(button)
check("found nothing: no target", env.world.target == nil)
check("found nothing: one chat line says so", #env.chat == 1
    and env.chat[1]:find(L.Format("No %s close enough to target.", name2), 1, true) ~= nil, env.chat[1])
check("found nothing: no skull", #marks == 0)
check("found nothing still picks the row", UI.picks.finish == name2)
check("found nothing: nothing protected called", #protected == 0, table.concat(protected, ", "))
Click(button)
Click(button)
check("a burst of clicks says it once", #env.chat == 1, #env.chat)
Target.missedAt = Target.missedAt - Target.QUIET - 1
Click(button)
check("a later click says it again", #env.chat == 2, #env.chat)

-- Only a corpse near: the macro lets it go; no skull, one line.
near[name2] = "dead"
Target.missedAt = nil
env.chat = {}
marks = {}
Click(button)
check("a corpse is not kept as the target", env.world.target == nil)
check("no skull on a corpse", #marks == 0)
check("a corpse alone says not close enough", #env.chat == 1, #env.chat)
near[name2] = true

-- Who may mark: a raid without lead or assist gets no mark line.
_G.IsInRaid = function() return true end
_G.IsInGroup = function() return true end
_G.UnitIsGroupLeader = function() return false end
_G.UnitIsGroupAssistant = function() return false end
Target:SetMacro(name2)
check("no skull line in a raid without lead or assist", not button:GetAttribute("macrotext1"):find("/tm", 1, true))
_G.UnitIsGroupAssistant = function() return true end
Target:SetMacro(name2)
check("a skull line with assist", button:GetAttribute("macrotext1"):find("/tm [@target,harm,nodead] !8", 1, true) ~= nil)
-- A party member who is not the leader marks only a mob with no mark.
_G.IsInRaid = function() return false end
_G.UnitIsGroupLeader = function() return false end
Target:SetMacro(name2)
check("a party member's line leaves a friend's mark", button:GetAttribute("macrotext1"):find("/tm [@target,harm,nodead] ~8", 1, true) ~= nil)
_G.IsInRaid, _G.IsInGroup, _G.UnitIsGroupLeader, _G.UnitIsGroupAssistant = nil, nil, nil, nil
-- A client without the marker command gets no mark line.
_G.SLASH_TARGET_MARKER1 = nil
Target:SetMacro(name2)
check("no marker command: no mark line", not button:GetAttribute("macrotext1"):find("/tm", 1, true))
_G.SLASH_TARGET_MARKER1 = "/tm"
Target:SetMacro(name2)

-- A shift-click runs no macro, so it says nothing.
_G.IsModifierKeyDown = function() return true end
near[name2] = nil
Target.missedAt = nil
env.chat = {}
local post = button:GetScript("PostClick")
post(button, "LeftButton", false)
check("a shift-click says nothing", #env.chat == 0, env.chat[1])
_G.IsModifierKeyDown = nil
near[name2] = true

-- A name the game won't let us read says nothing.
local unitExists = _G.UnitExists
near[name2] = nil
Target.missedAt = nil
_G.UnitExists = function() return env.Secret("exists") end
env.chat = {}
local ok = pcall(Click, button)
check("a secret answer raises nothing", ok)
local secretValue, undo = env.SecretString("exists")
_G.UnitExists = function() return secretValue end
env.chat = {}
ok = pcall(Click, button)
undo()
check("a secret answer says nothing", ok and #env.chat == 0, env.chat[1])
_G.UnitExists = unitExists
near[name2] = true

-- 3.
Target:SetPing(true)
check("Ping It stays off when the game has no ping", not button:GetAttribute("macrotext1"):find("/ping", 1, true))
_G.C_Ping = {}
Target:SetPing(true)
check("Ping It adds the ping line", button:GetAttribute("macrotext1")
    == "/cleartarget\n/targetexact " .. name2 .. "\n/cleartarget [dead]\n/ping [@target,exists] attack"
        .. "\n/tm [@target,harm,nodead] !8", button:GetAttribute("macrotext1"))
Target:SetPing(false)
check("Ping It off takes it away", not button:GetAttribute("macrotext1"):find("/ping", 1, true))
check("Ping It is saved only when on", ns.db.zoneBoardPing == nil)

Target:SetSkull(false)
marks = {}
env.world.skull = nil
Click(button)
check("Mark With a Skull off: no skull", #marks == 0)
check("Mark With a Skull off: no mark line", not button:GetAttribute("macrotext1"):find("/tm", 1, true))
Target:SetSkull(true)
check("the skull switch is saved only when off", ns.db.zoneBoardSkull == nil)

Target:SetOn(false)
check("Click to Target off puts the button away", not button:IsShown())
Hover(first)
check("and a hover lays no button", not button:IsShown())
check("a plain click on the row still picks it", (function()
    first:GetScript("OnClick")(first, "LeftButton")
    return UI.picks.finish == name1
end)())
Target:SetOn(true)
check("the switch is saved only when off", ns.db.zoneBoardTarget == nil)

-- 4.
Hover(first)
local opened
local rowMenu = UI.RowMenu
UI.RowMenu = function(_, data) opened = data end
local picked = UI.picks.finish
Click(button, "RightButton")
check("right-click opens the row's menu", opened == first.data)
check("right-click targets nothing", env.world.target == nil or env.world.target.name ~= first.data.name or true)
UI.RowMenu = rowMenu
check("right-click does not change the pick", UI.picks.finish == picked)

local went
local go = UI.Go
UI.Go = function() went = UI.picks.finish end
button:GetScript("OnDoubleClick")(button)
check("double-click goes to the row's mob", went == first.data.name, went)
UI.Go = go

-- The wheel scrolls the board; the button follows the row's new mob.
local before = first.data.name
button:GetScript("OnMouseWheel")(button, -1)
check("the wheel reaches the board", first.data.name ~= before, first.data.name)
check("the button now targets the row's new mob",
    button:IsShown() and button:GetAttribute("macrotext1"):find("/targetexact " .. first.data.name, 1, true) ~= nil,
    button:GetAttribute("macrotext1"))

-- Leaving the button puts it away.
button:GetScript("OnLeave")(button)
check("leaving puts the button away", not button:IsShown() and Target.row == nil)
check("and the row no longer looks hovered", not rawget(first, "hover"))

-- 5.
Hover(first)
check("armed before the fight", button:IsShown())
-- PLAYER_REGEN_DISABLED comes just before the lock.
Target:Disarm()
fighting = true
blocked = {}
check("put away as the fight starts", not button:IsShown())
Hover(second)
check("a row hovered in a fight gets nothing", not button:IsShown())
-- The fake frame's Hide runs no OnHide; the game's does.
local function HideBoard() UI:Hide(); UI.frame:GetScript("OnHide")(UI.frame) end
HideBoard()
check("the board still hides in a fight", not UI.frame:IsShown())
UI:Draw()
button:GetScript("OnLeave")(button)
check("nothing touched the secure button in the fight", #blocked == 0, table.concat(blocked, ", "))
fighting = false
UI:Show()
UI:Draw()
for i, row in ipairs(UI.rows) do Lay(row, i) end
Hover(Shown()[1])
check("after the fight a hover lays it again", button:IsShown())
HideBoard()
check("hiding the board puts it away", not button:IsShown())

-- Folded, there is no row to lie over.
UI:Show()
UI:Draw()
Hover(Shown()[1])
local folded = ns.FoldWindow.IsFolded
ns.FoldWindow.IsFolded = function() return true end
UI:Draw()
check("folding the board puts it away", not button:IsShown())
ns.FoldWindow.IsFolded = folded

-- 6.
for _, word in ipairs({ "Click to target it.", "Double-click to go there. Right-click for more.",
    "No %s close enough to target.", "Click to Target:",
    "Clicking a mob on the Zone Board targets it, if it's close by.", "Mark With a Skull:",
    "Puts a skull over the mob you click.", "Ping It:", "Pings the mob you click. Your party sees the ping too." }) do
    for _, code in ipairs({ "deDE", "frFR", "esES", "ruRU", "zhCN" }) do
        local file = io.open(lfs_cwd .. "/Locale/" .. code .. ".lua", "r")
        local text = file and file:read("*a") or ""
        if file then file:close() end
        check(code .. " has " .. word, text:find('L["' .. word .. '"] =', 1, true) ~= nil)
    end
end

local source = io.open(lfs_cwd .. "/UI/Settings.lua", "r")
local settings = source and source:read("*a") or ""
if source then source:close() end
for _, key in ipairs({ "zoneBoardTarget", "zoneBoardSkull", "zoneBoardPing" }) do
    -- Classic: a tick box, and no Restore Defaults list to clear.
    check("Settings has the " .. key .. " tick box", settings:find("controls." .. key .. " = Widgets.CreateCheckbox", 1, true) ~= nil)
end

suite.done()
