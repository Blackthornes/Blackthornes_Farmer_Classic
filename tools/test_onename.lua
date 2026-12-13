-- One mob ID, two names (2026-12-09).
--
-- What matters: a German client names one mob ID two ways, by gender
-- ("Defias-Schurke" and "Defias-Schurkin"). Its kills and loot are kept
-- under one name and add up; a mob already split is put back together at
-- login, with nothing dropped; a name two IDs share is left alone; and an
-- English client keeps nothing new.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("onename")

local ns = env.Load({ ui = true })
local Harvest, Tracker = ns.Harvest, ns.Tracker
Harvest:OnEnable()
Tracker:OnEnable()
local fire = ns.eventFrame:GetScript("OnEvent")

_G.GetRealZoneText = function() return "Westfall" end
_G.GetSubZoneText = function() return "" end

local serial = 0
local function Loot(name, npcID, items)
    serial = serial + 1
    env.world.target = { name = name, level = 15, dead = true, isPlayer = false,
        guid = ("Creature-0-4621-0-76516-%d-0000AA%04d"):format(npcID, serial) }
    env.world.loot = items or {}
    Harvest.lootReading = nil
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
end

local LINEN = { name = "Linen Cloth", id = 2589 }
local ROGUE = 6866
ns.NPC_NAMES[ROGUE] = "Defias Rogue"

--------------------------------------------------------------------------------
-- English: nothing new is kept
--------------------------------------------------------------------------------

Loot("Defias Rogue", ROGUE, { LINEN })
suite.check("English: the kill counts", ns.db.tracker.mobs["Defias Rogue"].kills == 1)
suite.check("English: no name is kept by ID", ns.db.npcOneName == nil)

--------------------------------------------------------------------------------
-- German: both names count as one mob
--------------------------------------------------------------------------------

_G.GetLocale = function() return "deDE" end

Loot("Defias-Schurke", ROGUE, { LINEN })
Loot("Defias-Schurkin", ROGUE, { LINEN })
Loot("Defias-Schurkin", ROGUE, {})

local mobs = ns.db.tracker.mobs
suite.check("one line for the mob", mobs["Defias-Schurkin"] == nil)
suite.check("with every kill", mobs["Defias-Schurke"] and mobs["Defias-Schurke"].kills == 3,
    mobs["Defias-Schurke"] and mobs["Defias-Schurke"].kills)
suite.check("and every drop", mobs["Defias-Schurke"] and mobs["Defias-Schurke"].items["Linen Cloth"] == 2)
local record = Harvest.records["Defias-Schurke|Westfall|"]
suite.check("one drop record", Harvest.records["Defias-Schurkin|Westfall|"] == nil)
suite.check("with every corpse", record and record.corpses == 3, record and record.corpses)
suite.check("the name is kept for the language", ns.db.npcOneName.deDE[ROGUE] == "Defias-Schurke")

--------------------------------------------------------------------------------
-- Already split before the fix: put back together at login
--------------------------------------------------------------------------------

local THUG = 449
local function Record(mob, npc, corpses, linen)
    Harvest.records[mob .. "|Westfall|"] = { mob = mob, zone = "Westfall", corpses = corpses, npc = npc,
        minLevel = 14, maxLevel = 15,
        items = { ["Linen Cloth"] = { name = "Linen Cloth", id = 2589, corpses = linen, count = linen } } }
end
Record("Defias-Schläger", THUG, 10, 4)
Record("Defias-Schlägerin", THUG, 30, 9)
mobs["Defias-Schläger"] = { kills = 10, copper = 100, coinKills = 10, items = { ["Linen Cloth"] = 4 },
    qty = {}, stacks = {}, places = { Westfall = 10 } }
mobs["Defias-Schlägerin"] = { kills = 30, copper = 300, coinKills = 30, items = { ["Linen Cloth"] = 9 },
    qty = {}, stacks = {}, places = { Westfall = 30 } }

-- One name two IDs share: its kills can't be told apart.
Record("Grauer Wolf", 1, 5, 0)
Harvest.records["Grauer Wolf|Elwynn|"] = { mob = "Grauer Wolf", zone = "Elwynn", corpses = 2, npc = 2, items = {} }
Record("Graue Wölfin", 1, 3, 0)
mobs["Grauer Wolf"] = { kills = 7, copper = 0, coinKills = 7, items = {}, qty = {}, stacks = {}, places = {} }
mobs["Graue Wölfin"] = { kills = 3, copper = 0, coinKills = 3, items = {}, qty = {}, stacks = {}, places = {} }

Harvest:OneNamePerMob()

local thug = mobs["Defias-Schlägerin"]
suite.check("the name with more kills is kept", mobs["Defias-Schläger"] == nil and thug ~= nil)
suite.check("the kills add up", thug and thug.kills == 40, thug and thug.kills)
suite.check("so do coin and drops", thug and thug.copper == 400 and thug.items["Linen Cloth"] == 13)
suite.check("and places", thug and thug.places.Westfall == 40)
local merged = Harvest.records["Defias-Schlägerin|Westfall|"]
suite.check("the drop records add up", Harvest.records["Defias-Schläger|Westfall|"] == nil
    and merged and merged.corpses == 40 and merged.items["Linen Cloth"].count == 13)
suite.check("new kills go to the kept name", ns.db.npcOneName.deDE[THUG] == "Defias-Schlägerin")
suite.check("the name put back is kept as its other name",
    type(ns.db.npcOtherNames) == "table" and type(ns.db.npcOtherNames.deDE) == "table"
    and type(ns.db.npcOtherNames.deDE[THUG]) == "table" and ns.db.npcOtherNames.deDE[THUG]["Defias-Schläger"] == true)
Loot("Defias-Schläger", THUG, {})
suite.check("so the next one adds to it", thug.kills == 41 and mobs["Defias-Schläger"] == nil, thug.kills)

suite.check("a name two IDs share keeps its kills", mobs["Grauer Wolf"].kills == 7)
suite.check("so its other name stays apart", mobs["Graue Wölfin"].kills == 3)

suite.check("a name kept from an English client stays as it is",
    mobs["Defias Rogue"] and mobs["Defias Rogue"].kills == 1 and Harvest.records["Defias Rogue|Westfall|"] ~= nil)
suite.check("the first mob is still one line", mobs["Defias-Schurke"].kills == 3 and mobs["Defias-Schurkin"] == nil)

suite.done()
