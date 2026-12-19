-- Blackthornes Farmer -- Logic/KillTime.lua
-- How long this character takes to kill a mob (the owner said build it,
-- 2026-12-03, from a mockup, and may take it back out). Shown on the mob's
-- tooltip ("Kill Time: 14 sec") and in a KILL TIME column on Rankings.
--
-- Each mob is timed on its own, from the moment it joins the fight to the
-- moment it dies, so pulls straight after a kill count too. A fight with a
-- friend in your party counts; your pet never matters. A mob is left out
-- when:
--   * you are in a raid or inside an instance (where the client hands out
--     secret values), or the client will not say which character is playing;
--   * it was already fighting you before you picked it, or you switched to
--     another live mob before it died;
--   * the mob was another player's, or you died.
-- Health is never read as a number (Forever makes it secret); only "dead or
-- not" and "in combat or not" are asked, inside a pcall.
--
-- Light by design: nothing runs between fights. In combat a ticker looks at
-- the target a few times a second, and UNIT_HEALTH is heard for the target
-- alone where the client sends it.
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
-- A mob picked this soon after combat starts is the one that started it.
KillTime.GRACE = 1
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

--- Is the target in combat: true, false, or nil when the client won't say.
local function TargetInCombat()
    local fn = _G.UnitAffectingCombat
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, "target")
    if not ok then return nil end
    local readable, answer = pcall(function()
        if value == nil then return nil end
        return value == true or value == 1
    end)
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

--- Outside raids and every instance. A party is fine: most players level
--- with a friend, and a pet never counts as one. Any doubt counts as not.
function KillTime:Allowed()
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
    -- A mob's other name is timed under the one its kills are kept under.
    name = ns.Harvest:KeptName(ns.Harvest.NpcID(guid), name)
    local key = name
    if ns.Tracker and ns.Tracker.KeyHere then
        local gotKey, here = pcall(ns.Tracker.KeyHere, ns.Tracker, name, guid)
        if gotKey and type(here) == "string" then key = here end
    end
    return guid, key
end

--- The target's GUID, if the client will say.
local function TargetGUID()
    if type(UnitGUID) ~= "function" then return nil end
    local ok, value = pcall(UnitGUID, "target")
    return ok and Readable(value) or nil
end

--- Is the target the mob with this GUID, and dead?
function KillTime:TargetDied(guid)
    if TargetGUID() ~= guid then return false end
    return Ask(_G.UnitIsDead, "target") == true
end

--------------------------------------------------------------------------------
-- The fight
--------------------------------------------------------------------------------

-- Each mob is timed on its own, so a pull straight after a kill counts too
-- (found 2026-12-05: timing whole stretches of combat left out every chain
-- of pulls, and the solo rule left out every fight with a friend).
--
-- The combat going on: { start, me, spoiled, clock, watch, skip }.
--   clock = { guid, key, start }: the mob being timed.
--   watch = { guid, key }: a mob targeted before it was in the fight; its
--     clock starts when it joins.
--   skip[guid]: mobs that can't be timed this combat (already fighting
--     before we could see, tapped by another player, or left mid-fight).
KillTime.fight = nil

function KillTime:Spoil(why)
    local fight = self.fight
    if fight and not fight.spoiled then
        fight.spoiled = why or true
        self:Listen(false)
    end
end

--- Take a live target: time it, watch it, or skip it.
function KillTime:Take(guid, key)
    local fight = self.fight
    if fight.skip[guid] then return end
    if fight.clock and fight.clock.guid == guid then return end
    if fight.watch and fight.watch.guid == guid then return end

    local switched = false
    if fight.clock then
        -- Left a live mob mid-fight: its time would be wrong.
        fight.skip[fight.clock.guid] = true
        fight.clock = nil
        switched = true
    end
    fight.watch = nil
    if Ask(_G.UnitIsTapDenied, "target") then fight.skip[guid] = true return end

    local inCombat = TargetInCombat()
    local now = Now()
    if inCombat == false then
        fight.watch = { guid = guid, key = key }
    elseif not switched and now - fight.start <= self.GRACE then
        -- The mob that started this combat.
        fight.clock = { guid = guid, key = key, start = fight.start }
    elseif inCombat == nil and not switched then
        -- The client won't say if it was already fighting: start now.
        fight.clock = { guid = guid, key = key, start = now }
    else
        -- It was on you before we could start its clock.
        fight.skip[guid] = true
    end
end

--- Look at the target: a timed mob died, a watched mob joined the fight,
--- or a new mob was picked.
function KillTime:Check()
    local fight = self.fight
    if not fight or fight.spoiled then return end
    if Ask(_G.UnitIsDeadOrGhost, "player") then return self:Spoil("died") end

    local clock = fight.clock
    if clock and self:TargetDied(clock.guid) then
        fight.clock = nil
        fight.skip[clock.guid] = true
        local seconds = Now() - clock.start
        if seconds > 0 and seconds <= self.LONGEST and self:Me() == fight.me then
            self:Record(fight.me, clock.key, seconds)
            return seconds
        end
        return nil
    end

    local guid, key = self:Target()
    if not guid then return nil end
    local watch = fight.watch
    if watch and watch.guid == guid then
        if TargetInCombat() == true then
            fight.clock = { guid = guid, key = watch.key, start = Now() }
            fight.watch = nil
        end
        return nil
    end
    self:Take(guid, key)
    return nil
end

function KillTime:OnCombatStart()
    local fight = { start = Now(), skip = {} }
    self.fight = fight
    fight.me = self:Me()
    if not fight.me then return self:Spoil("no guid") end
    if not self:Allowed() then return self:Spoil("raid or instance") end
    self:Listen(true)
    self:Check()
end

--- Kept for the health event and older callers: look at the target.
function KillTime:OnHealth(unit)
    if unit ~= "target" then return end
    return self:Check()
end

function KillTime:OnCombatEnd()
    local fight = self.fight
    if not fight then return nil end
    -- The last mob often dies as combat ends: look once more.
    local seconds = nil
    if not fight.spoiled and self:Allowed() then seconds = self:Check() end
    self.fight = nil
    self:Listen(false)
    return seconds
end

--------------------------------------------------------------------------------
-- Watching the target, only during a fight
--------------------------------------------------------------------------------

-- How often the target is looked at in combat. A few cheap reads of one
-- unit; nothing is drawn. UNIT_HEALTH, where the client sends it for the
-- target, makes a kill's moment exact.
KillTime.TICK = 0.2

function KillTime:Listen(on)
    if on then
        if not self.ticker and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
            local ok, ticker = pcall(C_Timer.NewTicker, self.TICK, function()
                local fine, err = pcall(KillTime.Check, KillTime)
                if not fine then ns.Debug("kill time:", tostring(err)) end
            end)
            if ok then self.ticker = ticker end
        end
    elseif self.ticker then
        if type(self.ticker.Cancel) == "function" then pcall(self.ticker.Cancel, self.ticker) end
        self.ticker = nil
    end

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
        -- Without unit filtering it would hear every unit near you: leave it
        -- to the ticker.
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
        local ok, err = pcall(KillTime.Check, KillTime)
        if not ok then ns.Debug("kill time:", tostring(err)) end
    end)
end
