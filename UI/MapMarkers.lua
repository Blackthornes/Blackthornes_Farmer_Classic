-- Blackthornes Farmer -- UI/MapMarkers.lua
-- Markers on the world map and the minimap where you gathered herbs and ore,
-- and where you fished a school you moused over first.
--
-- The rules for these: they must never read as a node you can gather, and
-- a live node must always show over them. On the world map a marker is the
-- icon of what that spot gave you, in a gold ring, with a green check in the
-- corner, at the bottom of the map's pins. It stays greyed and faded until
-- Logic/Respawn.lua says the node should be back, then shows in full color.
-- A school never grows back, so its marker is always in full color, in a
-- blue ring. On the minimap, where the game's node blips are part of the
-- map and every addon frame draws over them, a marker is an empty gold
-- frame with the check outside a corner, so a node that has grown back shows
-- through its middle. The longer ago the gather, the fainter the marker.
-- Hover one and it says what it was, what it gave you, how many times you
-- took it, when last, and when it should be back (Logic/Respawn.lua).
--
-- The spots themselves are Logic/Gathering.lua's. This file only draws them,
-- and only the ones on the map you are looking at (world map) or standing on
-- (minimap). Each map has its own switch, both on unless turned off on the
-- settings page or with /farm markers. Each character sees only the spots
-- for the gathering skills it knows, unless "My Professions Only:" is
-- unticked (MapMarkers.MineOnly).
--
-- Nothing here has a template or XML behind it: markers are plain frames
-- parented to the map's canvas and to the minimap, placed by hand. Every
-- client call is guarded, since nothing documents which of the map APIs this
-- client ships; a map this cannot read simply gets no markers.

local _, ns = ...
local L = ns.L

local MapMarkers = ns.NewModule("MapMarkers")

local Theme = ns.Theme
local Util = ns.Util

-- On screen, whatever the zoom. The minimap's is the outside of its frame;
-- the clear middle is a little smaller, and wider than the game's node blip.
local WORLD_SIZE = 18
local MINIMAP_SIZE = 20

-- The minimap is redrawn this often while you move, in seconds.
local MINIMAP_STEP = 0.1

-- At most this many markers on the minimap, nearest first.
local MINIMAP_MAX = 40

-- Fading with age: full strength for FRESH seconds, down to FADED_ALPHA by OLD.
local FRESH = 5 * 60
local OLD = 60 * 60
local FRESH_ALPHA = 0.95
local FADED_ALPHA = 0.5

-- Stand-ins for a spot whose item is not known.
local ICONS = {
    herb = [[Interface\Icons\INV_Misc_Flower_02]],
    ore = [[Interface\Icons\INV_Ore_Copper_01]],
    fish = [[Interface\Icons\INV_Misc_Fish_02]],
    chest = [[Interface\Icons\INV_Box_02]],
}

-- At most this many items in a marker's hover.
local TOOLTIP_ITEMS = 4

-- How a greyed icon is tinted, and a node that should be back.
local GREY_TINT = 0.8
local BACK_ALPHA = FRESH_ALPHA

-- A soft round alpha mask the game ships: it rounds the icon and, tinted,
-- makes the ring behind it.
local ROUND = [[Interface\CharacterFrame\TempPortraitAlphaMask]]
local CHECK = [[Interface\RaidFrame\ReadyCheck-Ready]]

MapMarkers.FRESH = FRESH
MapMarkers.OLD = OLD
MapMarkers.FRESH_ALPHA = FRESH_ALPHA
MapMarkers.ICONS = ICONS

--------------------------------------------------------------------------------
-- Switches
--------------------------------------------------------------------------------

function MapMarkers.WorldOn()
    return ns.db and ns.db.markersWorld ~= false
end

function MapMarkers.MinimapOn()
    return ns.db and ns.db.markersMinimap ~= false
end

function MapMarkers:SetWorld(on)
    ns.db.markersWorld = on and true or false
    self:Refresh()
    if ns.MapToggle then ns.MapToggle:Paint() end
end

function MapMarkers:SetMinimap(on)
    ns.db.markersMinimap = on and true or false
    self:Refresh()
end

-- How big the marks are drawn on both maps (a player asked, the owner said
-- build it, 2026-11-17). Normal is the size they always had and saves
-- nothing, so nobody's maps change until another size is picked.
MapMarkers.SIZES = { "small", "normal", "large" }
MapMarkers.SIZE_SCALE = { small = 0.6, normal = 1, large = 1.4 }

--- The size picked: "small", "normal" or "large".
function MapMarkers.Size()
    local size = ns.db and ns.db.markerSize
    if MapMarkers.SIZE_SCALE[size] then return size end
    return "normal"
end

--- How much bigger or smaller than normal the marks are drawn.
function MapMarkers.SizeScale()
    return MapMarkers.SIZE_SCALE[MapMarkers.Size()]
end

--- The size's name as the player reads it.
function MapMarkers.SizeName(size)
    if size == "small" then return L["Small"] end
    if size == "large" then return L["Large"] end
    return L["Normal"]
end

--- Pick a size; anything else is left alone. Both maps redraw.
function MapMarkers:SetSize(size)
    if not MapMarkers.SIZE_SCALE[size] or type(ns.db) ~= "table" then return false end
    ns.db.markerSize = size ~= "normal" and size or nil
    self:Refresh()
    return true
end

--- Only the spots for the gathering skills this character knows (2026-11-01:
--- they are of no use on another character). On unless unticked; nil reads
--- as on.
function MapMarkers.MineOnly()
    return ns.db and ns.db.markersMyProfessions ~= false
end

function MapMarkers:SetMineOnly(on)
    ns.db.markersMyProfessions = on and true or false
    self.known = nil
    self:Refresh()
