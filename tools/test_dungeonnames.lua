-- Dungeon mobs' names on a client that is not English (2026-12-28).
--
-- What matters: a dungeon hides its mobs' names, so the shipped English
-- name stands in. Once the client names that mob ID in its own language
-- (asked outside, by ID), the kills and drops kept under the English name
-- move to it at the next login with nothing lost. Left alone: a name two
-- IDs share, a mob kept in the open world by an English client, and
-- everything on an English client.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("dungeonnames")

local HUNTER, TWIN, OTHERTWIN, OUTSIDE, BOSS = 7246, 7001, 7002, 7003, 7004
local FURY, FURYTWIN = 7005, 7006
local GERMAN = { [HUNTER] = "Schattenjäger der Sandwüter", [TWIN] = "Zwilling",
    [OTHERTWIN] = "Zwilling", [OUTSIDE] = "Defias-Schurke", [BOSS] = "Antu'sul",
    [FURY] = "Wüter", [FURYTWIN] = "Wüter" }

local ns, Harvest, fire, asked, inside, answers
local serial = 0

local function Client(locale)
    ns = env.Load({ ui = true, locale = locale })
    Harvest = ns.Harvest
    ns.NPC_NAMES[TWIN], ns.NPC_NAMES[OTHERTWIN] = "Test Twin", "Test Twin"
    ns.NPC_NAMES[OUTSIDE], ns.NPC_NAMES[BOSS] = "Defias Rogue", "Antu'sul"
    ns.NPC_NAMES[FURY], ns.NPC_NAMES[FURYTWIN] = "Test Fury", "Test Rager"
    Harvest:OnEnable()
    ns.Tracker:OnEnable()
    fire = ns.eventFrame:GetScript("OnEvent")
    asked, inside, answers = {}, true, true
    _G.IsInInstance = function() return inside, inside and "party" or "none" end
    _G.GetRealZoneText = function() return "Zul'Farrak" end
    _G.GetSubZoneText = function() return "" end
    _G.UnitName = function() return env.Secret("string") end
    _G.UnitGUID = function() return env.Secret("string") end
    _G.UnitIsDead = function() return true end
    -- Names a mob by ID, but only outside.
    _G.C_TooltipInfo = { GetHyperlink = function(link)
        local id = tonumber(link:match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-"))
        if inside or not id then return nil end
        asked[id] = (asked[id] or 0) + 1
        local name = answers and GERMAN[id] or _G.RETRIEVING_DATA
        return { lines = { { leftText = name } } }
    end }
end
_G.RETRIEVING_DATA = "Daten werden abgerufen"

local function Loot(npcID)
    serial = serial + 1
    local guid = ("Creature-0-4621-209-76516-%d-0000AA%04d"):format(npcID, serial)
    env.world.loot = { { name = "Linen Cloth", id = 2589 } }
    _G.GetLootSourceInfo = function(slot) if slot == 1 then return guid, 1 end end
    Harvest.lootReading = nil
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
end

local function Leave()
    inside = false
    fire(ns.eventFrame, "PLAYER_ENTERING_WORLD")
end

local function Kills(name)
    local tally = ns.db.tracker.mobs[name]
    return tally and tally.kills
end
local function Corpses(name, zone)
    local record = Harvest.records[name .. "|" .. (zone or "Zul'Farrak") .. "|"]
    return record and record.corpses
end

--------------------------------------------------------------------------------
-- German
--------------------------------------------------------------------------------

Client("deDE")
local ENGLISH = ns.NPC_NAMES[HUNTER]
suite.check("the mob's English name is shipped", ENGLISH == "Sandfury Shadowhunter", ENGLISH)
Loot(HUNTER) Loot(HUNTER) Loot(TWIN) Loot(BOSS) Loot(FURY)
suite.check("inside, the English name stands in", Kills(ENGLISH) == 2, Kills(ENGLISH))
fire(ns.eventFrame, "PLAYER_ENTERING_WORLD")
suite.check("nothing is asked inside", next(asked) == nil)
ns.DB:Hide("source", ENGLISH)
ns.db.skinLog = { [ENGLISH] = { skins = 2, items = { ["Linen Cloth"] = 3 } },
    [GERMAN[HUNTER]] = { skins = 1, items = { ["Linen Cloth"] = 1 } } }
-- What else is kept by the mob's name, and the shipped data's own row.
ns.db.farmStats = { days = { ["2026-12-01"] = { mobs = { [ENGLISH] = 5, [GERMAN[HUNTER]] = 1 } } },
    pace = { [ENGLISH] = { kills = 9, seconds = 90 } } }
ns.db.bestCorpses = { [ENGLISH] = { worth = 500, n = 12 }, [GERMAN[HUNTER]] = { worth = 20, n = 1 } }
ns.db.dropWaits = { [ENGLISH] = { n = 7, items = { ["Linen Cloth"] = 4 } },
    [GERMAN[HUNTER]] = { n = 1, items = {} } }
ns.DB:RegisterItem({ name = "Test Hide", id = 999001, sources = { { kind = "mob", name = ENGLISH,
    zone = "Zul'Farrak", minLevel = 44, chance = 10 } } })

-- Kept in the open world by an English client on this account.
Harvest.records["Defias Rogue|Westfall|"] = { mob = "Defias Rogue", zone = "Westfall", corpses = 4,
    npc = OUTSIDE, items = {} }
ns.db.tracker.mobs["Defias Rogue"] = { kills = 4, copper = 0, coinKills = 4, items = {}, qty = {},
    stacks = {}, places = { Westfall = 4 } }
-- Another mob already goes by Wüter.
Harvest.records["Wüter|Tanaris|"] = { mob = "Wüter", zone = "Tanaris", corpses = 1, npc = FURYTWIN, items = {} }
ns.db.npcOneName = { deDE = { [FURYTWIN] = "Wüter", [OUTSIDE] = "Defias-Schurke" } }

answers = false
Leave()
suite.check("a mob the client is still fetching keeps no name", ns.db.npcOneName.deDE[HUNTER] == nil)
suite.check("and is asked only a few times", asked[HUNTER] and asked[HUNTER] <= Harvest.ASK_PASSES, asked[HUNTER])
answers = true
Leave()
suite.check("the client's name is kept by ID", ns.db.npcOneName.deDE[HUNTER] == GERMAN[HUNTER],
    ns.db.npcOneName.deDE[HUNTER])
suite.check("a name two IDs share is not asked for", asked[TWIN] == nil)
suite.check("nor one an English client kept", asked[OUTSIDE] == nil)
local times = asked[HUNTER]
Leave()
suite.check("a mob named is not asked again", asked[HUNTER] == times)

inside = true
Loot(HUNTER)
suite.check("until the next login its line stays one", Kills(ENGLISH) == 3 and Kills(GERMAN[HUNTER]) == nil)

-- The next login.
Harvest:NameUnnamed()
Harvest:OneNamePerMob()
suite.check("its kills go by the client's name", Kills(GERMAN[HUNTER]) == 3 and Kills(ENGLISH) == nil,
    Kills(GERMAN[HUNTER]))
suite.check("so do its corpses", Corpses(GERMAN[HUNTER]) == 3 and Corpses(ENGLISH) == nil)
local record = Harvest.records[GERMAN[HUNTER] .. "|Zul'Farrak|"]
suite.check("its drops", record and record.items["Linen Cloth"].count == 3
    and ns.db.tracker.mobs[GERMAN[HUNTER]].items["Linen Cloth"] == 3)
suite.check("and its ID", record and record.npc == HUNTER)
suite.check("a mob on the hide list stays hidden", ns.DB:IsHiddenSource(GERMAN[HUNTER]))
local skins = ns.GrindGather:Skins(GERMAN[HUNTER])
suite.check("its skins move too", skins and skins.skins == 3 and skins.items["Linen Cloth"] == 4
    and ns.db.skinLog[ENGLISH] == nil)
local stats = ns.db.farmStats
suite.check("so do its kill speed and its days", stats.pace[GERMAN[HUNTER]].kills == 9
    and stats.pace[ENGLISH] == nil and stats.days["2026-12-01"].mobs[GERMAN[HUNTER]] == 6
    and stats.days["2026-12-01"].mobs[ENGLISH] == nil)
suite.check("and its best loot and waits", ns.db.bestCorpses[GERMAN[HUNTER]].worth == 500
    and ns.db.dropWaits[GERMAN[HUNTER]].n >= 7 and ns.db.bestCorpses[ENGLISH] == nil)
ns.DB:Unhide("source", GERMAN[HUNTER])
ns.DB:Unhide("source", ENGLISH)
suite.check("the shipped rows of it go by that name too, so it is listed once",
    ns.DB:ByName()[ENGLISH] == nil and #(ns.DB:ByName()[GERMAN[HUNTER]] or {}) >= 1)
suite.check("a goal on the English name still counts",
    ns.KillGoal.Counts({ mob = ENGLISH }, GERMAN[HUNTER]))
Loot(HUNTER)
suite.check("the next kill inside adds to it", Kills(GERMAN[HUNTER]) == 4 and Kills(ENGLISH) == nil,
    Kills(GERMAN[HUNTER]))
Harvest:OneNamePerMob()
suite.check("a second login changes nothing", Kills(GERMAN[HUNTER]) == 4 and Corpses(GERMAN[HUNTER]) == 4)

suite.check("a name two IDs share stays alone", Kills("Test Twin") == 1 and Kills("Zwilling") == nil)
suite.check("a mob an English client kept outside stays", Kills("Defias Rogue") == 4
    and Corpses("Defias Rogue", "Westfall") == 4)
suite.check("a name another mob goes by is not taken", Kills("Test Fury") == 1
    and Corpses("Wüter", "Tanaris") == 1)
suite.check("a name the same in both stays", Kills("Antu'sul") == 1)

local export = Harvest:ExportItem("Linen Cloth")
suite.check("the export still names it in English", export:find('name = "' .. ENGLISH .. '"', 1, true) ~= nil
    and not export:find(GERMAN[HUNTER], 1, true))

-- Guildmates keep getting it under the name they already hold it by.
local ours = Harvest.records[GERMAN[HUNTER] .. "|Zul'Farrak|"]
suite.check("a guildmate is sent its English name", Harvest.GuildName(ours) == ENGLISH)
local sent
ns.Share:Build({ sections = { h = true }, dataNames = true }, function(manifest) sent = manifest.h end)
suite.check("under its English key", sent and sent[ns.Comm.Hash(ENGLISH .. "|Zul'Farrak|")] ~= nil
    and sent[ns.Comm.Hash(GERMAN[HUNTER] .. "|Zul'Farrak|")] == nil)
suite.check("one always kept in German goes as it is",
    Harvest.GuildName({ mob = GERMAN[BOSS] .. "x", npc = BOSS, zone = "Zul'Farrak" }) == GERMAN[BOSS] .. "x")
suite.check("an open world mob goes as it is kept",
    Harvest.GuildName({ mob = "Defias-Schurke", npc = OUTSIDE, zone = "Westfall" }) == "Defias-Schurke")
ns.db.shareGuild = true
ns.db.guildDrops = { [ENGLISH .. "|Zul'Farrak|"] = { mob = ENGLISH, zone = "Zul'Farrak", npc = HUNTER,
    corpses = 30, items = { ["Linen Cloth"] = { name = "Linen Cloth", id = 2589, corpses = 3, count = 3 } } } }
ns.GuildShare:DropsChanged()
local guild = ns.GuildShare:LootFor(GERMAN[HUNTER])
suite.check("the guild's drops of it are found by the client's name", guild and guild.kills == 30)
ns.db.shareGuild, ns.db.guildDrops = false, nil

-- An English partner's copy of the same mob meets it.
ns.Share.ownNames, ns.Share.learned = nil, nil
local key, theirs = ns.Share.Canonical("h", ENGLISH .. "|Zul'Farrak|",
    { mob = ENGLISH, zone = "Zul'Farrak", npc = HUNTER, corpses = 1, items = {} }, {})
suite.check("a partner's English record meets it", theirs.mob == GERMAN[HUNTER], key)

-- The partner's next update, its name remembered from before the move or
-- its tally sent alone: neither may bring the English line back.
ns.Share.ownNames, ns.Share.learned = nil, nil
local _, again = ns.Share.Canonical("h", ENGLISH .. "|Zul'Farrak|",
    { mob = ENGLISH, zone = "Zul'Farrak", npc = HUNTER, corpses = 2, items = {} },
    { count = 1, ["m|" .. ENGLISH] = ENGLISH })
suite.check("a name remembered from before the move follows it", again.mob == GERMAN[HUNTER], again.mob)
ns.Share.learned = nil
local tallyKey = ns.Share.Canonical("k", ENGLISH, { kills = 2, copper = 0, coinKills = 2 }, {})
suite.check("so does a tally sent alone", tallyKey == GERMAN[HUNTER], tallyKey)

--------------------------------------------------------------------------------
-- Kept in English both outside and in a dungeon: one line, as before
--------------------------------------------------------------------------------

Client("deDE")
Harvest.records["Defias Rogue|Westfall|"] = { mob = "Defias Rogue", zone = "Westfall", corpses = 4,
    npc = OUTSIDE, items = {} }
ns.db.tracker.mobs["Defias Rogue"] = { kills = 4, copper = 0, coinKills = 4, items = {}, qty = {},
    stacks = {}, places = { Westfall = 4 } }
Harvest:OneNamePerMob()
Loot(OUTSIDE)
Leave()
Harvest:OneNamePerMob()
inside = true
Loot(OUTSIDE)
suite.check("a mob kept in English outside too is not asked for", asked[OUTSIDE] == nil)
suite.check("and stays one line", Kills("Defias Rogue") == 6 and Kills(GERMAN[OUTSIDE]) == nil,
    Kills("Defias Rogue"))

--------------------------------------------------------------------------------
-- Seen alive where the client does name it
--------------------------------------------------------------------------------

Client("deDE")
Loot(HUNTER)
_G.C_TooltipInfo = nil
_G.UnitIsDead = function() return false end
_G.UnitGUID = function() return "Creature-0-4621-209-76516-7246-0000BB0001" end
_G.UnitName = function() return GERMAN[HUNTER] end
suite.check("a live one teaches the name too", Harvest:LearnName("target", true) == true
    and ns.db.npcOneName.deDE[HUNTER] == GERMAN[HUNTER])
Harvest:NameUnnamed()
Harvest:OneNamePerMob()
suite.check("and its kills move", Kills(GERMAN[HUNTER]) == 1 and Kills(ENGLISH) == nil)

--------------------------------------------------------------------------------
-- English: nothing is asked, kept or moved
--------------------------------------------------------------------------------

Client("enUS")
Loot(HUNTER)
Leave()
Harvest:NameUnnamed()
Harvest:OneNamePerMob()
suite.check("English: nothing is asked", next(asked) == nil)
suite.check("English: nothing new is kept", ns.db.npcOneName == nil and ns.db.npcOtherNames == nil)
suite.check("English: the kill stays", Kills(ENGLISH) == 1 and Corpses(ENGLISH) == 1)

_G.RETRIEVING_DATA = nil
_G.IsInInstance = nil
_G.C_TooltipInfo = nil
_G.GetLootSourceInfo = nil
suite.done()
