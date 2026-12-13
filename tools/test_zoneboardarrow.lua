-- A Zone Board hunt and the arrow it borrows.
--
-- What matters: a hunt ends when the player closes the arrow (the red close
-- gem) or another arrow takes over (Take Me There on Rankings, a goal), so
-- the hunted mob's 20th kill never turns the arrow on again or takes it
-- back. An arrow that put itself away on arrival is no such thing: the hunt
-- goes on and aims at the next mob. And the arrow's top line names a camp's
-- zone once when the camp has no place of its own inside it.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("zoneboardarrow")
local check = suite.check

local ns = env.Load({ ui = true })
ns.db.zoneBoardOpen = true
ns.db.zoneBoard = true -- Classic: the Zone Board is off unless ticked
local ZoneBoard, Tracker, Arrow = ns.ZoneBoard, ns.Tracker, ns.Arrow

_G.C_Item = { GetItemInfo = function() return "item", nil, 1, 1, 1, "", "", 1, "", "", 0 end }
_G.BlackthornesTS = { Prices = { GetValue = function() return 40 end } }

local ZONE = "Testwood Vale"
env.world.zone = ZONE

local function Mob(item, id, name, zone, location, level, coords)
    ns.DB:RegisterItem({ name = item, id = id, category = "misc",
        sources = { { name = name, zone = zone, location = location, minLevel = level, maxLevel = level + 1,
            chance = 10, coords = coords, provenance = "forever" } } })
end
Mob("Wolf Pelt Test", 99101, "Test Wolf", ZONE, "North Tide", 10, { 40, 30 })
Mob("Spider Silk Test", 99102, "Test Spider", ZONE, "Fenris Isle", 12, { 60, 70 })
Mob("Bear Claw Test", 99103, "Test Bear", ZONE, "Olsen's Farthing", 30, { 50, 50 })
Mob("Boar Tusk Test", 99104, "Test Boar", ZONE, "Olsen's Farthing", 31, { 52, 52 })
Mob("Far Scale Test", 99109, "Far Whelp", "Redridge Mountains", "Lakeridge Highway", 17, { 30, 71 })
Mob("Plain Scale Test", 99110, "Plain Whelp", "Redridge Mountains", nil, 17, { 35, 60 })

local serial = 0
local function Kill(mob, times)
    for _ = 1, times or 1 do
        serial = serial + 1
        env.world.target = { name = mob, level = 10, dead = true, guid = "ZA-" .. serial }
        env.world.loot = { { name = "12 Copper", money = true } }
        Tracker:OnLoot()
    end
end

ZoneBoard:List(ZONE, true)

-- The red close gem ends the hunt ----------------------------------------------
Kill("Test Spider", 18)
local target = ZoneBoard:StartHunt("Test Spider")
check("a hunt aims the arrow", target and target.name == "Test Spider" and Arrow.IsOn()
    and Arrow.grind and Arrow.grind.zoneBoard == true)
ns.ArrowUI:Close()
check("the red close gem puts the arrow away", not Arrow.IsOn() and Arrow.grind == nil)
check("and ends the hunt", not ZoneBoard:Hunting())
Kill("Test Spider", 2)
check("the 20th kill leaves the arrow put away", not Arrow.IsOn() and Arrow.grind == nil,
    Arrow.grind and Arrow.grind.location)

-- Another arrow taking over ends the hunt ------------------------------------
Kill("Test Wolf", 18)
target = ZoneBoard:StartHunt("Test Wolf")
check("a second hunt", target and target.name == "Test Wolf" and ZoneBoard:Hunting())
check("Take Me There on Rankings takes the arrow", ns.Rankings:TakeMeThere(ns.Rankings:Entry("Far Whelp"))
    and Arrow.grind and Arrow.grind.location == "Lakeridge Highway")
check("and ends the hunt", not ZoneBoard:Hunting())
Kill("Test Wolf", 2)
check("the 20th kill leaves the arrow where you sent it", Arrow.grind and Arrow.grind.location == "Lakeridge Highway"
    and not Arrow.grind.zoneBoard, Arrow.grind and Arrow.grind.location)

-- A goal followed ends the hunt too.
target = ZoneBoard:StartHunt("Test Bear")
check("a third hunt", target ~= nil and ZoneBoard:Hunting())
ns.Goals:Set("Far Scale Test", 5)
check("a goal followed takes the arrow", Arrow:Follow("Far Scale Test") and Arrow.grind == nil)
check("and ends the hunt", not ZoneBoard:Hunting())

-- Arrival is not the player putting it away ------------------------------------
Kill("Test Bear", 18)
target = ZoneBoard:StartHunt("Test Bear")
check("a fourth hunt", target and target.name == "Test Bear")
Arrow:Arrived({ name = "Test Bear", kind = "mob" })
check("the arrow puts itself away when you get there", not Arrow.IsOn())
check("the hunt goes on", ZoneBoard:Hunting() and ZoneBoard.hunt.target == "Test Bear")
Kill("Test Bear", 2)
check("and the 20th kill aims at the next mob", Arrow.IsOn() and Arrow.grind and Arrow.grind.zoneBoard == true
    and ZoneBoard.hunt and ZoneBoard.hunt.target == "Test Boar", ZoneBoard.hunt and ZoneBoard.hunt.target)
ZoneBoard:StopHunt()

-- The top line names the zone once ---------------------------------------------
ns.Rankings:TakeMeThere(ns.Rankings:Entry("Plain Whelp"))
local following = Arrow:Following()
check("a camp with no place of its own names its zone once",
    following and following.item == "Redridge Mountains", following and following.item)
ns.Rankings:TakeMeThere(ns.Rankings:Entry("Far Whelp"))
following = Arrow:Following()
check("a camp with a place keeps zone and place",
    following and following.item == "Redridge Mountains, Lakeridge Highway", following and following.item)

suite.done()
