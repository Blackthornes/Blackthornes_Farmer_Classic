-- Blackthornes Farmer -- Logic/Share.lua
-- Kills, drop rates, gathering and fishing shared with your other account.
--
-- Asked 2026-10-11 (a viewer's question on stream, the owner agreeing): WoW
-- keeps each account's saved data apart, so Farmer on one account could not
-- see what Farmer on the other had measured. This is the same pairing as
-- Tradeskills' account link (Logic/AccountLink.lua): each side names a
-- character on the other account in Settings > Sharing, and while both are
-- logged in they whisper each other. Off until ticked and a name is typed.
--
-- What is shared is counts only: the loot harvest (corpses and what they
-- held), the lifetime kill tally, nodes gathered and spots fished. Not
-- goals, settings or positions.
--
-- How two accounts' counts add up without ever counting one twice:
--   * Each side sends only what it counted ITSELF: its totals less what it
--     has already taken from partners. So a count goes round no loop, and
--     with three accounts nothing is passed on.
--   * The other side adds only what is new since it last heard: for every
--     number it keeps the largest value seen from that partner
--     (`shareIn[partner].credit`), and adds the difference. A message heard
--     twice adds nothing the second time; a partner whose counts went down
--     (a reset) adds nothing until they pass what was already taken.
--   * Taken counts are merged into the ordinary tables, so Rankings, the
--     tooltip and the drop rates just work. They cannot be taken back out.
--
-- What keeps it safe, as in Tradeskills:
--   * Only whispers, only from a name this side typed, and only after that
--     side typed this one (a hello from anyone else gets no answer).
--   * Every field is whitelisted and checked for its type and size; strings
--     lose their "|" (no colour, link or texture codes from someone else).
--   * Nothing is run, and nothing is relayed.
--
-- Saved, account wide, never renamed: `shareData` (on or off), `shareNames`
-- (the other account's characters, full names, comma apart) and `shareIn`
-- (`[partner] = { name, hashes, credit }`: what was heard and taken).
--
-- Smooth play: the lists are cut into frame-sized slices, nothing runs in
-- combat, and what is sent goes out a batch at a time as the pacing allows.
--
-- Guildmates use the same conversation (Logic/GuildShare.lua): a state with
-- `guild` set comes from GuildShare:PartnerFor instead of the typed names,
-- and carries where its counts go instead of the player's own tables:
-- `sections` (the ones shared), `store(key, create)` and `book()` (ledgers).
-- Such a state also sets `apart` (its records keep the key they came with),
-- `id` (the Farmer its manifest must name) and `owner` (told Compared and
-- Received). Logic/Contribute.lua adds two more: `giveOnly` (this side
-- serves and never asks) and `takeOnly` (this side asks and never says
-- what it has).

local _, ns = ...
local L = ns.L

local Share = ns.NewModule("Share")

local Comm = ns.Comm
local Serialize = ns.Serialize
local Util = ns.Util

Share.CHECK_SECONDS = 600
-- Records worked per frame when lists are built, and sent per message.
Share.SLICE = 30
Share.BATCH = 5
-- The most one section's manifest lists, and the most records a partner may
-- have us holding for one section.
Share.MAX_MANIFEST = 2500
Share.MAX_HELD = 6000
Share.MAX_WANT = 3000

local MAX_STRING = 120
local MAX_MAP = 400
local MAX_NUMBER = 2 ^ 31

--------------------------------------------------------------------------------
-- What is shared
--------------------------------------------------------------------------------

local function Set(list)
    local set = {}
    for _, name in ipairs(list) do set[name] = true end
    return set
end

-- Each record's fields: strings and fill numbers are taken only when the
-- field is empty, `add` numbers are added, `min` and `max` widen. A map's
-- value is "count" (a number to add) or the spec of its entries.
local ITEM_DROP = { strings = Set { "name" }, add = Set { "count", "corpses" }, fill = Set { "id" } }
local ITEM_NODE = { add = Set { "gathers", "count" }, fill = Set { "id" } }
local ITEM_CAST = { add = Set { "casts", "count" }, fill = Set { "id" } }

local SECTIONS = {
    { key = "h", what = "drop rates", label = L["drop rates"],
      spec = { strings = Set { "mob", "zone", "location" }, add = Set { "corpses" },
               min = Set { "minLevel" }, max = Set { "maxLevel" }, fill = Set { "npc" },
               coords = true, maps = { items = ITEM_DROP } } },
    { key = "g", what = "gathering", label = L["gathering"],
      spec = { strings = Set { "zone", "location", "node", "kind" }, add = Set { "gathers" },
               coords = true, maps = { items = ITEM_NODE } } },
    { key = "f", what = "fishing", label = L["fishing"],
      spec = { strings = Set { "zone", "location", "school" }, add = Set { "casts" },
               min = Set { "minSkill" }, max = Set { "maxSkill" },
               coords = true, maps = { items = ITEM_CAST } } },
    { key = "k", what = "kills", label = L["kills"],
      spec = { add = Set { "kills", "copper", "coinKills" },
               maps = { items = "count", qty = "count", stacks = "count", places = "count" } } },
}
Share.SECTIONS = SECTIONS

local BY_KEY = {}
for _, section in ipairs(SECTIONS) do BY_KEY[section.key] = section end

--- The saved table a section lives in; made if `create`.
function Share.Store(key, create)
    local db = ns.db
    if type(db) ~= "table" then return nil end

    if key == "h" then
        local records = ns.Harvest and ns.Harvest.records
        if type(records) ~= "table" and create then records = {} end
        return records
    elseif key == "g" then
        if create and ns.Gathering then return ns.Gathering:Store() end
        return type(db.gathering) == "table" and db.gathering.nodes or nil
    elseif key == "f" then
        if create and ns.Fishing then return ns.Fishing:Store() end
        return type(db.fishing) == "table" and db.fishing.spots or nil
    elseif key == "k" then
        if create and ns.Tracker then return ns.Tracker:Store() end
        return type(db.tracker) == "table" and db.tracker.mobs or nil
    end
end

--- What a record's key must be, from its own fields: a record sent under any
--- other key is not taken, so nothing lands where the addon never looks.
local KEYS = {
    h = function(record) return record.mob and ("%s|%s|%s"):format(record.mob, record.zone or "?", record.location or "") end,
    g = function(record) return ("%s|%s|%s"):format(record.zone or "?", record.location or "", record.node or "?") end,
    f = function(record) return ("%s|%s|%s"):format(record.zone or "?", record.location or "", record.school or "") end,
    k = function(_, key) return key end,
}

--------------------------------------------------------------------------------
-- Checking what arrives
--------------------------------------------------------------------------------

local function CleanString(value)
    if type(value) ~= "string" then return nil end
    value = value:gsub("|", "")
    if value == "" or #value > MAX_STRING then return nil end
    return value
end

local function CleanNumber(value)
    if type(value) ~= "number" or value ~= value then return nil end
    if value < 0 or value > MAX_NUMBER then return nil end
    return value
end

local function CleanCoords(value)
    if type(value) ~= "table" then return nil end
    local x, y = value[1], value[2]
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y then return nil end
    if math.abs(x) > 1e6 or math.abs(y) > 1e6 then return nil end
    return { x, y }
end

local function CleanRecord(spec, value)
    if type(value) ~= "table" then return nil end
    local out = {}

    for field in pairs(spec.strings or {}) do
        local text = CleanString(value[field])
        if text then out[field] = text end
    end
    for _, group in ipairs { spec.add or {}, spec.min or {}, spec.max or {}, spec.fill or {} } do
        for field in pairs(group) do
            local number = CleanNumber(value[field])
            if number then out[field] = number end
        end
    end
    if spec.coords then out.coords = CleanCoords(value.coords) end

    for field, sub in pairs(spec.maps or {}) do
        local map = value[field]
        if type(map) == "table" then
            local clean, count = {}, 0
            for name, entry in pairs(map) do
                local key = count < MAX_MAP and CleanString(name)
                if key then
                    local cleaned
                    if sub == "count" then cleaned = CleanNumber(entry) else cleaned = CleanRecord(sub, entry) end
                    if cleaned ~= nil then
                        clean[key] = cleaned
                        count = count + 1
                    end
                end
            end
            out[field] = clean
        end
    end
    return out
end
Share.CleanRecord = CleanRecord

--------------------------------------------------------------------------------
-- Taking a partner's counts
--------------------------------------------------------------------------------

--- Add what is new in `inn` (a checked record) to `own`, keeping in `credit`
--- the most of each number ever taken.
-- @return true when a count went up
local function Merge(spec, own, inn, credit)
    local added = false

    for field in pairs(spec.add or {}) do
        local value = inn[field]
        if value then
            local seen = credit[field] or 0
            if value > seen then
                own[field] = (tonumber(own[field]) or 0) + (value - seen)
                credit[field] = value
                added = true
            end
        end
    end
    for field in pairs(spec.min or {}) do
        if inn[field] then own[field] = math.min(tonumber(own[field]) or inn[field], inn[field]) end
    end
    for field in pairs(spec.max or {}) do
        if inn[field] then own[field] = math.max(tonumber(own[field]) or inn[field], inn[field]) end
    end
    for field in pairs(spec.fill or {}) do
        if own[field] == nil and inn[field] then own[field] = inn[field] end
    end
    for field in pairs(spec.strings or {}) do
        if own[field] == nil and inn[field] then own[field] = inn[field] end
    end
    if spec.coords and own.coords == nil and inn.coords then own.coords = inn.coords end

    for field, sub in pairs(spec.maps or {}) do
        local map = inn[field]
        if map then
            if type(own[field]) ~= "table" then own[field] = {} end
            if type(credit[field]) ~= "table" then credit[field] = {} end
            for name, entry in pairs(map) do
                if sub == "count" then
                    local seen = credit[field][name] or 0
                    if entry > seen then
                        own[field][name] = (tonumber(own[field][name]) or 0) + (entry - seen)
                        credit[field][name] = entry
                        added = true
                    end
                else
                    if type(own[field][name]) ~= "table" then
                        -- Every count starts at 0, as OwnRecord's do: a
                        -- 0 or missing count left it nil, and the next
                        -- loot's `entry.corpses + 1` raised.
                        local fresh = {}
                        for add in pairs(sub.add or {}) do fresh[add] = 0 end
                        own[field][name] = fresh
                    end
                    if type(credit[field][name]) ~= "table" then credit[field][name] = {} end
                    if Merge(sub, own[field][name], entry, credit[field][name]) then added = true end
                end
            end
        end
    end
    return added
end
Share.Merge = Merge

--- The record to take counts into, made if it is new. A kill tally goes
--- through the tracker, which sets a tally from before coin was counted
--- over kills aside first, so merged kills never skew an old average.
--- Two ledgers one partner holds for the same record (a mob kept as
--- "Creature #ID" and under its name, before and after a name was learned):
--- both are that partner's counts at two times, so the larger holds the
--- smaller. `hi` is the ledger to keep, `lo` what own counts took twice.
local function Combine(spec, a, b)
    local hi, lo = {}, {}
    for field in pairs(spec.add or {}) do
        local x, y = tonumber(a[field]), tonumber(b[field])
        if x and y then hi[field], lo[field] = math.max(x, y), math.min(x, y)
        else hi[field] = x or y end
    end
    for field, sub in pairs(spec.maps or {}) do
        local ma = type(a[field]) == "table" and a[field] or {}
        local mb = type(b[field]) == "table" and b[field] or {}
        if type(a[field]) == "table" or type(b[field]) == "table" then
            hi[field], lo[field] = {}, {}
            local names = {}
            for name in pairs(ma) do names[name] = true end
            for name in pairs(mb) do names[name] = true end
            for name in pairs(names) do
                local x, y = ma[name], mb[name]
                if sub == "count" then
                    x, y = tonumber(x), tonumber(y)
                    if x and y then hi[field][name], lo[field][name] = math.max(x, y), math.min(x, y)
                    else hi[field][name] = x or y end
                elseif type(x) == "table" and type(y) == "table" then
                    hi[field][name], lo[field][name] = Combine(sub, x, y)
                else
                    hi[field][name] = type(x) == "table" and x or y
                end
            end
        end
    end
    return hi, lo
end
Share.Combine = Combine

--- Takes `lo` (from Combine) back off a record's counts, never below 0.
local function Subtract(spec, own, lo)
    if type(own) ~= "table" or type(lo) ~= "table" then return end
    for field in pairs(spec.add or {}) do
        local value = tonumber(lo[field])
        if value and tonumber(own[field]) then own[field] = math.max(0, own[field] - value) end
    end
    for field, sub in pairs(spec.maps or {}) do
        local map, taken = own[field], lo[field]
        if type(map) == "table" and type(taken) == "table" then
            for name, value in pairs(taken) do
                if sub == "count" then
                    if tonumber(value) and tonumber(map[name]) then map[name] = math.max(0, map[name] - value) end
                else
                    Subtract(sub, map[name], value)
                end
            end
        end
    end
end
Share.Subtract = Subtract

--------------------------------------------------------------------------------
-- Names from another language's client
--
-- Every record is kept under the names the player's own client shows: a
-- German client keeps "Brachland", "Kupfervorkommen", "Kupfererz" where an
-- English one keeps "The Barrens", "Copper Vein", "Copper Ore". A record
-- from a client in another language went in as it came, beside this side's
-- own, so the Grind tab showed a second zone and vein with no spots and no
-- prices (a German player's report, 2026-11-28). Each record taken in is
-- named the way this client names it first:
--
-- * zones through Forever's game tables (Data/Zones.lua), whatever language
--   they came in;
-- * items by their ID: the data's English name on an English client, the
--   client's own name on any other;
-- * veins and herbs by what they gave: this side's own node that gives the
--   same item, or on an English client the data's node for that item;
-- * mobs by their ID: this side's own record of that mob;
-- * fishing schools by this side's own school in that zone with that catch.
--
-- Subzones have no table and stay as they came; the lists join by zone.
-- Nothing this side already kept is renamed. Each choice is remembered in
-- the partner's or import's ledger (`names`), so a later sync or a newer
-- text of the same data names it the same way and its counts meet the same
-- record and credit, never counted a second time.
--------------------------------------------------------------------------------

-- The most choices one ledger remembers. Past it new names stay as they came.
Share.MAX_NAMES = 4000
-- Seconds this side's own names are read once for, while records come in.
Share.OWN_NAMES_FOR = 10

--- `zone` in the English the data uses, from any language Forever's tables
--- know; else as it is.
function Share.EnglishZone(zone)
    if type(zone) ~= "string" then return zone end
    local english = ns.Spots and ns.Spots.English and ns.Spots.English(zone) or zone
    if english ~= zone then return english end
    local tables = type(ns.ZONE_DATA) == "table" and type(ns.ZONE_DATA.english) == "table" and ns.ZONE_DATA.english or {}
    for _, names in pairs(tables) do
        if type(names) == "table" and type(names[zone]) == "string" then return names[zone] end
    end
    return zone
end

--- `zone` as this client names it.
function Share.ZoneHere(zone)
    if type(zone) ~= "string" then return zone end
    local english = Share.EnglishZone(zone)
    if ns.Spots and ns.Spots.Show then return ns.Spots.Show(english) or english end
    return english
end

--- A "Lake Nazferiti, Stranglethorn Vale" place with its zone as this
--- client names it.
local function PlaceHere(place)
    if type(place) ~= "string" then return place end
    local location, zone = place:match("^(.*), ([^,]+)$")
    if not zone then return Share.ZoneHere(place) end
    return location .. ", " .. Share.ZoneHere(zone)
end

--- Item `id` as this client names it, or nil when it will not say.
function Share.ItemHere(id)
    id = tonumber(id)
    if not id or not ns.DB then return nil end
    if Util.EnglishClient() then
        local item = ns.DB:ByID()[id]
        if item and type(item.name) == "string" then return item.name end
    end
    return ns.DB.ClientItemName and ns.DB.ClientItemName(id) or nil
end

--- This side's own names, read from its records: { mobs = { [name] =
--- true }, npc = { [id] = name }, nodes = { [kind] = { [name] = true } },
--- byItem = { [kind] = { [item id] = { [zone] = name, any = name } } },
--- schools = { [zone .. "|" .. item id] = school } }. Read once for a few
--- seconds while records come in, not once a record.
function Share:OwnNames()
    local now = time()
    local kept = self.ownNames
    if kept and now - kept.at < Share.OWN_NAMES_FOR then return kept end

    local own = { at = now, mobs = {}, npc = {}, nodes = {}, byItem = {}, schools = {} }
    local function Top(items)
        local best, bestCount
        for _, entry in pairs(type(items) == "table" and items or {}) do
            local id, count = type(entry) == "table" and tonumber(entry.id), type(entry) == "table" and tonumber(entry.count) or 0
            if id and (not bestCount or count > bestCount) then best, bestCount = id, count end
        end
        return best
    end
    own.Top = Top

    local npcCorpses = {}
    for _, record in pairs(Share.Store("h") or {}) do
        if type(record) == "table" and type(record.mob) == "string" then
            own.mobs[record.mob] = true
            local npc, corpses = tonumber(record.npc), tonumber(record.corpses) or 0
            if npc and corpses >= (npcCorpses[npc] or -1) then
                own.npc[npc], npcCorpses[npc] = record.mob, corpses
            end
        end
    end
    for name in pairs(Share.Store("k") or {}) do
        if type(name) == "string" then own.mobs[name] = true end
    end

    local gathered = {}
    for _, record in pairs(Share.Store("g") or {}) do
        if type(record) == "table" and type(record.node) == "string" and type(record.kind) == "string" then
            local kind = record.kind
            own.nodes[kind] = own.nodes[kind] or {}
            own.nodes[kind][record.node] = true
            local id = Top(record.items)
            if id then
                own.byItem[kind] = own.byItem[kind] or {}
                local byZone = own.byItem[kind][id] or {}
                own.byItem[kind][id] = byZone
                local gathers = tonumber(record.gathers) or 0
                local zoneKey = (record.zone or "?") .. "|" .. kind .. "|" .. id
                if gathers >= (gathered[zoneKey] or -1) then
                    byZone[record.zone or "?"], gathered[zoneKey] = record.node, gathers
                end
                if gathers >= (gathered[kind .. "|" .. id] or -1) then
                    byZone.any, gathered[kind .. "|" .. id] = record.node, gathers
                end
            end
        end
    end

    for _, record in pairs(Share.Store("f") or {}) do
        if type(record) == "table" and type(record.school) == "string" and record.school ~= "" then
            local id = Top(record.items)
            if id then own.schools[(record.zone or "?") .. "|" .. id] = record.school end
        end
    end

    self.ownNames = own
    return own
end

--- The data's node for item `id` on an English client: the one node that
--- gives it in `zone`, else the one node anywhere; nil when it is not one.
local function DataNode(id, zone)
    if not (ns.DB and Util.EnglishClient()) then return nil end
    local item = ns.DB:ByID()[id]
    if not (item and type(item.sources) == "table") then return nil end
    local here, anywhere = {}, {}
    local hereCount, anyCount, hereName, anyName = 0, 0, nil, nil
    for _, source in ipairs(item.sources) do
        if source.kind == "node" and type(source.name) == "string" then
            if not anywhere[source.name] then anywhere[source.name] = true anyCount = anyCount + 1 anyName = source.name end
            if source.zone == zone and not here[source.name] then
                here[source.name] = true hereCount = hereCount + 1 hereName = source.name
            end
        end
    end
    if hereCount == 1 then return hereName end
    if hereCount == 0 and anyCount == 1 then return anyName end
    return nil
end

--- Is `name` a node the data knows?
local function DataNodeName(name)
    if not ns.DB then return false end
    local changes = ns.DB.changes
    if not Share.dataNodes or Share.dataNodesAt ~= changes then
        local names = {}
        for item in ns.DB:Iterate() do
            for _, source in ipairs(item.sources or {}) do
                if source.kind == "node" and type(source.name) == "string" then names[source.name] = true end
            end
        end
        Share.dataNodes, Share.dataNodesAt = names, changes
    end
    return Share.dataNodes[name] == true
end

--- One choice, remembered in `memo` so the same name is always named the
--- same way. `pick()` makes it the first time; nil keeps it as it came.
local function Remember(memo, key, sent, pick)
    if type(memo) ~= "table" then return pick() or sent end
    local kept = memo[key]
    if type(kept) == "string" then return kept end
    if (memo.count or 0) >= Share.MAX_NAMES then return sent end
    local chosen = pick() or sent
    memo[key] = chosen
    memo.count = (memo.count or 0) + 1
    return chosen
end

--- A map of items by name, each named the way this client names it. Two
--- names that come out the same are added together.
local function ItemsHere(map, sub, memo, ids, renamed)
    if type(map) ~= "table" then return map end
    local out = {}
    for name, entry in pairs(map) do
        local id = type(entry) == "table" and tonumber(entry.id) or (ids and ids[name])
        local here = name
        if id then
            here = Remember(memo, "i|" .. name, name, function()
                local client = Share.ItemHere(id)
                if client and client ~= name then return client end
            end)
        end
        if renamed and here ~= name then renamed[name] = here end
        local kept = out[here]
        if kept == nil then
            if type(entry) == "table" and here ~= name and entry.name then entry.name = here end
            out[here] = entry
        elseif sub == "count" then
            out[here] = kept + entry
        else
            for field in pairs(sub.add or {}) do
                kept[field] = (tonumber(kept[field]) or 0) + (tonumber(entry[field]) or 0)
            end
            for field in pairs(sub.fill or {}) do
                if kept[field] == nil then kept[field] = entry[field] end
            end
        end
    end
    return out
end

--- The mob `name` (with ID `npc`, if known) as this side keeps it.
local function MobHere(name, npc, memo)
    if type(name) ~= "string" then return name end
    local own = Share:OwnNames()
    if own.mobs[name] then return name end
    npc = tonumber(npc)
    local here = not npc and name or Remember(memo, "m|" .. name, name, function()
        local mine = own.npc[npc]
        if mine then return mine end
        if Util.EnglishClient() and ns.Harvest and ns.Harvest.KnownNpcName then
            return ns.Harvest.KnownNpcName(npc)
        end
    end)
    -- A name whose kills moved to this client's own (Harvest:NameStandIns),
    -- remembered from before that or sent with no ID, goes there too.
    if own.mobs[here] or not ns.Harvest then return here end
    return ns.Harvest:KeptNameOf(here)
end

--- The vein or herb `record.node` as this side names it.
local function NodeHere(record, memo, renamed)
    local node, kind = record.node, record.kind
    if type(node) ~= "string" or type(kind) ~= "string" then return node end
    local own = Share:OwnNames()
    if own.nodes[kind] and own.nodes[kind][node] then return node end
    return Remember(memo, "n|" .. kind .. "|" .. (record.zone or "?") .. "|" .. node, node, function()
        -- A herb is named for what it gives: Peacebloom gives Peacebloom.
        if renamed[node] then return renamed[node] end
        local items = type(record.items) == "table" and record.items or {}
        if Util.EnglishClient() and DataNodeName(node) then return nil end
        local id = own.Top(items)
        if not id then return nil end
        local byZone = own.byItem[kind] and own.byItem[kind][id]
        if byZone and (byZone[record.zone or "?"] or byZone.any) then
            return byZone[record.zone or "?"] or byZone.any
        end
        return DataNode(id, Share.EnglishZone(record.zone))
    end)
end

--- `record` (of section `sectionKey`, kept under `key`) named the way this
--- client names things. `memo` is the ledger's remembered choices;
--- `learned` carries item and mob IDs from one record to the next (a kill
--- tally names its items and mob without them).
-- @return the key to keep it under, and the record
function Share.NamesHere(sectionKey, key, record, memo, learned)
    if type(record) ~= "table" then return key, record end
    learned = learned or Share.learned
    if not learned then
        learned = { items = {}, npc = {} }
        Share.learned = learned
    end
    local spec = BY_KEY[sectionKey] and BY_KEY[sectionKey].spec
    if not spec then return key, record end

    if sectionKey == "k" then
        record.items = ItemsHere(record.items, "count", memo, learned.items)
        record.qty = ItemsHere(record.qty, "count", memo, learned.items)
        record.stacks = ItemsHere(record.stacks, "count", memo, learned.items)
        if type(record.places) == "table" then
            local places = {}
            for place, count in pairs(record.places) do
                local here = PlaceHere(place)
                places[here] = (places[here] or 0) + count
            end
            record.places = places
        end
        return MobHere(key, learned.npc[key], memo), record
    end

    -- What its items and mob are, for the kill tallies that follow.
    for name, entry in pairs(type(record.items) == "table" and record.items or {}) do
        if type(entry) == "table" and tonumber(entry.id) then learned.items[name] = tonumber(entry.id) end
    end
    if sectionKey == "h" and type(record.mob) == "string" and tonumber(record.npc) then
        learned.npc[record.mob] = tonumber(record.npc)
    end

    record.zone = Share.ZoneHere(record.zone)
    local renamed = {}
    for field, sub in pairs(spec.maps or {}) do
        record[field] = ItemsHere(record[field], sub, memo, nil, renamed)
    end
    if sectionKey == "h" then
        record.mob = MobHere(record.mob, record.npc, memo)
    elseif sectionKey == "g" then
        record.node = NodeHere(record, memo, renamed)
    elseif sectionKey == "f" and type(record.school) == "string" and record.school ~= "" then
        local id = Share:OwnNames().Top(record.items)
        local mine = id and Share:OwnNames().schools[(record.zone or "?") .. "|" .. id]
        if mine and mine ~= record.school then
            record.school = Remember(memo, "s|" .. record.zone .. "|" .. record.school, record.school,
                function() return mine end)
        end
    end
    return KEYS[sectionKey](record, key), record
end

--- A partner's or an import's record for a mob kept as "Creature #ID" goes
--- under the name this side knows for it, so it meets this side's own
--- record and ledger (Harvest:NameUnnamed moved those to the name). Left
--- under the old key, the same counts were taken a second time.
-- @return the key to keep it under, and the record
function Share.Canonical(sectionKey, key, record, memo, learned)
    key, record = Share.NamesHere(sectionKey, key, record, memo, learned)
    local harvest = ns.Harvest
    if not (harvest and harvest.KnownNpcName) then return key, record end
    if sectionKey == "h" and harvest.Unnamed and harvest.Unnamed(record) then
        local npcID = tonumber(record.npc) or tonumber(record.mob:match("%d+"))
        local name = npcID and harvest.KnownNpcName(npcID)
        if type(name) == "string" and name ~= "" then
            record.mob = name
            record.npc = record.npc or npcID
            return KEYS.h(record), record
        end
    elseif sectionKey == "k" then
        local npcID = tonumber(key:match("^Creature #(%d+)$"))
        local name = npcID and harvest.KnownNpcName(npcID)
        if type(name) == "string" and name ~= "" then return name, record end
    end
    return key, record
end

local function OwnRecord(section, store, key, record)
    local own = store[key]
    if section.key == "k" and ns.Tracker then
        return ns.Tracker:GetMob(key)
    end
    if type(own) ~= "table" then
        own = {}
        for field in pairs(section.spec.strings or {}) do own[field] = record[field] end
        for field in pairs(section.spec.add or {}) do own[field] = 0 end
        for field in pairs(section.spec.maps or {}) do own[field] = {} end
        store[key] = own
    end
    return own
end

--------------------------------------------------------------------------------
-- What this side sends
--------------------------------------------------------------------------------

--- This side's own counts for one record: the totals less everything taken
--- from partners (`credits`, one per partner, any may be nil).
-- @return the record to send, and whether any count of it is this side's own
local function Export(spec, data, credits)
    local out, any = {}, false

    for _, group in ipairs { spec.strings or {}, spec.min or {}, spec.max or {}, spec.fill or {} } do
        for field in pairs(group) do
            if data[field] ~= nil then out[field] = data[field] end
        end
    end
    if spec.coords and type(data.coords) == "table" then
        out.coords = { data.coords[1], data.coords[2] }
    end

    for field in pairs(spec.add or {}) do
        local value = tonumber(data[field])
        if value then
            for _, credit in ipairs(credits) do value = value - (tonumber(credit[field]) or 0) end
            if value > 0 then out[field] = value any = true else out[field] = 0 end
        end
    end

    for field, sub in pairs(spec.maps or {}) do
        local map = data[field]
        if type(map) == "table" then
            local sent = {}
            for name, entry in pairs(map) do
                if type(name) == "string" then
                    if sub == "count" then
                        local value = tonumber(entry)
                        if value then
                            for _, credit in ipairs(credits) do
                                local taken = type(credit[field]) == "table" and tonumber(credit[field][name])
                                value = value - (taken or 0)
                            end
                            if value > 0 then sent[name] = value any = true end
                        end
                    elseif type(entry) == "table" then
                        local subs = {}
                        for _, credit in ipairs(credits) do
                            local held = type(credit[field]) == "table" and credit[field][name]
                            if type(held) == "table" then subs[#subs + 1] = held end
                        end
                        local record, subAny = Export(sub, entry, subs)
                        if subAny then sent[name] = record any = true end
                    end
                end
            end
            out[field] = sent
        end
    end
    return out, any
end
Share.Export = Export

--------------------------------------------------------------------------------
-- Partners
--------------------------------------------------------------------------------

Share.partners = {}   -- name key -> { name, online, heardAt, manifestAt, ... }

function Share:Enabled()
    return ns.db ~= nil and ns.db.shareData == true and #self:GetPartners() > 0
end

--- Sharing with the other account or with the guild, either.
function Share:Active()
    return self:Enabled() or (ns.GuildShare ~= nil and ns.GuildShare:On())
        or (ns.Contribute ~= nil and ns.Contribute:Active())
end

--- The names typed in Settings, as { key = "ana smith", name = "Ana Smith" }.
function Share:GetPartners()
    local list, seen = {}, {}
    local text = ns.db and ns.db.shareNames
    if type(text) ~= "string" then return list end

    for part in text:gmatch("[^,;]+") do
        local name = part:gsub("^%s+", ""):gsub("%s+$", "")
        local key = Comm.NameKey(name)
        if key and not seen[key] and #name <= 48 then
            seen[key] = true
            list[#list + 1] = { key = key, name = name }
        end
    end
    return list
end

--- The partner a sender is, or nil for anyone else.
function Share:PartnerFor(sender)
    local key = Comm.NameKey(sender)
    if not key or Comm.IsMe(sender) then return nil end
    if self:Enabled() then
        for _, partner in ipairs(self:GetPartners()) do
            if partner.key == key then
                local state = self.partners[key]
                if not state then
                    state = { name = partner.name, key = key }
                    self.partners[key] = state
                end
                state.name = partner.name
                return state
            end
        end
    end
    -- A guildmate heard on the guild channel (Logic/GuildShare.lua).
    local guildmate = ns.GuildShare and ns.GuildShare:PartnerFor(sender)
    if guildmate then return guildmate end
    -- Drops given to, or taken from, a player who opted in (Logic/Contribute.lua).
    local giver = ns.Contribute and ns.Contribute:PartnerFor(sender) or nil
    if not giver then Share:NoteUnmatched(sender) end
    return giver
end

--- Whispers from someone no sharing knows, by name as it came, for `/farm
--- share guild check`: a guildmate's whisper whose name reads otherwise than
--- their guild hello's shows here.
Share.unmatched, Share.unmatchedCount = {}, 0
function Share:NoteUnmatched(sender)
    if type(sender) ~= "string" then return end
    if not self.unmatched[sender] then
        if self.unmatchedCount >= 20 then return end
        self.unmatchedCount = self.unmatchedCount + 1
    end
    self.unmatched[sender] = (self.unmatched[sender] or 0) + 1
end

--- What was heard from and taken from a partner, made if new.
function Share:Held(state)
    -- A guildmate's ledger is kept apart (GuildShare.Book), as their counts are.
    local book = state.book and state.book()
    if not book then
        if type(ns.db.shareIn) ~= "table" then ns.db.shareIn = {} end
        book = ns.db.shareIn
    end
    local held = book[state.key]
    if type(held) ~= "table" then
        held = {}
        book[state.key] = held
    end
    held.name = state.name
    if type(held.hashes) ~= "table" then held.hashes = {} end
    if type(held.credit) ~= "table" then held.credit = {} end
    for _, section in ipairs(SECTIONS) do
        if type(held.hashes[section.key]) ~= "table" then held.hashes[section.key] = {} end
        if type(held.credit[section.key]) ~= "table" then held.credit[section.key] = {} end
    end
    return held
end

--- Every partner's taken counts for one record, to be left out of what is
--- sent. Includes partners no longer named: taken is taken.
local function CreditsFor(section, key)
    local list = {}
    for _, held in pairs(ns.db.shareIn or {}) do
        local taken = type(held) == "table" and type(held.credit) == "table"
            and type(held.credit[section.key]) == "table" and held.credit[section.key][key]
        if type(taken) == "table" then list[#list + 1] = taken end
    end
    -- What was gathered, skinned or caught with a Legacy perk stays here: it
    -- is noted in the record's own shape (Logic/Legacy.lua), so it comes off
    -- like anything taken.
    local store = Share.Store(section.key)
    local boosted = type(store) == "table" and type(store[key]) == "table" and store[key].boosted
    if type(boosted) == "table" then list[#list + 1] = boosted end
    return list
end

local function InCombat()
    local ok, inCombat = pcall(InCombatLockdown)
    return ok and inCombat == true
end

--- Work through `list` a few at a time, a frame apart, then call `done`.
-- Waits out combat.
local function Slices(list, each, done)
    local index = 1
    local function Step()
        if InCombat() then C_Timer.After(2, Step) return end
        local stop = math.min(#list, index + Share.SLICE - 1)
        while index <= stop do
            pcall(each, list[index])
            index = index + 1
        end
        if index <= #list then C_Timer.After(0, Step) else done() end
    end
    Step()
end

--- The key and record as a partner is sent them. A guildmate, who keeps
--- names as they come, gets a dungeon mob's shipped English one.
local function SentAs(state, section, key, out)
    if not state.dataNames or section.key ~= "h" then return key, out end
    local name = ns.Harvest.GuildName(out)
    if name == out.mob then return key, out end
    out.mob = name
    return KEYS.h(out), out
end

--- What is this side's own, as { [section] = { [short key] = short hash } },
--- with the full keys kept in `state.keys` to look records up again.
function Share:Build(state, done)
    if state.building then
        state.building[#state.building + 1] = done
        return
    end
    state.building = { done }

    local manifest, keys, jobs = {}, {}, {}
    for _, section in ipairs(SECTIONS) do
        manifest[section.key], keys[section.key] = {}, {}
        local store = (not state.sections or state.sections[section.key]) and Share.Store(section.key)
        if type(store) == "table" then
            for key in pairs(store) do
                if type(key) == "string" then jobs[#jobs + 1] = { section = section, key = key } end
            end
        end
    end

    local counts = {}
    Slices(jobs, function(job)
        local section, key = job.section, job.key
        local store = Share.Store(section.key)
        local data = store and store[key]
        if type(data) ~= "table" then return end
        if (counts[section.key] or 0) >= Share.MAX_MANIFEST then return end

        local out, any = Export(section.spec, data, CreditsFor(section, key))
        if not any then return end
        local sent
        sent, out = SentAs(state, section, key, out)
        local short = Comm.Hash(sent)
        manifest[section.key][short] = Comm.Hash(Serialize.EncodeCanonical(out))
        keys[section.key][short] = key
        counts[section.key] = (counts[section.key] or 0) + 1
    end, function()
        state.keys = keys
        local waiting = state.building
        state.building = nil
        for _, fn in ipairs(waiting) do pcall(fn, manifest) end
    end)
end

--------------------------------------------------------------------------------
-- The conversation
--------------------------------------------------------------------------------
-- H hello, A hello back: the other side is there and paired.
-- M (table) manifest: [section] = { [short key] = hash of its own counts }.
-- W (table) want: [section] = { short key, ... } whose hash differs from the
--   copy held.
-- C (table) records: { { s = section, k = key, h = hash, d = record }, ... }.

local function Whisper(kind, text, target)
    return Comm:Send(kind, text, "WHISPER", target)
end

function Share:Hello(name)
    Whisper("H", ns.VERSION or "", name)
end

function Share:SendManifest(state)
    -- A side that only takes never says what it has.
    if state.takeOnly then return end
    state.manifestAt = time()
    self:Build(state, function(manifest)
        -- Which Farmer this is, so a partner naming two characters of this
        -- account counts it once (Share:Identify).
        if ns.Transfer then manifest.i = ns.Transfer:SourceId() end
        if self:Active() then Comm:SendTable("M", manifest, "WHISPER", state.name) end
    end)
end

--- Say hello to every partner not yet heard from, and tell the ones who are
--- what this side has. Called now and then, and by Sync now.
function Share:Check()
    if not self:Enabled() then return end
    for _, partner in ipairs(self:GetPartners()) do
        local state = self.partners[partner.key] or { name = partner.name, key = partner.key }
        self.partners[partner.key] = state
        state.name = partner.name
        if state.online then
            -- Not on top of a transfer still going out: the partner asks
            -- again for whatever has not come.
            if Comm:Pending() == 0 and not (state.todo and #state.todo > 0) then
                self:SendManifest(state)
            end
        else
            self:Hello(partner.name)
        end
    end
end

--- Two characters of one account send the same saved data, so a partner is
--- the account, not the name: the first character heard from holds the
--- ledger, and a second one with the same Farmer id adds nothing. Naming a
--- character of this very account takes nothing either.
-- @return true when this partner's counts are to be taken
function Share:Identify(state, id)
    if type(id) ~= "string" or #id < 6 or #id > 16 or not id:match("^%x+$") then
        state.duplicate = nil
        return true
    end
    state.duplicate, state.sameAs = nil, nil
    if ns.Transfer and id == ns.Transfer:SourceId() then
        state.duplicate, state.sameAs = true, L["this account"]
        return false
    end
    for key, held in pairs(ns.db.shareIn or {}) do
        if key ~= state.key and type(held) == "table" and held.kind ~= "import" and held.account == id then
            state.duplicate, state.sameAs = true, held.name or key
            return false
        end
    end
    local held = self:Held(state)
    held.account = id
    return true
end

function Share:OnHello(sender, _, channel, isReply)
    if channel ~= "WHISPER" then return end
    local state = self:PartnerFor(sender)
    if not state then return end

    state.online, state.heardAt = true, time()
    if not isReply then Whisper("A", ns.VERSION or "", state.name) end
    self:SendManifest(state)
end

function Share:OnManifest(sender, manifest, channel)
    if channel ~= "WHISPER" then return end
    local state = self:PartnerFor(sender)
    if not state then return end
    state.online, state.heardAt, state.manifestIn, state.manifestRefused = true, time(), time(), nil

    -- Either side's check syncs both ways: answered with this side's own,
    -- unless one went out a moment ago (which is what stops the two
    -- answering each other for ever).
    if not state.manifestAt or time() - state.manifestAt > 60 then self:SendManifest(state) end
    -- A side that only gives never asks for anything.
    if state.giveOnly then return end

    -- A guildmate's manifest must come from the Farmer its hello named.
    if state.id and manifest.i ~= state.id then state.manifestRefused = "from another Farmer" return end
    if not self:Identify(state, manifest.i) then return end
    local held = self:Held(state)
    local want, total = {}, 0
    for _, section in ipairs(SECTIONS) do
        local listed = (not state.sections or state.sections[section.key])
            and type(manifest[section.key]) == "table" and manifest[section.key] or {}
        local mine = held.hashes[section.key]
        local asked = {}
        for short, hash in pairs(listed) do
            if type(short) == "string" and #short <= 12 and type(hash) == "string" and #hash <= 12
                and mine[short] ~= hash and total < Share.MAX_WANT then
                asked[#asked + 1] = short
                total = total + 1
            end
        end
        if #asked > 0 then want[section.key] = asked end
    end
    if total > 0 then Comm:SendTable("W", want, "WHISPER", state.name) end
    if state.owner then state.owner:Compared(state, total) end
end

function Share:OnWant(sender, want, channel)
    if channel ~= "WHISPER" then return end
    local state = self:PartnerFor(sender)
    if not state or state.takeOnly then return end

    local function Serve()
        local todo = {}
        for _, section in ipairs(SECTIONS) do
            local asked = (not state.sections or state.sections[section.key]) and want[section.key]
            local known = state.keys and state.keys[section.key]
            if type(asked) == "table" and known then
                for _, short in ipairs(asked) do
                    local key = type(short) == "string" and known[short]
                    if key and #todo < Share.MAX_WANT then todo[#todo + 1] = { section = section, key = key } end
                end
            end
        end
        state.todo = todo
        self:Serve(state)
    end

    if state.keys then Serve() else self:Build(state, Serve) end
end

--- Send what was asked for, a batch at a time as the pacing frees up.
function Share:Serve(state)
    if state.serving then return end
    state.serving = true

    local function Step()
        local todo = state.todo
        if not todo or #todo == 0 or not self:Active() then
            state.serving = false
            return
        end
        if Comm:Pending() > 12 or InCombat() then C_Timer.After(2, Step) return end

        local batch = {}
        while #todo > 0 and #batch < Share.BATCH do
            local job = table.remove(todo, 1)
            local store = Share.Store(job.section.key)
            local data = store and store[job.key]
            if type(data) == "table" then
                local out, any = Export(job.section.spec, data, CreditsFor(job.section, job.key))
                if any then
                    local sent
                    sent, out = SentAs(state, job.section, job.key, out)
                    local hash = Comm.Hash(Serialize.EncodeCanonical(out))
                    batch[#batch + 1] = { s = job.section.key, k = sent, h = hash, d = out }
                end
            end
        end
        if #batch > 0 then
            Comm:SendTable("C", batch, "WHISPER", state.name)
            state.sentAt = time()
        end
        C_Timer.After(0.5, Step)
    end
    Step()
end

--- Take one record a partner sent.
-- @return true, or nil and why it was refused
function Share:Accept(state, entry)
    if type(entry) ~= "table" then return nil, "not a record" end
    local section = type(entry.s) == "string" and BY_KEY[entry.s]
    if not section then return nil, "unknown kind" end
    if state.sections and not state.sections[section.key] then return nil, "not shared" end

    -- A record's key joins its fields with "|", so it keeps them; it must
    -- then be exactly what the record's own fields make (below).
    local key = type(entry.k) == "string" and #entry.k >= 1 and #entry.k <= 3 * MAX_STRING + 2 and entry.k or nil
    if key and section.key == "k" and key:find("|", 1, true) then key = nil end
    local hash = type(entry.h) == "string" and #entry.h <= 12 and entry.h or nil
    local record = CleanRecord(section.spec, entry.d)
    if not (key and hash and record) then return nil, "unreadable" end
    if KEYS[section.key](record, key) ~= key then return nil, "wrong key" end
    -- A guildmate's counts are checked for being play (GuildShare.Plausible).
    if state.check and not state.check(section, record) then return nil, "not plausible" end

    local store
    if state.store then store = state.store(section.key, true) else store = Share.Store(section.key, true) end
    if type(store) ~= "table" then return nil, "no saved data" end

    -- The hash stays under the key the partner sent, which their manifest
    -- names; the counts go under this side's name for the mob. A guildmate's
    -- records live apart (guildDrops) and keep the key they came with.
    local sentKey = key
    local held = self:Held(state)
    if not state.apart then
        if type(held.names) ~= "table" then held.names = {} end
        key, record = Share.Canonical(section.key, key, record, held.names)
    end

    local credit = held.credit[section.key]
    if credit[key] == nil then
        local count = 0
        for _ in pairs(credit) do count = count + 1 end
        if count >= Share.MAX_HELD then return nil, "too many" end
    end
    if type(credit[key]) ~= "table" then credit[key] = {} end

    local own = OwnRecord(section, store, key, record)
    Merge(section.spec, own, record, credit[key])
    held.hashes[section.key][Comm.Hash(sentKey)] = hash
    held.at = time()
    return true
end

function Share:OnRecords(sender, batch, channel)
    if channel ~= "WHISPER" then return end
    local state = self:PartnerFor(sender)
    if not state or state.duplicate or state.giveOnly then return end

    local taken = 0
    for index, entry in ipairs(batch) do
        if index > Share.BATCH * 4 then break end
        local ok, why = self:Accept(state, entry)
        if ok then taken = taken + 1 else ns.Debug("share: a record from", tostring(sender), "was not taken:", tostring(why)) end
    end
    if taken > 0 then
        state.receivedAt = time()
        self.taken = (self.taken or 0) + taken
        -- A guildmate's counts are not the player's: only the guild's rates
        -- in the database move (GuildShare:Received).
        if state.owner then state.owner:Received(state, taken) else self:Changed() end
    end
end

--- Windows showing counts catch up, once after a burst of records.
function Share:Changed()
    if self.refreshing then return end
    self.refreshing = true
    C_Timer.After(1, function()
        self.refreshing = nil
        -- What the arrow's places were made from moved too (Arrow:Sources).
        if ns.Harvest then ns.Harvest.changes = (ns.Harvest.changes or 0) + 1 end
        if ns.TrackerUI and ns.TrackerUI.Refresh then pcall(ns.TrackerUI.Refresh, ns.TrackerUI) end
        if ns.UI and ns.UI.RefreshActive then pcall(ns.UI.RefreshActive, ns.UI) end
        if ns.SettingsUI and ns.SettingsUI.ShareStatusChanged then pcall(ns.SettingsUI.ShareStatusChanged, ns.SettingsUI) end
    end)
end

--- The pieces Logic/Transfer.lua (a string handed to someone else) shares
--- with this file, so a record is checked and merged the same way both ways.
Share.Parts = {
    SECTIONS = SECTIONS, BY_KEY = BY_KEY, KEYS = KEYS, MAX_STRING = MAX_STRING,
    CreditsFor = CreditsFor, OwnRecord = OwnRecord, InCombat = InCombat,
    CleanRecord = CleanRecord,
}

--- Room for one more partner in a ledger book kept to `most` (guildmates,
--- players sending drops). When full, the ledger heard from longest ago
--- (its last record, `at`) goes, as in Tradeskills and Equipment; the drops
--- it brought stay. Anyone heard this session (`byId`) is kept. Before
--- (until 2026-12-15) a full book took nobody new again.
-- @return true when there is room
function Share.MakeRoom(book, byId, most)
    local live, count = {}, 0
    for _, state in pairs(byId or {}) do
        if type(state) == "table" and state.key then
            live[state.key] = true
            if type(book[state.key]) ~= "table" then count = count + 1 end
        end
    end
    for _, held in pairs(book) do
        if type(held) == "table" then count = count + 1 end
    end
    while count >= most do
        local oldest, oldestAt
        for key, held in pairs(book) do
            if type(held) == "table" and not live[key] then
                local at = tonumber(held.at) or 0
                if not oldestAt or at < oldestAt then oldest, oldestAt = key, at end
            end
        end
        if not oldest then return false end
        book[oldest] = nil
        count = count - 1
    end
    return true
end

--- A section's records were reset (a typed reset confirm): what was taken
--- into them from another account or an import is gone with them, so their
--- ledgers for it are emptied too. Kept, a later Remove of an import took the
--- old amount off the player's own new counts, and export left those new
--- counts out until they passed the old credit. The guild's ledgers
--- (guildIn) keep their own records apart and are not touched.
function Share:ForgetSection(sectionKey)
    local book = ns.db and ns.db.shareIn
    if type(book) ~= "table" or not BY_KEY[sectionKey] then return end
    for _, held in pairs(book) do
        if type(held) == "table" then
            if type(held.credit) == "table" then held.credit[sectionKey] = {} end
            if type(held.hashes) == "table" then held.hashes[sectionKey] = {} end
        end
    end
end

function Share:OnOffline(key)
    local state = self.partners[key]
    if state then state.online = false end
    if ns.GuildShare then ns.GuildShare:OnOffline(key) end
    if ns.Contribute then ns.Contribute:OnOffline(key) end
end

--------------------------------------------------------------------------------
-- Status, for Settings and /farm share
--------------------------------------------------------------------------------

--- How many records each partner's counts are held in: { [section] = n }.
function Share:CountTaken(key)
    local held = ns.db and ns.db.shareIn and ns.db.shareIn[key]
    local counts, total = {}, 0
    if type(held) == "table" and type(held.credit) == "table" then
        for _, section in ipairs(SECTIONS) do
            local n = 0
            for _ in pairs(type(held.credit[section.key]) == "table" and held.credit[section.key] or {}) do n = n + 1 end
            counts[section.key] = n
            total = total + n
        end
    end
    return total, counts
end

--- "just now", "12 min ago", "2 hours ago", "yesterday", "3 days ago".
function Share.Ago(when, now)
    when, now = tonumber(when), tonumber(now or time())
    if not (when and now) then return nil end
    local seconds = math.max(0, now - when)
    if seconds < 60 then return L["just now"] end
    if seconds < 3600 then return L.Format("%d min ago", math.floor(seconds / 60)) end
    if seconds < 7200 then return L["an hour ago"] end
    if seconds < 86400 then return L.Format("%d hours ago", math.floor(seconds / 3600)) end
    local days = math.floor(seconds / 86400)
    return days == 1 and L["yesterday"] or L.Format("%d days ago", days)
end

--- How many mobs drop records are held for, from the keys of a credit or
--- record table (mob|zone|location).
function Share.MobsIn(records)
    local mobs, count = {}, 0
    for key in pairs(type(records) == "table" and records or {}) do
        local mob = type(key) == "string" and key:match("^(.-)|") or key
        if mob and not mobs[mob] then mobs[mob] = true; count = count + 1 end
    end
    return count
end

--- One line for Settings, under the names typed: what came in, from whom
--- and when. Empty while nothing has.
function Share:Status(now)
    if not ns.db then return "" end
    if ns.db.shareData ~= true then return L["Sharing is off."] end
    local partners = self:GetPartners()
    if #partners == 0 then return L["Sharing is on, but you haven't named a character on your other account yet."] end
    local best
    for _, partner in ipairs(partners) do
        local held = type(ns.db.shareIn) == "table" and ns.db.shareIn[partner.key]
        if type(held) == "table" and tonumber(held.at) and (not best or held.at > best.at) then
            best = { at = held.at, name = held.name or partner.name,
                mobs = Share.MobsIn(type(held.credit) == "table" and held.credit.h) }
        end
    end
    if not best or best.mobs == 0 then return "" end
    return L.Format("Got drops for %s from %s.", Util.Plural(best.mobs, L["mob"], L["mobs"]), best.name)
        .. " " .. L.Format("The last came in %s.", Share.Ago(best.at, now))
end

function Share:Describe()
    if not ns.db then return "" end
    local partners = self:GetPartners()
    if ns.db.shareData ~= true then return L["Sharing is off."] end
    if #partners == 0 then return L["Sharing is on, but you haven't named a character on your other account yet."] end

    local parts = {}
    for _, partner in ipairs(partners) do
        local state = self.partners[partner.key] or {}
        local total = self:CountTaken(partner.key)
        if state.duplicate then
            parts[#parts + 1] = L.Format("%s: the same account as %s, so nothing is counted twice",
                partner.name, tostring(state.sameAs))
        else
            local heard = state.online and L["online"] or L["not heard from this session"]
            if total == 1 then
                parts[#parts + 1] = L.Format("%s: %s, %d entry taken in", partner.name, heard, total)
            else
                parts[#parts + 1] = L.Format("%s: %s, %d entries taken in", partner.name, heard, total)
            end
        end
    end
    local pending = Comm:Pending()
    if pending > 0 then
        if pending == 1 then
            parts[#parts + 1] = L.Format("%d message waiting to go", pending)
        else
            parts[#parts + 1] = L.Format("%d messages waiting to go", pending)
        end
    end
    return table.concat(parts, ".  ") .. "."
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

--- Start or stop listening to match the settings.
function Share:Apply()
    if self:Active() then Comm:Start() else Comm:Stop() end
    if self:Enabled() then
        if not self.started then
            self.started = true
            C_Timer.After(20, function() Share:Check() end)
        end
    else
        for _, state in pairs(self.partners) do state.online = false end
    end
    if ns.GuildShare then ns.GuildShare:Apply() end
    if ns.Contribute then ns.Contribute:Apply() end
end

function Share:SetEnabled(on)
    ns.db.shareData = on == true
    self:Apply()
    if on then self:Check() end
end

function Share:SetNames(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    ns.db.shareNames = text
    self:Apply()
    self:Check()
end

function Share:OnEnable()
    Comm:On("H", function(sender, body, channel) Share:OnHello(sender, body, channel, false) end)
    Comm:On("A", function(sender, body, channel) Share:OnHello(sender, body, channel, true) end)
    Comm:OnTable("M", function(...) Share:OnManifest(...) end)
    Comm:OnTable("W", function(...) Share:OnWant(...) end)
    Comm:OnTable("C", function(...) Share:OnRecords(...) end)
    Comm.onOffline = function(key) Share:OnOffline(key) end

    self:Apply()
    -- Now and then; nothing happens while sharing is off.
    self.ticker = C_Timer.NewTicker(self.CHECK_SECONDS, function() Share:Check() end)
end

ns.RegisterCommand("share", L["share kills, drop rates and gathering with your other account or guild: on, off, with <names>, sync, guild on|off, drops on|off"],
    function(args)
        local word, rest = (args or ""):match("^(%S*)%s*(.-)%s*$")
        word = (word or ""):lower()

        if word == "on" or word == "off" then
            Share:SetEnabled(word == "on")
            ns.Print(word == "on" and L["sharing with your other account is on"] or L["sharing with your other account is off"])
        elseif word == "with" then
            Share:SetNames(rest)
            ns.Print(rest ~= "" and L.Format("sharing with: %s", rest) or L["you haven't named anyone to share with"])
        elseif word == "sync" then
            Share:Check()
            ns.Print(Share:Enabled() and L["asked your other account for anything new"] or L["sharing is off, or you haven't named a character yet"])
        elseif word == "guild" then
            ns.GuildShare:Command(rest)
        elseif word == "drops" then
            local choice = (rest or ""):lower()
            if choice == "log" then return ns.Contribute:PrintLog() end
            if choice == "on" or choice == "off" then ns.Contribute:SetOn(choice == "on") end
            ns.Print(ns.Contribute:Describe())
        else
            ns.Print(Share:Describe())
            ns.Print(ns.GuildShare:Describe())
        end
    end)
