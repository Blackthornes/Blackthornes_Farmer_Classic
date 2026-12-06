-- Blackthornes Farmer -- Logic/TomTom.lua
-- The goal arrow's place, handed to TomTom (a player asked, 2026-10-09).
--
-- When TomTom is installed and "Use TomTom" is ticked (on unless unticked),
-- the place the goal arrow would point at goes to TomTom as a waypoint, and
-- Farmer's own dial stays hidden, so only TomTom's arrow is on screen. The
-- waypoint follows the dial's choice: a new nearest place, the next place or
-- the next goal swaps it, and the goal finished, the arrow turned off, a
-- dungeon, or another Blackthornes arrow aimed later take it away. Places
-- the dial cannot point at (the other continent, the zone you are in) have
-- no waypoint; the dial shows them as before.
--
-- Without TomTom, nothing changes. TomTom is only read through its global,
-- inside a pcall, so a missing or different version breaks nothing: a
-- waypoint TomTom will not take falls back to Farmer's own dial. Waypoints
-- are never saved in TomTom's list; Farmer adds them again after a reload.
-- Equipment's quest arrow and Pets' beast arrow have the same file.

local _, ns = ...

local TomTomLink = ns.NewModule("TomTom")

local Util = ns.Util

local FROM = "Blackthornes Farmer"

--- TomTom's global, when it is loaded and has the calls used here.
function TomTomLink.Addon()
    local tomtom = rawget(_G, "TomTom")
    if type(tomtom) ~= "table" then return nil end
    local ok, usable = pcall(function()
        return type(tomtom.AddWaypoint) == "function" and type(tomtom.RemoveWaypoint) == "function"
    end)
    return ok and usable and tomtom or nil
end

function TomTomLink.Installed()
    return TomTomLink.Addon() ~= nil
end

--- The switch: on unless the player unticked it.
function TomTomLink.IsOn()
    return ns.db ~= nil and ns.db.useTomTom ~= false
end

function TomTomLink:SetOn(on)
    ns.db.useTomTom = on and true or false
    if ns.SharedChoices then ns.SharedChoices:Changed("useTomTom", ns.db.useTomTom) end
    if not on then self:Clear() end
    if ns.Arrow then ns.Arrow:Changed() end
end

--- True when TomTom shows the goal arrow's place for this state.
function TomTomLink.Fits(state)
    if not (TomTomLink.IsOn() and TomTomLink.Installed()) then return false end
    if type(state) ~= "table" or not (state.mode == "point" or state.mode == "arrived") then
        return false
    end
    local target = TomTomLink.Point(state)
    return type(target) == "table" and type(target.map) == "number"
        and type(target.x) == "number" and type(target.y) == "number"
end

--- The place TomTom is given: the next stop on a trip (Logic/Travel.lua),
--- else the place itself.
function TomTomLink.Point(state)
    if type(state.trip) == "table" then return state.trip.point end
    return state.target
end

--- What the waypoint is called: "Copper Ore: Copper Vein, Westfall".
function TomTomLink.Title(state)
    if type(state.trip) == "table" and state.trip.line then return state.trip.line end
    local place = ns.Arrow.Place(state.target)
    local item = state.goal and state.goal.item
    return item and (item .. ": " .. place) or place
end

--- Is our waypoint still on TomTom? True when TomTom cannot say.
function TomTomLink.StillThere(uid)
    local tomtom = TomTomLink.Addon()
    if not (tomtom and type(tomtom.IsValidWaypoint) == "function") then return true end
    local ok, valid = pcall(tomtom.IsValidWaypoint, tomtom, uid)
    if not ok then return true end
    return valid and true or false
end

--- True while a Gather Route runs. TomTom then puts no pin on the
--- minimap: its pin sat right on the herb's blip and hid it, and the route
--- draws its own hollow ring there (the owner said build it, 2026-11-16).
--- TomTom's arrow and world map pin stay.
function TomTomLink.OnRoute()
    local route = ns.GatherRoute
    if not (route and type(route.Running) == "function") then return false end
    local ok, running = pcall(route.Running)
    return ok and running == true
end

--- How near a waypoint gone from TomTom counts as reached (TomTom's own
--- arrival clearing is closer than this); farther, the player removed it.
TomTomLink.ARRIVED = 40

--- True here: this arrow walks a list of places, so one TomTom cleared
--- on arrival moves the arrow on to the next, and only a removal farther
--- than ARRIVED forgets it.
TomTomLink.LIST = true

