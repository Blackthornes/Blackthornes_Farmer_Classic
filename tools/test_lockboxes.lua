-- Lockboxes on the Grind tab, with chest pins (2026-12-10).
--
-- What matters: the chip shows only for a character that knows
-- Lockpicking; a picked pocket is kept by mob ID, and nothing is written
-- when the mob ID can't be read; rows come from picked pockets, drop
-- records and chests opened; a box above your skill is greyed with "125,
-- you have 95"; the skill takes the game's colors; a chest that needs
-- Lockpicking gets a map pin only for a character that knows it; and the
-- tab draws the view, its footer and its empty line.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("lockboxes")

-- The suites share one Lua: every global this one sets is put back at the end.
local SET = { "GetTime", "time", "GetNumSkillLines", "GetSkillLineInfo", "IsPlayerSpell", "UnitName",
    "UnitIsDead", "UnitGUID", "UnitIsPlayer", "GetLootSourceInfo", "GameTooltipTextLeft1",
    "GameTooltipTextLeft2", "GameTooltipTextLeft3" }
local kept = {}
for _, name in ipairs(SET) do kept[name] = _G[name] end

local ns = env.Load({ ui = true })
local Box, Tracker, Harvest, L = ns.Lockboxes, ns.Tracker, ns.Harvest, ns.L

local clock, wall = 100, 1000000
_G.GetTime = function() return clock end
_G.time = function() return wall end
_G.C_Map.GetMapWorldSize = function() return 3000, 2000 end

-- The skill lines: a warrior first, then a rogue with Lockpicking 95.
local skills = { { "Defense", 100 } }
_G.GetNumSkillLines = function() return #skills end
_G.GetSkillLineInfo = function(index)
    local line = skills[index]
    if not line then return nil end
    return line[1], false, nil, line[2]
end

for _, module in ipairs(ns.moduleOrder) do
    if module.OnEnable then module:OnEnable() end
end

local fire = ns.eventFrame:GetScript("OnEvent")

local function Rogue(rank)
    skills = { { "Defense", 100 }, { "Lockpicking", rank } }
    Box.ForgetSkill()
end
local function Warrior()
    skills = { { "Defense", 100 } }
    Box.ForgetSkill()
end

--------------------------------------------------------------------------------
-- Who sees the chip
--------------------------------------------------------------------------------

Warrior()
suite.check("a warrior doesn't know Lockpicking", not Box.Known())
ns.db.grindGives = "lockbox"
suite.check("a saved Lockboxes pick reads as any mob for a warrior", ns.Grinding:Gives() == nil)

Rogue(95)
suite.check("a rogue knows it", Box.Known())
suite.check("and the skill is read", select(1, Box.Skill()) == 95)
suite.check("Lockboxes is the view", ns.Grinding:Gives() == "lockbox")

-- Pick Lock alone says the skill is known, with no number.
skills = { { "Defense", 100 } }
Box.ForgetSkill()
_G.IsPlayerSpell = function(id) return id == 1804 end
local rank, known = Box.Skill()
suite.check("Pick Lock alone: known, no number", known and rank == nil)
_G.IsPlayerSpell = nil
Rogue(95)

--------------------------------------------------------------------------------
-- Picked pockets
--------------------------------------------------------------------------------

local units = {}
local baseName, baseDead, baseGUID, basePlayer = UnitName, UnitIsDead, UnitGUID, UnitIsPlayer
_G.UnitName = function(unit) if units[unit] then return units[unit].name end return baseName(unit) end
_G.UnitIsDead = function(unit) if units[unit] then return units[unit].dead == true end return baseDead(unit) end
_G.UnitGUID = function(unit) if units[unit] then return units[unit].guid end return baseGUID(unit) end
_G.UnitIsPlayer = function(unit) if units[unit] then return false end return basePlayer(unit) end

local MOB = "Blackrock Outrunner"
local NPC = 436
local WORN = { name = "Worn Junkbox", id = 16883 }
local COIN = { name = "8 Copper", money = true }

