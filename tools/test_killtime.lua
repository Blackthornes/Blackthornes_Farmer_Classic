-- Kill Time: how long this character takes to kill a mob (Logic/KillTime.lua).
--
-- What matters: each mob is timed from when it joins the fight to its
-- death; the time shows after 5 fights, grey "2 of 5 fights" before; party
-- fights and pulls straight after a kill count; raids, instances, a mob
-- already on you when picked, a switch to another mob, a mob another player
-- tapped and your own death are left out; nothing is saved
-- when the character's GUID can't be read; each character keeps its own;
-- the tooltip line follows its Off, Shift or Always stepper; Rankings sorts
-- by it with blanks last.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("killtime")

local ns = env.Load({ ui = true })
local KillTime = ns.KillTime

local now = 1000
_G.GetTime = function() return now end
_G.UnitCanAttack = function(_, unit) return unit == "target" end
-- nil when a test mob doesn't say: the client won't tell.
_G.UnitAffectingCombat = function(unit)
    if unit == "target" and env.world.target then return env.world.target.inCombat end
    return nil
end

KillTime:OnEnable()
local fire = ns.eventFrame:GetScript("OnEvent")

local serial = 0
local function NewMob(name)
    serial = serial + 1
    env.world.target = {
        name = name or "Worg", level = 11, dead = false, isPlayer = false,
        guid = ("Creature-0-1-2-3-%d-%08d"):format(1765, serial),
    }
    return env.world.target
end

--- One fight: combat starts with `mob` targeted, it dies after `seconds`,
--- and combat ends `after` seconds later.
local function Fight(seconds, opts)
    opts = opts or {}
    local mob = NewMob(opts.name)
    mob.inCombat = true
    fire(ns.eventFrame, "PLAYER_REGEN_DISABLED")
    if opts.during then opts.during(mob) end
    now = now + seconds
    mob.dead = true
    if not opts.noHealth then KillTime:OnHealth("target") end
    now = now + (opts.after or 0.2)
    fire(ns.eventFrame, "PLAYER_REGEN_ENABLED")
    now = now + 30
end

local function Kept(name)
    local n, seconds = KillTime:For(name or "Worg")
    return n, seconds
end

-- Text.
suite.check("under a minute says seconds", KillTime.Text(14) == "14 sec", KillTime.Text(14))
suite.check("past a minute says both", KillTime.Text(72) == "1 min 12 sec", KillTime.Text(72))
suite.check("a whole minute says minutes", KillTime.Text(120) == "2 min", KillTime.Text(120))
suite.check("never 0 sec", KillTime.Text(0.2) == "1 sec")

-- Nothing before the first fight.
suite.check("no line before any fight", KillTime:Line("Worg") == nil)

-- Two fights: grey, counting toward 5.
Fight(14); Fight(14)
local line, grey = KillTime:Line("Worg")
suite.check("two fights count toward five", line == "Kill Time: 2 of 5 fights", line)
suite.check("and the line is grey", grey == true)
suite.check("no time to sort by yet", KillTime:Seconds("Worg") == nil)

-- Five fights: the time.
Fight(14); Fight(14); Fight(14)
line, grey = KillTime:Line("Worg")
suite.check("five fights show the time", line == "Kill Time: 14 sec", line)
suite.check("in plain white", grey == false)
local saved = ns.db.killTime and ns.db.killTime["Player-1-Blackthornes"]
suite.check("kept under the character's GUID", type(saved) == "table" and saved.Worg ~= nil)

-- Counted: a friend in your party (found 2026-12-05: every fight with a
-- friend was left out, so the column stayed blank).
local n = Kept()
_G.IsInGroup = function() return true end
Fight(14)
_G.IsInGroup = nil
suite.check("a fight with a friend in your party counts", Kept() == n + 1)
n = Kept()

-- Left out: a raid.
_G.IsInGroup = function() return true end
_G.IsInRaid = function() return true end
Fight(40)
_G.IsInGroup, _G.IsInRaid = nil, nil
suite.check("a raid fight is left out", Kept() == n)

-- Left out: a dungeon.
_G.IsInInstance = function() return true, "party" end
Fight(40)
_G.IsInInstance = nil
suite.check("a dungeon fight is left out", Kept() == n)

-- Counted: still in combat after the mob died (the pet or a friend is on
-- the next one).
Fight(14, { after = 6 })
suite.check("staying in combat after the kill still counts", Kept() == n + 1)
n = Kept()

