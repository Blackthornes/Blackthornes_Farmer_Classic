-- Blackthornes Farmer -- Logic/Lockboxes.lua
-- Lockboxes on the Grind tab (the owner said "build it with chest pins",
-- 2026-12-10): the mobs and chests that gave you a lockbox, with the
-- Lockpicking each box needs, so a rogue knows where to raise the skill.
-- Shown only to a character that knows Lockpicking. Drawn by
-- UI/LockboxView.lua over the Grind tab's list.
--
-- Three sources, all already in the save or your own play:
-- 1. Pockets you picked. Kept here, account wide, own play only, never
--    shared: `pocketLog[npcID] = { picks, items = { [itemID] = n } }`, plus
--    the mob's name, zone, place, spot and levels as first seen, so a row
--    has a camp. Written from Tracker:PickedPocket only when the mob ID
--    can be read; a secret or missing GUID writes nothing.
-- 2. Boxes mobs dropped: your drop records (Logic/Harvest.lua), and the
--    data's sources of those boxes (YOURS shows "--" for those).
-- 3. Chests you opened: the gathering record's "container" nodes
--    (Logic/Containers.lua) whose chest needs Lockpicking.
--
-- The Lockpicking a box or chest needs is read off its tooltip ("Requires
-- Lockpicking (70)") and kept in `lockSkill[itemID or chest name]`. A chest
-- you cast Pick Lock on is kept as 0 (needs Lockpicking, number not read
-- yet). BOXES covers the boxes not seen yet, with Classic's numbers.
--
-- Chests that need Lockpicking get a pin on the minimap and world map
-- (UI/MapMarkers.lua, kind "chest"), grey until Logic/Respawn.lua says
-- they are back, added only while the character knows Lockpicking.
--
-- Nothing here is sent anywhere.

local _, ns = ...
local L = ns.L

local Lockboxes = ns.NewModule("Lockboxes")

local Util = ns.Util

-- Lockpicking's skill line and the spell that picks a lock.
Lockboxes.SKILL_LINE = 633
Lockboxes.PICK_LOCK_ID = 1804

-- Boxes not seen yet, by item ID: the Lockpicking each needs (Classic's
-- numbers; what the tooltip says wins once read).
Lockboxes.BOXES = {
    [4632] = 1,     -- Ornate Bronze Lockbox
    [4633] = 25,    -- Heavy Bronze Lockbox
    [4634] = 70,    -- Iron Lockbox
    [4636] = 125,   -- Strong Iron Lockbox
    [4637] = 175,   -- Steel Lockbox
    [4638] = 225,   -- Reinforced Steel Lockbox
    [5758] = 225,   -- Mithril Lockbox
    [5759] = 225,   -- Thorium Lockbox
    [5760] = 225,   -- Eternium Lockbox
    [6354] = 1,     -- Small Locked Chest
    [6355] = 70,    -- Sturdy Locked Chest
    [13875] = 175,  -- Ironbound Locked Chest
    [13918] = 250,  -- Reinforced Locked Chest
    [16882] = 1,    -- Battered Junkbox
    [16883] = 70,   -- Worn Junkbox
    [16884] = 175,  -- Sturdy Junkbox
    [16885] = 250,  -- Heavy Junkbox
}

-- The skill is read again after this many seconds (a tooltip asks often).
Lockboxes.SKILL_KEEP = 10

-- How far past a box's number the skill colors move, as for gathering.
Lockboxes.ORANGE, Lockboxes.YELLOW, Lockboxes.GREEN = 25, 50, 100

-- A Pick Lock cast names the chest it was on for this long.
Lockboxes.CAST_SECONDS = 10

local function Readable(value) return ns.Harvest.Readable(value) end
local function ReadableNumber(value) return ns.Harvest.ReadableNumber(value) end

local function Now()
    if type(GetTime) ~= "function" then return nil end
    local ok, now = pcall(GetTime)
    return ok and ReadableNumber(now) or nil
end

--------------------------------------------------------------------------------
-- Your Lockpicking
--------------------------------------------------------------------------------

--- Every name the client may give Lockpicking: { [name] = true }.
function Lockboxes.SkillNames()
    local names = { Lockpicking = true }
    if type(L["Lockpicking"]) == "string" then names[L["Lockpicking"]] = true end
    local ui = _G.C_TradeSkillUI
    local get = type(ui) == "table" and ui.GetProfessionInfoBySkillLineID
    if type(get) == "function" then
        local ok, info = pcall(get, Lockboxes.SKILL_LINE)
        if ok and type(info) == "table" then
            local got, name = pcall(function() return info.professionName end)
            name = got and Readable(name) or nil
            if name then names[name] = true end
        end
    end
    return names
end

--- Read your Lockpicking from the client: the skill (or nil), and whether
--- you know it at all. A client that lists the skill lines says both; the
--- Pick Lock spell alone says you know it without a number.
function Lockboxes.ReadSkill()
    local names = Lockboxes.SkillNames()

    if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local ok, lines = pcall(GetNumSkillLines)
        local count = ok and ReadableNumber(lines) or nil
        for index = 1, count or 0 do
            local got, name, header, _, rank = pcall(GetSkillLineInfo, index)
            name = got and not header and Readable(name) or nil
            if name and names[name] then
                local value = ReadableNumber(rank)
                if value and value > 0 then return value, true end
                return nil, true
            end
        end
    end

    -- A retail engine may list it with the professions.
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local ok, a, b, c, d, e = pcall(GetProfessions)
        if ok then
            for _, index in ipairs({ a or false, b or false, c or false, d or false, e or false }) do
                index = index and ReadableNumber(index)
                if index then
                    local got, name, _, rank, _, _, line = pcall(GetProfessionInfo, index)
                    name = got and Readable(name) or nil
                    if got and (ReadableNumber(line) == Lockboxes.SKILL_LINE or (name and names[name])) then
                        local value = ReadableNumber(rank)
                        if value and value > 0 then return value, true end
                        return nil, true
                    end
                end
            end
        end
    end

    for _, ask in ipairs({ "IsPlayerSpell", "IsSpellKnown" }) do
        local fn = _G[ask]
        if type(fn) == "function" then
            local ok, known = pcall(fn, Lockboxes.PICK_LOCK_ID)
            local readable, yes = pcall(function() return ok and known == true end)
            if readable and yes then return nil, true end
        end
    end
    return nil, false
end

function Lockboxes.ForgetSkill()
    Lockboxes.skillAt, Lockboxes.skillKept = nil, nil
end

--- Your Lockpicking and whether you know it, kept SKILL_KEEP seconds.
function Lockboxes.Skill()
    local now = Now()
    local kept = Lockboxes.skillKept
    if kept and now and Lockboxes.skillAt and now - Lockboxes.skillAt < Lockboxes.SKILL_KEEP then
        return kept.rank, kept.known
    end
    local rank, known = Lockboxes.ReadSkill()
    Lockboxes.skillAt, Lockboxes.skillKept = now, { rank = rank, known = known }
    return rank, known
end

--- Does this character know Lockpicking?
function Lockboxes.Known()
    local _, known = Lockboxes.Skill()
    return known == true
end

--- How a box's number reads against your skill: "short" (you can't open
--- it yet), "orange", "yellow", "green" or "grey"; nil when either is
--- not known.
function Lockboxes.Color(need, have)
    need, have = tonumber(need), tonumber(have)
    if not need or need <= 0 or not have then return nil end
    if have < need then return "short" end
    if have < need + Lockboxes.ORANGE then return "orange" end
    if have < need + Lockboxes.YELLOW then return "yellow" end
    if have < need + Lockboxes.GREEN then return "green" end
    return "grey"
