-- A trunk fished up and opened: what's inside counts, like a clam.
--
-- What matters (a player's report, 2026-12-02: trunks from schools are most
-- of fishing gold, and only the trunk itself counted): a trunk opened from
-- the bags right after a catch is an opening, even on a client that still
-- calls that window fishing loot, and never a second cast; once 10 are
-- opened, the fishing spot's worth per cast and the Fishing Panel's gold
-- count what's inside, as session gold already did.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("fishedtrunks")

local clock = 1000
local ns = env.Load({ ui = true })
local Containers, Fishing, Value = ns.Containers, ns.Fishing, ns.Value

_G.GetTime = function() return clock end

local TRUNK = { name = "Waterlogged Trunk", id = 21150 }
local GEM = { name = "Moss Agate", id = 1206 }
local FISH = { name = "Oily Blackmouth", id = 6358 }

-- Slot 1 holds the trunk once it is caught.
local SLOTS = {
    [1] = { itemID = TRUNK.id, hyperlink = "|cffffffff|Hitem:21150::|h[Waterlogged Trunk]|h|r", hasLoot = true },
}
_G.C_Container = {
    GetContainerItemInfo = function(_, slot) return SLOTS[slot] end,
    UseContainerItem = function() end,
}
_G.hooksecurefunc = function(target, name, fn)
    if type(target) == "string" then target, name, fn = _G, target, name end
    local original = target[name]
    target[name] = function(...)
        local result = original(...)
        fn(...)
        return result
    end
end

-- The trunk sells for 1c, the gem is worth 500c, the fish 2c.
local VENDOR = { [21150] = 1, [6358] = 2 }
_G.C_Item = {
    GetItemInfo = function(id)
        return "item", nil, 1, 1, 1, "", "", 1, "", "", VENDOR[id] or 0
    end,
}
_G.BlackthornesTS = { Prices = { GetValue = function(_, id) return id == 1206 and 500 or nil end } }

ns.Harvest:OnEnable()
ns.Tracker:OnEnable()
Fishing:OnEnable()
ns.Gathering:OnEnable()
Containers:OnEnable()

local fire = ns.eventFrame:GetScript("OnEvent")

env.world.zone, env.world.subZone = "Stranglethorn Vale", "The Savage Coast"
local SPOT = Fishing.SpotKey("Stranglethorn Vale", "The Savage Coast", nil)

local BOBBER = "GameObject-0-1-2-3-" .. Fishing.BOBBER_ID .. "-1"
local function Sources(guid)
    _G.GetLootSourceInfo = function(slot)
        if slot <= #(env.world.loot or {}) then return guid, 1 end
    end
end

--- One cast: a fish and a trunk come up off the bobber.
local function Catch()
    fire(ns.eventFrame, "UNIT_SPELLCAST_CHANNEL_START", "player", "Cast-1", 7620)
    env.world.fishing = true
    env.world.target = nil
    env.world.loot = { FISH, TRUNK }
    Sources(BOBBER)
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
    clock = clock + 1
end

--- The trunk opened from the bags. `stillFishing`: the client keeps calling
--- the window fishing loot.
local function OpenTrunk(stillFishing)
    C_Container.UseContainerItem(0, 1)
    env.world.fishing = stillFishing and true or false
    env.world.loot = { GEM }
    Sources("Item-4620-0-40000000ABCD")
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
    env.world.fishing = false
    clock = clock + 1
end

local function Opens()
    local entry = Containers:Store()[TRUNK.name]
    return entry and entry.opens or 0
end

--------------------------------------------------------------------------------
-- The trunk's window right after a catch
--------------------------------------------------------------------------------

Catch()
suite.check("the catch is one cast", Fishing:Summary(SPOT).casts == 1, Fishing:Summary(SPOT).casts)

OpenTrunk(true)
suite.check("a trunk opened while the client still says fishing is an opening", Opens() == 1, Opens())
suite.check("and not a second cast", Fishing:Summary(SPOT).casts == 1, Fishing:Summary(SPOT).casts)

OpenTrunk(false)
suite.check("a trunk opened the plain way is an opening too", Opens() == 2, Opens())

--------------------------------------------------------------------------------
-- Ten opened: the spot is worth what's inside
--------------------------------------------------------------------------------

for _ = 3, Value.MIN_OPENS do OpenTrunk(false) end
suite.check("ten trunks opened", Opens() == Value.MIN_OPENS, Opens())
suite.check("the trunk is worth its gem now", Value:WorthOf(TRUNK.name, TRUNK.id) == 500,
    tostring(Value:WorthOf(TRUNK.name, TRUNK.id)))

-- Enough casts to price the spot, a trunk each time.
for _ = 2, Fishing.MIN_CASTS do Catch() end
local summary = Fishing:Summary(SPOT)
suite.check("the spot is rated", summary and summary.rated)

local perCast = Fishing:WorthPerCast(SPOT)
-- A fish (2c) and a trunk (500c inside) each cast.
suite.check("worth per cast counts what's inside the trunk",
    perCast and math.abs(perCast - 502) < 0.01, tostring(perCast))

--------------------------------------------------------------------------------
-- The Fishing Panel's gold
--------------------------------------------------------------------------------

local panel = ns.FishingPanel
if panel then
    panel.SetEnabled(panel, true)
    local session = panel:Session()
    local before = session.copper or 0
    panel:Caught(SPOT, { FISH.name, TRUNK.name }, { [FISH.name] = 1, [TRUNK.name] = 1 })
    local gained = (panel:Session().copper or 0) - before
    suite.check("the Fishing Panel counts what's inside the trunk", math.abs(gained - 502) < 0.01, gained)
else
    suite.check("the Fishing Panel loads", false)
end

suite.done()
