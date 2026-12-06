-- Loot that goes to a roll, in a party or raid (a player's report,
-- 2026-11-28): a boss's greens and blues showed in the loot feed and went
-- into the kill goal as yours the moment the window opened, before the roll
-- ended. The game does not always mark a slot locked when the window is
-- read, and with a roll the slot leaves the window when the roll starts.
--
-- What matters: in a group the loot feed and the kill goal take an item only
-- when the game's own "You receive loot" line names it, and coin only from
-- the game's money line (your share). Items others win never show. Solo play
-- is as it was.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("rollloot")

local ns = env.Load({ ui = true })
local Tracker, Feed, KillGoal = ns.Tracker, ns.LootFeed, ns.KillGoal

local now = 5000
_G.GetTime = function() return now end
_G.time = function() return now end
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
_G.LOOT_MONEY_SPLIT = "Your share of the loot is %s."
_G.YOU_LOOT_MONEY = "You loot %s"

local grouped = true
_G.IsInGroup = function() return grouped end

ns.Harvest:OnEnable()
Tracker:OnEnable()
ns.TrackerUI:OnEnable()
ns.Goals:OnEnable()
ns.GoalsUI:OnEnable()
Feed:SetEnabled(true)

local fire = ns.eventFrame:GetScript("OnEvent")
local BOSS = "Captain Greenskin"
local COIN = { name = "Booty Bay Coin", id = 90001 }
local BLUE = { name = "Cutlass of the Deep", id = 90002 }
local GREEN = { name = "Sea Dog Boots", id = 90003 }
local GOLD = { name = "1 Silver 20 Copper", money = true }

local function Link(name) return "|cffffffff|Hitem:1::::|h[" .. name .. "]|h|r" end
local function Rows()
    local found = {}
    for _, row in ipairs(Feed.rows) do found[row.name] = row.count end
    return found
end

-- Open the boss, take every slot. With a roll, the rolled slots leave the
-- window as the roll starts, which the game tells as a slot cleared too.
local function LootAll(guid, items)
    env.world.target = { name = BOSS, level = 20, dead = true, isPlayer = false, guid = guid }
    env.world.loot = items
    fire(ns.eventFrame, "LOOT_READY")
    for slot = 1, #items do fire(ns.eventFrame, "LOOT_SLOT_CLEARED", slot) end
    fire(ns.eventFrame, "LOOT_CLOSED")
end

local goal = KillGoal:Start(5)

-- In a group: you take the coin, the blue and green go to a roll.
LootAll("Creature-0-1-2-3-200-A", { COIN, BLUE, GREEN, GOLD })
suite.check("grouped, nothing shows before the game says it is yours", Rows()[COIN.name] == nil
    and Rows()[BLUE.name] == nil and Rows()[GREEN.name] == nil, #Feed.rows)
suite.check("grouped, the window's whole coin stays out of the feed", Feed.coin == 0, Feed.coin)
suite.check("the kill goal counts the kill", goal.have == 1, goal.have)
local items = goal.mobs[BOSS] and goal.mobs[BOSS].items or {}
suite.check("but no item before the game says it is yours", items[BLUE.name] == nil
    and items[GREEN.name] == nil and items[COIN.name] == nil)
suite.check("and none of the window's whole coin", (tonumber(goal.copper) or 0) == 0, goal.copper)

-- The coin is yours at once.
fire(ns.eventFrame, "CHAT_MSG_LOOT", "You receive loot: " .. Link(COIN.name) .. ".")
suite.check("your coin shows in the feed", Rows()[COIN.name] == 1, Rows()[COIN.name])
suite.check("and in the kill goal", items[COIN.name] == 1, items[COIN.name])

-- Your share of the gold.
fire(ns.eventFrame, "CHAT_MSG_MONEY", "Your share of the loot is 40 Copper.")
suite.check("your share of the gold shows in the feed", Feed.coin == 40, Feed.coin)
suite.check("and in the kill goal", tonumber(goal.copper) == 40, goal.copper)

-- Later you win the green; someone else wins the blue.
now = now + 30
fire(ns.eventFrame, "CHAT_MSG_LOOT", "You receive loot: " .. Link(GREEN.name) .. ".")
fire(ns.eventFrame, "CHAT_MSG_LOOT", "Bob receives loot: " .. Link(BLUE.name) .. ".")
suite.check("a roll you win shows", Rows()[GREEN.name] == 1, Rows()[GREEN.name])
suite.check("a roll you win counts in the kill goal", items[GREEN.name] == 1, items[GREEN.name])
suite.check("a roll someone else wins never shows", Rows()[BLUE.name] == nil)
suite.check("and never counts in the kill goal", items[BLUE.name] == nil)
suite.check("the session has the green and not the blue",
    Tracker.sessionLoot[GREEN.name] == 1 and Tracker.sessionLoot[BLUE.name] == nil)

-- A line no window showed adds nothing to the feed.
fire(ns.eventFrame, "CHAT_MSG_LOOT", "You receive loot: " .. Link("Hearthstone") .. ".")
suite.check("a line no window showed adds nothing", Rows()["Hearthstone"] == nil)

-- Solo: the window counts as before, and a line adds nothing more.
grouped = false
now = now + 10
LootAll("Creature-0-1-2-3-200-B", { BLUE, GOLD })
suite.check("solo, a taken slot shows", Rows()[BLUE.name] == 1, Rows()[BLUE.name])
suite.check("solo, the window's coin shows", Feed.coin == 160, Feed.coin)
suite.check("solo, the kill goal counts the item", items[BLUE.name] == 1, items[BLUE.name])
fire(ns.eventFrame, "CHAT_MSG_LOOT", "You receive loot: " .. Link(BLUE.name) .. ".")
suite.check("solo, a line adds nothing more", Rows()[BLUE.name] == 1 and items[BLUE.name] == 1)

suite.done()