end

--------------------------------------------------------------------------------
-- What a box or chest needs
--------------------------------------------------------------------------------

function Lockboxes:SkillStore()
    local db = ns.db
    if type(db.lockSkill) ~= "table" then db.lockSkill = {} end
    return db.lockSkill
end

--- The Lockpicking `key` (an item ID or a chest's name) needs: a number,
--- 0 for "needs Lockpicking, number not read", or nil when it needs none
--- that Farmer knows of.
function Lockboxes:Need(key)
    local kept = ns.db and type(ns.db.lockSkill) == "table" and ns.db.lockSkill[key]
    if tonumber(kept) then return tonumber(kept) end
    if type(key) == "number" then return Lockboxes.BOXES[key] end
    return nil
end

--- Is item `itemID` a lockbox?
function Lockboxes:IsBox(itemID)
    itemID = tonumber(itemID)
    return itemID ~= nil and self:Need(itemID) ~= nil
end

--- Is a world object named `name` a chest that needs Lockpicking?
function Lockboxes:IsChest(name)
    return type(name) == "string" and self:Need(name) ~= nil
end

--- The number in a "Requires Lockpicking (70)" line, or nil.
function Lockboxes.Requirement(text)
    if type(text) ~= "string" then return nil end
    for name in pairs(Lockboxes.SkillNames()) do
        local at = text:find(name, 1, true)
        if at then
            local number = tonumber(text:sub(at + #name):match("%((%d+)%)"))
            if number then return number end
        end
    end
    return nil
end

--- The lines a tooltip shows, as text: from the tooltip data when given,
--- else from its font strings.
function Lockboxes.TooltipLines(tooltip, data)
    local lines = {}
    local list = type(data) == "table" and data.lines
    if type(list) == "table" then
        for _, line in ipairs(list) do
            local ok, text = pcall(function() return line.leftText end)
            text = ok and Readable(text) or nil
            if text then lines[#lines + 1] = text end
        end
        if #lines > 0 then return lines end
    end
    local name = tooltip and type(tooltip.GetName) == "function" and tooltip:GetName() or "GameTooltip"
    local count = tooltip and type(tooltip.NumLines) == "function" and tooltip:NumLines() or 12
    for index = 1, math.min(tonumber(count) or 12, 30) do
        local region = _G[name .. "TextLeft" .. index]
        if region and type(region.GetText) == "function" then
            local ok, text = pcall(region.GetText, region)
            text = ok and Readable(text) or nil
            if text then lines[#lines + 1] = text end
        end
    end
    return lines
end

--- Keep what `key` needs, when a tooltip says it.
function Lockboxes:LearnFrom(key, lines)
    if key == nil then return nil end
    for _, text in ipairs(lines or {}) do
        local need = Lockboxes.Requirement(text)
        if need then
            self:SkillStore()[key] = need
            return need
        end
    end
    return nil
end

--- An item's tooltip showed.
function Lockboxes:OnItemTooltip(tooltip, data)
    local id = type(data) == "table" and ReadableNumber(data.id) or nil
    if not id and tooltip and type(tooltip.GetItem) == "function" then
        local ok, _, link = pcall(tooltip.GetItem, tooltip)
        link = ok and Readable(link) or nil
        id = link and tonumber(link:match("item:(%d+)")) or nil
    end
    if not id then return nil end
    return self:LearnFrom(id, Lockboxes.TooltipLines(tooltip, data))
end

--- The game tooltip showed something that is no unit and no item: a
--- world object, named on its first line.
function Lockboxes:OnObjectTooltip(tooltip, unitOrItem)
    if unitOrItem then return nil end
    local lines = Lockboxes.TooltipLines(tooltip or GameTooltip)
    if not lines[1] then return nil end
    local rest = {}
    for index = 2, #lines do rest[#rest + 1] = lines[index] end
    return self:LearnFrom(lines[1], rest)
end

--- Is `spellID` Pick Lock?
function Lockboxes.IsPickLock(spellID)
    local id = ReadableNumber(spellID)
    return id ~= nil and id == Lockboxes.PICK_LOCK_ID
end

--- One of your casts was sent: Pick Lock on a chest marks the chest as one
--- that needs Lockpicking, when nothing told its number yet.
function Lockboxes:OnCastSent(unit, target, _, spellID)
    if Readable(unit) ~= "player" or not Lockboxes.IsPickLock(spellID) then return end
    local name = Readable(target)
    if not name then return end
    self.picked = { name = name, at = Now() }
    local store = self:SkillStore()
    if store[name] == nil then store[name] = 0 end
end

--------------------------------------------------------------------------------
-- Pockets you picked
--------------------------------------------------------------------------------

function Lockboxes:PocketStore()
    local db = ns.db
    if type(db.pocketLog) ~= "table" then db.pocketLog = {} end
    return db.pocketLog
end

--- One pocket you picked from mob `npcID`, which gave `names` (item names,
--- each once) in `quantities`. Nothing is written without a readable mob
--- ID. Returns the entry.
function Lockboxes:NotePocket(npcID, mobName, names, quantities)
    npcID = ReadableNumber(npcID)
    if not npcID or npcID <= 0 then return nil end
    if ns.db and ns.db.harvestPaused then return nil end

    local log = self:PocketStore()
    local entry = log[npcID]
    if type(entry) ~= "table" then
        entry = { picks = 0, items = {} }
        log[npcID] = entry
    end
    if type(entry.items) ~= "table" then entry.items = {} end
    entry.picks = (tonumber(entry.picks) or 0) + 1

    for _, name in ipairs(names or {}) do
        local id = ns.Tracker and tonumber(ns.Tracker:LookOf(name).id)
        if not id and ns.DB then
            local item = ns.DB:GetItem(name)
            id = item and tonumber(item.id)
        end
        if id then
            local count = tonumber(quantities and quantities[name]) or 1
            entry.items[id] = (tonumber(entry.items[id]) or 0) + count
        end
    end

    mobName = Readable(mobName)
    if mobName then entry.name = mobName end
    -- Where it was first picked, for its camp.
    if not entry.zone then
        local zone, location = ns.Harvest:Where()
        entry.zone, entry.location = zone, location
        local mapID, x, y = ns.Harvest:PlayerMapPosition()
        if mapID and x and y then entry.coords = { x * 100, y * 100 } end
    end
    if type(UnitLevel) == "function" then
        local ok, level = pcall(UnitLevel, "target")
        level = ok and ReadableNumber(level) or nil
        if level and level > 0 then
            entry.minLevel = math.min(tonumber(entry.minLevel) or level, level)
            entry.maxLevel = math.max(tonumber(entry.maxLevel) or level, level)
        end
    end
    self.version = (self.version or 0) + 1
    return entry
end

--------------------------------------------------------------------------------
-- Chests you opened
--------------------------------------------------------------------------------

--- A chest you opened in the world. One that needs Lockpicking gets a pin,
--- while you know Lockpicking. Returns the spot.
function Lockboxes:ChestOpened(name, mapID, x, y)
    -- The chest just picked is that one, even when no tooltip said so.
    local picked = self.picked
    if type(name) ~= "string" and picked and picked.at and Now()
        and Now() - picked.at <= Lockboxes.CAST_SECONDS then
        name = picked.name
    end
    self.picked = nil
    self.version = (self.version or 0) + 1
    if not (self:IsChest(name) and Lockboxes.Known()) then return nil end
    if not (mapID and x and y) then return nil end
    return ns.Gathering:AddSpot(mapID, x, y, name, "chest", nil)
end

--------------------------------------------------------------------------------
-- The rows
--------------------------------------------------------------------------------

--- An item's name by its ID: the client's, else the data's.
function Lockboxes.ItemName(id)
    if type(id) == "string" then return id end
    local api = _G.C_Item
    local get = type(api) == "table" and api.GetItemNameByID or _G.GetItemInfo
    if type(get) == "function" then
        local ok, name = pcall(get, id)
        name = ok and Readable(name) or nil
        if name then return name end
    end
    local byID = ns.DB and ns.DB:ByID()
    local item = type(byID) == "table" and byID[id]
    return type(item) == "table" and item.name or nil
end

local function ItemID(name, entry)
    local id = type(entry) == "table" and tonumber(entry.id)
    if id then return id end
    id = ns.Tracker and tonumber(ns.Tracker:LookOf(name).id)
    if id then return id end
    local item = ns.DB and ns.DB:GetItem(name)
    return item and tonumber(item.id) or nil
end

--- Every lockbox row Farmer knows, before any filter: { how, mob, zone,
--- location, coords, minLevel, maxLevel, box (item ID or chest name),
--- got, of }. `got` is nil where only the data knows it.
function Lockboxes:AllRows()
    -- One row per mob, zone, place and box: a mob seen at two camps in one
    -- zone keeps both. A row from the data alone (no `got`) is left out
    -- when one of yours already shows that mob, zone and box.
    local rows, seen, shown = {}, {}, {}
    local function Add(row)
        row.zone = row.zone and ns.Spots.English(row.zone) or row.zone
        local wide = ("%s|%s|%s|%s"):format(row.how, row.mob, tostring(row.zone), tostring(row.box))
        local key = wide .. "|" .. tostring(row.location)
        local same = seen[key]
        if same and same.got and row.got then
            -- Two mob IDs of one name in one place are one row to you.
            same.got, same.of = same.got + row.got, (same.of or 0) + (row.of or 0)
            if row.minLevel then same.minLevel = math.min(same.minLevel or row.minLevel, row.minLevel) end
            if row.maxLevel then same.maxLevel = math.max(same.maxLevel or row.maxLevel, row.maxLevel) end
        end
        if same or (row.got == nil and shown[wide]) then return end
        seen[key], shown[wide] = row, true
        rows[#rows + 1] = row
    end

    -- 1. Your picked pockets.
    for npcID, entry in pairs(ns.db and type(ns.db.pocketLog) == "table" and ns.db.pocketLog or {}) do
        local name = type(entry) == "table" and (entry.name or ns.Harvest.KnownNpcName(npcID))
        if name and type(entry.items) == "table" then
            for id, count in pairs(entry.items) do
                if self:IsBox(id) and (tonumber(count) or 0) > 0 then
                    Add({ how = "pocket", mob = name, npcID = npcID, zone = entry.zone,
                        location = entry.location, coords = entry.coords,
                        minLevel = tonumber(entry.minLevel), maxLevel = tonumber(entry.maxLevel),
                        box = tonumber(id), got = tonumber(count), of = tonumber(entry.picks) or 0 })
                end
            end
        end
    end

    -- 2. Boxes mobs dropped: your records first, then the data's sources.
    for _, record in pairs(ns.Harvest and ns.Harvest.records or {}) do
        if type(record) == "table" and type(record.mob) == "string" and type(record.items) == "table" then
            for name, entry in pairs(record.items) do
                local id = ItemID(name, entry)
                if id and self:IsBox(id) then
                    Add({ how = "drop", mob = record.mob, zone = record.zone, location = record.location,
                        coords = record.coords, minLevel = tonumber(record.minLevel),
                        maxLevel = tonumber(record.maxLevel), box = id,
                        got = tonumber(type(entry) == "table" and entry.count) or 0,
                        of = tonumber(record.corpses) or 0 })
                end
            end
        end
    end
    local byID = ns.DB and ns.DB:ByID() or {}
    local boxes = {}
    for id in pairs(Lockboxes.BOXES) do boxes[id] = true end
    for key, value in pairs(ns.db and type(ns.db.lockSkill) == "table" and ns.db.lockSkill or {}) do
        if type(key) == "number" and tonumber(value) then boxes[key] = true end
    end
    for id in pairs(boxes) do
        local item = byID[id]
        for _, source in ipairs(type(item) == "table" and item.sources or {}) do
            if (source.kind or "mob") == "mob" and type(source.name) == "string" and type(source.zone) == "string"
                and not source.searchOnly then
                Add({ how = "drop", mob = source.name, zone = source.zone, location = source.location,
                    coords = source.coords, minLevel = tonumber(source.minLevel),
                    maxLevel = tonumber(source.maxLevel), box = id })
            end
        end
    end

    -- 3. Chests you opened.
    local nodes = ns.db and type(ns.db.gathering) == "table" and ns.db.gathering.nodes
    for _, entry in pairs(type(nodes) == "table" and nodes or {}) do
        if type(entry) == "table" and entry.kind == "container" and self:IsChest(entry.node) then
            Add({ how = "chest", mob = entry.node, zone = entry.zone, location = entry.location,
                coords = entry.coords, box = entry.node, got = tonumber(entry.gathers) or 0,
                items = entry.items })
        end
    end
    return rows
end

--- The pins of chest `name`, as spots for the arrow: { x, y, map = id }.
function Lockboxes.ChestSpots(name, zone)
    local list = {}
    local spots = ns.db and type(ns.db.gathering) == "table" and ns.db.gathering.spots
    for _, spot in ipairs(type(spots) == "table" and spots or {}) do
        if type(spot) == "table" and spot.kind == "chest" and spot.node == name
            and tonumber(spot.x) and tonumber(spot.y)
            and (not zone or ns.Spots.MAP_ZONES[spot.map] == nil or ns.Spots.MAP_ZONES[spot.map] == zone) then
            list[#list + 1] = { spot.x * 100, spot.y * 100, map = spot.map }
        end
    end
    return list
end

--- How near a row's box is to your skill, smaller first: boxes you can
--- open, the highest first; then those above you, the lowest first; then
--- those with no number.
function Lockboxes.Nearness(need, have)
    need = tonumber(need)
    if not need or need <= 0 then return 100000 end
    if not have then return need end
    if need <= have then return have - need end
    return 10000 + need - have
end

--- The camps for the level band `low` to `high`: { zone, location, label,
--- rows }, nearest your skill first. A chest has no level and always shows.
--- A mob row with no level (inside an instance the game hides levels) is
--- left out, as on the rest of the Grind tab (Grinding.InRange).
function Lockboxes:Camps(low, high, have)
    local camps, byKey = {}, {}
    for _, row in ipairs(self:AllRows()) do
        local fits = row.how == "chest" or ns.Grinding.InRange(row, low, high)
        if fits and type(row.zone) == "string" then
            row.need = self:Need(row.box)
            row.near = Lockboxes.Nearness(row.need, have)
            local key = ("%s|%s"):format(row.zone, row.location or "")
            local camp = byKey[key]
            if not camp then
                camp = { zone = row.zone, location = row.location, rows = {} }
                camp.label = row.location or L["around the zone"]
                byKey[key] = camp
                camps[#camps + 1] = camp
            end
            camp.rows[#camp.rows + 1] = row
        end
    end
    for _, camp in ipairs(camps) do
        table.sort(camp.rows, function(a, b)
            if a.near ~= b.near then return a.near < b.near end
            return a.mob < b.mob
        end)
        camp.near = camp.rows[1].near
    end
    table.sort(camps, function(a, b)
        if a.near ~= b.near then return a.near < b.near end
        if a.zone ~= b.zone then return a.zone < b.zone end
        return (a.location or "") < (b.location or "")
    end)
    return camps
end

--- A row as a camp for the arrow (Arrow:Grind): its spots, or its zone.
function Lockboxes.ArrowCamp(row)
    local mobs = {}
    if row.how == "chest" then
        for index, coords in ipairs(Lockboxes.ChestSpots(row.mob, row.zone)) do
            if index > 8 then break end
            mobs[#mobs + 1] = { name = row.mob, zone = row.zone, coords = coords, kind = "node" }
        end
    end
    if #mobs == 0 then
        mobs[1] = { name = row.mob, zone = row.zone, location = row.location, coords = row.coords,
            minLevel = row.minLevel, maxLevel = row.maxLevel, kind = row.how == "chest" and "node" or "mob" }
    end
    return { zone = row.zone, label = row.mob, mobs = mobs, count = #mobs, coords = mobs[1].coords }
end

--------------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------------

--- How the box came: "Pick Pocket", "Drop" or "Chest".
function Lockboxes.HowText(how)
    if how == "pocket" then return L["Pick Pocket"] end
    if how == "chest" then return L["Chest"] end
    return L["Drop"]
end

--- What you got: "3 in 24 picks", "1 in 31 kills", "6 opened", or "--".
function Lockboxes.YoursText(row)
    if row.how == "pocket" and row.got then return L.Format("%d in %d picks", row.got, row.of or 0) end
    if row.how == "chest" and row.got then return L.Format("%d opened", row.got) end
    if row.how == "drop" and row.got and (row.of or 0) > 0 then
        return L.Format("%d in %d kills", row.got, row.of)
    end
    return "--"
end

--- The skill column: "70", "125, you have 95", or "--"; and whether it is
--- out of reach.
function Lockboxes.SkillText(need, have)
    need = tonumber(need)
    if not need or need <= 0 then return "--", false end
    if have and have < need then return L.Format("%d, you have %d", need, have), true end
    return tostring(need), false
end

function Lockboxes.LevelText(row)
    if not row.minLevel then return "--" end
    if row.maxLevel and row.maxLevel ~= row.minLevel then return ("%d-%d"):format(row.minLevel, row.maxLevel) end
    return tostring(row.minLevel)
end

--------------------------------------------------------------------------------
-- Lifecycle and the check
--------------------------------------------------------------------------------

function Lockboxes:OnEnable()
    ns.RegisterEvent(self, "SKILL_LINES_CHANGED", function() Lockboxes.ForgetSkill() end)
    ns.RegisterPlayerEvent(self, "UNIT_SPELLCAST_SENT", function(_, _, ...)
        pcall(Lockboxes.OnCastSent, Lockboxes, ...)
    end)

    if ns.Harvest.WatchTooltip then
        ns.Harvest.WatchTooltip("Lockboxes", function(tooltip, unitOrItem)
            pcall(Lockboxes.OnObjectTooltip, Lockboxes, tooltip, unitOrItem)
        end)
    end

    local processor = _G.TooltipDataProcessor
    local types = type(_G.Enum) == "table" and _G.Enum.TooltipDataType
    local add = type(processor) == "table" and processor.AddTooltipPostCall
    if type(add) == "function" and type(types) == "table" and types.Item ~= nil then
        pcall(add, types.Item, function(tooltip, data) pcall(Lockboxes.OnItemTooltip, Lockboxes, tooltip, data) end)
    elseif GameTooltip and type(GameTooltip.HookScript) == "function" then
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tooltip)
            pcall(Lockboxes.OnItemTooltip, Lockboxes, tooltip, nil)
        end)
    end
end

--- `/farm lockbox check`: what the client says about Lockpicking, kept as
--- lastProbe for "read the probe".
function Lockboxes.Check()
    local function Line(label, text) ns.PrintRaw(("  %s: %s"):format(label, tostring(text))) end
    ns.Print("lockbox check:")
    local rank, known = Lockboxes.ReadSkill()
    Line("lockpicking", known and (rank and tostring(rank) or "known, no number") or "not found")
    Line("skill lines", type(GetNumSkillLines) == "function" and "yes" or "no such call")
    if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local ok, lines = pcall(GetNumSkillLines)
        for index = 1, (ok and ReadableNumber(lines)) or 0 do
            local got, name, header, _, value = pcall(GetSkillLineInfo, index)
            if got then
                Line(header and "  header" or "  line", ("%s %s"):format(ns.Harvest.Describe(name),
                    header and "" or ns.Harvest.Describe(value)))
            end
        end
    end
    for _, ask in ipairs({ "IsPlayerSpell", "IsSpellKnown" }) do
        local fn = _G[ask]
        local text = "no such call"
        if type(fn) == "function" then
            local ok, value = pcall(fn, Lockboxes.PICK_LOCK_ID)
            text = ok and ns.Harvest.Describe(value) or "raised"
        end
        Line(ask .. " Pick Lock", text)
    end
    local kept = 0
    for _ in pairs(ns.db and type(ns.db.lockSkill) == "table" and ns.db.lockSkill or {}) do kept = kept + 1 end
    Line("numbers read", kept)
end

ns.RegisterHiddenCommand("lockbox", function(rest)
    if Util.Trim(rest or ""):lower() == "check" then
        ns.KeepCheck("lockbox check", Lockboxes.Check)
    elseif ns.Grinding then
        ns.Grinding:Command("lockboxes")
    end
end)
