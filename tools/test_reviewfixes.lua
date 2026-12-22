-- Fixes from the review of 2026-12-21.
--
-- What matters: Clear in the middle of a timed run keeps the run's gold; a
-- saved farm counts what was looted, though it is mailed, sold or banked
-- before the run ends; a /reload carries the run on, so it still gets
-- done; a run weeks or months old says so; a mob split by zone never shows
-- its raw key; zones show in the player's language; the Grind tab prices an
-- item Kills & Loot can price; and Best Day has no computer date in it.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("reviewfixes")

local clock = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
local copper = 0
local bags = {}
local DAY = 86400

local function Fire(ns, event, ...)
    ns.eventFrame:GetScript("OnEvent")(ns.eventFrame, event, ...)
end

local function Login(saved, opts)
    opts = opts or {}
    opts.ui = true
    local ns = env.Load(opts)
    _G.time = function(parts) if parts then return os.time(parts) end return clock end
    _G.GetTime = function() return clock end
    _G.date = function(format, at) return os.date(format, at or clock) end
    _G.C_Item = { GetItemCount = function(item) return bags[item] or 0 end }
    _G.BlackthornesFarmerDB = saved or {}
    ns.LoadSavedVariables()
    ns.db.oneWindow = false
    for _, module in ipairs(ns.moduleOrder) do
        if module.OnEnable then pcall(module.OnEnable, module) end
    end
    if not opts.realWorth then ns.Value.Session = function() return copper end end
    ns.Goals.quietUntil = 0
    return ns
end

local ns = Login()
local F, T = ns.SavedFarms, ns.SessionTimer
local SILK = ns.Value:ItemID("Silk Cloth")
local function Price(game)
    game.Value.UnitPrice = function(_, id) if id == SILK then return 300 end return nil end
end
Price(ns)

--------------------------------------------------------------------------------
-- 1. Clear in the middle of a timed run
--------------------------------------------------------------------------------

T:SetOn(true)
T:Start()
local kills = 0
ns.Tracker.SessionKills = function() return kills end
clock, copper, kills = clock + 3600, 100000, 40
suite.check("10 gold an hour before Clear", T:PerHour() == 100000)
ns.Session:Clear()
copper, kills = 0, 0
suite.check("Clear keeps the run's gold an hour", T:PerHour() == 100000, T:PerHour())
clock, copper, kills = clock + 3600, 20000, 5
local gained, killed = T:Gained()
suite.check("and counts on from there", gained == 120000 and killed == 45, gained)
ns.Session:Clear()
copper, kills = 0, 0
suite.check("a second Clear too", (T:Gained()) == 120000, (T:Gained()))
local kept = T:Snapshot()
T:Reset()
suite.check("Restore puts it back", T:Restore(kept) and (T:Gained()) == 120000, (T:Gained()))
T:Reset()
T:Start()
suite.check("a new run starts from nothing", (T:Gained()) == 0)
T:Reset()
suite.check("an old save with nothing set aside restores", T:Restore({ state = "timing", timed = 60,
    paused = 0, startCopper = 0, startKills = 0 }) and (T:Gained()) == 0)
T:Reset()

--------------------------------------------------------------------------------
-- 2. Got counts what was looted, not what is left in the bags
--------------------------------------------------------------------------------

local farm = F:Save({ item = "Silk Cloth", amount = 40, how = "goal", daily = true })
T:SetOn(false)

local function Bags(count)
    bags[SILK] = count
    Fire(ns, "BAG_UPDATE_DELAYED")
end

Bags(10)
F:Start(farm.id)
clock = clock + 900
Bags(48)
Fire(ns, "MAIL_SHOW")
Bags(0)
Fire(ns, "MAIL_CLOSED")
clock = clock + 60
Bags(4)
F:End("stop")
suite.check("mailed off before the end, still got", F:Runs()[1].got == 42, F:Runs()[1].got)
suite.check("and done for today", F:DoneToday(farm) == true)

-- Taken out of the mail or the bank is not looted.
bags[SILK] = 0
F:Start(farm.id)
clock = clock + 100
Bags(5)
Fire(ns, "MAIL_SHOW")
Bags(25)
Fire(ns, "MAIL_CLOSED")
Bags(25)
clock = clock + 60
Bags(28)
-- With the crafting window open, a loot is still a loot.
Fire(ns, "TRADE_SKILL_SHOW")
Bags(30)
Fire(ns, "TRADE_SKILL_CLOSE")
clock = clock + 60
F:End("stop")
suite.check("the mailbox gives nothing toward it", F:Runs()[1].got == 10, F:Runs()[1].got)

