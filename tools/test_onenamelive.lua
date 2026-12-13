-- A mob's other name, read off a live mob (2026-12-10).
--
-- What matters: since one mob ID keeps one name (tools/test_onename.lua),
-- a German client's loot of "Defias-Schurkin" goes under "Defias-Schurke".
-- Everything that reads a live mob's name must read it the same way: the
-- tooltip and nameplate count, New Goal's pick, a kill goal already set on
-- the other name, Kill Time, the kill's XP and the Zone Board's click to
-- target. An English client reads names as before, and a name two mobs
-- share is never taken for one of them.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("onenamelive")

local ns = env.Load({ ui = true })
local Harvest, Tracker = ns.Harvest, ns.Tracker
Harvest:OnEnable()
Tracker:OnEnable()
local fire = ns.eventFrame:GetScript("OnEvent")

_G.GetRealZoneText = function() return "Westfall" end
_G.GetSubZoneText = function() return "" end
_G.UnitCanAttack = function() return true end
_G.UnitExists = function(unit) return unit == "target" and env.world.target ~= nil end

local ROGUE = 6866
local serial = 0
local function Guid(npcID)
    serial = serial + 1
    return ("Creature-0-4621-0-76516-%d-0000AA%04d"):format(npcID, serial)
end
local function Loot(name, npcID)
    env.world.target = { name = name, level = 15, dead = true, isPlayer = false, guid = Guid(npcID) }
    env.world.loot = { { name = "Linen Cloth", id = 2589 } }
    Harvest.lootReading = nil
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
end
local function Live(name, npcID)
    env.world.target = { name = name, level = 15, dead = false, isPlayer = false, guid = Guid(npcID) }
end

--------------------------------------------------------------------------------
-- English: names read as the client gives them
--------------------------------------------------------------------------------

Live("Defias Rogue", ROGUE)
suite.check("English: the tooltip reads the client's name",
    ns.KillTooltip:MobName("target", env.world.target.guid) == "Defias Rogue")
suite.check("English: one name targets one name", ns.ZoneBoardTarget.Macro("Defias Rogue")
    == "/cleartarget\n/targetexact Defias Rogue\n/cleartarget [dead]",
    ns.ZoneBoardTarget.Macro("Defias Rogue"))

--------------------------------------------------------------------------------
-- German: the first name seen is kept, the second read as it
--------------------------------------------------------------------------------

_G.GetLocale = function() return "deDE" end
for _ = 1, 12 do Loot("Defias-Schurke", ROGUE) end
for _ = 1, 12 do Loot("Defias-Schurkin", ROGUE) end
suite.check("every kill is kept under the first name", ns.db.tracker.mobs["Defias-Schurke"].kills == 24)

-- The tooltip and the nameplate count.
Live("Defias-Schurkin", ROGUE)
local KT = ns.KillTooltip
local name = KT:MobName("target", env.world.target.guid)
suite.check("the tooltip reads the other name as the kept one", name == "Defias-Schurke", name)
suite.check("so it shows every kill", KT:LineFor(KT.KeyHere(name or "")) == "Kills: 24",
    KT:LineFor(KT.KeyHere(name or "")))
local plate = ns.KillPlates:Read("target")
suite.check("and so does the nameplate", plate == "Defias-Schurke", plate)

-- Kill Time.
local _, key = ns.KillTime:Target()
suite.check("Kill Time times it under the kept name", key == "Defias-Schurke", key)

-- New Goal starts on the target, by the kept name, and counts it.
local choices = ns.KillGoalUI.Choices()
suite.check("New Goal offers the target by the kept name", choices[2] == "Defias-Schurke", choices[2])
ns.KillGoal:Start(10, choices[2])
Loot("Defias-Schurkin", ROGUE)
suite.check("that goal counts the other name's kill", ns.KillGoal:Current().have == 1, ns.KillGoal:Current().have)

-- A goal already set on the other name counts both.
ns.KillGoal:Start(10, "Defias-Schurkin")
Loot("Defias-Schurkin", ROGUE)
Loot("Defias-Schurke", ROGUE)
suite.check("a goal set on the other name counts every kill", ns.KillGoal:Current().have == 2,
    ns.KillGoal:Current().have)
ns.KillGoal:Start(10, "defias-schurkin")
Loot("Defias-Schurkin", ROGUE)
suite.check("whatever its capitals", ns.KillGoal:Current().have == 1, ns.KillGoal:Current().have)
ns.KillGoal:Start(10, "Kobold-Minenarbeiter")
Loot("Defias-Schurkin", ROGUE)
suite.check("a goal on another mob counts none of them", ns.KillGoal:Current().have == 0,
    ns.KillGoal:Current().have)
ns.KillGoal:Stop()

-- The kill's XP line names the mob as the client does.
ns.XP.session = ns.XP.session or { started = 0, gained = 0, kills = 0, killXP = 0, quests = 0, questXP = 0,
    banked = 0, bankedTime = 0 }
pcall(ns.XP.Killed, ns.XP, "Defias-Schurkin", 120, 0)
suite.check("the kill's XP goes to the kept name", ns.XP.mobs["Defias-Schurke"] ~= nil
    and ns.XP.mobs["Defias-Schurkin"] == nil)

-- The Zone Board's click targets both names, the kept one first.
local macro = ns.ZoneBoardTarget.Macro("Defias-Schurke")
suite.check("click to target tries the kept name first", macro:find("/targetexact Defias-Schurke\n", 1, true) ~= nil, macro)
suite.check("then the other name, when nothing was found", macro:find(
    "/cleartarget [dead]\n/targetexact [noexists] Defias-Schurkin\n/cleartarget [dead]", 1, true) ~= nil, macro)

--------------------------------------------------------------------------------
-- A name two mobs share is left alone
--------------------------------------------------------------------------------

-- Wolf 1 was seen first as "Grauer Wolf", then as "Graue Wölfin"; wolf 3 is
-- kept as "Graue Wölfin" itself.
Loot("Grauer Wolf", 1)
Loot("Graue Wölfin", 1)
Loot("Graue Wölfin", 3)
suite.check("a name another mob keeps stays itself", Harvest:KeptNameOf("Graue Wölfin") == "Graue Wölfin",
    Harvest:KeptNameOf("Graue Wölfin"))
Live("Graue Wölfin", 3)
suite.check("so its own tooltip reads it", KT:MobName("target", env.world.target.guid) == "Graue Wölfin")
Live("Graue Wölfin", 1)
suite.check("and the first wolf's reads its kept name", KT:MobName("target", env.world.target.guid) == "Grauer Wolf")

suite.done()