-- Counted: a chain of pulls without leaving combat (found 2026-12-05: only
-- the last mob before combat ended could count, and mostly none did).
do
    local before = Kept("Basilisk")
    local first = NewMob("Basilisk")
    first.inCombat = true
    fire(ns.eventFrame, "PLAYER_REGEN_DISABLED")
    now = now + 12
    first.dead = true
    KillTime:Check()
    -- The next one, picked while still in combat and not yet pulled.
    now = now + 3
    local second = NewMob("Basilisk")
    second.inCombat = false
    fire(ns.eventFrame, "PLAYER_TARGET_CHANGED")
    now = now + 2
    second.inCombat = true
    KillTime:Check()
    now = now + 12
    second.dead = true
    KillTime:Check()
    -- One already on you when picked can't be timed.
    local third = NewMob("Basilisk")
    third.inCombat = true
    fire(ns.eventFrame, "PLAYER_TARGET_CHANGED")
    now = now + 5
    third.dead = true
    KillTime:Check()
    now = now + 0.2
    fire(ns.eventFrame, "PLAYER_REGEN_ENABLED")
    now = now + 30
    local count, _ = Kept("Basilisk")
    suite.check("each mob in a chain of pulls counts", count == before + 2, tostring(count))
    local kept = ns.db.killTime["Player-1-Blackthornes"].Basilisk
    suite.check("timed from its pull, not from when combat began", kept and math.abs(kept.avg - 12) < 0.01,
        kept and tostring(kept.avg))
end

-- Left out: switching to another live mob mid-fight.
Fight(40, { during = function()
    NewMob("Worg").inCombat = true
    fire(ns.eventFrame, "PLAYER_TARGET_CHANGED")
end })
suite.check("switching to another mob leaves it out", Kept() == n)

-- Left out: a mob another player tagged first.
_G.UnitIsTapDenied = function() return true end
Fight(40)
_G.UnitIsTapDenied = nil
suite.check("another player's mob is left out", Kept() == n)

-- Left out: you died.
_G.UnitIsDeadOrGhost = function(unit) return unit == "player" end
Fight(40)
_G.UnitIsDeadOrGhost = nil
suite.check("a fight you died in is left out", Kept() == n)

-- Left out: a fight that never ended in a death.
local mob = NewMob()
fire(ns.eventFrame, "PLAYER_REGEN_DISABLED")
now = now + 20
fire(ns.eventFrame, "PLAYER_REGEN_ENABLED")
suite.check("a mob that got away is left out", Kept() == n)

-- No health event heard: the end of combat times it.
Fight(14, { noHealth = true })
suite.check("without the health event the end of combat times it", Kept() == n + 1)
local _, seconds = Kept()
suite.check("and the time stays near", seconds and math.abs(seconds - 14) < 0.5, seconds)

-- The mob is targeted after combat starts (it pulled you).
do
    local before = Kept("Plainstrider")
    env.world.target = nil
    fire(ns.eventFrame, "PLAYER_REGEN_DISABLED")
    local strider = NewMob("Plainstrider")
    fire(ns.eventFrame, "PLAYER_TARGET_CHANGED")
    now = now + 10
    strider.dead = true
    KillTime:OnHealth("target")
    fire(ns.eventFrame, "PLAYER_REGEN_ENABLED")
    suite.check("a mob targeted after the pull still counts", Kept("Plainstrider") == before + 1)
end

-- A GUID the client won't read: nothing saved.
do
    ns.Goals.me = nil
    local guid = _G.UnitGUID
    _G.UnitGUID = function(unit)
        if unit == "player" then return env.Secret("guid") end
        return guid(unit)
    end
    local before = ns.db.killTime and ns.db.killTime.Wolf
    Fight(10, { name = "Wolf" })
    _G.UnitGUID = guid
    ns.Goals.me = nil
    local any = false
    for _, mobs in pairs(ns.db.killTime) do
        if type(mobs) == "table" and mobs.Wolf then any = true end
    end
    suite.check("nothing is saved when the GUID can't be read", not any and before == nil)
end

-- Each character keeps its own.
do
    local name = _G.UnitName
    _G.UnitName = function(unit)
        if unit == "player" then return "Altie" end
        return name(unit)
    end
    ns.Goals.me = nil
    suite.check("another character starts with nothing", KillTime:Line("Worg") == nil)
    Fight(30)
    _G.UnitName = name
    ns.Goals.me = nil
    local _, mine = Kept()
    suite.check("and its fights leave yours alone", mine and math.abs(mine - 14) < 0.5, mine)
end

-- A long fight.
for _ = 1, 5 do Fight(72, { name = "Elder Shadowhorn Stag" }) end
suite.check("a long fight says minutes and seconds",
    KillTime:Line("Elder Shadowhorn Stag") == "Kill Time: 1 min 12 sec", KillTime:Line("Elder Shadowhorn Stag"))

--------------------------------------------------------------------------------
-- The tooltip line
--------------------------------------------------------------------------------

local KillTooltip = ns.KillTooltip
local hovered
local unitName, unitGuid = _G.UnitName, _G.UnitGUID
_G.UnitName = function(unit)
    if unit == "mouseover" then return hovered.name end
    return unitName(unit)
