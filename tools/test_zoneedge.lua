-- A mob killed on the edge of its zone stays on its one line.
--
-- The zone a kill is kept under is the one the client names where the
-- player stands. Near a zone line, or in a spot the client names as a zone
-- of its own ("Dalaran" beside Old Dalaran Ruins, "Azurelode Mine" in
-- Hillsbrad), the same mob was split into two lines, and the kills made
-- there went to a line of their own. A mob's ID is one mob wherever it
-- stands, so its kills now stay in the zone its first kill was kept in.
-- Two mobs that only share a name still get a line a zone.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("zoneedge")

local ns = env.Load({ ui = true })
local Tracker = ns.Tracker

_G.C_Item = {
    GetItemInfo = function()
        return "item", nil, 1, 1, 1, "", "", 1, "", "", 1
    end,
}

local serial = 0
local function Loot(mob, npcID, zone, subZone, item)
    serial = serial + 1
    env.world.zone, env.world.subZone = zone, subZone
    local guid = ("Creature-0-1-0-1-%d-%010d"):format(npcID, serial)
    env.world.target = { name = mob, level = 33, dead = true, guid = guid }
    env.world.loot = { { name = "12 Copper", money = true }, item }
    Tracker:OnLoot()
end

local STONE = { name = "Lifeless Stone", id = 5221 }

-- Elemental Slaves in Old Dalaran Ruins, then a few where the client says
-- the player stands in "Dalaran".
for _ = 1, 6 do Loot("Elemental Slave", 2359, "Alterac Mountains", "Old Dalaran Ruins", STONE) end
for _ = 1, 3 do Loot("Elemental Slave", 2359, "Dalaran", nil, STONE) end
suite.check("the mob is not split", not Tracker:IsSplit("Elemental Slave"))
local slave = Tracker:Store()["Elemental Slave"]
suite.check("every kill is on its zone's tally", slave.zones["Alterac Mountains"].kills == 9,
    slave.zones["Alterac Mountains"].kills)
suite.check("no line for the spot", slave.zones["Dalaran"] == nil)
suite.check("its loot is there too", slave.zones["Alterac Mountains"].items["Lifeless Stone"] == 9)
suite.check("where it was is still kept", slave.places["Dalaran"] == 3)
suite.check("the whole tally counts them all", slave.kills == 9)
suite.check("the line on top is its name", Tracker.currentKey == "Elemental Slave")

-- Over a zone line: the same Snapjaw from the other side.
for _ = 1, 4 do Loot("Snapjaw", 2408, "Alterac Mountains", "Misty Shore", STONE) end
for _ = 1, 2 do Loot("Snapjaw", 2408, "Hillsbrad Foothills", nil, STONE) end
suite.check("a mob over a zone line is not split", not Tracker:IsSplit("Snapjaw"))
suite.check("its kills stay in its first zone", Tracker:Store()["Snapjaw"].zones["Alterac Mountains"].kills == 6)

-- Two mobs that share a name are still a line a zone.
for _ = 1, 3 do Loot("Ghoul", 210, "Duskwood", "Raven Hill Cemetery", STONE) end
for _ = 1, 2 do Loot("Ghoul", 8530, "Eastern Plaguelands", nil, STONE) end
suite.check("another mob of the name is split", Tracker:IsSplit("Ghoul"))
suite.check("each has its own kills",
    Tracker:Tally(Tracker.ZoneKey("Ghoul", "Duskwood")).kills == 3
    and Tracker:Tally(Tracker.ZoneKey("Ghoul", "Eastern Plaguelands")).kills == 2)
suite.check("the line on top is the one just killed",
    Tracker.currentKey == Tracker.ZoneKey("Ghoul", "Eastern Plaguelands"))

