-- Blackthornes Farmer -- Logic/KillTime.lua
-- How long this character takes to kill a mob (the owner said build it,
-- 2026-12-03, from a mockup, and may take it back out). Shown on the mob's
-- tooltip ("Kill Time: 14 sec") and in a KILL TIME column on Rankings.
--
-- A fight is timed from the moment you go into combat to the moment its mob
-- dies. Only clean fights count: on your own, outside dungeons and raids,
-- one mob at a time. A fight is left out when:
--   * you are in a group, or inside an instance (where the client hands out
--     secret values), or the client will not say which character is playing;
--   * you switch to another live mob mid-fight, or you are still in combat
--     a moment after your mob died (something else was on you);
--   * the mob was another player's, or you died.
-- Health is never read as a number (Forever makes it secret); only "dead or
-- not" is asked, inside a pcall.
--
-- Light by design: no OnUpdate and nothing between fights. UNIT_HEALTH is
-- heard for the target alone, and only while a fight is on.
--
-- Saved account wide as `killTime[character GUID][mob key] = { n, avg }`
-- (never rename it). `avg` is a running mean that weighs the last
-- `KillTime.KEEP` fights, so it follows the character as gear gets better.
-- The time between kills on the Stats tab (Logic/Stats.lua) is its own
-- thing and is left alone.
--
-- Easy to take out: this file, its TOC line, its tooltip line in
-- UI/KillTooltip.lua, its Rankings column and its Settings row.

local _, ns = ...
local L = ns.L

local KillTime = ns.NewModule("KillTime")

-- Fights a mob needs before its time shows.
KillTime.NEED = 5
-- How many recent fights the mean follows.
KillTime.KEEP = 20
-- Still in combat this long after your mob died: another mob was on you.
KillTime.GRACE = 2
-- A fight longer than this was not a normal kill.
KillTime.LONGEST = 600

local function Now()
    if type(GetTime) == "function" then
        local ok, value = pcall(GetTime)
        if ok and type(value) == "number" then return value end
    end
    return time()
end

--- A client answer that must be plain true, read in a pcall.
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if not ok then return nil end
    local readable, answer = pcall(function() return value == true or value == 1 end)
    if not readable then return nil end
    return answer
end

local function Readable(value)
    return ns.Harvest and ns.Harvest.Readable(value) or nil
end

--------------------------------------------------------------------------------
-- Who and where
--------------------------------------------------------------------------------

--- The character playing, as its GUID, or nil when the client won't say.
function KillTime:Me()
    if ns.Goals and ns.Goals.Owner then return ns.Goals:Owner() end
    return nil
end

--- Solo and outside every instance. Any doubt counts as not.
function KillTime:Solo()
    if type(_G.IsInGroup) == "function" and Ask(_G.IsInGroup) ~= false then return false end
    if Ask(_G.IsInRaid) then return false end
    if type(_G.IsInInstance) == "function" then
        local ok, inside = pcall(_G.IsInInstance)
        if not ok then return false end
        local readable, yes = pcall(function() return inside == true or inside == 1 end)
        if not readable or yes then return false end
    end
    return true
end

