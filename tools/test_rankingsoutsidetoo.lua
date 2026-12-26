-- Rankings' "Outside dungeons only" keeps a mob that also lives outside
-- (the owner, 2026-12-21: a mob killed only inside a dungeon was left off
-- Rankings while the Grind to 60 panel ranked it, since the database also
-- puts it in the open world).
--
-- What must hold:
--   1. A mob whose kills were all inside a dungeon, but which the database
--      also puts in the open world, stays on the board with the switch on.
--   2. Its Where is the open world place, not the dungeon.
--   3. A mob found only inside, by kills and database alike, still leaves.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("rankingsoutsidetoo")
local check = suite.check

local ns = env.Load({ ui = true })
local Rankings, Tracker, Spots = ns.Rankings, ns.Tracker, ns.Spots

local INSIDE = "Excavation Site: Wetlands"
_G.C_Item = { GetItemInfo = function() return "item", nil, 1, 1, 1, "", "", 1, "", "", 1 end }
_G.BlackthornesTS = { Prices = { GetValue = function(_, id) return ({ [99601] = 400, [99602] = 300 })[id] end } }

-- Lives in the dungeon and outside; only the dungeon rows have no level.
ns.DB:RegisterItem({ name = "Ot Leg", id = 99601, category = "misc",
    sources = {
        { name = "Ot Spider", zone = INSIDE, location = "Site of the Guardian", chance = 40, provenance = "forever" },
        { name = "Ot Spider", zone = "Wetlands", location = "Thelgen Rock", minLevel = 27, maxLevel = 28,
            chance = 20, provenance = "forever" },
    } })
-- Lives only in the dungeon.
ns.DB:RegisterItem({ name = "Ot Dust", id = 99602, category = "misc",
    sources = { { name = "Ot Golem", zone = INSIDE, location = "Lost Dig Site", chance = 40, provenance = "forever" } } })

local serial = 0
local function Loot(mob)
    serial = serial + 1
    env.world.zone, env.world.subZone = INSIDE, "Site of the Guardian"
    env.world.target = { name = mob, level = 27, dead = true, guid = "OT-" .. serial }
    env.world.loot = { { name = "30 Copper", money = true } }
    Tracker:OnLoot()
end
Loot("Ot Spider"); Loot("Ot Spider"); Loot("Ot Golem")

local function Find(list, mob)
    for _, entry in ipairs(list or {}) do if entry.mob == mob then return entry end end
end

check("the dig site is a dungeon", Spots.IsInstance(INSIDE))
ns.db.rankingsOutside = true
local board = Rankings:Build()
local spider = Find(board.estimate, "Ot Spider")
check("a mob killed only inside that also lives outside stays", spider ~= nil)
check("its Where is the open world place", spider and spider.where and spider.where:find("Wetlands", 1, true) == 1
    and not spider.where:find("Excavation", 1, true), spider and tostring(spider.where))
check("a mob found only inside still leaves", Find(board.estimate, "Ot Golem") == nil
    and Find(board.pending, "Ot Golem") == nil)
ns.db.rankingsOutside = nil
board = Rankings:Build()
check("off, the dungeon mob is back", Find(board.estimate, "Ot Golem") ~= nil)

suite.done()
