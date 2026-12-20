-- Ore, herbs and fish in a group.
--
-- What matters: in a party the session's loot waits for the game's "You
-- receive loot" line, matched to an item a kill's window showed. A vein's
-- own line is not a kill's: Gathering already counted the vein from its
-- window. So a vein mined in a group counts once, even right after a kill
-- that dropped the same ore, and a kill that dropped ore a moment after a
-- vein does not take the vein's line as its own. Solo play is unchanged.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("groupgather")

local clock = 500
local ns = env.Load({ ui = true })
local Tracker, Gathering = ns.Tracker, ns.Gathering

local plainTime = _G.GetTime
_G.GetTime = function() return clock end
_G.C_Item = { GetItemInfo = function(id)
    return "item", nil, 1, 1, 1, "", "", 1, "", "", id == 2770 and 5 or 0
end }
local plainSlotInfo = _G.GetLootSlotInfo
_G.GetLootSlotInfo = function(slot)
    local item = env.world.loot[slot]
    if not item then return nil end
    return "icon", item.name, item.quantity or 1, nil, 1, item.locked
end
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local grouped = false
local plainGroup = _G.IsInGroup
_G.IsInGroup = function() return grouped end

ns.Harvest:OnEnable()
Tracker:OnEnable()
ns.Fishing:OnEnable()
Gathering:OnEnable()
ns.TrackerUI:OnEnable()

local fire = ns.eventFrame:GetScript("OnEvent")
local MINING, casts = 2575, 0
local ORE = "Copper Ore"
local function Link(name) return "|cffffffff|Hitem:1::::|h[" .. name .. "]|h|r" end
local function Line(count)
    fire(ns.eventFrame, "CHAT_MSG_LOOT",
        "You receive loot: " .. Link(ORE) .. (count > 1 and ("x" .. count) or "") .. ".")
end

--- Mine a vein that gives `count` ore; in a group the game's line follows,
--- `wait` seconds after the window opens (looting by hand).
local function Mine(count, wait)
    casts = casts + 1
    local id = "Cast-" .. casts
    env.world.target = nil
    fire(ns.eventFrame, "UNIT_SPELLCAST_SENT", "player", "Copper Vein", id, MINING)
    clock = clock + 2
    fire(ns.eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", id, MINING)
    env.world.loot = { { name = ORE, id = 2770, quantity = count } }
    fire(ns.eventFrame, "LOOT_READY")
    fire(ns.eventFrame, "LOOT_OPENED")
    clock = clock + (wait or 0)
    if grouped then Line(count) end
    fire(ns.eventFrame, "LOOT_CLOSED")
    clock = clock + 1
end

local serial = 0
local function Kill(count)
    serial = serial + 1
    env.world.target = { name = "Kobold Miner", level = 8, dead = true,
        guid = "Creature-0-1-2-3-4-" .. serial }
    env.world.loot = { { name = ORE, id = 2770, quantity = count } }
    fire(ns.eventFrame, "LOOT_OPENED")
    if grouped then Line(count) end
    fire(ns.eventFrame, "LOOT_CLOSED")
    clock = clock + 1
end

local function Shown()
    for _, entry in ipairs(ns.TrackerUI:SessionItems()) do
        if entry.name == ORE then return entry.count, entry.value end
    end
    return 0, nil
end

Mine(2)
local count, value = Shown()
suite.check("solo, one vein of 2 shows 2", count == 2, count)
suite.check("worth 2 ore", value == 10, value)

grouped = true
Mine(2)
count = Shown()
suite.check("in a group, one vein of 2 adds 2", count == 4, count)

Kill(1)
count = Shown()
suite.check("a kill's ore right after a vein is only the kill's", count == 5, count)
suite.check("under the mob once", Tracker.sessionFrom[ORE]["Kobold Miner"] == 1,
    Tracker.sessionFrom[ORE]["Kobold Miner"])

clock = clock + 20
Mine(2)
count = Shown()
suite.check("a vein after a kill that dropped ore adds 2", count == 7, count)
suite.check("and the mob gets none of it", Tracker.sessionFrom[ORE]["Kobold Miner"] == 1,
    Tracker.sessionFrom[ORE]["Kobold Miner"])

Kill(1)
count = Shown()
suite.check("the next kill's ore still counts", count == 8, count)

Mine(2, 8)
count = Shown()
suite.check("a vein looted slowly after that kill adds 2", count == 10, count)
suite.check("still none of it the mob's", Tracker.sessionFrom[ORE]["Kobold Miner"] == 2,
    Tracker.sessionFrom[ORE]["Kobold Miner"])

-- The same window read twice sets its lines aside once.
casts = casts + 1
fire(ns.eventFrame, "UNIT_SPELLCAST_SENT", "player", "Copper Vein", "Cast-x", MINING)
fire(ns.eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-x", MINING)
env.world.target = nil
env.world.loot = { { name = ORE, id = 2770, quantity = 2 } }
Tracker:NotAKill()
Tracker:NotAKill()
suite.check("a window read twice is set aside once", Tracker.notKill[ORE].count == 2,
    Tracker.notKill[ORE].count)
fire(ns.eventFrame, "LOOT_CLOSED")
clock = clock + Tracker.LINE_WAIT + 1
suite.check("and is no longer due once it closed and the wait passed",
    not Tracker.NotKillDue(Tracker.notKill[ORE], clock))

grouped = false
Mine(2)
count = Shown()
suite.check("solo again, as before", count == 12, count)

_G.IsInGroup = plainGroup
_G.GetTime = plainTime
_G.GetLootSlotInfo = plainSlotInfo
_G.C_Item = nil
_G.LOOT_ITEM_SELF, _G.LOOT_ITEM_SELF_MULTIPLE = nil, nil

suite.done()
