-- A running gather route stays light (Farmer 1.55.0: a player saw the game
-- slow down with a route on; timed with 700 spots it cost about 100 ms a
-- second).
--
-- What matters: while a route runs and you stand still, the look each
-- second prices no gathers, lays no zones out and sorts no spots; walking
-- still moves the yards and the next stop at once; a new gather or a
-- changed setting lays the route out again, once; and the map lines are
-- not drawn again while you stand still.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("routework")
local check = suite.check

local ns = env.Load({ ui = true })
local GatherRoute, RouteMap = ns.GatherRoute, ns.RouteMap

_G.C_Timer = {
    After = function() end,
    NewTicker = function(_, fn) return { _fn = fn, Cancel = function() end } end,
}

-- A big save: 12 zones, 180 spots where you stand, 48 in each of the rest.
ns.Spots.Skills = function() return { Herbalism = 150, Mining = 150 } end
local here = { 1, 0.5, 0.5 }
ns.Harvest.PlayerMapPosition = function() return here[1], here[2], here[3] end
ns.Gathering.MapSize = function() return 1500, 1000 end
local clock = 100000
ns.Gathering.Clock = function() return clock end
ns.Spots.MAP_ZONES = ns.Spots.MAP_ZONES or {}
local spots, pace = {}, {}
local seed = 7
local function Random()
    seed = (seed * 16807) % 2147483647
    return seed / 2147483647
end
for m = 1, 12 do
    local zone = "Work Zone " .. m
    ns.Spots.MAP_ZONES[m] = zone
    for i = 1, (m == 1 and 180 or 48) do
        spots[#spots + 1] = { map = m, x = Random(), y = Random(), kind = i % 3 == 0 and "ore" or "herb",
            node = "Herb " .. (i % 15), gathers = 3, first = 1, last = clock - 5000 + i }
    end
    for n = 0, 14 do
        pace[zone .. "|Herb " .. n] = { seconds = 600, gathers = 20,
            items = { ["Leaf " .. n] = 30, ["Root " .. n] = 10 } }
    end
end
ns.Gathering.Spots = function() return spots end
ns.db.gathering = ns.db.gathering or {}
ns.db.gathering.pace = pace

-- Count the costly work: a gather priced, the zones laid out, a loop
-- sorted.
local work = { priced = 0, zones = 0, orders = 0 }
local worth = ns.GrindGather.Worth
ns.GrindGather.Worth = function(...)
    work.priced = work.priced + 1
    return worth(...)
end
local zones = GatherRoute.Zones
GatherRoute.Zones = function(...)
    work.zones = work.zones + 1
    return zones(...)
end
local order = GatherRoute.Order
GatherRoute.Order = function(...)
    work.orders = work.orders + 1
    return order(...)
end
local function Reset() work.priced, work.zones, work.orders = 0, 0, 0 end

