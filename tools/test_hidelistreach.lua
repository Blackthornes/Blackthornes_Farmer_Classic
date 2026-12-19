-- The hide list reaches every list that names a mob or node (bug pass,
-- 2026-12-14, from Forever). A node hidden stayed on the Gather Route and the Gather to
-- cap path, because both asked DB:HidesSource with a name, which answered
-- only for a source table. A mob hidden still led a goal's Where list and
-- its arrow, because Spots:Candidates never asked the hide list and the
-- kept rankings did not hang on it. Each place is asked again here after
-- a hide and after Show Again, so a new list that skips the hide list, or
-- keeps an answer past it, fails.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("hidelistreach")

local ns = env.Load({ ui = true })

local DB = ns.DB

--------------------------------------------------------------------------------
-- The test itself: DB:HidesSource answers for a name as well as a source
--------------------------------------------------------------------------------

ns.HandleSlash("hide Tin Vein")
suite.check("Tin Vein is on the hide list", DB:IsHiddenSource("Tin Vein"))
suite.check("DB:HidesSource answers for a name", DB:HidesSource("Tin Vein") == true)
suite.check("and for a source table", DB:HidesSource({ name = "Tin Vein", kind = "node" }) == true)
suite.check("a name not hidden is not", DB:HidesSource("Copper Vein") == false)
ns.HandleSlash("unhide Tin Vein")

--------------------------------------------------------------------------------
-- Gather Route and Gather to cap: a miner with spots of two veins
--------------------------------------------------------------------------------

ns.Spots.Skills = function() return { Mining = 150 } end
ns.Harvest.PlayerMapPosition = function() return 1, 0.1, 0.1 end
ns.Gathering.MapSize = function() return 1000, 1000 end
ns.Spots.MAP_ZONES[1] = "The Barrens"
ns.db.gathering = ns.db.gathering or {}
ns.db.gathering.spots = {}
for i = 1, 6 do
    table.insert(ns.db.gathering.spots, { kind = "ore", map = 1, x = 0.1 * i, y = 0.2, node = "Copper Vein" })
    table.insert(ns.db.gathering.spots, { kind = "ore", map = 1, x = 0.1 * i, y = 0.6, node = "Tin Vein" })
end
ns.Gathering.spotsVersion = (ns.Gathering.spotsVersion or 0) + 1

local function RouteStops(node)
    ns.GatherRoute:Changed()
    local count = 0
    for _, stop in ipairs(ns.GatherRoute:Plan().stops) do
        if stop.spot.node == node then count = count + 1 end
    end
    return count
end

local getProfessions, getProfessionInfo = _G.GetProfessions, _G.GetProfessionInfo
_G.GetProfessions = function() return 1 end
_G.GetProfessionInfo = function() return "Mining", 0, 87, 150 end
local function PathHas(node)
    for _, stop in ipairs(ns.GatherToCap:Path("ore").stops) do
        if stop.node == node then return true end
    end
    return false
end

suite.check("the route walks to Tin Vein", RouteStops("Tin Vein") == 6, RouteStops("Tin Vein"))
suite.check("Gather to cap stops at Tin Vein", PathHas("Tin Vein"))

ns.HandleSlash("hide Tin Vein")
suite.check("hidden, the route leaves Tin Vein out", RouteStops("Tin Vein") == 0, RouteStops("Tin Vein"))
suite.check("and keeps Copper Vein", RouteStops("Copper Vein") == 6, RouteStops("Copper Vein"))
suite.check("hidden, Gather to cap leaves Tin Vein out", not PathHas("Tin Vein"))

ns.HandleSlash("unhide Tin Vein")
suite.check("shown again, the route walks to Tin Vein", RouteStops("Tin Vein") == 6, RouteStops("Tin Vein"))
suite.check("shown again, Gather to cap stops there", PathHas("Tin Vein"))

--------------------------------------------------------------------------------
-- A goal's places: the Where list and the goal arrow
--------------------------------------------------------------------------------

DB:RegisterItem({ name = "Proof Silk", id = 990001, category = "Cloth", sources = {
    { name = "Proof Bandit", zone = "Silverpine Forest", location = "The Sepulcher", coords = { 45, 40 },
        minLevel = 22, maxLevel = 24, chance = 40, provenance = "forever" },
    { name = "Proof Rogue", zone = "Silverpine Forest", location = "Ambermill", coords = { 60, 60 },
        minLevel = 22, maxLevel = 24, chance = 15, provenance = "forever" },
} })

local function Where()
    local spots = ns.Spots:For("Proof Silk")
    local names = {}
    for _, spot in ipairs(spots) do names[#names + 1] = spot.name end
    return table.concat(names, ", "), spots[1] and spots[1].name
end

local function ArrowPick()
    local player = ns.Spots:Player()
    local _, ranked = ns.Arrow:Sources("Proof Silk", player)
    return ranked[1] and ranked[1].name
end

local list, pick = Where()
suite.check("the Where list has both mobs", list == "Proof Bandit, Proof Rogue", list)
suite.check("the goal leads with the better drop", pick == "Proof Bandit", pick)
suite.check("so does the goal arrow", ArrowPick() == "Proof Bandit", ArrowPick())

ns.HandleSlash("hide Proof Bandit")
list, pick = Where()
suite.check("hidden, the Where list leaves the mob out", list == "Proof Rogue", list)
suite.check("the goal leads with the other mob", pick == "Proof Rogue", pick)
suite.check("the kept goal arrow follows the hide list", ArrowPick() == "Proof Rogue", ArrowPick())

ns.HandleSlash("unhide Proof Bandit")
list = Where()
suite.check("shown again, the Where list has it", list == "Proof Bandit, Proof Rogue", list)
suite.check("and the arrow leads with it again", ArrowPick() == "Proof Bandit", ArrowPick())

-- Suites share one Lua state: the professions go back.
_G.GetProfessions, _G.GetProfessionInfo = getProfessions, getProfessionInfo
suite.done()