env.world.zone, env.world.subZone = "Redridge Mountains", "Render's Camp"
env.world.mapID, env.world.position = 49, { 0.30, 0.20 }

local casts = 0
local function Pick(guid, items, level)
    clock = clock + 30
    casts = casts + 1
    units.target = { name = MOB, dead = false, guid = guid }
    env.world.target = { name = MOB, level = level or 20 }
    fire(ns.eventFrame, "PLAYER_TARGET_CHANGED")
    fire(ns.eventFrame, "UNIT_SPELLCAST_SENT", "player", MOB, "Cast-" .. casts, 921)
    env.world.loot = items
    _G.GetLootSourceInfo = function(slot) if items[slot] then return guid, 1 end end
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
end

local GUID = "Creature-0-1-2-3-" .. NPC .. "-0000AAAA"
Pick(GUID, { WORN, COIN })
Pick("Creature-0-1-2-3-" .. NPC .. "-0000BBBB", { COIN }, 21)
Pick("Creature-0-1-2-3-" .. NPC .. "-0000CCCC", { WORN })

local entry = ns.db.pocketLog and ns.db.pocketLog[NPC]
suite.check("a pocket is kept by mob ID", entry ~= nil)
suite.check("three picks", entry and entry.picks == 3, entry and entry.picks)
suite.check("two boxes", entry and entry.items[16883] == 2, entry and entry.items[16883])
suite.check("where it was", entry and entry.zone == "Redridge Mountains" and entry.location == "Render's Camp")
suite.check("its levels", entry and entry.minLevel == 20 and entry.maxLevel == 21)

-- No readable mob ID: nothing written.
local before = 0
for _ in pairs(ns.db.pocketLog) do before = before + 1 end
Pick(env.Secret("guid"), { WORN })
units.target = { name = MOB, dead = false, guid = nil }
clock = clock + 30
fire(ns.eventFrame, "UNIT_SPELLCAST_SENT", "player", MOB, "Cast-x", 921)
env.world.loot = { WORN }
_G.GetLootSourceInfo = function() return nil end
fire(ns.eventFrame, "LOOT_OPENED")
fire(ns.eventFrame, "LOOT_CLOSED")
local after = 0
for _ in pairs(ns.db.pocketLog) do after = after + 1 end
suite.check("a secret or missing GUID writes nothing", after == before and ns.db.pocketLog[NPC].picks == 3,
    tostring(after) .. " " .. tostring(ns.db.pocketLog[NPC].picks))
suite.check("NotePocket refuses a secret ID", Box:NotePocket(env.Secret("number"), MOB, {}, {}) == nil)

--------------------------------------------------------------------------------
-- Drops and chests
--------------------------------------------------------------------------------

-- A box a mob dropped, in your own records.
local record = Harvest:GetRecord("Shadowhide Assassin", 24, "Redridge Mountains", "Render's Camp")
record.corpses = 31
record.items["Strong Iron Lockbox"] = { name = "Strong Iron Lockbox", count = 1, corpses = 1, id = 4636 }

-- A footlocker: its tooltip says what it needs, then you open it.
_G.GameTooltipTextLeft1 = { GetText = function() return "Footlocker" end }
_G.GameTooltipTextLeft2 = { GetText = function() return "Locked" end }
_G.GameTooltipTextLeft3 = { GetText = function() return "Requires Lockpicking (70)" end }
GameTooltip.NumLines = function() return 3 end
GameTooltip.GetName = function() return "GameTooltip" end
Box:OnObjectTooltip(GameTooltip, false)
suite.check("a chest's tooltip teaches its number", Box:Need("Footlocker") == 70, Box:Need("Footlocker"))

-- An item tooltip teaches a box's number too, over the shipped one.
Box:OnItemTooltip(GameTooltip, { id = 16883, lines = { { leftText = "Worn Junkbox" },
    { leftText = "Requires Lockpicking (75)" } } })
