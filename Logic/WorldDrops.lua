-- Blackthornes Farmer -- Logic/WorldDrops.lua
-- How often green, blue, purple and orange gear drops, by the mob's level.
--
-- The owner asked (2026-10-13) whether the farm data could tell the chance
-- of a world drop, then for it in the kills panel, Rankings, the mob tooltip
-- and the search. It is worked out from the harvest, corpses opened and what
-- each held (Logic/Harvest.lua), never from anywhere else:
--
--   * Only gear counts: weapons and armour (the client's item class 2 or 4,
--     read with GetItemInfoInstant, which needs no item cache). A green gem
--     or recipe is not a world drop of gear.
--   * Quality is the colour of the item's loot link, kept by the kills panel
--     (Tracker:Looks), else what the client says for the item ID.
--   * Mobs are grouped by level, five levels a band, from the level the
--     record was taken at. A dungeon record has no level and is left out:
--     its bosses have their own loot.
--
-- The shipped harvest carries the same counts from the owner's own kills
-- (DB:WorldDrops, written by the import beside the creature types), so a
-- new player sees chances from the start. A band uses whichever has more
-- kills, the player's own or the shipped ones, never the two added, since
-- the owner's own save holds the shipped kills too.
--
-- Smooth play (2026-12-29): a corpse has its own record read again and no
-- other. The first read of a long history, and items the client names late,
-- are done a few at a time over frames (WorldDrops.LOOKS). Prices are read
-- only for the Rankings line that shows them (WorldDrops.Price), never on a
-- kill.

local _, ns = ...
local L = ns.L

local WorldDrops = ns.NewModule("WorldDrops")

WorldDrops.BAND = 5

-- A band's chance shows from this many kills, so it never guesses from a
-- handful.
WorldDrops.MIN_KILLS = 200

-- Kept bands are summed again after this long, in case sharing or an import
-- added kills without a corpse being opened here.
WorldDrops.KEEP_FOR = 60

-- How many items the kills panel and the mob tooltip may have looked up in
-- one frame. The rest follow, as many each frame.
WorldDrops.LOOKS = 300

-- The history is first read this many seconds after login.
WorldDrops.WARM = 6

-- Green, blue, purple, orange.
WorldDrops.QUALITIES = { 2, 3, 4, 5 }

local QUALITY_OF_COLOR = {}
for quality, color in pairs(ns.Tracker and ns.Tracker.QUALITY or {}) do
    QUALITY_OF_COLOR[color] = quality
end

local GEAR_CLASSES = { [2] = true, [4] = true }

--------------------------------------------------------------------------------
-- One item
--------------------------------------------------------------------------------

-- [itemID] = true or false, once the client has said.
local gear = {}

--- Is this a weapon or armour? Nil when the client will not say.
function WorldDrops.IsGear(itemID)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    if gear[itemID] ~= nil then return gear[itemID] end

    local instant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    if type(instant) ~= "function" then return nil end

    local ok, id, _, _, _, _, classID = pcall(instant, itemID)
    if not ok or id == nil then return nil end
    classID = tonumber(classID)
    if not classID then return nil end

    gear[itemID] = GEAR_CLASSES[classID] == true
    return gear[itemID]
end

function WorldDrops.ForgetGear()
    gear = {}
    WorldDrops.shippedKept = nil
end

--- An item's quality, 0 to 5, from its loot link's colour, else the client.
function WorldDrops.QualityOf(itemID, name)
    local looks = ns.db and type(ns.db.tracker) == "table" and ns.db.tracker.looks
    local look = type(looks) == "table" and name and looks[name]
    if type(look) == "table" and type(look.color) == "string" then
        local quality = QUALITY_OF_COLOR[look.color:lower()]
        if quality then return quality end
    end

    itemID = tonumber(itemID)
    if not itemID then return nil end

    local byID = C_Item and C_Item.GetItemQualityByID
    if type(byID) == "function" then
        local ok, quality = pcall(byID, itemID)
        if ok and type(quality) == "number" then return quality end
    end
    return nil
end

--- The item ID a harvest entry carries, else the one its loot link gave.
local function ItemIDOf(name, entry)
    local id = tonumber(type(entry) == "table" and entry.id)
    if id then return id end
    local looks = ns.db and type(ns.db.tracker) == "table" and ns.db.tracker.looks
    local look = type(looks) == "table" and looks[name]
    return type(look) == "table" and tonumber(look.id) or nil
end

--- Green or better gear: its quality, else nil.
function WorldDrops.WorldQuality(itemID, name)
    local quality = WorldDrops.QualityOf(itemID, name)
    if not quality or quality < 2 then return nil end
    if WorldDrops.IsGear(itemID) ~= true then return nil end
    return math.min(quality, 5)