end

-- What each marker kind needs, by the skill's English name.
MapMarkers.KIND_SKILL = { herb = "Herbalism", ore = "Mining", fish = "Fishing", chest = "Lockpicking" }
-- How often the skills are read again; a learned or dropped skill also
-- reads them at once (SKILL_LINES_CHANGED).
MapMarkers.KNOWN_EVERY = 10

local SKILL_NAMES = { "Herbalism", "Herb Gathering", "Mining", "Fishing" }
local SAME_SKILL = { ["Herb Gathering"] = "Herbalism" }

local function SkillFromName(name, line, found)
    line = ns.Harvest.ReadableNumber(line)
    if line then
        for english, lines in pairs(ns.Gathering.SKILL_LINES or {}) do
            for _, id in ipairs(lines) do
                if id == line then found[english] = true end
            end
        end
    end
    name = ns.Harvest.Readable(name)
    local english = name and ns.Gathering.SkillOf(name, SKILL_NAMES)
    if english then found[SAME_SKILL[english] or english] = true end
end

--- The gathering skills this character knows: { Herbalism = true, ... },
--- or nil when the client will not say (then every spot shows).
function MapMarkers.ReadKnown()
    local found, read = {}, false

    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local ok, a, b, c, d, e = pcall(GetProfessions)
        if ok then
            read = true
            for _, index in ipairs({ a or false, b or false, c or false, d or false, e or false }) do
                index = index and ns.Harvest.ReadableNumber(index)
                if index then
                    local got, name, _, _, _, _, _, line = pcall(GetProfessionInfo, index)
                    if got then SkillFromName(name, line, found) end
                end
            end
        end
    end

    if not next(found) and type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local ok, lines = pcall(GetNumSkillLines)
        lines = ok and ns.Harvest.ReadableNumber(lines) or nil
        if lines and lines > 0 then
            read = true
            for index = 1, lines do
                local got, name, header = pcall(GetSkillLineInfo, index)
                if got and not header then SkillFromName(name, nil, found) end
            end
        end
    end

    -- Lockpicking is no profession: Logic/Lockboxes.lua reads it.
    if ns.Lockboxes then
        local ok, known = pcall(ns.Lockboxes.Known)
        if ok and known then found.Lockpicking = true end
    end

    return read and found or nil
end