-- The bags fill in after a loading screen: not loot.
bags[SILK] = 20
F:Start(farm.id)
clock = clock + 100
Fire(ns, "PLAYER_ENTERING_WORLD", false, false)
Bags(0)
Bags(20)
clock = clock + 100
Bags(21)
F:End("stop")
suite.check("a loading screen gives nothing toward it", F:Runs()[1].got == 1, F:Runs()[1].got)

-- Nor does a count read before the bags are full, with the mail open or not.
F:Start(farm.id)
clock = clock + 100
Fire(ns, "PLAYER_ENTERING_WORLD", false, false)
Fire(ns, "MAIL_SHOW")
Bags(0)
Fire(ns, "MAIL_CLOSED")
clock = clock + 100
Bags(21)
-- Count the Bank ticked mid-run adds no loot.
_G.C_Item.GetItemCount = function(item, bank) return (bags[item] or 0) + (bank and 10 or 0) end
ns.Goals:SetCountsBank(true)
Bags(21)
Bags(23)
ns.Goals:SetCountsBank(false)
Bags(23)
-- Looted right after the crafting window shuts.
Fire(ns, "TRADE_SKILL_SHOW")
Fire(ns, "TRADE_SKILL_CLOSE")
clock = clock + 1
Bags(26)
clock = clock + 100
F:End("stop")
_G.C_Item.GetItemCount = function(item) return bags[item] or 0 end
suite.check("nor the bags filling in, nor the bank counted", F:Runs()[1].got == 5, F:Runs()[1].got)

--------------------------------------------------------------------------------
-- 3. A /reload carries the run on
--------------------------------------------------------------------------------

local function Relog(saved, initial, opts)
    local game = Login(saved, opts)
    Price(game)
    Fire(game, "PLAYER_ENTERING_WORLD", initial, not initial)
    clock = clock + 10
    return game
end