end

--------------------------------------------------------------------------------
-- Bands
--------------------------------------------------------------------------------

function WorldDrops.Band(level)
    level = tonumber(level)
    if not level or level < 1 then return nil end
    return math.floor(level / WorldDrops.BAND) * WorldDrops.BAND
end

--- A dungeon, raid or city: a boss's own loot, or no world mobs at all.
--- Some dungeon records carry a level (the target was readable), so the
--- zone is what tells.
function WorldDrops.Inside(zone)
    local inside = ns.Spots and ns.Spots.INSIDE
    if type(inside) ~= "table" or type(zone) ~= "string" then return false end
    if inside[zone] then return true end
    local english = ns.Spots.English and ns.Spots.English(zone)
    return english ~= nil and inside[english] ~= nil
end

--- The band a harvest record counts in, or nil when it does not count.
function WorldDrops.RecordBand(record)
    if WorldDrops.Inside(record.zone) then return nil end
    return WorldDrops.Band(record.minLevel)
end

function WorldDrops.BandLabel(band)
    if band == 0 then return L.Format("Levels %d-%d", 1, WorldDrops.BAND - 1) end
    return L.Format("Levels %d-%d", band, band + WorldDrops.BAND - 1)
end

-- `items[quality][id]` is how many corpses held each item of that colour
-- (the World Drops strip), `counts` how many of it dropped (two in one
-- corpse are worth two).
local function NewBand(band)
    return { band = band, kills = 0, drops = { [2] = 0, [3] = 0, [4] = 0, [5] = 0 },
        best = nil,
        items = { [2] = {}, [3] = {}, [4] = {}, [5] = {} },
        counts = { [2] = {}, [3] = {}, [4] = {}, [5] = {} } }
end

--- `n` more corpses in this band held item `id`, `count` of it in all. Both
--- may be below 0, to take a record's old sum back out.
local function AddItem(band, id, quality, n, count)
    local items, counts = band.items[quality], band.counts[quality]
    local held, had = (items[id] or 0) + n, (counts[id] or 0) + (count or n)
    items[id] = held ~= 0 and held or nil
    counts[id] = had ~= 0 and had or nil
end