--- Give TomTom the place for `state`. True when TomTom shows it, so the
--- dial can stay hidden; false (and no waypoint of ours left) otherwise.
--- A second true means the player put our waypoint away in TomTom
--- (removed it, or cleared it from TomTom's arrow), or TomTom cleared it
--- at the place: forget the arrow.
function TomTomLink:Take(state)
    if not TomTomLink.Fits(state) then
        self:Clear()
        return false
    end

    local target = TomTomLink.Point(state)
    local onRoute = TomTomLink.OnRoute()
    local key = (state.goal and state.goal.item or "?") .. "|" .. ns.Arrow.Key(state.target)
    if state.trip then key = key .. "|" .. (state.trip.index or 0) .. "|" .. (state.trip.line or "") end
    if onRoute then key = key .. "|route" end
    if self.uid and self.key == key then
        if TomTomLink.StillThere(self.uid) then
            -- Still on TomTom's list, but the player cleared it from
            -- TomTom's arrow ("Clear waypoint from crazy arrow"): put away
            -- like the red X, or it came back on the arrow at the next
            -- reload or dungeon.
            if self.offArrow then return false, true end
            return true
        end
        -- Gone from TomTom. Close to it, TomTom cleared it on arrival: the
        -- dial shows the last steps, with its arrival check, until the
        -- place changes. Farther off, the player removed it: the arrow is
        -- forgotten, not brought back as the dial (every arrow can be put
        -- away, the owner 2026-11-29).
        self.uid, self.key, self.refused = nil, nil, key
        if type(state.trip) ~= "table" and not TomTomLink.LIST then return false, true end
        local yards = tonumber(state.yards)
        return false, not (yards and yards <= TomTomLink.ARRIVED)
    end
    -- TomTom turned this one down already: the dial shows it.
    if self.refused == key then return false end

    self:Clear()
    local tomtom = TomTomLink.Addon()
    local title = TomTomLink.Title(state)
    self:Listen(tomtom)
    self.adding, self.addedTarget = true, nil
    local ok, uid = pcall(tomtom.AddWaypoint, tomtom, target.map, target.x, target.y, {
        title = title, desc = title, from = FROM,
        persistent = false, minimap = not onRoute, world = true, crazy = true, silent = true,
    })
    self.adding = nil
    if not ok or uid == nil then
        ns.Debug("TomTom would not take the waypoint:", tostring(uid))
        self.refused = key
        return false
    end

    self.uid, self.key, self.refused = uid, key, nil
    -- TomTom aims its arrow while it adds: was it ours it aimed at?
    self.onArrow = self.addedTarget ~= nil and self.addedTarget == uid
    self.offArrow = nil
    return true
end

--- Hear where TomTom's arrow points, when this TomTom tells (its public
--- ArrowTargetChanged callback). Without it nothing changes.
function TomTomLink:Listen(tomtom)
    if self.listening or type(tomtom) ~= "table" then return end
    local ok = pcall(function()
        if type(tomtom.RegisterCallback) ~= "function" then error("no callbacks") end
        tomtom.RegisterCallback(TomTomLink, "ArrowTargetChanged", function(_, uid)
            TomTomLink:ArrowMoved(uid)
        end)
    end)
    self.listening = ok and true or false
end

--- TomTom's arrow now points at `uid`, or at nothing. Emptied while it
--- pointed at ours means the player cleared it (another waypoint taking
--- the arrow is not); Take decides once it knows whether ours is still
--- on TomTom's list, since TomTom also empties the arrow as it removes one.
function TomTomLink:ArrowMoved(uid)
    if self.adding then
        self.addedTarget = uid
        return
    end
    if self.uid == nil then return end
    if uid ~= nil and uid == self.uid then
        self.onArrow, self.offArrow = true, nil
    elseif uid == nil then
        if self.onArrow then self.offArrow = true end
        self.onArrow = false
    else
        self.onArrow = false
    end
end

--- Take our waypoint off TomTom, if there is one.
function TomTomLink:Clear()
    local uid = self.uid
    -- A place TomTom turned down is offered again after a clearing: the
    -- arrow turned off and on, or Use TomTom re-ticked, means try again,
    -- not keep the dial until the place changes.
    self.uid, self.key, self.refused = nil, nil, nil
    self.onArrow, self.offArrow = nil, nil
    if uid == nil then return end
    local tomtom = TomTomLink.Addon()
    if tomtom then pcall(tomtom.RemoveWaypoint, tomtom, uid) end
end

--- One line for /farm arrow check.
function TomTomLink.CheckLine()
    if not TomTomLink.Installed() then
        return "  TomTom: not installed, so the dial shows the way"
    end
    if not TomTomLink.IsOn() then
        return "  TomTom: installed, not used (/farm arrow tomtom on)"
    end
    return "  TomTom: " .. Util.Colored("good", "yes") .. ", its arrow shows the way and the dial hides"
end
