-- A mob pulled over a zone line (the owner, 2026-12-01: Worg, which lives
-- in Silverpine Forest, showed on the Zone Board's Grind to 60 tab in
-- Tirisfal Glades after one was logged just over the line).
--
-- What matters: a zone where a mob was seen only a little, while another
-- zone holds most of its sightings, is not a camp for it, on the Grind tab,
-- the Zone Board or Grind to 60; this reads the shipped drops and your own
-- loot alike; a zone seen often stays, a mob seen in one zone stays, two
-- zones both seen often both stay, and a Classic row elsewhere takes no
-- Forever spot away.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("strayzone")
local check = suite.check

local ns = env.Load({ ui = true })
local Grinding, ZoneBoard, DB = ns.Grinding, ns.ZoneBoard, ns.DB

local HOME, EDGE, FAR = "Stray Test Pines", "Stray Test Glades", "Stray Test Moor"

local function Row(name, zone, chance, extra)
    local row = { name = name, zone = zone, coords = { 50, 50 }, minLevel = 10, maxLevel = 11,
        chance = chance, provenance = "forever" }
    for key, value in pairs(extra or {}) do row[key] = value end
    return row
end

DB:RegisterItem({ name = "Stray Test Pelt", category = "Leatherworking", sources = {
    -- Lives in HOME, seen often (rated) at two spots; once logged in EDGE.
    Row("Stray Worg", HOME, 25),
    Row("Stray Worg", HOME, 20, { location = "Old Orchard" }),
    Row("Stray Worg", EDGE, nil),
    -- Lives in two zones, seen often in both.
    Row("Stray Wolf", HOME, 30),
    Row("Stray Wolf", EDGE, 15),
    -- Seen only a little, but only ever in EDGE.
    Row("Stray Bat", EDGE, nil),
    -- Forever saw it in EDGE once; Classic rates it in FAR.
    Row("Stray Bear", EDGE, nil),
    Row("Stray Bear", FAR, 40, { provenance = "classic" }),
} })

local function Rebuild()
    Grinding.cache, Grinding.cacheStamp = nil, nil
    return Grinding:Mobs().all
end

local function Zones(all, name)
    local zones = {}
    for _, mob in pairs(all) do
        if mob.name == name then zones[mob.zone] = (zones[mob.zone] or 0) + 1 end
    end
    return zones
end

local all = Rebuild()
local worg = Zones(all, "Stray Worg")
check("the mob stays where it lives", worg[HOME] == 2, worg[HOME])
check("and leaves the zone it was pulled into", worg[EDGE] == nil, worg[EDGE])
local wolf = Zones(all, "Stray Wolf")
check("a mob seen often in two zones stays in both", wolf[HOME] and wolf[EDGE])
check("a mob seen a little, in one zone only, stays", Zones(all, "Stray Bat")[EDGE])
check("a Classic row elsewhere takes no Forever spot away", Zones(all, "Stray Bear")[EDGE])
check("no working fields left on the spots", next(all) and (function()
    for _, mob in pairs(all) do if mob.rated ~= nil then return false end end
    return true
end)())

-- The Zone Board for EDGE leaves the stray out.
local function BoardNames(zone)
    ZoneBoard.list, ZoneBoard.building = nil, nil
    local list = ZoneBoard:List(zone, true)
    local names = {}
    for _, entry in ipairs(list and list.entries or {}) do names[entry.name] = true end
    return names
end
local board = BoardNames(EDGE)
check("the Zone Board in the zone it was pulled into leaves it out", not board["Stray Worg"])
check("and keeps the zone's own mobs", board["Stray Bat"] and board["Stray Wolf"])
check("the Zone Board where it lives keeps it", BoardNames(HOME)["Stray Worg"])

-- Your own loot counts too: a couple of corpses over the line is a stray...
ns.Harvest.records["Stray Worg|" .. EDGE .. "|"] = {
    mob = "Stray Worg", zone = EDGE, minLevel = 10, maxLevel = 11, corpses = 3, items = {},
}
check("a few of your own corpses over the line stay a stray", Zones(Rebuild(), "Stray Worg")[EDGE] == nil)

-- ...and a mob only you looted, only over the line, still shows somewhere.
ns.Harvest.records["Stray Hound|" .. EDGE .. "|"] = {
    mob = "Stray Hound", zone = EDGE, minLevel = 10, maxLevel = 11, corpses = 2, items = {},
}
check("a mob only you looted stays where you looted it", Zones(Rebuild(), "Stray Hound")[EDGE])

-- ...but a zone you farmed it in often is a real camp.
ns.Harvest.records["Stray Worg|" .. EDGE .. "|"].corpses = Grinding.WELL_SEEN
check("a zone you looted it in often keeps it", Zones(Rebuild(), "Stray Worg")[EDGE])

suite.done()
