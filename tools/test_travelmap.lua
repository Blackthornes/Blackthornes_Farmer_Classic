-- The gold trip line on the world map (UI/TravelMap.lua, the same file in
-- all five addons).
--
-- What matters: a trip point turns into both numbers of its spot, so a leg
-- has a start and an end and its line can be drawn. Written as
-- `point and Spot(...)` it kept only x, and no line ever showed.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("travelmap")

local ns = env.Load({ ui = true })
local TravelMap = ns.TravelMap

local oldVector, oldMap = _G.CreateVector2D, _G.C_Map
_G.CreateVector2D = function(x, y)
    return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
end
_G.C_Map = setmetatable({
    GetMapPosFromWorldPos = function(continent, vector, mapID)
        return continent, CreateVector2D(vector.x / 1000, vector.y / 1000)
    end,
}, { __index = oldMap })

local x, y = TravelMap.PointSpot(1414, { continent = 1, north = 400, west = 600 })
suite.check("a point gives its x", x == 0.4)
suite.check("a point gives its y too", y == 0.6)
suite.check("no point gives nothing", TravelMap.PointSpot(1414, nil) == nil)
local fx, fy = TravelMap.PointSpot(1414, { continent = 1, north = 5000, west = 600 })
suite.check("a point well off the map gives nothing", fx == nil and fy == nil)

_G.CreateVector2D, _G.C_Map = oldVector, oldMap
suite.done()
