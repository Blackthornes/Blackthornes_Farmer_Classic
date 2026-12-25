-- Veins whose cast was lost before their loot came.
--
-- The owner's report, 2026-12-21: iron he had just mined was not marked on
-- the map or minimap. His save counted the gathers but as something opened
-- (Logic/Containers.lua), which marks no spot: a vein takes several strikes,
-- and a second click whose cast failed, or another spell sent before the
-- loot window, made Gathering forget the strike that did go through.
--
-- What matters: such a window is still the vein's, with its spot, its pace
-- and its kind; a chest or a corpse never becomes a node; and a strike whose
-- name was lost takes the vein's name, never a second "Mineral vein" marker.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("lostcast")

local clock = 1000
local ns = env.Load({ ui = true })
local Gathering, Containers, Tracker = ns.Gathering, ns.Containers, ns.Tracker

_G.GetTime = function() return clock end

ns.Harvest:OnEnable()
Tracker:OnEnable()
ns.Fishing:OnEnable()
Gathering:OnEnable()
Containers:OnEnable()

local fire = ns.eventFrame:GetScript("OnEvent")
local function Fire(event, ...) fire(ns.eventFrame, event, ...) end

local MINING, AUTO_SHOT = 2575, 75
local IRON = { name = "Iron Ore", id = 2772 }
local COPPER = { name = "Copper Ore", id = 2770 }
local LINEN = { name = "Linen Cloth", id = 2589 }

-- Where the player stands, and the object the interact key picks.
local here = { x = 0.11, y = 0.35 }
ns.Harvest.PlayerMapPosition = function() return 1441, here.x, here.y end

local soft
local realGUID, realName = _G.UnitGUID, _G.UnitName
_G.UnitGUID = function(unit)
    if unit == "softinteract" then return soft and soft.guid end
    return realGUID(unit)
end
_G.UnitName = function(unit)
    if unit == "softinteract" then return soft and soft.name end
    return realName(unit)
end

local source
_G.GetLootSourceInfo = function() return source, 1 end

local casts, objects = 0, 0
local function Send(spell, target)
    casts = casts + 1
    local id = "Cast-" .. casts
    Fire("UNIT_SPELLCAST_SENT", "player", target, id, spell)
    return id
end

--- Face a new object called `name`, standing somewhere new.
local function Face(name)
    objects = objects + 1
    here.x = here.x + 0.05
    soft = { name = name, guid = "GameObject-0-1-2-3-1735-" .. objects }
    source = soft.guid
end

local function Loot(items)
    env.world.loot = items
    Fire("LOOT_READY")
    Fire("LOOT_OPENED")
    Fire("LOOT_CLOSED")
end

local function Spots() return #Gathering:Spots() end
local function Last() return Gathering:Spots()[Spots()] end

env.world.zone, env.world.subZone = "Thousand Needles", "Highperch"
env.world.target = nil

-- A second click on the vein: its cast fails before the first one's loot.
Face("Iron Deposit")
local id = Send(MINING, "Iron Deposit")
clock = clock + 2
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
local second = Send(MINING, "Iron Deposit")
Fire("UNIT_SPELLCAST_FAILED", "player", second, MINING)
Loot({ IRON })
suite.check("a vein clicked twice is marked", Spots() == 1, Spots())
suite.check("by its name", Last() and Last().node == "Iron Deposit", Last() and Last().node)
suite.check("as ore", Last() and Last().kind == "ore", Last() and Last().kind)
suite.check("with its icon", Last() and Last().item == 2772, Last() and Last().item)
local key = Gathering.NodeKey("Thousand Needles", "Highperch", "Iron Deposit")
local node = Gathering:Store()[key]
suite.check("counted once", node and node.gathers == 1, node and node.gathers)
suite.check("as ore, not something opened", node and node.kind == "ore", node and node.kind)
suite.check("the gather ends with its window", not Gathering:IsGathering())

-- Another spell sent between the strike and its loot.
clock = clock + 30
Face("Iron Deposit")
id = Send(MINING, "Iron Deposit")
clock = clock + 2
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
Send(AUTO_SHOT, "Highperch Wyvern")
Loot({ IRON })
suite.check("a shot fired before the loot: still marked", Spots() == 2, Spots())
suite.check("and counted", node and node.gathers == 2, node and node.gathers)