end
_G.UnitGUID = function(unit)
    if unit == "mouseover" then return hovered.guid end
    return unitGuid(unit)
end
_G.UnitCanAttack = function(_, unit) return unit == "target" or unit == "mouseover" end
_G.UnitIsPlayer = function() return false end

local function Hover(name)
    serial = serial + 1
    hovered = { name = name, guid = ("Creature-0-1-2-3-%d-%08d"):format(1765, serial) }
    local tooltip = {
        _lines = {}, _colors = {},
        AddLine = function(self, text, r, g, b) self._lines[#self._lines + 1] = text; self._colors[#self._lines] = { r, g, b } end,
        AddDoubleLine = function() end,
        NumLines = function(self) return #self._lines end,
        GetUnit = function() return hovered.name, "mouseover" end,
        Show = function() end,
    }
    _G.GameTooltip = tooltip
    KillTooltip:OnTooltip(tooltip, { guid = hovered.guid })
    return tooltip._lines
end

local function Has(lines, text)
    for _, line in ipairs(lines) do if line == text then return true end end
    return false
end

suite.check("the tooltip shows the time", Has(Hover("Worg"), "Kill Time: 14 sec"))
suite.check("on by default", ns.DEFAULTS.killTimeTooltip == true)

ns.SettingsUI:Show()
local stepper = ns.SettingsUI.controls.killTime
suite.check("the Settings row is there", stepper ~= nil)
stepper:SetValue(0)
suite.check("Off takes the line away", not Has(Hover("Worg"), "Kill Time: 14 sec"))
suite.check("and keeps the kill count", ns.db.killTimeTooltip == false and ns.db.killTooltip ~= false)
stepper:SetValue(1)
suite.check("Shift holds the line back", not Has(Hover("Worg"), "Kill Time: 14 sec"))
local shiftDown = _G.IsShiftKeyDown
_G.IsShiftKeyDown = function() return true end
suite.check("and shows it with Shift held", Has(Hover("Worg"), "Kill Time: 14 sec"))
_G.IsShiftKeyDown = shiftDown
stepper:SetValue(2)
suite.check("Always brings it back", Has(Hover("Worg"), "Kill Time: 14 sec"))

--------------------------------------------------------------------------------
-- Rankings
--------------------------------------------------------------------------------

local RankingsUI = ns.RankingsUI
ns.db.rankingsSort = { key = "killTime", ascending = true }
local sorted = RankingsUI:SortEntries({
    { mob = "Plainstrider" }, { mob = "Elder Shadowhorn Stag" }, { mob = "Worg" },
})
suite.check("Rankings sorts fastest first", sorted[1].mob == "Worg" and sorted[2].mob == "Elder Shadowhorn Stag",
    sorted[1].mob)
suite.check("and mobs short of 5 fights go last", sorted[3].mob == "Plainstrider")
ns.db.rankingsSort = nil

-- A mob killed in a second zone gets a line for each zone (Tracker:IsSplit),
-- and its key changes from its name to the zone's. Its time comes along: it
-- used to go blank and count again from 0 of 5 (found 2026-12-04).
do
    local me = KillTime:Me()
    for _ = 1, 5 do KillTime:Record(me, "Moor Cat", 12) end
    suite.check("the cat's time shows under its name", KillTime:Seconds("Moor Cat") == 12)
    local mob = ns.Tracker:GetMob("Moor Cat")
    mob.kills = 6
    mob.zones = { ["Silverpine Forest"] = { kills = 5 }, ["Hillsbrad Foothills"] = { kills = 1 } }
    local here = ns.Tracker.ZoneKey("Moor Cat", "Silverpine Forest")
    local there = ns.Tracker.ZoneKey("Moor Cat", "Hillsbrad Foothills")
    suite.check("the cat is split by zone now", ns.Tracker:IsSplit("Moor Cat"))
    suite.check("its time shows on the first zone's line", KillTime:Seconds(here) == 12, tostring(KillTime:Seconds(here)))
    suite.check("and on the second zone's line", KillTime:Seconds(there) == 12)
    suite.check("the tooltip line is the time, not a count",
        (KillTime:Line(here)) == "Kill Time: 12 sec", tostring((KillTime:Line(here))))
    -- A new fight in one zone carries on from the kept time.
    KillTime:Record(me, there, 18)
    local n, seconds = KillTime:For(there)
    suite.check("a new fight there carries on from it", n == 6 and seconds == 13, tostring(n) .. " " .. tostring(seconds))
    suite.check("the other zone keeps the time it had", KillTime:Seconds(here) == 12)
    suite.check("the name's own record is left as it was", ns.db.killTime[me]["Moor Cat"].n == 5)
end

suite.done()
