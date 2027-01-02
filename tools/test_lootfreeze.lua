-- A kill with a long drop history (a player's report, 2026-12-29).
--
-- What matters: an open card's world drop line asks the client only about
-- the record that moved, also when many records hold an item the client has
-- not named; the first read of the history is spread over frames; an item
-- that comes in late is counted; no kill reads a price; and after any mix of
-- kills the bands hold what a fresh read of everything gives.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("lootfreeze")
local ns = env.Load({ ui = true })
local WorldDrops, Harvest = ns.WorldDrops, ns.Harvest
local check = suite.check

local now = 1000
_G.GetTime = function() return now end
local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function Frame()
    now = now + 0.016
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do fn() end
end

-- Every third item is gear. A quality of false is one the client won't give.
local asked, quality = 0, {}
_G.C_Item = {
    GetItemInfoInstant = function(id) return id, "", "", "", 1, id % 3 == 0 and 4 or 7, 0 end,
    GetItemQualityByID = function(id)
        asked = asked + 1
        if quality[id] == false then return nil end
        return quality[id] or (id % 2 == 0 and 2 or 1)
    end,
}
ns.db.tracker = ns.db.tracker or {}
ns.db.tracker.looks = {}
ns.DB.worldDrops = nil

local RECORDS, ITEMS = 1000, 12
local function Fill(unknown)
    Harvest.records = {}
    for n = 1, RECORDS do
        local items = {}
        for i = 1, ITEMS do
            local id = 5000 + (n * 7 + i * 13) % 600
            items["Item " .. id] = { id = id, count = i + 1, corpses = i }
        end
        -- One item in each record the client has yet to name.
        if unknown then
            local id = 9000 + (n % 50) * 6
            quality[id] = false
            items["Late " .. id] = { id = id, count = 2, corpses = 2 }
        end
        Harvest.records["r" .. n] = { mob = "Mob " .. n, zone = "The Barrens",
            minLevel = 1 + n % 58, corpses = 40, items = items }
    end
    Harvest.changes = (Harvest.changes or 0) + 1
    WorldDrops.Forget()
    timers = {}
end

local function Kill(n)
    local record = Harvest.records["r" .. n]
    record.corpses = record.corpses + 1
    local _, entry = next(record.items)
    if entry then entry.corpses, entry.count = entry.corpses + 1, entry.count + 1 end
    Harvest.changes = Harvest.changes + 1
    now = now + 2
    return record
end

--- The bands as one text, to compare two of them.
local function Words(list)
    local out = {}
    for _, band in ipairs(list) do
        out[#out + 1] = ("%d:%d"):format(band.band, band.kills)
        for _, q in ipairs(WorldDrops.QUALITIES) do
            out[#out + 1] = q .. "=" .. band.drops[q]
            local ids = {}
            for id, held in pairs(band.items[q]) do ids[#ids + 1] = id .. "x" .. held .. "/" .. band.counts[q][id] end
            table.sort(ids)
            out[#out + 1] = table.concat(ids, ",")
        end
        out[#out + 1] = "best " .. tostring(band.best and band.best.quality)
    end
    return table.concat(out, " ")
end

--------------------------------------------------------------------------------
-- 1. The first loot
--------------------------------------------------------------------------------

Fill(true)
WorldDrops.recordsRead, asked = 0, 0
local first = WorldDrops:CardLines("Mob 5")
local most = WorldDrops.LOOKS / ITEMS + 1
check("the first loot reads a few records, not all", WorldDrops.recordsRead > 0 and WorldDrops.recordsRead <= most,
    WorldDrops.recordsRead)
check("the line waits until the history is read", first == nil)

for n = 1, 20 do WorldDrops:CardLines("Mob " .. n) end
check("many open cards in one frame share the limit", WorldDrops.recordsRead <= most, WorldDrops.recordsRead)

local refreshed, realRefresh = 0, ns.TrackerUI.Refresh
ns.TrackerUI.Refresh = function() refreshed = refreshed + 1 end
local frames, worst = 0, 0
while #timers > 0 and frames < 500 do
    local before = WorldDrops.recordsRead
    Frame()
    frames = frames + 1
    worst = math.max(worst, WorldDrops.recordsRead - before)
end
check("the rest follow over frames", frames > 10 and worst <= most, frames .. " frames, " .. worst .. " at most")
check("each record is read once", WorldDrops.recordsRead == RECORDS, WorldDrops.recordsRead)
check("the open card is drawn once more, with its line", refreshed == 1 and WorldDrops:CardLines("Mob 5") ~= nil,
    refreshed)

-- The last record fills the frame to its limit: the line still comes.
local allRecords = RECORDS
for _, count in ipairs({ 25, 50, 75 }) do
    RECORDS = count
    Fill(false)
    WorldDrops:CardLines("Mob 5")
    for _ = 1, 50 do Frame() end
    check(count .. " records of " .. ITEMS .. " items: the line comes", WorldDrops:Bands(nil, true) ~= nil)
end
RECORDS = allRecords

-- No records at all: the shipped chances still show.
Harvest.records = {}
Harvest.changes = Harvest.changes + 1
WorldDrops.Forget()
check("no history is a read history", WorldDrops:Bands(nil, true) ~= nil)

-- Records reset, or put together, while the first read runs.
Fill(true)
WorldDrops:Bands(nil, true)
Harvest.records = {}
for _ = 1, 500 do Frame() end
check("a reset during the first read leaves nothing", #(WorldDrops:Bands()) == 0)
Fill(true)
WorldDrops:Bands(nil, true)
for n = 1, 500 do
    local from, into = Harvest.records["r" .. n], Harvest.records["r" .. n + 500]
    into.corpses = into.corpses + from.corpses
    Harvest.records["r" .. n] = nil
end
for _ = 1, 500 do Frame() end
local total = 0
for _, band in ipairs((WorldDrops:Bands())) do total = total + band.kills end
check("records put together during it count once", total == RECORDS * 40, total)

-- After login the history is read before anyone asks.
Fill(true)
WorldDrops:OnEnable()
WorldDrops.recordsRead = 0
Frame()
check("the read after login starts in a frame of its own", WorldDrops.recordsRead <= most, WorldDrops.recordsRead)
for _ = 1, 500 do Frame() end
check("and reads it all", WorldDrops.recordsRead == RECORDS and WorldDrops:CardLines("Mob 5") ~= nil,
    WorldDrops.recordsRead)

-- Another reader may finish the first read: the open card is still drawn.
Fill(true)
refreshed = 0
WorldDrops:CardLines("Mob 5")
WorldDrops:Bands()
for _ = 1, 10 do Frame() end
check("the card is drawn when another reader finished", refreshed == 1, refreshed)
ns.TrackerUI.Refresh = realRefresh

-- Two records put together later on.
local function Total()
    local sum = 0
    for _, band in ipairs((WorldDrops:Bands(nil, true))) do sum = sum + band.kills end
    return sum
end
local before = Total()
Harvest.records["Mob 3 old"] = { mob = "Old Name", zone = "The Barrens", minLevel = 4, corpses = 7, items = {} }
Harvest.changes = Harvest.changes + 1
check("a record more", Total() == before + 7)
Harvest:MoveRecord("Mob 3 old", Harvest.records["Mob 3 old"], "New Name")
Harvest.records["again"] = { mob = "Older Name", zone = "The Barrens", minLevel = 4, corpses = 5, items = {} }
Harvest.changes = Harvest.changes + 1
check("and another", Total() == before + 12)
Harvest:MoveRecord("again", Harvest.records["again"], "New Name")
WorldDrops:CardLines("New Name")
check("put together they count once", Total() == before + 12, Total() - before)

--------------------------------------------------------------------------------
-- 2. A kill, with an unnamed item in every record
--------------------------------------------------------------------------------

local prices, realPrice = 0, ns.Value.UnitPrice
ns.Value.UnitPrice = function() prices = prices + 1 return 100 end
WorldDrops.recordsRead, asked = 0, 0
for n = 1, 10 do
    Kill(n)
    WorldDrops:CardLines("Mob " .. n)
end
check("ten kills read ten records", WorldDrops.recordsRead == 10, WorldDrops.recordsRead)
check("and ask the client only about their items", asked <= 10 * (ITEMS + 1) * 3, asked)
check("a kill reads no price", prices == 0, prices)
local worthBand = select(2, WorldDrops:Bands())[15]
check("the Rankings line still has its price", (WorldDrops.Worth(worthBand, 2) or 0) > 0 and prices > 0)
ns.Value.UnitPrice = realPrice

--------------------------------------------------------------------------------
-- 3. An item that comes in late
--------------------------------------------------------------------------------

local LATE = 9000 + 6
local bandOf = select(2, WorldDrops:Bands())
local function Held(id)
    local held = 0
    for _, band in pairs(select(2, WorldDrops:Bands())) do held = held + (band.items[2][id] or 0) end
    return held
end
check("an unnamed item is not counted", bandOf and Held(LATE) == 0)
quality[LATE] = 2
WorldDrops.recordsRead = 0
WorldDrops:OnEnable()
ns.eventFrame:GetScript("OnEvent")(ns.eventFrame, "GET_ITEM_INFO_RECEIVED", LATE, true)
check("named, it counts in each record that holds it", Held(LATE) == 2 * RECORDS / 50, Held(LATE))
check("and only those are read again", WorldDrops.recordsRead == RECORDS / 50, WorldDrops.recordsRead)

-- "No such item" for one that is waited for: nothing is read again.
WorldDrops.recordsRead = 0
ns.eventFrame:GetScript("OnEvent")(ns.eventFrame, "GET_ITEM_INFO_RECEIVED", 9000 + 24, false)
WorldDrops:Bands()
check("an answer of no such item reads nothing", WorldDrops.recordsRead == 0, WorldDrops.recordsRead)

-- One the client never tells us about is found within a minute.
local QUIET = 9000 + 12
quality[QUIET] = 2
now = now + WorldDrops.KEEP_FOR + 1
WorldDrops:GreenText(16)
for _ = 1, 20 do Frame() end
check("with no word from the client it is asked for again", Held(QUIET) == 2 * RECORDS / 50, Held(QUIET))

-- A look's colour can be the first word on it.
local COLORED = 9000 + 18
ns.db.tracker.looks["Late " .. COLORED] = { color = "ff1eff00", id = COLORED }
WorldDrops:ItemArrived(COLORED)
check("a loot link's colour counts too", Held(COLORED) == 2 * RECORDS / 50, Held(COLORED))

--------------------------------------------------------------------------------
-- 4. The same as reading it all afresh
--------------------------------------------------------------------------------

math.randomseed(11)
for step = 1, 400 do
    local n = math.random(RECORDS)
    local record = Harvest.records["r" .. n]
    if record then
        Kill(n)
        if step % 9 == 0 then
            local id = 7000 + step
            quality[id] = 2 + step % 4
            record.items["New " .. id] = { id = id, count = 1, corpses = 1 }
        elseif step % 23 == 0 then
            Harvest.records["r" .. n] = nil
        elseif step % 31 == 0 then
            Harvest.records["r" .. n] = { mob = record.mob, zone = record.zone, minLevel = 60, corpses = 3, items = {} }
        end
    end
    WorldDrops:GreenText(16)
end
local kept = Words((WorldDrops:Bands()))
local hadKept = WorldDrops.HadText(WorldDrops:MobInfo("Mob 3").had)
WorldDrops.Forget()
check("after 400 kills the bands are what a fresh read gives", kept == Words((WorldDrops:Bands())))
check("and so is what you had from a mob", hadKept == WorldDrops.HadText(WorldDrops:MobInfo("Mob 3").had))

Harvest.records = {}
Harvest.changes = Harvest.changes + 1
check("a reset empties them", #(WorldDrops:Bands()) == 0)

suite.done()