--- What the world drops of `quality` in this band sell for: the copper all
--- the priced ones come to, and how many those are. Kept until the band
--- moves or KEEP_FOR passes. `tick` is called once an item.
function WorldDrops.Price(entry, quality, tick)
    local now = type(GetTime) == "function" and GetTime() or 0
    entry.prices = entry.prices or {}
    local kept = entry.prices[quality]
    if kept and kept.moves == entry.moves and now >= kept.at and now - kept.at < WorldDrops.KEEP_FOR then
        return kept.value, kept.priced
    end

    local price = { at = now, moves = entry.moves, value = 0, priced = 0 }
    -- Listed first: a kill between two frames may add an item.
    local list = {}
    for id, count in pairs(entry.counts[quality]) do list[#list + 1] = { id, count } end
    for _, item in ipairs(list) do
        if tick then tick() end
        local each = ns.Value and ns.Value:UnitPrice(item[1])
        if each and each > 0 then
            price.value = price.value + each * item[2]
            price.priced = price.priced + item[2]
        end
    end
    entry.prices[quality] = price
    return price.value, price.priced
end

--------------------------------------------------------------------------------
-- The player's own records, each summed once
--------------------------------------------------------------------------------

-- What a record with no world drops adds. Read only.
local NONE = {}

-- [mob] = { level, had }, kept until one of the mob's records moves.
local mobInfo = {}

-- sums[record]    what the record adds to the bands now, and `sums` holds
--                 only records that are in the bands
-- bands[band]     the sums added up
-- todo, queued    records to read, the last one first; the same as a set
-- waiting[id]     the records holding an item the client has yet to name
-- arrived[id]     true once it came in
-- asks            items to ask the client for again
-- looked          the harvest has been walked
-- whole           every record has been read once
-- moves           goes up each time a record's sum moves
local own

local function NewOwn()
    return { sums = {}, count = 0, bands = {}, todo = {}, queued = {}, waiting = {}, arrived = {},
        asks = {}, whole = false, moves = 0 }
end
own = NewOwn()

-- Records read in full, so a test can see a kill reads its own alone.
WorldDrops.recordsRead = 0

local function Queue(record)
    if own.queued[record] then return end
    own.queued[record] = true
    own.todo[#own.todo + 1] = record
end

--- Read one record: what it adds, and how many items were looked at.
local function ReadRecord(record)
    WorldDrops.recordsRead = WorldDrops.recordsRead + 1
    local sum = { corpses = tonumber(record.corpses) or 0, seen = record.corpses, mob = record.mob,
        band = WorldDrops.RecordBand(record), drops = NONE, items = NONE }
    local looks = 0

    for name, entry in pairs(type(record.items) == "table" and record.items or NONE) do
        looks = looks + 1
        local id = ItemIDOf(name, entry)
        local quality = id and WorldDrops.WorldQuality(id, name)
        if quality then
            local n = tonumber(entry.corpses) or 0
            if sum.items == NONE then sum.drops, sum.items = {}, {} end
            sum.drops[quality] = (sum.drops[quality] or 0) + n
            sum.items[#sum.items + 1] = { id = id, name = name, quality = quality,
                corpses = n, count = tonumber(entry.count) or n }
        elseif id and (WorldDrops.IsGear(id) == nil or WorldDrops.QualityOf(id, name) == nil) then
            -- The client has not said yet: the record is read again once
            -- the item comes in.
            own.waiting[id] = own.waiting[id] or {}
            own.waiting[id][record] = true
        end
    end
    return sum, looks
end

--- Put a sum in its band (`sign` 1) or take it out again (-1).
local function AddSum(sum, sign)
    if sum.mob ~= nil then mobInfo[sum.mob] = nil end
    if not sum.band or sum.corpses <= 0 then return end
    local band = own.bands[sum.band] or NewBand(sum.band)
    own.bands[sum.band] = band
    band.moves = (band.moves or 0) + 1
    band.itemLists = nil
    band.kills = band.kills + sign * sum.corpses
    for quality, n in pairs(sum.drops) do band.drops[quality] = band.drops[quality] + sign * n end
    for _, item in ipairs(sum.items) do
        AddItem(band, item.id, item.quality, sign * item.corpses, sign * item.count)
        if sign < 0 then
            if band.best == item then
                band.best, band.bestLost = nil, math.max(item.quality, band.bestLost or 0)
            end
        elseif not band.best or item.quality > band.best.quality then
            band.best = item
        end
    end
    if band.kills <= 0 then own.bands[sum.band] = nil end
end

--- Read a record again and swap its old sum for the new one. Returns how
--- many items were looked at.
local function CountRecord(record)
    local sum, looks = ReadRecord(record)
    local old = own.sums[record]
    if old then AddSum(old, -1) else own.count = own.count + 1 end
    AddSum(sum, 1)
    own.sums[record] = sum
    own.moves = own.moves + 1
    return looks
end

--- A band whose best item was taken out finds its best again.
local function MendBest()
    local lost
    for _, band in pairs(own.bands) do
        if band.bestLost then
            if band.best and band.best.quality >= band.bestLost then
                band.bestLost = nil  -- the same record put as good a one back
            else
                lost = true
            end
        end
    end
    if not lost then return end
    for _, sum in pairs(own.sums) do
        local band = sum.band and sum.corpses > 0 and own.bands[sum.band]
        if band and band.bestLost then
            for _, item in ipairs(sum.items) do
                if not band.best or item.quality > band.best.quality then band.best = item end
            end
        end
    end
    for _, band in pairs(own.bands) do band.bestLost = nil end
end

local function Moved(record, sum)
    return not sum or sum.seen ~= record.corpses or sum.mob ~= record.mob
end

--- Find the records that moved since the last look: plain table reads, no
--- question to the client.
local function FindMoved()
    own.looked = true
    local records = ns.Harvest and ns.Harvest.records or NONE
    local sums, known = own.sums, 0
    local unread = #own.todo > 0
    -- Thousands on every kill, so a record that stands costs two compares.
    for _, record in next, records do
        local sum = sums[record]
        if sum then
            known = known + 1
            if sum.seen ~= record.corpses or sum.mob ~= record.mob then Queue(record) end
        elseif type(record) == "table" then
            Queue(record)
        end
    end
    if known == own.count and not unread then return end

    -- Some are gone (a reset, a mob's records put together).
    local here, gone = {}, {}
    for _, record in pairs(records) do here[record] = true end
    -- One still to be read may be gone too.
    local todo = {}
    for _, record in ipairs(own.todo) do
        if here[record] then todo[#todo + 1] = record else own.queued[record] = nil end
    end
    own.todo = todo
    for record in pairs(sums) do
        if not here[record] then gone[#gone + 1] = record end
    end
    for _, record in ipairs(gone) do
        AddSum(sums[record], -1)
        sums[record] = nil
        own.count = own.count - 1
        own.moves = own.moves + 1
    end
end

--- Have the records holding an item that came in read again.
local function Settle()
    for id in pairs(own.arrived) do
        own.arrived[id] = nil
        local holders = own.waiting[id]
        own.waiting[id] = nil
        for record in pairs(holders or NONE) do
            if own.sums[record] then Queue(record) end
        end
    end
end

--- The client can say what this item is now.
function WorldDrops:ItemArrived(itemID)
    if itemID and own.waiting[itemID] then own.arrived[itemID] = true end
end

--- Read what is waiting to be read. With `limit`, no more than about that
--- many items, and the rest over the next frames.
local function Work(tick, limit)
    local looks = 0
    Settle()
    while true do
        local record = table.remove(own.todo)
        if record then
            own.queued[record] = nil
            looks = looks + CountRecord(record)
            if tick then tick() end
            if limit and looks >= limit then break end
        else
            own.whole = own.looked or false
            -- Asked again in small bites whoever is asking.
            local id = (tick or looks < WorldDrops.LOOKS) and table.remove(own.asks)
            if not id then break end
            looks = looks + 1
            if WorldDrops.IsGear(id) ~= nil and WorldDrops.QualityOf(id) ~= nil then
                WorldDrops:ItemArrived(id)
                Settle()
            end
            if tick then tick() end
        end
    end
    -- The last record may be the one that filled the frame.
    if own.looked and #own.todo == 0 then own.whole = true end
    MendBest()
    if #own.todo > 0 or #own.asks > 0 then WorldDrops:Later() end
    return looks
end

--- Look for records that moved, when a corpse was opened or a minute has
--- gone by (a merge from sharing or an import does not tell us).
local function Look(now)
    local changes = ns.Harvest and ns.Harvest.changes or 0
    local late = not own.at or now - own.at >= WorldDrops.KEEP_FOR or now < own.at
    if late or own.changes ~= changes then
        own.changes = changes
        if late then own.at = now end
        FindMoved()
    end
    -- An item the client never tells us about is asked for once a minute.
    if own.whole and #own.asks == 0
        and (not own.askedAt or now - own.askedAt >= WorldDrops.KEEP_FOR or now < own.askedAt) then
        if own.askedAt then
            for id in pairs(own.waiting) do own.asks[#own.asks + 1] = id end
        end
        own.askedAt = now
    end
end

--- Go on with the reading, a few items a frame.
function WorldDrops:Later()
    if self.reading or type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
    self.reading = true
    C_Timer.After(0, function()
        WorldDrops.reading = nil
        local wasWhole = own.whole
        -- Records may have gone, or been put together, since the last frame.
        Look(type(GetTime) == "function" and GetTime() or 0)
        -- A record that can't be read is left out, and the rest go on.
        local ok, err = pcall(Work, nil, WorldDrops.LOOKS)
        if not ok then
            ns.Debug("world drops over frames:", tostring(err))
            if #own.todo > 0 then WorldDrops:Later() end
        end
        if own.whole and not wasWhole then
            -- One more look: putting two records together moves no counter.
            FindMoved()
            if #own.todo > 0 then WorldDrops:Later() end
        end
        -- An open card left its line out until now, whoever read the last.
        if own.whole and WorldDrops.wanted then
            WorldDrops.wanted = nil
            if ns.TrackerUI and ns.TrackerUI.Refresh then pcall(ns.TrackerUI.Refresh, ns.TrackerUI) end
        end
    end)
end

--- What one harvest record adds: its band, kills and world drops.
function WorldDrops:RecordSum(record)
    if type(record) ~= "table" then return nil end
    if Moved(record, own.sums[record]) then CountRecord(record) end
    return own.sums[record]
end

-- Own, Shipped and Bands take `tick`, called once for each row read, so
-- Rankings can lay the bands out over frames (Rankings:BuildSoon); without
-- it they do it in one go. The bands are the live ones: a later corpse moves
-- them.
local function Nothing() end

--- The player's own bands, from the harvest.
function WorldDrops:Own(tick)
    FindMoved()
    Work(tick)
    return own.bands
end

--- The shipped bands, from the owner's kills (DB:WorldDrops).
function WorldDrops:Shipped(tick)
    tick = tick or Nothing
    local data = ns.DB and ns.DB.worldDrops
    local bands = {}
    if type(data) ~= "table" then return bands end

    -- The shipped rows never change while you play, and summing them on
    -- every kill was a fifth of the kills panel's work (2026-12-01). Kept
    -- for KEEP_FOR, and not at all while the client has yet to say what an
    -- item is.
    local now = type(GetTime) == "function" and GetTime() or 0
    local kept = self.shippedKept
    if kept and kept.data == data and now - kept.at < WorldDrops.KEEP_FOR and now >= kept.at then
        return kept.bands
    end
    local unsure = false

    for key, count in pairs(type(data.kills) == "table" and data.kills or {}) do
        local band, kills = tonumber(key), tonumber(count)
        if band and kills and kills > 0 then
            bands[band] = NewBand(band)
            bands[band].kills = kills
        end
    end

    for _, row in ipairs(type(data.drops) == "table" and data.drops or {}) do
        tick()
        local band, id, quality, n = tonumber(row[1]), tonumber(row[2]), tonumber(row[3]), tonumber(row[4])
        local entry = band and bands[band]
        local isGear = entry and id and quality and quality >= 2 and n and WorldDrops.IsGear(id)
        if isGear == nil and entry and id and quality and quality >= 2 and n then unsure = true end
        if isGear == true then
            quality = math.min(quality, 5)
            entry.drops[quality] = entry.drops[quality] + n
            AddItem(entry, id, quality, n)
            if not entry.best or quality > entry.best.quality then
                entry.best = { id = id, quality = quality }
            end
        end
    end

    self.shippedKept = not unsure and { data = data, at = now, bands = bands } or nil
    return bands
end

local kept

--- Every band with kills, lowest first: the player's own where they have
--- killed more there than the shipped data has, else the shipped ones.
--- With `soon` it never holds the game: nil until the history has been read
--- once over frames. With `tick` the prices are read too.
function WorldDrops:Bands(tick, soon)
    local now = type(GetTime) == "function" and GetTime() or 0
    Look(now)
    if #own.todo > 0 or #own.asks > 0 or next(own.arrived) then
        if soon then
            -- Every open card asks in the same frame: they share one limit.
            if own.frame ~= now then own.frame, own.spent = now, 0 end
            local left = WorldDrops.LOOKS - own.spent
            if left > 0 then own.spent = own.spent + Work(nil, left) end
        else
            Work(tick)
        end
    end
    if own.looked and #own.todo == 0 then own.whole = true end
    if soon and not own.whole then
        self.wanted = true
        return nil
    end
    own.whole = true

    if not (kept and kept.moves == own.moves and now >= kept.at and now - kept.at < WorldDrops.KEEP_FOR) then
        local shipped = self:Shipped(tick)
        local byBand, list = {}, {}
        for band, entry in pairs(shipped) do byBand[band] = entry end
        for band, entry in pairs(own.bands) do
            if not byBand[band] or entry.kills >= byBand[band].kills then byBand[band] = entry end
        end
        for _, entry in pairs(byBand) do list[#list + 1] = entry end
        table.sort(list, function(a, b) return a.band < b.band end)
        kept = { moves = own.moves, at = now, list = list, byBand = byBand }
    end

    local list, byBand = kept.list, kept.byBand
    if tick then
        for _, entry in ipairs(list) do
            for _, quality in ipairs(WorldDrops.QUALITIES) do WorldDrops.Price(entry, quality, tick) end
        end
    end
    return list, byBand
end

function WorldDrops.Forget()
    kept = nil
    WorldDrops.shippedKept = nil
    mobInfo = {}
    own = NewOwn()
end

--- Read the history once, over frames, before the first card asks for it.
function WorldDrops:OnEnable()
    ns.RegisterEvent(self, "GET_ITEM_INFO_RECEIVED", function(_, _, itemID, success)
        -- No such item: reading its records again would only ask once more.
        if success == false then return end
        WorldDrops:ItemArrived(ns.Harvest.ReadableNumber(itemID))
    end)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(WorldDrops.WARM, function()
            if own.whole or not WorldDrops:IsEnabled() then return end
            FindMoved()
            WorldDrops:Later()
        end)
    end
end

--- Enough kills in this band to say a chance?
function WorldDrops.Measured(entry)
    return type(entry) == "table" and entry.kills >= WorldDrops.MIN_KILLS
end

--- "1 in 25" for `drops` in `kills`.
function WorldDrops.OneIn(kills, drops)
    if not drops or drops <= 0 then return nil end
    return math.max(1, math.floor(kills / drops + 0.5))
end

--- The band for a mob of this level, or nil.
function WorldDrops:ForLevel(level)
    local band = WorldDrops.Band(level)
    if not band then return nil end
    local _, byBand = self:Bands(nil, true)
    return byBand and byBand[band]
end

--- "1 in 25 kills" for green gear at this level, or nil while there are too
--- few kills to say or none has dropped.
function WorldDrops:GreenText(level)
    local entry = self:ForLevel(level)
    if not WorldDrops.Measured(entry) then return nil end
    local one = WorldDrops.OneIn(entry.kills, entry.drops[2])
    if not one then return nil end
    return L.Format("1 in %d kills", one), entry
end

--- What gear of `quality` (green when nil) adds to a kill in this band, in
--- copper, or nil.
function WorldDrops.Worth(entry, quality)
    quality = quality or 2
    if not WorldDrops.Measured(entry) or (entry.drops[quality] or 0) == 0 then return nil end
    local value, priced = WorldDrops.Price(entry, quality)
    if priced == 0 then return nil end
    -- The ones priced stand for all of them.
    local each = value / priced
    return math.floor(each * entry.drops[quality] / entry.kills + 0.5)
end

--- The greens' worth a kill, as the Rankings rows read it on Era.
function WorldDrops.GreenWorth(entry) return WorldDrops.Worth(entry, 2) end

--- The items of `quality` that dropped in this band, most first:
--- { { id, count }, ... }. Built once per band and kept with it, so a redraw
--- never sorts them again (dropped when a corpse moves the band).
function WorldDrops.Items(entry, quality)
    if type(entry) ~= "table" or type(entry.items) ~= "table" then return {} end
    entry.itemLists = entry.itemLists or {}
    local list = entry.itemLists[quality]
    if list then return list end
    list = {}
    for id, count in pairs(entry.items[quality] or {}) do
        list[#list + 1] = { id = id, count = count }
    end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.id < b.id
    end)
    entry.itemLists[quality] = list
    return list
end

--------------------------------------------------------------------------------
-- Mobs
--------------------------------------------------------------------------------

--- A mob's level as the harvest last saw it, highest record first.
function WorldDrops:MobLevel(mob)
    local level
    for _, record in pairs(ns.Harvest and ns.Harvest.records or {}) do
        if record.mob == mob and WorldDrops.RecordBand(record) then
            level = math.max(level or 0, tonumber(record.minLevel))
        end
    end
    if level then return level end
    local shipped = ns.DB and ns.DB.worldDrops and ns.DB.worldDrops.mobs
    local row = type(shipped) == "table" and shipped[mob]
    return type(row) == "table" and tonumber(row[1]) or nil
end

--- How many of each quality you have had from this mob: { [2] = n, ... }.
function WorldDrops:Had(mob)
    local had = { [2] = 0, [3] = 0, [4] = 0, [5] = 0 }
    for _, record in pairs(ns.Harvest and ns.Harvest.records or {}) do
        if record.mob == mob then
            local sum = self:RecordSum(record)
            for quality, n in pairs(sum and sum.drops or {}) do
                had[quality] = had[quality] + n
            end
        end
    end
    return had
end

--- A mob's level and what you have had from it, kept until its next corpse.
function WorldDrops:MobInfo(mob)
    local info = mobInfo[mob]
    if info then return info end
    info = { level = self:MobLevel(mob), had = self:Had(mob) }
    mobInfo[mob] = info
    return info
end

local HAD_COLORS = { [2] = "ff1eff00", [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000" }
local function HadWords(quality, n)
    if quality == 2 then return L.Format("%d green", n) end
    if quality == 3 then return L.Format("%d blue", n) end
    if quality == 4 then return L.Format("%d purple", n) end
    return L.Format("%d orange", n)
end

--- "2 green  1 blue" in their colours: green always, the rest once had.
function WorldDrops.HadText(had)
    local parts = {}
    for _, quality in ipairs(WorldDrops.QUALITIES) do
        local n = type(had) == "table" and had[quality] or 0
        if quality == 2 or n > 0 then
            parts[#parts + 1] = ("|c%s%s|r"):format(HAD_COLORS[quality], HadWords(quality, n))
        end
    end
    return table.concat(parts, "  ")
end

--- The two lines under an open mob in the kills panel, or nil: the chance of
--- green gear at its level and what you have had from it.
function WorldDrops:CardLines(mob)
    if not mob or not self:IsEnabled() then return nil end
    -- The bands first: they find the records that moved.
    if not self:Bands(nil, true) then return nil end
    local info = self:MobInfo(mob)
    if not info.level then return nil end
    local chance = self:GreenText(info.level)
    if not chance then return nil end
    return {
        label = L.Format("World drops, level %d", info.level),
        chance = chance,
        had = WorldDrops.HadText(info.had),
    }
end

--- The mobs that have dropped the most green gear or better, most first:
--- { name, zone, location, minLevel, maxLevel, kills, drops }. Your own
--- kills of a mob stand when there are more of them than shipped.
function WorldDrops:BestMobs(max)
    local mobs = {}

    local data = ns.DB and ns.DB.worldDrops
    local shipped = type(data) == "table" and type(data.mobs) == "table" and data.mobs or {}
    for name, row in pairs(shipped) do
        if type(row) == "table" and tonumber(row[3]) then
            mobs[name] = { name = name, minLevel = tonumber(row[1]), maxLevel = tonumber(row[2]),
                kills = tonumber(row[3]), zone = row[4], location = row[5], drops = 0 }
        end
    end
    for _, row in ipairs(type(data) == "table" and type(data.drops) == "table" and data.drops or {}) do
        local mob = mobs[row[5]]
        if mob and WorldDrops.IsGear(row[2]) == true and (tonumber(row[3]) or 0) >= 2 then
            mob.drops = mob.drops + (tonumber(row[4]) or 0)
        end
    end

    local mine = {}
    self:Own()
    for _, record in pairs(ns.Harvest and ns.Harvest.records or {}) do
        local sum = self:RecordSum(record)
        if sum and sum.band and record.mob then
            local mob = mine[record.mob] or { name = record.mob, kills = 0, drops = 0 }
            mine[record.mob] = mob
            mob.kills = mob.kills + sum.corpses
            for _, n in pairs(sum.drops) do mob.drops = mob.drops + n end
            -- The spot it was killed most at names where to go.
            if not mob.best or sum.corpses > mob.best then
                mob.best = sum.corpses
                mob.zone, mob.location = record.zone, record.location
                mob.minLevel, mob.maxLevel = tonumber(record.minLevel), tonumber(record.maxLevel)
            end
        end
    end
    for name, mob in pairs(mine) do
        if not mobs[name] or mob.kills >= mobs[name].kills then mobs[name] = mob end
    end

    local list = {}
    for _, mob in pairs(mobs) do
        local hidden = ns.DB and ns.DB.IsHiddenSource and ns.DB:IsHiddenSource(mob.name)
        if mob.drops > 0 and mob.zone and not hidden then list[#list + 1] = mob end
    end
    table.sort(list, function(a, b)
        if a.drops ~= b.drops then return a.drops > b.drops end
        if a.kills ~= b.kills then return a.kills < b.kills end
        return a.name < b.name
    end)
    while max and #list > max do table.remove(list) end
    return list
end

--------------------------------------------------------------------------------
-- The search: "greens", "world drops"
--------------------------------------------------------------------------------

local SEARCH_WORDS = { "greens", "green gear", "green items", "world drop", "world drops",
    "blues", "epics", "weltdrops", "grüne" }

function WorldDrops.IsQuery(query)
    query = type(query) == "string" and query:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if query == "" then return false end
    for _, word in ipairs(SEARCH_WORDS) do
        if query == word then return true end
    end
    local translated = L["greens"]
    return translated ~= "greens" and query == translated:lower()
end

--- A search result, shaped like an item from the database, whose spots are
--- the mobs best for green gear, each with its chance.
function WorldDrops:SearchItem()
    local sources = {}
    for _, mob in ipairs(self:BestMobs(15)) do
        sources[#sources + 1] = { kind = "mob", name = mob.name, zone = mob.zone,
            location = mob.location, minLevel = mob.minLevel or 1,
            maxLevel = mob.maxLevel or mob.minLevel,
            chance = math.floor(mob.drops / mob.kills * 1000 + 0.5) / 10,
            dropText = L.Format("%1$d in %2$d", mob.drops, mob.kills),
            provenance = "forever" }
    end
    if #sources == 0 then return nil end
    return { name = L["Green gear and better"], category = L["World drops"],
        aliases = {}, sources = sources, worldDrops = true, keepOrder = true }
end

--------------------------------------------------------------------------------
-- The shipped counts (tools/harvest_import.py)
--------------------------------------------------------------------------------

local DB = ns.DB

--- Hand the shipped counts in. Called from the end of Data/Data_Harvested.lua.
function DB:WorldDrops(data)
    if type(data) == "table" then self.worldDrops = data end
    WorldDrops.Forget()
end

local function Quote(text)
    return '"' .. tostring(text):gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

--- The block the harvest export writes: kills by band, every green or better
--- item by band with its corpses and mob, and those mobs. Quality comes from
--- the loot links kept in the save; whether it is gear is left to the game.
function WorldDrops:ExportBlock()
    local kills, drops, mobs = {}, {}, {}

    for _, record in pairs(ns.Harvest and ns.Harvest.records or {}) do
        local band = WorldDrops.RecordBand(record)
        local corpses = tonumber(record.corpses) or 0
        if band and corpses > 0 and record.mob and not ns.Harvest.Unnamed(record) then
            kills[band] = (kills[band] or 0) + corpses
            for name, entry in pairs(type(record.items) == "table" and record.items or {}) do
                local id = ItemIDOf(name, entry)
                local quality = id and WorldDrops.QualityOf(id, name)
                if quality and quality >= 2 then
                    drops[#drops + 1] = { band, id, math.min(quality, 5),
                        tonumber(entry.corpses) or 0, record.mob }
                    local mob = mobs[record.mob]
                    if not mob or corpses > mob.most then
                        mobs[record.mob] = { most = corpses,
                            minLevel = tonumber(record.minLevel), maxLevel = tonumber(record.maxLevel) or tonumber(record.minLevel),
                            zone = record.zone, location = record.location, kills = mob and mob.kills or 0 }
                    end
                end
            end
        end
    end

    if #drops == 0 then return nil end

    -- A mob's kills are every record of it, wherever it was killed.
    for _, record in pairs(ns.Harvest.records) do
        local mob = record.mob and mobs[record.mob]
        if mob and WorldDrops.RecordBand(record) then
            mob.kills = mob.kills + (tonumber(record.corpses) or 0)
        end
    end

    table.sort(drops, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        if a[5] ~= b[5] then return a[5] < b[5] end
        if a[2] ~= b[2] then return a[2] < b[2] end
        -- The same drop at two spots: settled too, so the same save always
        -- writes the same file.
        if a[4] ~= b[4] then return a[4] < b[4] end
        return a[3] < b[3]
    end)

    -- Guarded, because Equipment's and Pets' tools read this file with a DB
    -- that has only RegisterItem.
    local out = { "if DB.WorldDrops then DB:WorldDrops({", "    kills = {" }
    local bands = {}
    for band in pairs(kills) do bands[#bands + 1] = band end
    table.sort(bands)
    for _, band in ipairs(bands) do
        out[#out + 1] = ("        [%d] = %d,"):format(band, kills[band])
    end
    out[#out + 1] = "    },"
    out[#out + 1] = "    -- band, item ID, quality, corpses that held it, mob"
    out[#out + 1] = "    drops = {"
    for _, row in ipairs(drops) do
        out[#out + 1] = ("        { %d, %d, %d, %d, %s },"):format(row[1], row[2], row[3], row[4], Quote(row[5]))
    end
    out[#out + 1] = "    },"
    out[#out + 1] = "    -- lowest level, highest level, kills, zone, where in it"
    out[#out + 1] = "    mobs = {"
    local names = {}
    for name in pairs(mobs) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local mob = mobs[name]
        out[#out + 1] = ("        [%s] = { %d, %d, %d, %s%s },"):format(Quote(name),
            mob.minLevel or 0, mob.maxLevel or mob.minLevel or 0, mob.kills, Quote(mob.zone or "?"),
            mob.location and (", " .. Quote(mob.location)) or "")
    end
    out[#out + 1] = "    },"
    out[#out + 1] = "}) end"
    return table.concat(out, "\n")
end

--------------------------------------------------------------------------------
-- Turning it on and off, and the chat command
--------------------------------------------------------------------------------

function WorldDrops:IsEnabled()
    return not (ns.db and ns.db.worldDrops == false)
end

function WorldDrops:SetEnabled(on)
    ns.db.worldDrops = on and true or false
    if ns.TrackerUI and ns.TrackerUI.Refresh then pcall(ns.TrackerUI.Refresh, ns.TrackerUI) end
    if ns.RankingsUI and ns.RankingsUI.Refresh then pcall(ns.RankingsUI.Refresh, ns.RankingsUI) end
    if ns.KillTooltip and ns.KillTooltip.ForgetKept then ns.KillTooltip.ForgetKept() end
end

local function QualityName(quality)
    if quality == 3 then return L["Blue"] end
    if quality == 4 then return L["Purple"] end
    return L["Orange"]
end

--- The bands as chat lines.
function WorldDrops:Lines()
    local lines = {}
    for _, entry in ipairs((self:Bands())) do
        local label = WorldDrops.BandLabel(entry.band)
        if not WorldDrops.Measured(entry) then
            lines[#lines + 1] = L.Format("%1$s: %2$d kills, too few to say yet", label, entry.kills)
        else
            local one = WorldDrops.OneIn(entry.kills, entry.drops[2])
            lines[#lines + 1] = one
                and L.Format("%1$s: green gear 1 in %2$d kills (%3$d in %4$d)", label, one, entry.drops[2], entry.kills)
                or L.Format("%1$s: no green gear in %2$d kills", label, entry.kills)
            for _, quality in ipairs({ 3, 4, 5 }) do
                if entry.drops[quality] > 0 then
                    lines[#lines + 1] = "   " .. L.Format("%1$s: %2$d in %3$d kills",
                        QualityName(quality), entry.drops[quality], entry.kills)
                end
            end
        end
    end
    if #lines == 0 then lines[1] = L["No kills with a level yet."] end
    return lines
end

ns.RegisterCommand("worlddrops", L["world drop chances by mob level, or turn them on or off"], function(arg)
    arg = (arg or ""):lower()
    if arg == "on" or arg == "off" then
        WorldDrops:SetEnabled(arg == "on")
        ns.Print(WorldDrops:IsEnabled() and L["world drop chances on."] or L["world drop chances off."])
        if ns.SettingsUI then ns.SettingsUI:Refresh() end
        return
    end
    ns.Print(L["World drops, green gear and better, by mob level:"])
    for _, line in ipairs(WorldDrops:Lines()) do ns.Print("  " .. line) end
end)