--- The target, if it is a live mob you could farm: its GUID and its line's
--- key (the name, or the zone's key once kills of that name are kept apart).
function KillTime:Target()
    if type(UnitGUID) ~= "function" then return nil end
    local ok, value = pcall(UnitGUID, "target")
    local guid = ok and Readable(value) or nil
    if not guid or not ns.Harvest.NpcID(guid) then return nil end
    if Ask(_G.UnitIsPlayer, "target") then return nil end
    if Ask(_G.UnitPlayerControlled, "target") then return nil end
    if Ask(_G.UnitIsDead, "target") ~= false then return nil end
    if type(_G.UnitCanAttack) == "function" and Ask(_G.UnitCanAttack, "player", "target") ~= true then
        return nil
    end

    local gotName, name = pcall(UnitName, "target")
    name = gotName and Readable(name) or nil
    if not name then return nil end
    local key = name
    if ns.Tracker and ns.Tracker.KeyHere then
        local gotKey, here = pcall(ns.Tracker.KeyHere, ns.Tracker, name)
        if gotKey and type(here) == "string" then key = here end
    end
    return guid, key
end

--- Is the target the fight's mob, and dead?
function KillTime:TargetDied(guid)
    if type(UnitGUID) ~= "function" then return false end
    local ok, value = pcall(UnitGUID, "target")
    if not ok or Readable(value) ~= guid then return false end
    return Ask(_G.UnitIsDead, "target") == true
end

--------------------------------------------------------------------------------
-- The fight
--------------------------------------------------------------------------------

-- The fight going on: { start, guid, key, me, deadAt, spoiled }.
KillTime.fight = nil

function KillTime:Spoil(why)
    local fight = self.fight
    if fight and not fight.spoiled then
        fight.spoiled = why or true
        self:Listen(false)
    end
end

--- Take the target as the fight's mob, or spoil the fight when it is a
--- second live mob.
function KillTime:NoteTarget()
    local fight = self.fight
    if not fight or fight.spoiled or fight.deadAt then return end
    local guid, key = self:Target()
    if not guid then return end
    if fight.guid == nil then
        if Ask(_G.UnitIsTapDenied, "target") then return self:Spoil("tapped") end
        fight.guid, fight.key = guid, key
    elseif fight.guid ~= guid then
        self:Spoil("second mob")
    end
end

function KillTime:OnCombatStart()
    local fight = { start = Now() }
    self.fight = fight
    fight.me = self:Me()
    if not fight.me then return self:Spoil("no guid") end
    if not self:Solo() then return self:Spoil("group") end
    self:Listen(true)
    self:NoteTarget()
end

--- The target's health moved: note the moment it died.
function KillTime:OnHealth(unit)
    local fight = self.fight
    if unit ~= "target" or not fight or fight.spoiled or fight.deadAt or not fight.guid then return end
    if self:TargetDied(fight.guid) then
        fight.deadAt = Now()
        self:Listen(false)
    end
end

function KillTime:OnCombatEnd()
    local fight = self.fight
    self.fight = nil
    self:Listen(false)
    if not fight or fight.spoiled or not fight.guid then return nil end

    local now = Now()
    -- No health event heard: the end of combat is the moment, if it died.
    local deadAt = fight.deadAt
    if not deadAt then
        if not self:TargetDied(fight.guid) then return nil end
        deadAt = now
    end
    if now - deadAt > self.GRACE then return nil end
    if Ask(_G.UnitIsDeadOrGhost, "player") then return nil end
    if not self:Solo() then return nil end
    if self:Me() ~= fight.me then return nil end

    local seconds = deadAt - fight.start
    if seconds <= 0 or seconds > self.LONGEST then return nil end
    self:Record(fight.me, fight.key, seconds)
    return seconds
end

--------------------------------------------------------------------------------
-- UNIT_HEALTH, for the target alone and only during a fight
--------------------------------------------------------------------------------

function KillTime:Listen(on)
    local frame = self.frame
    if not frame then
        if not on or type(CreateFrame) ~= "function" then return end
        frame = CreateFrame("Frame")
        frame:SetScript("OnEvent", function(_, _, unit)
            local ok, err = pcall(KillTime.OnHealth, KillTime, Readable(unit))
            if not ok then ns.Debug("kill time:", tostring(err)) end
        end)
        self.frame = frame
    end
    if on == self.listening then return end
    if on then
        -- Without unit filtering it would hear every unit near you: leave it,
        -- and the end of combat times the kill instead.
        if type(frame.RegisterUnitEvent) ~= "function" then return end
        if pcall(frame.RegisterUnitEvent, frame, "UNIT_HEALTH", "target") then self.listening = true end
    else
        if type(frame.UnregisterEvent) == "function" then pcall(frame.UnregisterEvent, frame, "UNIT_HEALTH") end
        self.listening = false
    end
end

--------------------------------------------------------------------------------
-- What is kept
--------------------------------------------------------------------------------

function KillTime:Store(me)
    local db = ns.db
    if type(db) ~= "table" or type(me) ~= "string" then return nil end
    if type(db.killTime) ~= "table" then db.killTime = {} end
    if type(db.killTime[me]) ~= "table" then db.killTime[me] = {} end
    return db.killTime[me]
end

--- A line's record in `all`. A mob killed in a second zone gets a line for
--- each zone (Tracker:IsSplit) and its key changes from its name to the
--- zone's: until a zone's line has fights of its own it reads the name's,
--- so the time does not start over.
local function Kept(all, key)
    local mob = all[key]
    if type(mob) == "table" then return mob, true end
    local name, zone = key, nil
    if ns.Tracker and ns.Tracker.SplitKey then name, zone = ns.Tracker.SplitKey(key) end
    if zone and type(name) == "string" and type(all[name]) == "table" then return all[name], false end
    return nil
end

function KillTime:Record(me, key, seconds)
    if type(key) ~= "string" or type(seconds) ~= "number" then return end
    local store = self:Store(me)
    if not store then return end
    local mob, own = Kept(store, key)
    if not mob then
        mob = { n = 0, avg = 0 }
        store[key] = mob
    elseif not own then
        -- The first fight on a zone's line carries on from the name's.
        mob = { n = tonumber(mob.n) or 0, avg = tonumber(mob.avg) or 0 }
        store[key] = mob
    end
    local n = math.min((tonumber(mob.n) or 0) + 1, self.KEEP)
    local avg = tonumber(mob.avg) or 0
    mob.avg = avg + (seconds - avg) / n
    mob.n = n
end

--- Clean fights this character has with a mob, and its time in seconds
--- once there are `NEED` of them (else nil).
function KillTime:For(key)
    local me = self:Me()
    local db = ns.db
    local all = me and type(db) == "table" and type(db.killTime) == "table" and db.killTime[me]
    local mob = type(all) == "table" and type(key) == "string" and Kept(all, key)
    if type(mob) ~= "table" then return 0, nil end
    local n = tonumber(mob.n) or 0
    if n < self.NEED then return n, nil end
    return n, tonumber(mob.avg)
end

--- The time shown for a mob, or nil before `NEED` fights.
function KillTime:Seconds(key)
    local _, seconds = self:For(key)
    return seconds
end

--- "14 sec", "1 min" or "1 min 12 sec".
function KillTime.Text(seconds)
    local whole = math.max(1, math.floor(seconds + 0.5))
    if whole < 60 then return L.Format("%d sec", whole) end
    local minutes, rest = math.floor(whole / 60), whole % 60
    if rest == 0 then return L.Format("%d min", minutes) end
    return L.Format("%d min %d sec", minutes, rest)
end

--- The tooltip line and whether it is grey, or nil before the first fight.
function KillTime:Line(key)
    local n, seconds = self:For(key)
    if seconds then return L.Format("Kill Time: %s", KillTime.Text(seconds)), false end
    if n > 0 then return L.Format("Kill Time: %d of %d fights", n, self.NEED), true end
    return nil
end

function KillTime:OnEnable()
    ns.RegisterEvent(self, "PLAYER_REGEN_DISABLED", function()
        local ok, err = pcall(KillTime.OnCombatStart, KillTime)
        if not ok then ns.Debug("kill time:", tostring(err)) end
    end)
    ns.RegisterEvent(self, "PLAYER_REGEN_ENABLED", function()
        local ok, err = pcall(KillTime.OnCombatEnd, KillTime)
        if not ok then ns.Debug("kill time:", tostring(err)) end
    end)
    ns.RegisterEvent(self, "PLAYER_TARGET_CHANGED", function()
        if not KillTime.fight then return end
        local ok, err = pcall(KillTime.NoteTarget, KillTime)
        if not ok then ns.Debug("kill time:", tostring(err)) end
    end)
end
