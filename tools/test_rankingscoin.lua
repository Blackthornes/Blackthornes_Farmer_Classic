-- Rankings' Estimates add coin, like the Grind to 60 panel (the owner,
-- 2026-12-21).
--
-- What must hold:
--   1. An estimate is the drops from the usual rates plus the coin your
--      kills gave for mobs of its level (LevelUp's coin by level).
--   2. With no coin known near its level, it is the drops alone.
--   3. The Grind to 60 panel takes that same number and adds no coin of
--      its own, so the two screens show the same Per Kill.
--   4. A measured mob is untouched: its own coin is already in it.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("rankingscoin")
local check = suite.check

local ns = env.Load({ ui = true })
local Rankings, Tracker, LevelUp = ns.Rankings, ns.Tracker, ns.LevelUp

local ZONE = "Coinwood Vale"
local PRICE = { [99501] = 1000, [99502] = 500 }
_G.UnitLevel = function(unit)
    if unit == "target" then return env.world.target and env.world.target.level or 0 end
    return 20
end
_G.C_Item = {
    GetItemInfo = function() return "item", nil, 1, 1, 1, "", "", 1, "", "", 0 end,
    GetItemQualityByID = function() return 1 end,
}
_G.BlackthornesTS = { Prices = { GetValue = function(_, id) return PRICE[id] end } }

-- A mob known only from the database: 10% of a 1000 copper drop.
ns.DB:RegisterItem({ name = "Co Shard", id = 99501, category = "misc",
    sources = { { name = "Co Golem", zone = ZONE, location = "Here", minLevel = 20, maxLevel = 20,
        chance = 10, provenance = "forever" } } })
-- One far from any coin you have seen.
ns.DB:RegisterItem({ name = "Co Scale", id = 99502, category = "misc",
    sources = { { name = "Co Drake", zone = ZONE, location = "There", minLevel = 50, maxLevel = 50,
        chance = 10, provenance = "forever" } } })

-- Kills of another level 20 mob that each give 47 copper.
local serial = 0
local function Kill(mob, level, count, copper)
    for _ = 1, count do
        serial = serial + 1
        env.world.zone, env.world.subZone = ZONE, ""
        env.world.target = { name = mob, level = level, dead = true, guid = "Creature-0-1-2-3-" .. serial .. "-" .. serial }
        env.world.loot = { { name = copper .. " Copper", money = true } }
        ns.Harvest:RecordCorpse()
        Tracker:OnLoot()
    end
end
Kill("Co Wolf", 20, 20, 47)
LevelUp.byLevel = nil

local function Find(list, mob)
    for _, entry in ipairs(list or {}) do
        if entry.mob == mob then return entry end
    end
    return nil
end

local board = Rankings:Build()
local golem, drake, wolf = Find(board.estimate, "Co Golem"), Find(board.estimate, "Co Drake"), Find(board.measured, "Co Wolf")
check("the golem is an estimate", golem ~= nil)
check("an estimate adds the coin of mobs its level", golem and math.abs(golem.value - (100 + 47)) < 0.5,
    golem and tostring(golem.value))
check("its details carry the coin", golem and math.abs((golem.details.coin or 0) - 47) < 0.5,
    golem and tostring(golem.details.coin))
check("with no coin near its level it is the drops alone", drake and math.abs(drake.value - 50) < 0.5,
    drake and tostring(drake.value))
check("a measured mob keeps its own coin, no more", wolf and math.abs(wolf.value - 47) < 0.5,
    wolf and tostring(wolf.value))

-- The panel's number for the same mob.
LevelUp.perKills = {}
local row = { name = "Co Golem", kills = 0, minLevel = 20, maxLevel = 20 }
local perKill, priced = LevelUp:Estimate(row, LevelUp:Context("gold", 20))
check("the panel shows the same Per Kill as Rankings", golem and perKill and math.abs(perKill - golem.value) < 0.5,
    tostring(perKill) .. " vs " .. tostring(golem and golem.value))
check("and counts it as priced", priced == true)

-- No price at all: the panel still has coin alone, unpriced.
LevelUp.perKills = {}
local lone = { name = "Co Nobody", kills = 0, minLevel = 20, maxLevel = 20 }
local coinOnly, pricedLone = LevelUp:Estimate(lone, LevelUp:Context("gold", 20))
check("coin alone stays unpriced in the panel", coinOnly and math.abs(coinOnly - 47) < 0.5 and pricedLone == false,
    tostring(coinOnly) .. " " .. tostring(pricedLone))

suite.done()