for _, keep in ipairs({ false, true }) do
    local word = keep and " (panel kept)" or ""
    bags, copper = { [SILK] = 0 }, 0
    local a = Login()
    Price(a)
    a.db.sessionTimer, a.db.keepPanel = true, keep or nil
    a.Tracker.sessionCopper = 1
    local daily = a.SavedFarms:Save({ item = "Silk Cloth", amount = 40, how = "spot",
        zone = "Duskwood", mob = "Defias Night Blade", daily = true })
    a.SavedFarms:Start(daily.id)
    clock, bags[SILK], copper = clock + 900, 30, 9000
    Fire(a, "BAG_UPDATE_DELAYED")
    Fire(a, "PLAYER_LOGOUT")
    suite.check("the run is kept at logout" .. word, #a.SavedFarms:Runs() == 1 and a.SavedFarms:Runs()[1].got == 30)

    if not keep then copper = 0 end
    local b = Relog(a.db, false)
    local G = b.SavedFarms
    suite.check("a /reload carries it on" .. word, G.run ~= nil and G.run.id == daily.id)
    suite.check("and it is one run, not two" .. word, #G:Runs() == 0, #G:Runs())
    suite.check("the timer goes on" .. word, b.SessionTimer.state == "timing"
        and b.SessionTimer:Seconds() >= 900, b.SessionTimer:Seconds())
    suite.check("with its gold" .. word, (b.SessionTimer:Gained()) == 9000, (b.SessionTimer:Gained()))
    suite.check("the arrow keeps to the farm's mob" .. word, b.Arrow.pinned
        and b.Arrow.pinned.name == "Defias Night Blade" and b.Arrow.pinnedZone == "Duskwood")
    clock, bags[SILK], copper = clock + 300, 41, copper + 3000
    Fire(b, "BAG_UPDATE_DELAYED")
    suite.check("the goal ends it" .. word, G.run == nil and #G:Runs() == 1)
    suite.check("with the whole run in it" .. word, G:Runs()[1].got == 41 and G:Runs()[1].copper == 12300
        and G:Runs()[1].seconds >= 1200 and G:Runs()[1].seconds < 1220,
        G:Runs()[1].got .. " " .. G:Runs()[1].copper .. " " .. G:Runs()[1].seconds)
    suite.check("done today" .. word, G:DoneToday(G:Find(daily.id)) == true)
end

-- Logging out for real ends it, as it always did.
bags, copper = { [SILK] = 0 }, 0
local out = Login()
Price(out)
local id = out.SavedFarms:Save({ item = "Silk Cloth", amount = 40, how = "goal" }).id
for index = 1, 10 do
    out.SavedFarms:Start(id)
    clock, bags[SILK] = clock + 100, bags[SILK] + index
    out.SavedFarms:End("stop")
end
local oldest = out.SavedFarms:Runs()[10].at
out.SavedFarms:Start(id)
clock, bags[SILK] = clock + 100, bags[SILK] + 30
Fire(out, "PLAYER_LOGOUT")
local fresh = Relog(out.db, true)
suite.check("a new login starts no run", fresh.SavedFarms.run == nil)
suite.check("and keeps the one that ended", fresh.SavedFarms:Runs()[1].got == 30)
suite.check("nothing is left waiting", fresh.db.farmRunning == nil)
Fire(fresh, "PLAYER_ENTERING_WORLD", false, false)
suite.check("a later loading screen starts none", fresh.SavedFarms.run == nil)

-- Ten runs kept, and a /reload in the eleventh loses none of them.
local ten = fresh.SavedFarms
suite.check("ten runs", #ten:Runs() == 10 and ten:Runs()[10].at ~= oldest)
oldest = ten:Runs()[10].at
ten:Start(id)
clock, bags[SILK] = clock + 100, bags[SILK] + 5
Fire(fresh, "PLAYER_LOGOUT")
local again = Relog(fresh.db, false)
suite.check("the tenth run comes back while the run goes on", again.SavedFarms.run ~= nil
    and #again.SavedFarms:Runs() == 10 and again.SavedFarms:Runs()[10].at == oldest)
-- A second /reload before the bags are full, then a quick stop.
again.Goals.quietUntil = clock + 5
local full = bags[SILK]
bags[SILK] = 0
Fire(again, "PLAYER_LOGOUT")
bags[SILK] = full
local twice = Relog(again.db, false)
suite.check("a second /reload too", twice.SavedFarms.run ~= nil and #twice.SavedFarms:Runs() == 10
    and twice.SavedFarms:Runs()[10].at == oldest)
twice.SavedFarms:End("stop")
suite.check("one run for all of it", twice.SavedFarms:Runs()[1].got == 5
    and twice.SavedFarms:Runs()[2].got == 30, twice.SavedFarms:Runs()[1].got)

-- Another character's /reload leaves it alone.
twice.SavedFarms:Start(id)
clock = clock + 100
Fire(twice, "PLAYER_LOGOUT")
local name = _G.UnitName
_G.UnitName = nil
local other = env.Load({ ui = true })
_G.UnitName = function(unit) if unit == "player" then return "Another" end end
_G.UnitGUID = function(unit) return unit == "player" and "Player-1-Another" or nil end
_G.BlackthornesFarmerDB = twice.db
other.LoadSavedVariables()
for _, module in ipairs(other.moduleOrder) do
    if module.OnEnable then pcall(module.OnEnable, module) end
end
Fire(other, "PLAYER_ENTERING_WORLD", false, true)
suite.check("another character gets no run", other.SavedFarms.run == nil and #other.SavedFarms:Runs() == 0)
_G.UnitName = name

--------------------------------------------------------------------------------
-- 4. How long ago
--------------------------------------------------------------------------------

ns = Login(nil, { realWorth = true })
F = ns.SavedFarms
for _, case in ipairs({ { 0, "Today" }, { 1, "Yesterday" }, { 6, "6 days ago" }, { 7, "Last week" },
    { 13, "Last week" }, { 14, "2 weeks ago" }, { 20, "2 weeks ago" }, { 45, "6 weeks ago" },
    { 60, "8 weeks ago" }, { 61, "2 months ago" }, { 200, "6 months ago" }, { 364, "11 months ago" },
    { 366, "Over a year ago" }, { 900, "Over a year ago" } }) do
    suite.check(case[1] .. " days back", F.When(clock - case[1] * DAY, clock) == case[2],
        F.When(clock - case[1] * DAY, clock))
end

--------------------------------------------------------------------------------
-- 5. A mob split by zone in the fanfares
--------------------------------------------------------------------------------

local Tracker = ns.Tracker
_G.PlaySound = function() return true end
local seen = 0
local function Loot(zone)
    seen = seen + 1
    env.world.zone, env.world.subZone = zone, "X"
    env.world.target = { name = "Gray Wolf", level = 20, dead = true, guid = "Z-" .. seen }
    env.world.loot = { { name = "Large Fang", id = 5637 } }
    Tracker:OnLoot()
end
local banners = {}
local fanfare = Tracker.Fanfare
Tracker.Fanfare = function(self, line, banner, ...)
    banners[#banners + 1] = { line = ns.Util.StripColor(line), banner = banner }
    return fanfare(self, line, banner, ...)
end
for _ = 1, 5 do Loot("Elwynn Forest") end
for _ = 1, 20 do Loot("Westfall") end
local key = Tracker.currentKey
suite.check("the wolves are split by zone", key:find("\t", 1, true) ~= nil and #banners > 0)
Tracker:Champion(key)
Tracker:Bane(key)
for _, word in pairs(Tracker.PREVIEWS) do Tracker:Milestone(key, word, true) end
suite.check("every show was looked at", #banners == 8, #banners)
for _, entry in ipairs(banners) do
    suite.check("no raw key in chat", not entry.line:find("\t", 1, true), entry.line)
    suite.check("nor on the banner", not (entry.banner.subject or ""):find("\t", 1, true), entry.banner.subject)
    suite.check("nor on the takeover", not (entry.banner.mob or ""):find("[\t(]"), entry.banner.mob)
    suite.check("the panel's row still lights", entry.banner.key == "mob:" .. key, entry.banner.key)
end
suite.check("the zone is named", banners[1].banner.subject:find("Gray Wolf (Westfall)", 1, true) ~= nil,
    banners[1].banner.subject)

--------------------------------------------------------------------------------
-- 6. The Grind tab prices what Kills & Loot prices
--------------------------------------------------------------------------------

ns.Value.UnitPrice = function(_, item) if item == 999001 then return 5000 end return nil end
Tracker:Looks()["Test New Herb"] = { id = 999001, icon = 1, color = "ffffffff" }
local worth, priced = ns.GrindGather.Worth({ ["Test New Herb"] = 2 })
suite.check("an item the shipped data does not list has a price", priced and worth == 10000, worth)

--------------------------------------------------------------------------------
-- 7. Best Day
--------------------------------------------------------------------------------

ns.UI:Build()
ns.UI:Show()
ns.UI:ShowTab("stats")
local days = ns.Stats.Days
ns.Stats.Days = function(self, count, now)
    local list = days(self, count, now)
    list[#list - 37].copper = 38600
    return list
end
local card
for _, frame in ipairs(env.Descendants(ns.UI.frame)) do
    if rawget(frame, "bestDay") then card = frame end
end
suite.check("the days card is there", card ~= nil)
ns.StatsUI:DrawDays(card)
local best = ns.Util.StripColor(card.bestDay:GetText())
suite.check("Best Day says how long ago", best:find("5 weeks ago", 1, true) ~= nil
    and not best:find("%d%d%d%d%-"), best)

--------------------------------------------------------------------------------
-- 8. Zones in the player's language
--------------------------------------------------------------------------------

local de = Login(nil, { locale = "deDE" })
local UI = de.SavedFarmsUI
local shown = de.Spots.Show("Duskwood")
suite.check("Duskwood has a German name", shown ~= "Duskwood", shown)
local dusk = de.SavedFarms:Save({ item = "Silk Cloth", amount = 40, how = "spot", zone = "Duskwood" })
de.UI:Build()
de.UI:Show()
de.UI:ShowTab("farms")
UI:Render()
local where = UI.saved.list.rows[1].cells.where:GetText()
suite.check("the Where column shows it", where == shown, where)
local top = UI.LastLines({ farm = dusk, run = { at = clock, seconds = 60, copper = 10, got = 1 } })
suite.check("Last Farm shows it", top:find(shown, 1, true) ~= nil, top)
suite.check("the save keeps the data's name", dusk.zone == "Duskwood")
local a, b = { farm = { zone = "Duskwood" } }, { farm = { zone = "Elwynn Forest" } }
local first = UI.Sort("saved", { a, b }, "where", true)[1].farm.zone
suite.check("Where sorts by the name shown",
    (first == "Duskwood") == (shown:lower() < de.Spots.Show("Elwynn Forest"):lower()), first)
suite.check("weeks in German", de.SavedFarms.When(clock - 45 * DAY, clock) == "vor 6 Wochen",
    de.SavedFarms.When(clock - 45 * DAY, clock))

suite.done()