suite.check("an item tooltip wins over the shipped number", Box:Need(16883) == 75)

-- Open it: the loot window names a GameObject, the chest is in front of you.
local CHEST_GUID = "GameObject-0-1-2-3-2843-0000DDDD"
units.softinteract = { name = "Footlocker", guid = CHEST_GUID }
env.world.subZone = "Alther's Mill"
env.world.position = { 0.40, 0.50 }
env.world.target = nil
units.target = nil
local function OpenChest()
    clock = clock + 60
    env.world.loot = { { name = "Linen Cloth", id = 2589, quantity = 4 } }
    _G.GetLootSourceInfo = function(slot) if slot == 1 then return CHEST_GUID, 4 end end
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
end
OpenChest()

local pins = {}
for _, spot in ipairs(ns.Gathering:Spots()) do if spot.kind == "chest" then pins[#pins + 1] = spot end end
suite.check("the chest got a pin", #pins == 1 and pins[1].node == "Footlocker", #pins)
suite.check("on its map", pins[1] and pins[1].map == 49)
suite.check("the chest is in the record", ns.Gathering:Store()["Redridge Mountains|Alther's Mill|Footlocker"] ~= nil)

-- A warrior opening it gets no pin.
Warrior()
env.world.position = { 0.70, 0.70 }
OpenChest()
local count = 0
for _, spot in ipairs(ns.Gathering:Spots()) do if spot.kind == "chest" then count = count + 1 end end
suite.check("no pin for a character without Lockpicking", count == 1, count)

-- Pins show by My Professions Only, like herbs.
ns.MapMarkers.known = nil
local kinds = ns.MapMarkers:ShownKinds()
suite.check("a warrior's map leaves chests out", not ns.MapMarkers.KindShows("chest", kinds))
Rogue(95)
ns.MapMarkers.known = nil
kinds = ns.MapMarkers:ShownKinds()
suite.check("a rogue's map shows them", ns.MapMarkers.KindShows("chest", kinds))
suite.check("a chest pin shows a chest", ns.MapMarkers:IconFor(pins[1]) == ns.MapMarkers.ICONS.chest)

--------------------------------------------------------------------------------
-- The rows
--------------------------------------------------------------------------------

local camps = Box:Camps(18, 26, 95)
local rows = {}
for _, camp in ipairs(camps) do
    for _, row in ipairs(camp.rows) do rows[row.how .. ":" .. row.mob] = { row = row, camp = camp } end
end
local pocket, drop, chest = rows["pocket:" .. MOB], rows["drop:Shadowhide Assassin"], rows["chest:Footlocker"]
suite.check("a row from your pockets", pocket ~= nil)
suite.check("a row from your drops", drop ~= nil)
suite.check("a row from your chests", chest ~= nil)
suite.check("pocket words", pocket and Box.YoursText(pocket.row) == "2 in 3 picks",
    pocket and Box.YoursText(pocket.row))
suite.check("drop words", drop and Box.YoursText(drop.row) == "1 in 31 kills")
suite.check("chest words", chest and Box.YoursText(chest.row) == "2 opened", chest and Box.YoursText(chest.row))
suite.check("how", pocket and Box.HowText("pocket") == "Pick Pocket" and Box.HowText("chest") == "Chest")
suite.check("camps by place", pocket and pocket.camp.location == "Render's Camp"
    and chest and chest.camp.location == "Alther's Mill")

-- A level band that leaves the mobs out keeps the chest (it has no level).
local high = Box:Camps(40, 45, 95)
suite.check("a chest shows at any level", #high == 1 and high[1].rows[1].how == "chest", #high)

-- A mob row with no level (one inside an instance, where the game hides
-- levels) stays out of every level band, as on the rest of the Grind tab.
-- It showed at 23 to 27 before (2026-12-17). A chest still shows.
do
    local keptRecords = Harvest.records
    Harvest.records = {
        ["Gnomeregan Trogg|Gnomeregan|"] = { mob = "Gnomeregan Trogg", zone = "Gnomeregan",
            corpses = 50, items = { ["Iron Lockbox"] = { id = 4634, count = 2, corpses = 2 } } },
    }
    local trogg, chests = false, 0
    for _, camp in ipairs(Box:Camps(23, 27, 95)) do
        for _, row in ipairs(camp.rows) do
            if row.mob == "Gnomeregan Trogg" then trogg = true end
            if row.how == "chest" then chests = chests + 1 end
        end
    end
    suite.check("a mob row with no level stays out of the band", not trogg)
    suite.check("a chest row still shows with no level", chests >= 1, chests)
    Harvest.records = keptRecords
end

-- A mob that dropped a box at two camps in one zone keeps both camps, each
-- with its own kills (bug hunt 2026-12-15: the second camp was dropped).
do
    local keptRecords = Harvest.records
    Harvest.records = {
        ["Defias Pillager|Westfall|Moonbrook"] = { mob = "Defias Pillager", zone = "Westfall",
            location = "Moonbrook", minLevel = 14, maxLevel = 15, corpses = 200,
            items = { ["Iron Lockbox"] = { id = 4634, count = 9, corpses = 9 } } },
        ["Defias Pillager|Westfall|The Dead Acre"] = { mob = "Defias Pillager", zone = "Westfall",
            location = "The Dead Acre", minLevel = 14, maxLevel = 15, corpses = 40,
            items = { ["Iron Lockbox"] = { id = 4634, count = 1, corpses = 1 } } },
    }
    local yours, places, dataRows = {}, {}, 0
    for _, row in ipairs(Box:AllRows()) do
        if row.mob == "Defias Pillager" and row.zone == "Westfall" then
            if row.got then yours[#yours + 1] = Box.YoursText(row) else dataRows = dataRows + 1 end
        end
    end
    for _, camp in ipairs(Box:Camps(10, 20, 95)) do
        for _, row in ipairs(camp.rows) do
            if row.mob == "Defias Pillager" and row.got then places[camp.location] = true end
        end
    end
    table.sort(yours)
    suite.check("two camps in one zone keep two rows", #yours == 2
        and yours[1] == "1 in 40 kills" and yours[2] == "9 in 200 kills", table.concat(yours, "; "))
    suite.check("both camps show", places["Moonbrook"] and places["The Dead Acre"])
    suite.check("the data adds no row for a mob your drops already show", dataRows == 0, dataRows)
    Harvest.records = keptRecords
end

-- Two mob IDs of one name, first picked in the same place: one row with the
-- boxes and picks of both.
do
    local kept = ns.db.pocketLog
    ns.db.pocketLog = {
        [990001] = { name = "Twin Bandit", zone = "Westfall", location = "Moonbrook", picks = 10,
            minLevel = 14, maxLevel = 15, items = { [4632] = 2 } },
        [990002] = { name = "Twin Bandit", zone = "Westfall", location = "Moonbrook", picks = 40,
            minLevel = 12, maxLevel = 14, items = { [4632] = 5 } },
    }
    local twins = {}
    for _, row in ipairs(Box:AllRows()) do
        if row.mob == "Twin Bandit" then twins[#twins + 1] = row end
    end
    suite.check("two mob IDs of one name are one row", #twins == 1, #twins)
    suite.check("with the boxes and picks of both", twins[1].got == 7 and twins[1].of == 50,
        tostring(twins[1].got) .. " in " .. tostring(twins[1].of))
    suite.check("and the levels of both", twins[1].minLevel == 12 and twins[1].maxLevel == 15)
    suite.check("the saved counts stay apart", ns.db.pocketLog[990001].items[4632] == 2
        and ns.db.pocketLog[990002].picks == 40)
    ns.db.pocketLog = kept
end

-- Skill words and colors.
local text, short = Box.SkillText(125, 95)
suite.check("too high reads as the Ore view does", text == "125, you have 95" and short)
suite.check("in reach shows the number", Box.SkillText(70, 95) == "70")
suite.check("no number reads --", Box.SkillText(0, 95) == "--")
suite.check("orange near your skill", Box.Color(75, 95) == "orange")
suite.check("yellow", Box.Color(60, 95) == "yellow")
suite.check("green", Box.Color(25, 95) == "green")
suite.check("grey far below", Box.Color(1, 125) == "grey")
suite.check("short above", Box.Color(125, 95) == "short")
suite.check("nearest your skill first", camps[1].rows[1].need == 75, camps[1].rows[1].need)
local campRows = drop and drop.camp.rows or {}
suite.check("the box out of reach goes last in its camp", campRows[#campRows] == drop.row)

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

ns.UI:Show()
ns.UI:ShowTab("grind")
local GUI = ns.GrindingUI
ns.Grinding:SetRange(18, 26)
ns.Grinding:SetGives("lockbox")
local ok, err = pcall(GUI.Render, GUI)
suite.check("the tab draws the view", ok, err)
local view = ns.LockboxView
suite.check("the view shows", view.frame:IsShown())
suite.check("the list under it is hidden", not GUI.list:IsShown())
suite.check("the footer says your skill", GUI.footer:GetText() == "Your Lockpicking: 95.", GUI.footer:GetText())
suite.check("rows reach the list", #view.list.data > 3, #view.list.data)
suite.check("a camp band first", view.list.data[1].type == "camp")

local chip
for _, each in ipairs(GUI.givesChips) do if each.givesKey == "lockbox" then chip = each end end
suite.check("the chip shows for a rogue", chip and chip:IsShown())

-- The greyed row: its skill words.
local greyed
for _, line in ipairs(view.list.data) do
    if line.type == "row" then
        local texts = view.RowTexts(line.row, 95)
        if texts.short then greyed = texts end
    end
end
suite.check("a greyed row", greyed and greyed.skill == "125, you have 95")

-- A click points the arrow.
local aimed
local oldGrind = ns.Arrow.Grind
ns.Arrow.Grind = function(_, camp) aimed = camp end
for _, line in ipairs(view.list.data) do
    if line.type == "row" and line.row.how == "chest" then view:ShowWay(line) end
end
ns.Arrow.Grind = oldGrind
suite.check("a chest's click aims at its pin", aimed and aimed.mobs[1].coords
    and math.abs(aimed.mobs[1].coords[1] - 40) < 0.01, aimed and aimed.label)

-- Empty band.
ns.Grinding:SetRange(55, 60)
Box.version = (Box.version or 0) + 1
local savedNodes = ns.db.gathering.nodes
ns.db.gathering.nodes = {}
GUI:Render()
suite.check("the empty line", view.empty:IsShown()
    and view.empty:GetText() == "Farmer doesn't know any lockboxes from level 55 to 60 yet.", view.empty:GetText())
ns.db.gathering.nodes = savedNodes

-- A warrior: no chip, and the list comes back.
Warrior()
GUI:Render()
suite.check("the chip hides for a warrior", chip and not chip:IsShown())
suite.check("the view goes", not view.frame:IsShown())
suite.check("the list comes back", GUI.list:IsShown())

suite.check("new words in every language", (function()
    for _, file in ipairs({ "deDE", "frFR", "esES", "ruRU", "zhCN" }) do
        local handle = io.open(lfs_cwd .. "/Locale/" .. file .. ".lua")
        local text = handle:read("*a")
        handle:close()
        for _, key in ipairs({ "Lockboxes", "BOX", "HOW", "YOURS", "Pick Pocket", "Drop", "Chest",
            "%d in %d picks", "%d in %d kills", "%d opened", "Lockpicking" }) do
            if not text:find('L["' .. key .. '"]', 1, true) then return false end
        end
    end
    return true
end)())

for _, name in ipairs(SET) do _G[name] = kept[name] end
suite.done()