-- A mob split before this keeps its lines, and its next kills go where its
-- ID's first new kill went.
local old = Tracker:GetMob("Dreadmaw Crocolisk")
old.kills, old.coinKills = 5, 5
old.zones = {
    ["Durotar"] = { kills = 3, items = {}, qty = {}, stacks = {}, copper = 0, coinKills = 3, places = {} },
    ["The Barrens"] = { kills = 2, items = {}, qty = {}, stacks = {}, copper = 0, coinKills = 2, places = {} },
}
Loot("Dreadmaw Crocolisk", 3110, "Durotar", "Southfury River", STONE)
Loot("Dreadmaw Crocolisk", 3110, "The Barrens", "Southfury River", STONE)
suite.check("old lines are kept", old.zones["Durotar"].kills == 5 and old.zones["The Barrens"].kills == 2,
    old.zones["Durotar"].kills .. "/" .. old.zones["The Barrens"].kills)

-- A live mob of a line split before reads its ID's line, wherever you stand.
local croc = "Creature-0-1-0-1-3110-0000000999"
env.world.zone, env.world.subZone = "The Barrens", "Southfury River"
suite.check("a live mob reads its ID's line", Tracker:KeyHere("Dreadmaw Crocolisk", croc)
    == Tracker.ZoneKey("Dreadmaw Crocolisk", "Durotar"))
suite.check("the tooltip counts that line", ns.KillTooltip.Kills(ns.KillTooltip.KeyHere("Dreadmaw Crocolisk", croc)) == 5)
suite.check("without a guid it is the zone you stand in", Tracker:KeyHere("Dreadmaw Crocolisk")
    == Tracker.ZoneKey("Dreadmaw Crocolisk", "The Barrens"))

-- A mob kept before this on one line, met first after it in the spot the
-- client names as a zone: its kills join the line they always had.
local ruins = Tracker:GetMob("Dalaran Summoner")
ruins.kills, ruins.coinKills = 30, 30
ruins.zones = { ["Alterac Mountains"] = { kills = 30, items = {}, qty = {}, stacks = {}, copper = 0, coinKills = 30, places = {} } }
ns.Harvest.records["Dalaran Summoner|Alterac Mountains|Old Dalaran Ruins"] =
    { mob = "Dalaran Summoner", zone = "Alterac Mountains", location = "Old Dalaran Ruins", minLevel = 32, maxLevel = 33, corpses = 30, items = {} }
for _ = 1, 2 do Loot("Dalaran Summoner", 2358, "Dalaran", nil, STONE) end
suite.check("an old one line mob is not split by the spot", not Tracker:IsSplit("Dalaran Summoner"))
suite.check("its new kills join its line", ruins.zones["Alterac Mountains"].kills == 32 and ruins.zones["Dalaran"] == nil)
suite.check("the Zone Board counts them on its zone", ns.ZoneBoard.Kills("Dalaran Summoner", "Alterac Mountains") == 32)
suite.check("and no other zone's board", ns.ZoneBoard.Kills("Dalaran Summoner", "Hillsbrad Foothills") == 0)

-- A mob of the same name at another level is another mob.
local ghoul = Tracker:GetMob("Plague Ghoul")
ghoul.kills, ghoul.coinKills = 4, 4
ghoul.zones = { ["Duskwood"] = { kills = 4, items = {}, qty = {}, stacks = {}, copper = 0, coinKills = 4, places = {} } }
ns.Harvest.records["Plague Ghoul|Duskwood|"] =
    { mob = "Plague Ghoul", zone = "Duskwood", minLevel = 24, maxLevel = 25, corpses = 4, items = {} }
Loot("Plague Ghoul", 8531, "Eastern Plaguelands", nil, STONE)
suite.check("another level in another zone still splits", Tracker:IsSplit("Plague Ghoul"))

-- No mob ID (a guid the client won't give): kept where the player stands.
env.world.zone, env.world.subZone = "Westfall", nil
env.world.target = { name = "Harvest Golem", level = 12, dead = true, guid = nil }
env.world.loot = { { name = "12 Copper", money = true }, STONE }
Tracker:OnLoot()
suite.check("no ID keeps the zone you stand in", Tracker:Store()["Harvest Golem"].zones["Westfall"].kills == 1)

suite.done()
