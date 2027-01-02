-- Work that used to land in one frame (2026-12-01, timed against a
-- real-sized save: 33,000 drop rows, 1,000 mobs killed).
--
-- What matters: walking into a new zone after a kill no longer lays every
-- mob spot out again in that frame, nor does a mob's 20th kill; the spots
-- are laid out a few rows a frame and come out the same as in one go; a
-- change that could name the wrong mobs (the hide list) still reaches the
-- board; a row added or taken out while playing (the guild's drops) is put
-- in the index by name as it stands, and the index is what laying it all
-- out again would give; the look for a rank-up after kills builds no table
-- of every mob, and the order it keeps is the one laying it all out again
-- gives; the shipped world drop rows are summed once, not on every kill,
-- and again after a minute or while the client has yet to name an item;
-- after login the index by name is laid out over frames before the first
-- mob is valued, and the map of items by ID is not laid out again for a
-- row added to an item.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("hitches")
local check = suite.check

local ns = env.Load({ ui = true })
local Grinding, ZoneBoard, BoardUI, Tracker = ns.Grinding, ns.ZoneBoard, ns.ZoneBoardUI, ns.Tracker
local fire = ns.eventFrame:GetScript("OnEvent")

-- The game's timers: nothing runs until the next frame.
local queue = {}
_G.C_Timer = {
    After = function(_, fn) queue[#queue + 1] = fn end,
    NewTicker = function(_, fn) return env.Stub({ _fn = fn }) end,
}
--- One frame: what was waiting runs; what that asks for waits for the next.
local function Frame()
    local due = queue
    queue = {}
    for _, fn in ipairs(due) do fn() end
    return #due
end
local function Frames(limit)
    local count = 0
    while #queue > 0 and count < (limit or 5000) do
        Frame()
        count = count + 1
    end
    return count
end

local ZONE, OTHER = "Testwood Vale", "Otherwood Vale"
local function Mob(item, id, name, zone, location, level, coords)
    ns.DB:RegisterItem({ name = item, id = id, category = "misc",
        sources = { { name = name, zone = zone, location = location, minLevel = level, maxLevel = level + 1,
            chance = 10, coords = coords, provenance = "forever" } } })
end
for index = 1, 30 do
    Mob("Hitch Pelt " .. index, 98100 + index, "Hitch Wolf " .. index, ZONE, "North Tide", 10, { 40, 30 })
    Mob("Hitch Silk " .. index, 98200 + index, "Hitch Spider " .. index, OTHER, "South Tide", 12, { 60, 70 })
end

local serial = 0
--- Kill and loot one `mob` in `zone`: the tally and the drop record.
local function Kill(mob, zone)
    serial = serial + 1
    env.world.zone = zone
    env.world.target = { name = mob, level = 10, dead = true, guid = "Hitch-" .. serial }
    env.world.loot = { { name = "Hitch Scrap", id = 98001 }, { name = "12 Copper", money = true } }
    local before = ns.Harvest:CountCorpses()
    Tracker:OnLoot()
    ns.Harvest:RecordCorpse()
    check("the corpse is counted", ns.Harvest:CountCorpses() == before + 1, mob)
end

local function Names(list)
    local names = {}
    for _, entry in ipairs(list and list.entries or {}) do names[entry.name] = true end
    return names
end

--------------------------------------------------------------------------------
-- 1. A new zone after a kill
--------------------------------------------------------------------------------

env.world.zone = ZONE
ns.db.zoneBoard = true   -- off unless ticked on Classic
Grinding.SLICE = 20
ZoneBoard:OnEnable()
check("the board opens", BoardUI:Show() == true)
Frames()
local list = ZoneBoard:List(ZONE)
check("and lists the zone's mobs", list and list.ready and Names(list)["Hitch Wolf 1"])

local spots = Grinding:Mobs()
Kill("Hitch Wolf 1", ZONE)
check("a kill leaves the kept spots a kill behind", Grinding.cache == spots)

env.world.zone = OTHER
fire(ns.eventFrame, "ZONE_CHANGED_NEW_AREA")
check("walking into a new zone lays no spots out in that frame", Grinding.cache == spots)
Frame()
check("nor in the next: they come a few rows a frame", Grinding.cache == spots and #queue > 0)
local frames = Frames()
check("over many frames", frames > 5, frames)
check("then the new spots are kept", Grinding.cache ~= spots)
list = ZoneBoard:List(OTHER)
check("and the board lists the new zone", list and list.ready and list.zone == OTHER
    and Names(list)["Hitch Spider 30"] and not Names(list)["Hitch Wolf 1"])

-- Laid out over frames or in one go: the same spots.
local soon = Grinding.cache
Grinding.cache, Grinding.cacheStamp = nil, nil
local once = Grinding:Mobs()
local same, count = true, 0
for key, mob in pairs(once.all) do
    count = count + 1
    local other = soon.all[key]
    if not other or other.name ~= mob.name or other.zone ~= mob.zone or other.minLevel ~= mob.minLevel
        or other.corpses ~= mob.corpses or other.forever ~= mob.forever then same = false end
end
for key in pairs(soon.all) do if not once.all[key] then same = false end end
check("over frames or in one go, the spots are the same", same and count >= 60, count)

-- Asked for now while they are being laid out: answered now, once.
Kill("Hitch Spider 1", OTHER)
local done = 0
local kept, old = Grinding:MobsSoon(function() done = done + 1 end)
check("the old spots stand in while new ones are laid out", kept == once and old == true)
local now = Grinding:Mobs()
check("asking for them now answers now", now ~= once and Grinding.cache == now and done == 1)
Frames()
check("and the work over frames is dropped", Grinding.cache == now and done == 1)
check("spots still right are handed back as they are", Grinding:MobsSoon() == now)

--------------------------------------------------------------------------------
-- A mob's 20th kill with the board put away
--------------------------------------------------------------------------------

BoardUI:Hide()
env.world.zone = ZONE
fire(ns.eventFrame, "ZONE_CHANGED_NEW_AREA")
Frames()
for _ = 1, 19 do Kill("Hitch Wolf 2", ZONE) end
Frames()
spots = Grinding.cache
ZoneBoard.list = nil
Kill("Hitch Wolf 2", ZONE)
check("that was the 20th kill", ZoneBoard.Kills("Hitch Wolf 2", ZONE) == Tracker.MIN_KILLS,
    ZoneBoard.Kills("Hitch Wolf 2", ZONE))
check("it lays no spots out again", Grinding.cache == spots)
check("and the zone's list is there for its card", ZoneBoard.list and ZoneBoard.list.zone == ZONE
    and Names(ZoneBoard.list)["Hitch Wolf 2"])

--------------------------------------------------------------------------------
-- More than kills moved: the board still follows
--------------------------------------------------------------------------------

check("the board opens again", BoardUI:Show() == true)
Frames()
check("a mob is on it", Names(ZoneBoard:List(ZONE))["Hitch Wolf 3"])
check("spots a kill behind still fit", (Kill("Hitch Wolf 4", ZONE) or true) and Grinding:KeptFits())
ns.DB:Hide("source", "Hitch Wolf 3")
check("spots from before a hide do not", not Grinding:KeptFits())
BoardUI:Refresh()
Frames()
check("a hidden mob leaves the board", not Names(ZoneBoard:List(ZONE))["Hitch Wolf 3"]
    and Names(ZoneBoard:List(ZONE))["Hitch Wolf 5"])
ns.DB:Unhide("source", "Hitch Wolf 3")

-- The board opened before any spots were laid out (right after login).
BoardUI:Hide()
Frames()
Grinding.cache, Grinding.cacheStamp, Grinding.cacheShape = nil, nil, nil
ZoneBoard.list = nil
check("the board opens with no spots kept", BoardUI:Show() == true)
check("and lays none out in that frame", Grinding.cache == nil and #queue > 0)
check("they come over frames", Frames() > 5 and Grinding.cache ~= nil)
check("and the board lists the zone", Names(ZoneBoard:List(ZONE))["Hitch Wolf 5"])

--------------------------------------------------------------------------------
-- 2. A row added or taken out while playing
--------------------------------------------------------------------------------

local DB = ns.DB

--- The index as text: every name's rows in order, each with its item.
local function Flat()
    local names = {}
    local byName = DB:ByName()
    for name in pairs(byName) do names[#names + 1] = name end
    table.sort(names)
    local out = {}
    for _, name in ipairs(names) do
        local rows = {}
        for _, source in ipairs(byName[name]) do
            rows[#rows + 1] = ("%s/%s/%s/%s"):format(DB:ItemOf(source).name, source.zone,
                tostring(source.location), tostring(source.provenance))
        end
        out[#out + 1] = name .. "=" .. table.concat(rows, ",")
    end
    return table.concat(out, ";")
end
local function LongWay()
    DB.byName, DB.sourceItem = nil, nil
    return Flat()
end

-- Three items in order, each with a row for the same mob.
for index = 1, 3 do
    DB:RegisterItem({ name = "Index Hide " .. index, id = 98300 + index, category = "misc",
        sources = { { name = "Index Boar", zone = ZONE, location = "Glade " .. index, minLevel = 20, chance = 10 } } })
end
local index = DB:ByName()
check("the boar has its three rows", #index["Index Boar"] == 3)
local function Same(label)
    check(label .. ": the index is not laid out again", DB:ByName() == index)
    local patched = Flat()
    check(label .. ": and is what laying it out again gives", patched == LongWay(), label)
    index = DB:ByName()
end

local early = DB:AddSource("Index Hide 1", { name = "Index Boar", zone = OTHER, location = "Far Glade",
    minLevel = 8, chance = 5, provenance = "guild" })
check("a row is added to the first item", early ~= nil and #DB:ByName()["Index Boar"] == 4)
check("it sits after its item's rows, before the next item's", DB:ByName()["Index Boar"][2] == early)
check("and knows its item", DB:ItemOf(early).name == "Index Hide 1")
check("the mob's spot follows it", ns.Rankings:Spot("Index Boar").minLevel == 8)
Same("a row added")

local item = DB:RegisterItem({ name = "Index Guild Tusk", id = 98310, category = "misc" })
item.guildOnly = true
local new = DB:AddSource(item, { name = "Index Boar", zone = ZONE, location = "Glade 9", minLevel = 20,
    chance = 3, provenance = "guild" })
check("a new item's row comes last", DB:ByName()["Index Boar"][5] == new)
Same("an item added")

-- A guild row stands in for the Classic row of the same spot.
local classic = DB:ByName()["Index Boar"][3]
local over = DB:AddSource("Index Hide 2", { name = "Index Boar", zone = ZONE, location = "Glade 2",
    minLevel = 21, chance = 12, provenance = "guild" })
check("a guild row takes the Classic row's place", over ~= nil and over.replaced == classic
    and DB:ByName()["Index Boar"][3] == over and DB:ItemOf(over).name == "Index Hide 2")
Same("a row stood in for")

check("taken out, the Classic row is back in its place", DB:RemoveSource(DB:GetItem("Index Hide 2"), over)
    and DB:ByName()["Index Boar"][3] == classic and DB:ItemOf(classic).name == "Index Hide 2")
Same("a row put back")

check("a row taken out leaves the list", DB:RemoveSource(item, new) and #DB:ByName()["Index Boar"] == 4)
check("and its item goes", DB:RemoveItem(item) and DB:GetItem("Index Guild Tusk") == nil)
Same("a row and its item taken out")

DB:RemoveSource(DB:GetItem("Index Hide 1"), early)
check("the mob's spot follows a row taken out", ns.Rankings:Spot("Index Boar").minLevel == 20)
Same("the first row taken out")

-- A mob's only row: the name comes and goes with it.
local only = DB:AddSource("Index Hide 3", { name = "Index Lone Boar", zone = ZONE, minLevel = 5, chance = 1,
    provenance = "guild" })
check("a new name is in the index", DB:ByName()["Index Lone Boar"][1] == only)
DB:RemoveSource(DB:GetItem("Index Hide 3"), only)
check("and out of it with its last row", DB:ByName()["Index Lone Boar"] == nil)
Same("a name added and taken out")

-- What the index cannot follow is laid out again, and is still right.
DB:AddSource("Index Hide 3", { kind = "skinning", name = "Index Boar", zone = OTHER, minLevel = 20, chance = 50,
    provenance = "guild" })
check("a first skinning row lays the index out again", DB:ByName() ~= index)
check("and it is right", Flat() == LongWay())

--------------------------------------------------------------------------------
-- 4. The look for a rank-up after kills
--------------------------------------------------------------------------------

local RankUp = ns.RankUp
_G.C_Item = { GetItemInfo = function() return "item", nil, 1, 1, 1, "", "", 1, "", "", 0 end }
_G.InCombatLockdown = function() return false end

local function Coin(mob, copper, zone)
    serial = serial + 1
    env.world.zone = zone or ZONE
    env.world.target = { name = mob, level = 10, dead = true, guid = "Rank-" .. serial }
    env.world.loot = { { name = copper .. " Copper", money = true } }
    Tracker:OnLoot()
end
local function Rank(index) return ("Rank Mob %02d"):format(index) end
for mob = 1, 40 do
    for _ = 1, 20 do Coin(Rank(mob), 1000 - 20 * mob) end
end
Frames()
RankUp:Forget()
RankUp:BuildNow()

--- The order as text.
local function Order(snapshot)
    local out = {}
    for index, entry in ipairs(snapshot.list) do
        out[index] = ("%d:%s:%s:%s"):format(entry.rank, entry.mob, tostring(entry.value), tostring(entry.kills))
    end
    return table.concat(out, ";")
end
--- The order laid out from nothing, the kept one put back after.
local function LaidOutAgain()
    local kept, killed = RankUp.snapshot, RankUp.killed
    RankUp.snapshot, RankUp.building = nil, nil
    local text = Order(RankUp:BuildNow())
    RankUp.snapshot, RankUp.killed = kept, killed
    return text
end

local tallied = 0
local realTallies = Tracker.Tallies
Tracker.Tallies = function(...) tallied = tallied + 1 return realTallies(...) end
local function Look(label)
    -- The look the kills asked for is this one.
    queue = {}
    RankUp.pending = false
    tallied = 0
    local ok, move = pcall(RankUp.Compare, RankUp)
    check(label .. ": the look runs", ok, move)
    check(label .. ": no table of every mob is built", tallied == 0, tallied)
    check(label .. ": the order is the one laid out again", Order(RankUp.snapshot) == LaidOutAgain(), label)
    return move
end

check("a kill that changes nothing on the board moves nothing", (Coin("Rank Newcomer", 5000) or true)
    and Look("a mob short of its kills") == nil)

-- A big purse lifts Mob 30 up the order.
Coin(Rank(30), 400000)
local move = Look("a climb")
check("the climb is told", move and move.mob == Rank(30) and move.to == 1 and move.from == 30,
    move and (tostring(move.from) .. " to " .. tostring(move.to)))
check("with the old top and the new", move.before[1].mob == Rank(1) and move.after[1].mob == Rank(30)
    and move.after[2].mob == Rank(1) and move.after[2].rank == 2)

-- A poor kill drops a mob down: no card, the order still right.
Coin(Rank(2), 1)
for _ = 1, 30 do Coin(Rank(2), 1) end
check("a mob that sinks shows nothing", Look("a fall") == nil)

-- A 20th kill puts a mob on the board.
for _ = 1, 19 do Coin("Rank Newcomer", 5000) end
move = Look("a mob new to the board")
check("new to the board is told", move and move.mob == "Rank Newcomer" and move.new == true and move.from == nil)

-- Several mobs between two looks.
Coin(Rank(40), 90000) Coin(Rank(39), 80000) Coin(Rank(5), 1) Coin(Rank(17), 300)
Look("four mobs at once")

-- A mob killed in a second zone has a line for each.
for _ = 1, 20 do Coin(Rank(7), 700, OTHER) end
Look("a mob split by zone")

-- A tally taken away (a reset, a share undone) leaves the order.
Tracker:Store()[Rank(12)] = nil
Look("a mob taken away")
check("it is off the board", RankUp.snapshot.byMob[Rank(12)] == nil)
Tracker.Tallies = realTallies

--------------------------------------------------------------------------------
-- 5. The shipped world drops, summed once
--------------------------------------------------------------------------------

local WorldDrops = ns.WorldDrops
local clock = 5000
_G.GetTime = function() return clock end
local known = { [98501] = true }
local prices = { [98501] = 300 }
_G.C_Item = {
    GetItemInfo = function(id) return "item", nil, 2, 1, 1, "", "", 1, "", "", prices[id] or 0 end,
    GetItemInfoInstant = function(id)
        if not known[id] then return nil end
        return id, "Armor", "Cloth", "", 1, 4, 1
    end,
}
local band = WorldDrops.Band(12)
ns.DB.worldDrops = { kills = { [tostring(band)] = 200 }, drops = { { band, 98501, 2, 8 } } }
WorldDrops.Forget()
WorldDrops.ForgetGear()

local first = WorldDrops:Shipped()
check("the shipped band is summed", first[band] and first[band].kills == 200 and first[band].drops[2] == 8
    and WorldDrops.Price(first[band], 2) == 8 * 300, first[band] and WorldDrops.Price(first[band], 2))
Kill("Hitch Wolf 6", ZONE)
check("a kill does not sum the shipped rows again", WorldDrops:Shipped() == first)
local _, byBand = WorldDrops:Bands()
check("the bands read the kept sum", byBand[band] == first[band])

prices[98501] = 500
clock = clock + WorldDrops.KEEP_FOR - 1
check("it is kept for a minute", WorldDrops:Shipped() == first)
clock = clock + 2
local later = WorldDrops:Shipped()
check("then summed again, at the price as it is now", later ~= first and WorldDrops.Price(later[band], 2) == 8 * 500,
    (WorldDrops.Price(later[band], 2)))

-- An item the client has not named yet: asked again every time.
ns.DB.worldDrops.drops[2] = { band, 98502, 2, 4 }
WorldDrops.Forget()
local unsure = WorldDrops:Shipped()
check("an item the client has yet to name is left out", unsure[band].drops[2] == 8)
check("and the sum is not kept", WorldDrops:Shipped() ~= unsure)
known[98502] = true
WorldDrops.ForgetGear()
local sure = WorldDrops:Shipped()
check("once named it counts", sure[band].drops[2] == 12)
check("and the sum is kept", WorldDrops:Shipped() == sure)
check("Forget sums it again", (WorldDrops.Forget() or true) and WorldDrops:Shipped() ~= sure)
ns.DB.worldDrops = nil
WorldDrops.Forget()

--------------------------------------------------------------------------------
-- 3 and 6. After login
--------------------------------------------------------------------------------

queue = {}
DB.INDEX_SLICE = 40
DB.byName, DB.sourceItem = nil, nil
local told = 0
DB:ByNameSoon(function() told = told + 1 end)
check("asked for soon, the index is not laid out in that frame", DB.byName == nil and told == 0)
Frame()
check("nor in the next", DB.byName == nil and #queue > 0)
frames = Frames()
check("it is laid out over frames", frames > 5 and DB.byName ~= nil, frames)
check("the one waiting is told once", told == 1, told)
check("and it is the index laid out in one go", Flat() == LongWay())

-- The data moves while it is laid out: it still ends right.
DB.byName, DB.sourceItem = nil, nil
told = 0
DB:ByNameSoon(function() told = told + 1 end)
Frame() Frame()
local late = DB:AddSource("Index Hide 1", { name = "Index Late Boar", zone = ZONE, minLevel = 3, chance = 2,
    provenance = "guild" })
Frames()
check("a row added while it was laid out is in it", told == 1 and DB:ByName()["Index Late Boar"]
    and DB:ByName()["Index Late Boar"][1] == late)
check("and the index is right", Flat() == LongWay())

-- Asked for now while it is being laid out: answered now.
DB.byName, DB.sourceItem = nil, nil
told = 0
DB:ByNameSoon(function() told = told + 1 end)
Frame()
local nowIndex = DB:ByName()
check("asked for now, it is there now", nowIndex ~= nil and nowIndex["Index Boar"] ~= nil)
Frames()
check("the one waiting is still told, once", told == 1, told)
check("and the index is the one given", DB:ByName() == nowIndex)
check("an index that stands tells the one waiting at once", (DB:ByNameSoon(function() told = told + 1 end) or true)
    and told == 2)
DB:RemoveSource(DB:GetItem("Index Hide 1"), late)

-- The rank order waits for the index after login.
DB.byName, DB.sourceItem = nil, nil
RankUp:Forget()
RankUp:OnEnable()
fire(ns.eventFrame, "PLAYER_ENTERING_WORLD", true, false)
Frame()
check("after login the first frame lays out no index", DB.byName == nil and not RankUp.building)
Frames()
check("the order is started once the index stands", DB.byName ~= nil and (RankUp.building or RankUp.snapshot))

-- Items by ID: a row added to an item moves nothing there.
local byID = DB:ByID()
local extra = DB:AddSource("Index Hide 2", { name = "Index Boar", zone = OTHER, location = "ID Glade",
    minLevel = 20, chance = 1, provenance = "guild" })
check("a row added lays the items by ID out no more", DB:ByID() == byID)
DB:RemoveSource(DB:GetItem("Index Hide 2"), extra)
check("nor does one taken out", DB:ByID() == byID)
local fresh = DB:RegisterItem({ name = "Index ID Thing", id = 98399, category = "misc" })
check("a new item is found by its ID", DB:ByID()[98399] == fresh)
check("an item given its ID later is found", (DB:RegisterItem({ name = "Index No ID", category = "misc" }) or true)
    and DB:ByID()[98398] == nil
    and DB:RegisterItem({ name = "Index No ID", id = 98398 }) and DB:ByID()[98398] == DB:GetItem("Index No ID"))
check("an item taken out is gone from it", DB:RemoveItem(fresh) and DB:ByID()[98399] == nil)

suite.done()