--- The kinds of spot to show: { herb = true, ... }, a stamp for redraw
--- keys, and nil kinds when every kind shows. Kept KNOWN_EVERY seconds.
function MapMarkers:ShownKinds()
    if not MapMarkers.MineOnly() then return nil, "all" end

    local now = GetTime and GetTime() or 0
    local kept = self.known
    if kept and now - kept.at < MapMarkers.KNOWN_EVERY then return kept.kinds, kept.stamp end

    local known = MapMarkers.ReadKnown()
    local kinds, stamp
    if known then
        kinds, stamp = {}, {}
        for kind, skill in pairs(MapMarkers.KIND_SKILL) do
            if known[skill] then kinds[kind] = true; stamp[#stamp + 1] = kind end
        end
        table.sort(stamp)
        stamp = "mine:" .. table.concat(stamp, ",")
    else
        stamp = "all"
    end
    self.known = { at = now, kinds = kinds, stamp = stamp }
    return kinds, stamp
end

--- Does a spot of this kind show for this character?
function MapMarkers.KindShows(kind, kinds)
    if not kinds then return true end
    if not MapMarkers.KIND_SKILL[kind] then return true end
    return kinds[kind] == true
end

--------------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------------

--- "just now", "12 min ago", "3 h ago", "2 days ago". Nil if unknown.
function MapMarkers.Ago(when, now)
    when, now = tonumber(when), tonumber(now)
    if not (when and now) then return nil end

    local seconds = math.max(0, now - when)

    if seconds < 60 then return L["just now"] end
    if seconds < 3600 then return L.Format("%d min ago", math.floor(seconds / 60)) end
    if seconds < 86400 then return L.Format("%d h ago", math.floor(seconds / 3600)) end

    local days = math.floor(seconds / 86400)
    return days == 1 and L["yesterday"] or L.Format("%d days ago", days)
end

--- How strongly to draw a spot last gathered at `when`.
function MapMarkers.AlphaFor(when, now)
    when, now = tonumber(when), tonumber(now)
    if not (when and now) then return FADED_ALPHA end

    local age = now - when
    if age <= FRESH then return FRESH_ALPHA end
    if age >= OLD then return FADED_ALPHA end

    local through = (age - FRESH) / (OLD - FRESH)
    return FRESH_ALPHA + (FADED_ALPHA - FRESH_ALPHA) * through
end

--------------------------------------------------------------------------------
-- A marker
--------------------------------------------------------------------------------

local function ShowTooltip(pin)
    local spot = pin.spot
    if not (spot and GameTooltip) then return end

    pcall(GameTooltip.SetOwner, GameTooltip, pin, "ANCHOR_RIGHT")

    GameTooltip:AddLine(spot.node or L["Node"], Theme.Unpack("accent"))

    -- What it gave you, most first, each with its icon and how many.
    for index, item in ipairs(MapMarkers.SpotItems(spot)) do
        if index > TOOLTIP_ITEMS then break end
        GameTooltip:AddLine(MapMarkers.ItemLine(item), Theme.Unpack("text"))
    end

    local gathers = tonumber(spot.gathers) or 1
    local ago = MapMarkers.Ago(spot.last, ns.Gathering.Clock())
    local line
    if spot.kind == "fish" then
        line = gathers == 1 and L["Fished"] or L.Format("Fished %d times", gathers)
    elseif spot.kind == "chest" then
        line = L.Format("%d opened", gathers)
    else
        line = gathers == 1 and L["Gathered"] or L.Format("Gathered %d times", gathers)
    end
    if ago then line = L.Format("%s, last %s", line, ago) end

    GameTooltip:AddLine(line, Theme.Unpack("text"))

    -- When it grows back, from your own returns to spots like it.
    if ns.Respawn then
        local back, known = ns.Respawn:SpotLine(spot, ns.Gathering.Clock())
        if back then GameTooltip:AddLine(back, Theme.Unpack(known and "accent" or "muted")) end
    end

    GameTooltip:Show()
end

local function HideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

--- Hover and the marker's check, shared by both kinds.
local function Complete(pin, size, corner)
    local badge = pin:CreateTexture(nil, "OVERLAY")
    badge:SetSize(math.ceil(size * 0.6), math.ceil(size * 0.6))
    badge:SetPoint("CENTER", pin, corner, 0, 0)
    badge:SetTexture(CHECK)
    pin.badge = badge

    if pin.hollow == true then
        -- A minimap marker takes the mouse only on its check, never over
        -- its clear middle: a node grown back in there keeps the game's own
        -- tooltip, and a click there still pings the minimap.
        local hit = CreateFrame("Frame", nil, pin)
        hit:SetAllPoints(badge)
        hit:EnableMouse(true)
        pcall(hit.SetMouseClickEnabled, hit, false)
        hit:SetScript("OnEnter", function() ShowTooltip(pin) end)
        hit:SetScript("OnLeave", HideTooltip)
        pin.hit = hit
    else
        pin:SetScript("OnEnter", ShowTooltip)
        pin:SetScript("OnLeave", HideTooltip)
    end
    pin:Hide()

    return pin
end

-- The minimap's own herb and ore blips are drawn by the minimap itself, as
-- part of its map, and anything an addon puts on the minimap is drawn over
-- that map: there is no layer between the two. So a marker there cannot sit
-- under a live node; it has to leave the node room to show. It is an empty
-- gold frame, four corner brackets round a clear middle wide enough for the
-- game's blip, with the check outside a corner. A node that has grown back
-- shows through the middle, untouched.
local BRACKET = 2

--- A minimap marker: gold corner brackets round an empty middle.
function MapMarkers.CreateFramePin(parent, size)
    local pin = CreateFrame("Frame", nil, parent)
    pin:SetSize(size, size)
    pin:EnableMouse(false)
    pin.hollow = true

    local arm = math.max(3, math.floor(size / 4))
    local r, g, b = Theme.Unpack("accent")
    local corners = {}

    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local across = pin:CreateTexture(nil, "ARTWORK")
        across:SetColorTexture(r, g, b, 1)
        across:SetSize(arm, BRACKET)
        across:SetPoint(corner)

        local down = pin:CreateTexture(nil, "ARTWORK")
        down:SetColorTexture(r, g, b, 1)
        down:SetSize(BRACKET, arm)
        down:SetPoint(corner)

        corners[#corners + 1] = across
        corners[#corners + 1] = down
    end

    pin.corners = corners
    return Complete(pin, math.floor(size * 0.7), "TOPRIGHT")
end

--- A world map marker: a greyed, faded node icon in a gold ring, checked.
function MapMarkers.CreatePin(parent, size)
    local pin = MapMarkers.Own(CreateFrame("Frame", nil, parent))
    pin:SetSize(size, size)
    pin:EnableMouse(true)
    -- It shows its tooltip under the mouse, but a click goes on to the map:
    -- a herbalist's dozens of markers swallowed the clicks that zoom in or out.
    pcall(pin.SetMouseClickEnabled, pin, false)

    local ring = pin:CreateTexture(nil, "BACKGROUND")
    ring:SetAllPoints(pin)
    ring:SetTexture(ROUND)
    ring:SetVertexColor(Theme.Unpack("accent"))

    local icon = pin:CreateTexture(nil, "ARTWORK")
    local inset = math.max(1, math.floor(size / 8))
    icon:SetPoint("TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", -inset, inset)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pcall(icon.SetMask, icon, ROUND)
    pin.ring, pin.icon = ring, icon
    MapMarkers.Shade(pin, false)

    return Complete(pin, size, "BOTTOMRIGHT")
end

--------------------------------------------------------------------------------
-- What a spot shows
--------------------------------------------------------------------------------

-- Each node or school's name to what it gave you anywhere, from your own
-- gathering and fishing records ({ [item name] = { count, id } }), for a
-- spot saved before spots kept their own items. Laid out once, again only
-- after the spots move.
local function BuildNodeItems()
    local byNode = {}
    local function Take(name, items)
        if type(name) ~= "string" or type(items) ~= "table" then return end
        local into = byNode[name] or {}
        byNode[name] = into
        for itemName, entry in pairs(items) do
            local count = type(entry) == "table" and tonumber(entry.count) or nil
            if type(itemName) == "string" and count and count > 0 then
                local held = into[itemName] or { count = 0 }
                held.count = held.count + count
                held.id = held.id or tonumber(entry.id)
                into[itemName] = held
            end
        end
    end

    local db = ns.db or {}
    local nodes = type(db.gathering) == "table" and db.gathering.nodes
    for _, entry in pairs(type(nodes) == "table" and nodes or {}) do
        if type(entry) == "table" then Take(entry.node, entry.items) end
    end
    local schools = type(db.fishing) == "table" and db.fishing.spots
    for _, entry in pairs(type(schools) == "table" and schools or {}) do
        if type(entry) == "table" then Take(entry.school, entry.items) end
    end
    return byNode
end

function MapMarkers:NodeItems(node)
    local version = ns.Gathering.spotsVersion or 0
    if not self.nodeItems or self.nodeItemsAt ~= version then
        self.nodeItems, self.nodeItemsAt = BuildNodeItems(), version
    end
    return self.nodeItems[node]
end

--- What a spot gave, most first: { { name, count, id } }. Its own count,
--- else what its node gave you anywhere. Hidden items are left out.
function MapMarkers.SpotItems(spot)
    local list = {}
    local own = type(spot.items) == "table" and next(spot.items) ~= nil
    local counts = own and spot.items
        or (type(spot.node) == "string" and MapMarkers:NodeItems(spot.node)) or {}

    for name, entry in pairs(counts) do
        local count = tonumber(type(entry) == "table" and entry.count or entry)
        if type(name) == "string" and count and count > 0
            and not (ns.DB and ns.DB.IsHiddenItem and ns.DB:IsHiddenItem(name)) then
            local id = type(entry) == "table" and tonumber(entry.id) or nil
            if not id and ns.Value then id = tonumber(ns.Value:ItemID(name)) end
            list[#list + 1] = { name = name, count = count, id = id }
        end
    end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    return list
end

--- One hover line: "|T icon|t Silverleaf x9".
function MapMarkers.ItemLine(item)
    local icon = item.id and Theme.ItemIcon(item.id)
    local text = ("%s x%d"):format(item.name, item.count)
    if icon then text = ("|T%s:14:14|t %s"):format(tostring(icon), text) end
    return text
end

--- The id of the item a spot's marker shows: the one it gave most, else what
--- the data says its node gives.
function MapMarkers:SpotItem(spot)
    for _, item in ipairs(MapMarkers.SpotItems(spot)) do
        if item.id then return item.id end
    end
    if type(spot.node) ~= "string" then return nil end

    if ns.DB and type(ns.DB.ByName) == "function" then
        local ok, byName = pcall(ns.DB.ByName, ns.DB)
        local list = ok and type(byName) == "table" and byName[spot.node]
        for _, entry in ipairs(type(list) == "table" and list or {}) do
            local item = type(entry) == "table" and entry.item
            if type(item) == "table" and tonumber(item.id) then return tonumber(item.id) end
        end
    end
    return nil
end

--- The texture a spot's marker shows.
function MapMarkers:IconFor(spot)
    -- A chest shows as a chest, never as what it held.
    if spot.kind == "chest" then return ICONS.chest end
    local id = self:SpotItem(spot)
    return (id and Theme.ItemIcon(id)) or ICONS[spot.kind] or ICONS.herb
end

--- Greyed while the node is still growing back, full color once it should
--- be there. A fishing spot is always in full color, in a blue ring.
function MapMarkers.Shade(pin, back)
    if not pin.icon then return end
    pin.back = back and true or false
    pcall(pin.icon.SetDesaturated, pin.icon, not back)
    if back then
        pin.icon:SetVertexColor(1, 1, 1)
    else
        pin.icon:SetVertexColor(GREY_TINT, GREY_TINT, GREY_TINT)
    end
end

--- The ring's color: blue round a fishing spot, gold round the rest.
function MapMarkers.Ring(pin, spot)
    if not pin.ring then return end
    pin.ring:SetVertexColor(Theme.Unpack(spot and spot.kind == "fish" and "pool" or "accent"))
end

--- Should the node at this marker be back by `now`?
function MapMarkers.IsBack(pin, now)
    if pin.spot and pin.spot.kind == "fish" then return true end
    now = tonumber(now)
    local at = pin.backAt
    return type(at) == "number" and now ~= nil and now >= at
end

--- How strongly to draw a marker: a node that should be back, or a fishing
--- spot, at full strength, the rest faded with age.
function MapMarkers.PinAlpha(pin, now)
    if pin.back == true then return BACK_ALPHA end
    return MapMarkers.AlphaFor(pin.spot and pin.spot.last, now)
end

--- Point a marker at a spot.
function MapMarkers.Dress(pin, spot, now)
    pin.spot = spot
    if pin.hollow ~= true then
        pin.icon:SetTexture(MapMarkers:IconFor(spot))
        pin.backAt = ns.Respawn and ns.Respawn:BackAt(spot) or nil
        MapMarkers.Ring(pin, spot)
        MapMarkers.Shade(pin, MapMarkers.IsBack(pin, now))
    end
    pin:SetAlpha(MapMarkers.PinAlpha(pin, now))
end

--- A pool of markers under one parent, reused from one redraw to the next.
local function Pool(parent, size, create)
    return { parent = parent, size = size, create = create or MapMarkers.CreatePin,
        pins = {}, used = 0 }
end

local function Acquire(pool)
    pool.used = pool.used + 1
    local pin = pool.pins[pool.used]

    if not pin then
        pin = pool.create(pool.parent, pool.size)
        pool.pins[pool.used] = pin
    end

    return pin
end

--- Start a redraw. Markers are reused in place rather than hidden and shown
--- again, so one under the mouse keeps its tooltip while the minimap turns.
local function Begin(pool)
    pool.used = 0
end

--- End a redraw: put away whatever this one did not use.
local function Finish(pool)
    for index = pool.used + 1, #pool.pins do pool.pins[index]:Hide() end
end

local function Release(pool)
    Begin(pool)
    Finish(pool)
end

--------------------------------------------------------------------------------
-- World map
--------------------------------------------------------------------------------

--- The world map's canvas, the map it shows, and how far it is zoomed.
-- Frame levels over the world map's canvas and the minimap: over the kill
-- heat glow (UI/Heat.lua), under the Grind tab's pins.
MapMarkers.WORLD_ABOVE = 3
MapMarkers.MINIMAP_ABOVE = 2

--- The frame level our world map layers count up from: the canvas's own,
--- or, on a zone map, the parts you have explored, which the game lays
--- over the map's art as pins of their own. The glow sat at their level
--- and was drawn under them, so it showed on Kalimdor, which has none, and
--- not on Ashenvale (2026-10-18). Read from those pins, else from the
--- level the map keeps for them; never lower than the canvas.
function MapMarkers.BaseLevel(canvas)
    local okLevel, level = pcall(canvas.GetFrameLevel, canvas)
    level = okLevel and tonumber(level) or 1
    local map = _G.WorldMapFrame
    if type(map) ~= "table" then return level end

    local top
    if type(map.EnumeratePinsByTemplate) == "function" then
        -- A pool's active pins, as pairs gives them: the pin is the key or
        -- the value, whichever is a frame.
        local ok, step, state, key = pcall(map.EnumeratePinsByTemplate, map, "MapExplorationPinTemplate")
        if ok and type(step) == "function" then
            for _ = 1, 64 do
                local okNext, nextKey, value = pcall(step, state, key)
                if not okNext or nextKey == nil then break end
                key = nextKey
                local pin = type(nextKey) == "table" and nextKey or value
                if type(pin) == "table" and type(pin.GetFrameLevel) == "function" then
                    local okPin, pinLevel = pcall(pin.GetFrameLevel, pin)
                    pinLevel = okPin and tonumber(pinLevel)
                    if pinLevel and (not top or pinLevel > top) then top = pinLevel end
                end
            end
        end
    end
    if not top and type(map.GetPinFrameLevelsManager) == "function" then
        local ok, manager = pcall(map.GetPinFrameLevelsManager, map)
        if ok and type(manager) == "table" and type(manager.GetValidFrameLevel) == "function" then
            local okKept, kept = pcall(manager.GetValidFrameLevel, manager, "PIN_FRAME_LEVEL_MAP_EXPLORATION")
            top = okKept and tonumber(kept) or nil
        end
    end
    -- The art is one over the canvas; explored parts sit at or over it.
    if top and top - 1 > level then level = top - 1 end
    -- Another addon's layer over the whole map hid every pin under it
    -- (ore on the minimap, none on the world map, 2026-11-17): count up
    -- from the top of it instead.
    local cover = MapMarkers.CoverLevel(canvas)
    if cover and cover > level then level = cover end
    return level
end

--- Our own frames on the map: never counted as a layer to sit over, or
--- each redraw would climb over the last.
MapMarkers.own = setmetatable({}, { __mode = "k" })

function MapMarkers.Own(frame)
    if type(frame) == "table" then MapMarkers.own[frame] = true end
    return frame
end

-- A child at least this much of its parent's width and height lies over
-- the whole map. Children past the cap are not read.
MapMarkers.COVER_SHARE = 0.9
MapMarkers.COVER_CAP = 400

local function IsOwn(frame)
    if MapMarkers.own[frame] then return true end
    local travel = ns.TravelMap and ns.TravelMap.layer
    return type(travel) == "table" and travel.frame == frame
end

local function Size(frame)
    local okW, width = pcall(frame.GetWidth, frame)
    local okH, height = pcall(frame.GetHeight, frame)
    width = okW and tonumber(width) or nil
    height = okH and tonumber(height) or nil
    if width and height and width > 0 and height > 0 then return width, height end
end

--- The top frame level of anything another addon lays over the whole
--- world map, on the canvas or beside it in the scroll frame, or nil. The
--- game's own pins (each knows its map) and ours are left out, so the
--- game's pins still draw over a spot you have already taken.
function MapMarkers.CoverLevel(canvas)
    if type(canvas) ~= "table" then return nil end
    local containers = { canvas }
    if type(canvas.GetParent) == "function" then
        local ok, parent = pcall(canvas.GetParent, canvas)
        if ok and type(parent) == "table" then containers[2] = parent end
    end

    local top
    for _, container in ipairs(containers) do
        local width, height = Size(container)
        local children = type(container.GetChildren) == "function"
            and { pcall(container.GetChildren, container) } or {}
        if width and children[1] == true then
            for index = 2, math.min(#children, MapMarkers.COVER_CAP + 1) do
                local child = children[index]
                if type(child) == "table" and child ~= canvas and not IsOwn(child)
                    and rawget(child, "owningMap") == nil then
                    local okShown, shown = pcall(child.IsShown, child)
                    local w, h = Size(child)
                    if okShown and shown and w and w >= width * MapMarkers.COVER_SHARE
                        and h >= height * MapMarkers.COVER_SHARE then
                        local okLevel, level = pcall(child.GetFrameLevel, child)
                        level = okLevel and tonumber(level) or nil
                        if level and (not top or level > top) then top = level end
                    end
                end
            end
        end
    end
    return top
end

function MapMarkers:WorldView()
    local map = _G.WorldMapFrame
    if type(map) ~= "table" then return nil end

    local okShown, shown = pcall(map.IsShown, map)
    if not (okShown and shown) then return nil end

    local canvas
    if type(map.GetCanvas) == "function" then
        local ok, value = pcall(map.GetCanvas, map)
        if ok then canvas = value end
    end
    canvas = canvas or (map.ScrollContainer and map.ScrollContainer.Child)
    if type(canvas) ~= "table" then return nil end

    local mapID
    if type(map.GetMapID) == "function" then
        local ok, value = pcall(map.GetMapID, map)
        if ok then mapID = ns.Harvest.ReadableNumber(value) end
    end
    if not mapID then return nil end

    local scale = 1
    local scroll = map.ScrollContainer
    if type(scroll) == "table" and type(scroll.GetCanvasScale) == "function" then
        local ok, value = pcall(scroll.GetCanvasScale, scroll)
        scale = ok and ns.Harvest.ReadableNumber(value) or 1
    end
    if scale <= 0 then scale = 1 end

    local okW, width = pcall(canvas.GetWidth, canvas)
    local okH, height = pcall(canvas.GetHeight, canvas)
    width = okW and ns.Harvest.ReadableNumber(width) or nil
    height = okH and ns.Harvest.ReadableNumber(height) or nil
    if not (width and height and width > 0 and height > 0) then return nil end

    return { canvas = canvas, mapID = mapID, scale = scale, width = width, height = height }
end

function MapMarkers:DrawWorld()
    local view = self:WorldView()

    if not view then
        -- Put away once: the driver asks ten times a second while the map
        -- is closed, and pins already hidden have nothing to redo.
        local pool = self.worldPool
        if pool and pool.used > 0 then Release(pool) end
        self.worldKey = nil
        return
    end

    local _, kindStamp = self:ShownKinds()
    local key = ("%d:%s:%s:%s:%d:%s:%s"):format(view.mapID, view.scale, view.width,
        view.height, ns.Gathering.spotsVersion or 0, kindStamp, MapMarkers.Size())
    local on = MapMarkers.WorldOn()

    if key == self.worldKey and self.worldOn == on then
        self:WakeWorld()
        return
    end

    if not self.worldPool or self.worldPool.parent ~= view.canvas then
        if self.worldPool then Release(self.worldPool) end
        self.worldPool = Pool(view.canvas, WORLD_SIZE)
    end

    local pool = self.worldPool
    Begin(pool)

    -- Whatever happens below, nothing left over from the last redraw stays.
    local ok, err = true, nil
    if on then ok, err = pcall(self.PlaceWorld, self, pool, view) end
    Finish(pool)
    -- Kept only after a clean draw, so a failed one is tried again.
    self.worldKey, self.worldOn = ok and key or nil, on
    if not ok then error(err, 0) end
end

function MapMarkers:PlaceWorld(pool, view)
    local now = ns.Gathering.Clock()
    -- Low among the canvas's own pins: whatever else the map shows, the
    -- game's or another addon's, draws over a spot you have already taken.
    -- Just over the kill heat glow (HeatUI.WORLD_ABOVE), so a node shows on it.
    local level = MapMarkers.BaseLevel(view.canvas) + MapMarkers.WORLD_ABOVE

    -- Same size on screen at any zoom: shrink the marker as the canvas grows,
    -- and place it in its own, smaller, units. Marker Size grows or shrinks
    -- it from there, and pins join only when they would really touch.
    local size = MapMarkers.SizeScale()
    local scale = size / view.scale

    for _, spot in ipairs(self:JoinedOn(view.mapID)) do
        local pin = Acquire(pool)
        MapMarkers.Dress(pin, spot, now)
        pin:SetScale(scale)
        pin:SetFrameLevel(level)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", view.canvas, "TOPLEFT",
            spot.x * view.width / scale, -spot.y * view.height / scale)
        pin:Show()
    end
end

--- Once a second, on the world map markers already placed: color in the
--- ones whose node should now be back, and move the age fade. Nothing is
--- placed again.
function MapMarkers:WakeWorld()
    local pool = self.worldPool
    if not pool or pool.used == 0 then return end

    local now = ns.Gathering.Clock()
    if now == self.wokeAt then return end
    self.wokeAt = now

    for index = 1, pool.used do
        local pin = pool.pins[index]
        if pin.spot then
            if pin.back ~= true and MapMarkers.IsBack(pin, now) then MapMarkers.Shade(pin, true) end
            pin:SetAlpha(MapMarkers.PinAlpha(pin, now))
        end
    end
end

--------------------------------------------------------------------------------
-- Minimap
--------------------------------------------------------------------------------

-- How many yards from the centre to the edge of the minimap, by zoom level,
-- for a client without Minimap:GetViewRadius. The game's own figures.
local OUTDOOR_RADIUS = { [0] = 233.33, 200, 166.67, 133.33, 100, 66.67 }
local INDOOR_RADIUS = { [0] = 150, 120, 90, 60, 40, 25 }

--- Yards from the minimap's centre to its edge.
function MapMarkers.MinimapRadius()
    if not Minimap then return nil end

    if type(Minimap.GetViewRadius) == "function" then
        local ok, radius = pcall(Minimap.GetViewRadius, Minimap)
        radius = ok and ns.Harvest.ReadableNumber(radius) or nil
        if radius and radius > 0 then return radius end
    end

    local zoom = 0
    if type(Minimap.GetZoom) == "function" then
        local ok, value = pcall(Minimap.GetZoom, Minimap)
        zoom = ok and ns.Harvest.ReadableNumber(value) or 0
    end

    local indoors = false
    if type(IsIndoors) == "function" then
        local ok, value = pcall(IsIndoors)
        indoors = ok and value == true
    end

    local radii = indoors and INDOOR_RADIUS or OUTDOOR_RADIUS
    return radii[zoom] or radii[0]
end

--- Does the minimap turn with you, and which way are you facing (radians)?
local function Facing()
    if type(GetCVar) ~= "function" then return nil end

    local ok, rotate = pcall(GetCVar, "rotateMinimap")
    if not (ok and rotate == "1") then return nil end

    if type(GetPlayerFacing) ~= "function" then return nil end
    local gotFacing, facing = pcall(GetPlayerFacing)
    return gotFacing and ns.Harvest.ReadableNumber(facing) or nil
end

--- Is the minimap square? Some UI addons make it so.
local function IsSquare()
    if type(GetMinimapShape) ~= "function" then return false end
    local ok, shape = pcall(GetMinimapShape)
    return ok and shape == "SQUARE"
end

--- Where a spot sits on the minimap, in pixels from its centre, or nil when
--- it is off the edge. `player` is { mapID, x, y }.
function MapMarkers.MinimapOffset(spot, player, width, height, radius, facing, square, half)
    -- Yards east and north of you. Map y runs down the map, which is south.
    local east = (spot.x - player.x) * width
    local north = (player.y - spot.y) * height

    -- A turning minimap turns the world so that ahead of you is up.
    if facing then
        local c, s = math.cos(facing), math.sin(facing)
        east, north = east * c + north * s, north * c - east * s
    end

    -- Kept a marker's width inside the rim, so it never hangs off it.
    local reach = radius * 0.94

    if square then
        if math.abs(east) > reach or math.abs(north) > reach then return nil end
    elseif east * east + north * north > reach * reach then
        return nil
    end

    return east / radius * half, north / radius * half, east * east + north * north
end

--- What the minimap markers depend on: where you stand and face, the
--- minimap's zoom, shape and size, and the spots. Standing still, nothing in
--- it changes, so the markers are left where they are rather than placed
--- again ten times a second. The age fade, which moves once a second, is not
--- in it: it used to be, and every saved spot on the map was gathered up,
--- sorted and placed again once a second even standing still, a hitch a
--- player saw as a jerky craft bar (2026-10-09). FadeMinimap moves the fade
--- on the markers already placed instead.
---
--- The numbers go into `into` (a table kept between calls) as they are, and
--- SameMinimapKey compares them one by one: no text is built and no table
--- made ten times a second, as the old nine-part string was.
function MapMarkers:MinimapKey(into)
    into = into or {}
    if not MapMarkers.MinimapOn() then
        into.n, into[1] = 1, "off"
        return into
    end

    local mapID, px, py = ns.Harvest:PlayerMapPosition()
    if not mapID then
        into.n, into[1] = 1, "nowhere"
        return into
    end

    local okWidth, size = pcall(Minimap.GetWidth, Minimap)
    size = okWidth and ns.Harvest.ReadableNumber(size) or nil

    local _, kindStamp = self:ShownKinds()
    into.n = 10
    into[1], into[2], into[3] = mapID, px, py
    into[4], into[5], into[6] = Facing(), IsSquare(), MapMarkers.MinimapRadius()
    into[7], into[8], into[9] = size, ns.Gathering.spotsVersion or 0, kindStamp
    into[10] = MapMarkers.Size()
    return into
end

--- Are two minimap keys the same, number by number?
function MapMarkers.SameMinimapKey(a, b)
    if not (a and b) or a.n ~= b.n then return false end
    for index = 1, a.n do
        if a[index] ~= b[index] then return false end
    end
    return true
end

--- The spots on `mapID` this character shows (MineOnly), kept until the
--- spots or the skills change.
function MapMarkers:SpotsOn(mapID)
    local all = ns.Gathering:Spots()
    local version = ns.Gathering.spotsVersion or 0
    local kinds, stamp = self:ShownKinds()
    local kept = self.spotsKept
    if kept and kept.map == mapID and kept.version == version and kept.all == all
        and kept.stamp == stamp then
        return kept.spots
    end
    local spots = {}
    for _, spot in ipairs(ns.Gathering:SpotsOn(mapID)) do
        if MapMarkers.KindShows(spot.kind, kinds) then spots[#spots + 1] = spot end
    end
    self.spotsKept = { map = mapID, version = version, all = all, stamp = stamp, spots = spots }
    return spots
end

--- The spots the world map draws on `mapID`: older herbs or veins saved a
--- step apart as one marker. Kept until the spots change.
function MapMarkers:JoinedOn(mapID)
    local version = ns.Gathering.spotsVersion or 0
    local _, stamp = self:ShownKinds()
    local kept = self.joinedKept
    if kept and kept.map == mapID and kept.version == version and kept.stamp == stamp then
        return kept.spots
    end
    -- Only the kinds this character shows (MineOnly), then joined.
    local spots = ns.Gathering.Joined(self:SpotsOn(mapID))
    self.joinedKept = { map = mapID, version = version, stamp = stamp, spots = spots }
    return spots
end

function MapMarkers:DrawMinimap()
    if not Minimap then return end

    -- Read into the spare table; the kept one is the last clean draw's.
    local key = self:MinimapKey(self.minimapSpare)
    if MapMarkers.SameMinimapKey(key, self.minimapKey) then
        self.minimapSpare = key
        self:FadeMinimap()
        return
    end

    self.minimapPool = self.minimapPool or Pool(Minimap, MINIMAP_SIZE, MapMarkers.CreateFramePin)
    local pool = self.minimapPool
    Begin(pool)

    -- Whatever happens below, nothing left over from the last redraw stays.
    local ok, err = pcall(self.PlaceMinimap, self, pool)
    Finish(pool)
    -- Kept only after a clean draw, so a failed one is tried again. The
    -- table it replaces is filled next time.
    if ok then
        self.minimapSpare, self.minimapKey = self.minimapKey, key
    else
        self.minimapSpare, self.minimapKey = key, nil
    end
    if not ok then error(err, 0) end
end

--- Move the age fade on the minimap markers already placed, once a second.
function MapMarkers:FadeMinimap()
    local pool = self.minimapPool
    if not pool or pool.used == 0 then return end

    local now = ns.Gathering.Clock()
    if now == self.fadedAt then return end
    self.fadedAt = now

    for index = 1, pool.used do
        local pin = pool.pins[index]
        if pin.spot then pin:SetAlpha(MapMarkers.PinAlpha(pin, now)) end
    end
end

function MapMarkers:PlaceMinimap(pool)
    if not MapMarkers.MinimapOn() then return end

    local mapID, px, py = ns.Harvest:PlayerMapPosition()
    if not mapID then return end

    local spots = self:SpotsOn(mapID)
    if #spots == 0 then return end

    local width, height = ns.Gathering.MapSize(mapID)
    local radius = MapMarkers.MinimapRadius()
    if not (width and radius) then return end

    local okWidth, size = pcall(Minimap.GetWidth, Minimap)
    size = okWidth and ns.Harvest.ReadableNumber(size) or nil
    if not size then return end

    local player = { x = px, y = py }
    local facing, square = Facing(), IsSquare()

    local near = {}
    for _, spot in ipairs(spots) do
        local ox, oy, distance = MapMarkers.MinimapOffset(spot, player, width, height,
            radius, facing, square, size / 2)
        if ox then near[#near + 1] = { spot = spot, x = ox, y = oy, distance = distance } end
    end

    table.sort(near, function(a, b) return a.distance < b.distance end)

    local now = ns.Gathering.Clock()
    -- Just above the minimap and the kill heat glow, so another addon's pins
    -- draw over these.
    local okLevel, level = pcall(Minimap.GetFrameLevel, Minimap)
    level = (okLevel and tonumber(level) or 1) + MapMarkers.MINIMAP_ABOVE

    -- Marker Size: the pin is scaled, so its place is given in its own units.
    local scale = MapMarkers.SizeScale()

    for index = 1, math.min(#near, MINIMAP_MAX) do
        local entry = near[index]
        local pin = Acquire(pool)
        MapMarkers.Dress(pin, entry.spot, now)
        pin:SetScale(scale)
        pin:SetFrameLevel(level)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", Minimap, "CENTER", entry.x / scale, entry.y / scale)
        pin:Show()
    end
end

--------------------------------------------------------------------------------
-- Redrawing
--------------------------------------------------------------------------------

--- Draw both again: after a gather, a switch, or a clear.
function MapMarkers:Refresh()
    if not ns.db then return end
    self.worldKey = nil
    self.minimapKey = nil

    local ok, err = pcall(self.DrawWorld, self)
    if not ok then ns.Debug("world map markers:", tostring(err)) end

    ok, err = pcall(self.DrawMinimap, self)
    if not ok then ns.Debug("minimap markers:", tostring(err)) end
end

--- One tick of the driver: the world map when it changes, the minimap as you
--- move.
function MapMarkers:Step(elapsed)
    self.since = (self.since or 0) + (elapsed or 0)
    if self.since < MINIMAP_STEP then return end
    self.since = 0

    local ok, err = pcall(self.DrawWorld, self)
    if not ok then ns.Debug("world map markers:", tostring(err)) end

    ok, err = pcall(self.DrawMinimap, self)
    if not ok then ns.Debug("minimap markers:", tostring(err)) end
end

function MapMarkers:OnEnable()
    local driver = CreateFrame("Frame", nil, UIParent)
    driver:SetScript("OnUpdate", function(_, elapsed) MapMarkers:Step(elapsed) end)
    driver:Show()
    self.driver = driver

    -- A skill learned or dropped shows or hides its spots at once.
    ns.RegisterEvent(self, "SKILL_LINES_CHANGED", function()
        MapMarkers.known = nil
        MapMarkers:Refresh()
    end)
end

--------------------------------------------------------------------------------
-- Commands
--------------------------------------------------------------------------------

local function OnOff(on) return on and L["on"] or L["off"] end

local function Status()
    ns.Print(L.Format("gathered-node markers: world map %s, minimap %s. %s marked.",
        Util.Colored("accent", OnOff(MapMarkers.WorldOn())),
        Util.Colored("accent", OnOff(MapMarkers.MinimapOn())),
        Util.Plural(#ns.Gathering:Spots(), L["spot"], L["spots"])))
    ns.Print(L.Format("Only your professions: %s.", Util.Colored("accent", OnOff(MapMarkers.MineOnly()))))
    ns.Print(L.Format("Marker size: %s.", Util.Colored("accent", MapMarkers.SizeName(MapMarkers.Size()))))
    ns.PrintRaw(Util.Colored("muted",
        "  /farm markers on|off, /farm markers map on|off, /farm markers minimap on|off, /farm markers mine on|off, /farm markers button on|off, /farm markers size small|normal|large"))
end

ns.RegisterCommand("markers", L["gathered herb and ore markers on the maps (on, off, map, minimap)"], function(rest)
    local argument = Util.Trim(rest):lower()
    local which, state = argument:match("^(%S+)%s*(%S*)$")

    if argument == "" then
        Status()
        return
    end

    if argument == "clear" then
        ns.Print(L.Format("this removes all %s from your maps, for good. Your gathering counts stay. Type /farm markers clear confirm to do it.",
            Util.Plural(#ns.Gathering:Spots(), L["marker"], L["markers"])))
        return
    end

    if argument == "clear confirm" then
        local count = ns.Gathering:ClearSpots()
        ns.Print(L.Format("%s cleared from your maps.", Util.Plural(count, L["marker"], L["markers"])))
        return
    end

    if which == "on" or which == "off" then
        MapMarkers:SetWorld(which == "on")
        MapMarkers:SetMinimap(which == "on")
    elseif (which == "map" or which == "world") and (state == "on" or state == "off") then
        MapMarkers:SetWorld(state == "on")
    elseif which == "minimap" and (state == "on" or state == "off") then
        MapMarkers:SetMinimap(state == "on")
    elseif which == "mine" and (state == "on" or state == "off") then
        MapMarkers:SetMineOnly(state == "on")
    elseif which == "button" and (state == "on" or state == "off") and ns.MapToggle then
        ns.MapToggle:SetButton(state == "on")
    elseif which == "size" then
        MapMarkers:SetSize(state)
    end

    Status()
end)