GatherRoute:SetOn(true)
ns.db.grindGives = "herbs"
GatherRoute:SetRouteMode("herbs", true)
check("the Herbs page shows the route", ns.GrindingUI.Layout() == "route" and GatherRoute.page == "herb")
check("the route starts", GatherRoute:Start() == true)
local first = GatherRoute:Plan()
check("the loop is the nearest stops", #first.stops == GatherRoute.MAX_STOPS, #first.stops)
check("the route knows every zone", #first.zones == 12, #first.zones)

-- Standing still: ten looks, a second apart.
Reset()
for _ = 1, 10 do
    clock = clock + 1
    GatherRoute:Look()
    GatherRoute:Plan()
end
check("standing still prices no gathers", work.priced == 0, work.priced)
check("standing still lays no zones out", work.zones == 0, work.zones)
check("standing still sorts no loop", work.orders == 0, work.orders)
check("the route still runs", GatherRoute.Running())

-- Walking: the yards and the next stop move at once.
local before = GatherRoute:Plan()
local next = before.nextStop
check("a next stop is picked", next ~= nil)
local yardsBefore = before.stops[1].yards
here[2], here[3] = 0.52, 0.51
clock = clock + 1
local after = GatherRoute:Plan()
check("walking moves the yards", after.stops[1].yards ~= yardsBefore,
    tostring(yardsBefore) .. " " .. tostring(after.stops[1].yards))
-- Walk up to a stop that is not next: on the next look the arrow picks it.
local far = after.stops[#after.stops]
here[2], here[3] = far.spot.x + 0.002, far.spot.y
clock = clock + 1
local nearPlan = GatherRoute:Plan()
check("standing by a stop makes it next", nearPlan.nextStop and nearPlan.nextStop.spot == far.spot)
check("walking prices no gathers", work.priced == 0, work.priced)

-- A new gather lays the route out again, once.
here[2], here[3] = 0.5, 0.5
Reset()
ns.Gathering.spotsVersion = (ns.Gathering.spotsVersion or 0) + 1
for _ = 1, 5 do
    clock = clock + 1
    GatherRoute:Look()
    GatherRoute:Plan()
end
check("a new gather lays the zones out once", work.zones == 1, work.zones)

-- A setting changed lays it out again.
Reset()
GatherRoute:SetZoneOnly(false)
clock = clock + 1
local best = GatherRoute:Plan()
check("Current Zone Only unticked lays it out again", work.zones == 1, work.zones)
check("and the route goes to the best zone", best.map ~= nil)
GatherRoute:SetZoneOnly(true)

-- The layout is worked out again after a while, so prices that moved show.
Reset()
clock = clock + GatherRoute.LAYOUT_KEEP + 1
GatherRoute:Plan()
check("the zones are priced again after a while", work.zones == 1, work.zones)

-- The map lines: not drawn again while you stand still.
do
    local function Region()
        local r = { shown = false }
        function r:Show() self.shown = true end
        function r:Hide() self.shown = false end
        function r:IsShown() return self.shown end
        function r:CreateLine() return Region() end
        function r:CreateTexture() return Region() end
        return setmetatable(r, { __index = function() return function() end end })
    end
    local savedMarkers, savedTravel = ns.MapMarkers, ns.TravelMap
    ns.MapMarkers = setmetatable({ MinimapRadius = function() return 200 end }, { __index = savedMarkers })
    local canvas = Region()
    local savedWorld = _G.WorldMapFrame
    _G.WorldMapFrame = _G.WorldMapFrame or CreateFrame("Frame")
    ns.TravelMap = setmetatable({
        WorldView = function() return { mapID = 1, width = 1000, height = 700, canvas = canvas } end,
        BaseLevel = function() return 1 end,
    }, { __index = savedTravel })
    local legs, clips = RouteMap.Legs, RouteMap.Clip
    local drawn = { world = 0, mini = 0 }
    RouteMap.Legs = function(...) drawn.world = drawn.world + 1 return legs(...) end
    RouteMap.Clip = function(...) drawn.mini = drawn.mini + 1 return clips(...) end
    RouteMap.worldKey, RouteMap.miniKey = nil, nil
    local okDraw, why = pcall(RouteMap.Draw, RouteMap)
    check("the route map draws", okDraw, why)
    check("the route is drawn on the world map", drawn.world == 1, drawn.world)
    check("and on the minimap", drawn.mini > 0, drawn.mini)
    drawn.world, drawn.mini = 0, 0
    for _ = 1, 10 do
        clock = clock + 1
        GatherRoute:Look()
        RouteMap:Step(0.6)
    end
    check("standing still draws the world map line once only", drawn.world == 0, drawn.world)
    check("standing still draws the minimap line once only", drawn.mini == 0, drawn.mini)
    -- YOUR ROUTE's key goes with the route's lines.
    check("the key shows with the route", RouteMap.keyCard and RouteMap.keyCard:IsShown())
    local view = ns.TravelMap.WorldView
    ns.TravelMap.WorldView = function() return { mapID = 99, width = 1000, height = 700, canvas = canvas } end
    RouteMap:Step(0.6)
    check("another zone's map hides the key", not RouteMap.keyCard:IsShown())
    ns.TravelMap.WorldView = view
    RouteMap:Step(0.6)
    check("back on the route's map it shows", RouteMap.keyCard:IsShown())
    GatherRoute:SetDraw(false)
    RouteMap:Step(0.6)
    check("Draw on Maps off hides it", not RouteMap.keyCard:IsShown())
    GatherRoute:SetDraw(true)
    RouteMap.Legs, RouteMap.Clip = legs, clips
    ns.MapMarkers, ns.TravelMap, _G.WorldMapFrame = savedMarkers, savedTravel, savedWorld
end

GatherRoute:Stop()
suite.done()