-- The strike's name lost: the window names the vein.
clock = clock + 30
Face("Copper Vein")
id = Send(MINING, "Copper Vein")
second = Send(MINING, "Copper Vein")
Fire("UNIT_SPELLCAST_FAILED", "player", second, MINING)
clock = clock + 2
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
Loot({ COPPER })
suite.check("a strike with no name takes the vein's", Last() and Last().node == "Copper Vein",
    Last() and Last().node)

-- The same two, on a client that names no object to interact with.
for _, other in ipairs({ AUTO_SHOT, MINING }) do
    clock = clock + 30
    Face("Tin Vein")
    soft = nil
    local had = Spots()
    id = Send(MINING, "Tin Vein")
    if other == MINING then
        for _ = 1, 3 do
            second = Send(MINING, "Tin Vein")
            Fire("UNIT_SPELLCAST_FAILED", "player", second, MINING)
        end
    end
    clock = clock + 2
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
    if other == AUTO_SHOT then Send(AUTO_SHOT, "Highperch Wyvern") end
    Loot({ IRON })
    suite.check("no object named: the strike is marked", Spots() == had + 1, Spots())
    suite.check("by the vein's name", Last().node == "Tin Vein", Last().node)
end

-- A vein Farmer has no record of: the strike says it is ore.
clock = clock + 30
Face("Strange Lode")
id = Send(MINING, "Strange Lode")
clock = clock + 2
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
Send(AUTO_SHOT, "Highperch Wyvern")
Loot({ IRON })
suite.check("a vein not known yet is marked", Last().node == "Strange Lode" and Last().kind == "ore",
    Last().node)

-- A chest opened by hand while the interact key picks a vein beside it.
clock = clock + 30
Face("Iron Deposit")
source = "GameObject-0-1-2-3-2843-77"
do
    local had, gathers = Spots(), node.gathers
    local linen = node.items["Linen Cloth"]
    Send(6478, "Battered Chest")
    Loot({ LINEN })
    suite.check("a chest beside a vein marks no vein", Spots() == had, Spots())
    local pace = ns.db.gathering.pace["Thousand Needles|Iron Deposit"]
    suite.check("nor goes in the vein's pace", pace and pace.items["Linen Cloth"] == nil)
    suite.check("nor counts as a gather of the vein", node.gathers == gathers
        and node.items["Linen Cloth"] == linen, node.gathers)
    local opened = Gathering:Store()[Gathering.NodeKey("Thousand Needles", "Highperch", "Battered Chest")]
    suite.check("the chest has its own record", opened and opened.gathers == 1 and opened.items["Linen Cloth"] ~= nil,
        opened and opened.gathers)
end

-- A chest is still something opened.
clock = clock + 30
local before = Spots()
Face("Battered Chest")
Loot({ LINEN })
local chest = Gathering:Store()[Gathering.NodeKey("Thousand Needles", "Highperch", "Battered Chest")]
suite.check("a chest is no node", chest and chest.kind == "container", chest and chest.kind)
suite.check("and marks no node spot", Spots() == before, Spots())

-- Even right after a strike that gave nothing.
clock = clock + 30
id = Send(MINING, "Iron Deposit")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
Face("Battered Chest")
Send(6478, "Battered Chest")
clock = clock + 1
Loot({ LINEN })
suite.check("a chest right after a strike marks no spot", Spots() == before, Spots())

-- A corpse looted while a vein is the nearest thing to interact with.
clock = clock + 30
Face("Iron Deposit")
env.world.target = { name = "Highperch Wyvern", level = 28, dead = true, guid = "Creature-0-1-2-3-4107-9" }
source = env.world.target.guid
Loot({ LINEN })
suite.check("a corpse beside a vein is a kill",
    Tracker:Store()["Highperch Wyvern"] and Tracker:Store()["Highperch Wyvern"].kills == 1)
suite.check("and no gather", Spots() == before and node.gathers == 2, node and node.gathers)

-- Paused: nothing is recorded.
clock = clock + 30
env.world.target = nil
ns.db.harvestPaused = true
Face("Iron Deposit")
Loot({ IRON })
suite.check("recording off marks nothing", Spots() == before, Spots())
ns.db.harvestPaused = false

suite.done()
