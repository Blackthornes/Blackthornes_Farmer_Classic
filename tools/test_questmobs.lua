-- Your quest count beside quest mobs' names.
--
-- What matters: a mob whose tooltip carries an objective not yet met shows
-- that count beside its nameplate's name; else a quest log objective that
-- names it; a met count, a player, an object or a plain mob shows nothing;
-- a plate going away takes its count; a quest log change reads the plates
-- again; a secret value costs nothing worse; /farm questcount and the
-- Settings box turn it off and on.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("questmobs")

local ns = env.Load({ ui = true })
local QuestMobs = ns.QuestMobs

local units = {}       -- [token] = { guid, name, player, lines }
local plates = {}      -- [token] = frame
local realName, realGuid = _G.UnitName, _G.UnitGUID
_G.UnitGUID = function(unit) if units[unit] then return units[unit].guid end return realGuid(unit) end
_G.UnitName = function(unit) if units[unit] then return units[unit].name end return realName(unit) end
_G.UnitIsPlayer = function(unit) return units[unit] and units[unit].player or false end
_G.C_NamePlate = { GetNamePlateForUnit = function(unit) return plates[unit] end }
_G.C_TooltipInfo = { GetUnit = function(unit)
    local lines = {}
    for i, text in ipairs(units[unit] and units[unit].lines or {}) do
        if type(text) == "table" then lines[i] = { leftText = text[1], type = text[2] }
        else lines[i] = { leftText = text } end
    end
    return { lines = lines }
end }

local function Mob(token, name, lines, guid, player)
    units[token] = { name = name, lines = lines, guid = guid or ("Creature-0-1-2-3-2955-" .. token), player = player }
    plates[token] = plates[token] or CreateFrame("Frame")
    return QuestMobs:Update(token)
end

suite.check("on by default", ns.DEFAULTS.questMobCount == true)
suite.check("the tooltip's count shows", Mob("nameplate1", "Plainstrider", { "Plainstrider", "Level 8", "Plainstrider Beak: 3/8" }) == "3/8")
suite.check("beside the name", QuestMobs.CountIn("Plainstrider slain: 2/10") == "2/10")
suite.check("a count already met shows nothing", Mob("nameplate2", "Plainstrider", { "Plainstrider", "Plainstrider Beak: 8/8" }) == nil)
suite.check("a plain mob shows nothing", Mob("nameplate3", "Kodo", { "Kodo", "Level 9" }) == nil)
suite.check("a player shows nothing", Mob("nameplate4", "Bob", { "Bob", "Quest: 1/2" }, "Player-1-0001", true) == nil)
suite.check("an object shows nothing", Mob("nameplate5", "Peacebloom", { "Peacebloom", "1/2" }, "GameObject-0-1-2-3-1-0") == nil)
suite.check("a secret guid costs nothing worse", Mob("nameplate6", "Kodo", { "Kodo", "1/2" }, env.Secret("string")) == nil)

-- Not on the tooltip: the quest log names it.
_G.C_QuestLog = {
    GetNumQuestLogEntries = function() return 1 end,
    GetInfo = function() return { questID = 9 } end,
    GetQuestObjectives = function() return { { text = "Galak Centaur slain: 0/6", numFulfilled = 0, numRequired = 6, finished = false } } end,
}
suite.check("an objective in the log that names it", Mob("nameplate7", "Galak Centaur", { "Galak Centaur" }) == "0/6")

-- The plate goes; the count goes with it.
suite.check("it shows over the plate", QuestMobs:Shown(plates.nameplate1) == "3/8")
QuestMobs:Removed("nameplate1")
suite.check("a plate going away takes its count", QuestMobs:Shown(plates.nameplate1) == nil)

-- The quest log moves on: every plate is read again.
units.nameplate7.lines = { "Galak Centaur", "Galak Centaur slain: 1/6" }
QuestMobs:UpdateAll()
suite.check("read again after the log changes", QuestMobs:Update("nameplate7") == "1/6")

-- Forever's plate puts the level just past the bar, where the name ends:
-- the count goes past the level, never on it.
local function Text() local t = env.Stub(); t.GetObjectType = function() return "FontString" end; return t end
local levelPlate = CreateFrame("Frame")
levelPlate.UnitFrame = { name = Text(), LevelFrame = env.Stub({ _shown = true }) }
levelPlate.UnitFrame.name._right = 100
levelPlate.UnitFrame.LevelFrame._right = 130
levelPlate.UnitFrame.LevelFrame.GetRight = function(self) return self._right end
levelPlate.UnitFrame.name.GetRight = function(self) return self._right end
plates.nameplate8 = levelPlate
Mob("nameplate8", "Strigid Owl", { "Strigid Owl", "Strigid Owl slain: 0/8" })
local label = QuestMobs:LabelFor(levelPlate)
-- Tied to the name, never to the level: on Forever the level sits on a
-- guarded part of the plate, and a count tied to it can't show in a fight.
suite.check("the count is tied to the name, not the level", label and label.frame._point[2] == levelPlate.UnitFrame.name)
suite.check("and pushed past where the level ends", label and label.frame._point[4] == 4 + 30)
suite.check("it shows", QuestMobs:Shown(levelPlate) == "0/8")
local namePlate = CreateFrame("Frame")
namePlate.UnitFrame = { name = Text(), LevelFrame = env.Stub({ _shown = false }) }
plates.nameplate9 = namePlate
Mob("nameplate9", "Strigid Owl", { "Strigid Owl", "Strigid Owl slain: 0/8" })
label = QuestMobs:LabelFor(namePlate)
suite.check("with no level showing, beside the name", label and label.frame._point[2] == namePlate.UnitFrame.name)
suite.check("and past where the level would be", label and (label.frame._point[4] or 0) >= QuestMobs.LEVEL_ROOM)
local scanPlate = CreateFrame("Frame")
local lvl = Text(); lvl._shown = true; lvl.IsShown = function() return true end; lvl.GetText = function() return "10" end
scanPlate.UnitFrame = env.Stub({ name = Text() })
scanPlate.UnitFrame.GetRegions = function() return lvl end
scanPlate.UnitFrame.GetChildren = function() end
plates.nameplate10 = scanPlate
Mob("nameplate10", "Kobold Tunneler", { "Kobold Tunneler", "Kobold Tunneler slain: 1/10" })
label = QuestMobs:LabelFor(scanPlate)
suite.check("a level under another name is found too", QuestMobs.RightOf(scanPlate) == lvl)
suite.check("but the count is still tied to the name", label and label.frame._point[2] == scanPlate.UnitFrame.name)
suite.check("past the level's room when its edge can't be read", label and label.frame._point[4] >= QuestMobs.LEVEL_ROOM)
-- A guarded part of the plate (the cast bar) hands back a secret for
-- IsShown and its edge: never compared, the count still shows by the name.
local secrets = {}
local realIsSecret = _G.issecretvalue
_G.issecretvalue = function(v) return secrets[v] == true end
local secretShown, secretRight = env.Secret("boolean"), env.Secret("number")
secrets[secretShown], secrets[secretRight] = true, true
local guarded = CreateFrame("Frame")
local castBar = Text(); castBar.IsShown = function() return secretShown end
castBar.GetRight = function() return secretRight end
castBar.GetText = function() return secretRight end
guarded.UnitFrame = env.Stub({ name = Text(), LevelFrame = castBar })
guarded.UnitFrame.GetRegions = function() return castBar end
guarded.UnitFrame.GetChildren = function() end
plates.nameplate12 = guarded
local okGuarded = pcall(Mob, "nameplate12", "Kobold Vermin", { "Kobold Vermin", "Kobold Vermin slain: 3/10" })
label = QuestMobs:LabelFor(guarded)
suite.check("a secret on the plate raises nothing", okGuarded)
suite.check("and the count still shows by the name", label and label.frame._point[2] == guarded.UnitFrame.name and QuestMobs:Shown(guarded) == "3/10")
suite.check("a secret counts as not shown", QuestMobs.RightOf(guarded) == guarded.UnitFrame.name)
_G.issecretvalue = realIsSecret
-- Every read off a plate's own pieces goes through Plain, so a secret is
-- never compared, added or joined outside a pcall.
local source = io.open("UI/QuestMobs.lua"):read("*a")
local bare = {}
for line in source:gmatch("[^\n]+") do
    local read = line:find("[%w_]+:IsShown%(%)") or line:find(":GetRight%(%)") or line:find(":GetText%(%)")
        or line:find(":GetObjectType%(%)") or line:find(":GetEffectiveScale%(%)")
    if read and (line:find("piece:") or line:find("name:") or line:find("own:")) then
        if not line:find("Plain%(function") then
            bare[#bare + 1] = line
        end
    end
end
suite.check("no plate read skips Plain", #bare == 0, table.concat(bare, " | "))

-- A spot the game refuses still leaves the count showing, by the plate.
local stubborn = CreateFrame("Frame")
stubborn.UnitFrame = { name = Text() }
plates.nameplate11 = stubborn
units.nameplate11 = nil
local realAnchor = QuestMobs.Anchor
QuestMobs.Anchor = function() return stubborn.UnitFrame.name, 4 end
local refused = CreateFrame("Frame")
local realCreate = _G.CreateFrame
_G.CreateFrame = function(...) local f = realCreate(...); f.SetPoint = function(self, p, to, ...) if to == stubborn.UnitFrame.name then error("blocked") end self._point = { p, to, ... } end return f end
Mob("nameplate11", "Kobold Miner", { "Kobold Miner", "Kobold Miner slain: 2/10" })
_G.CreateFrame, QuestMobs.Anchor = realCreate, realAnchor
label = QuestMobs:LabelFor(stubborn)
suite.check("a refused spot still shows the count by the plate", label and label.frame._point[2] == stubborn and QuestMobs:Shown(stubborn) == "2/10")

-- In a fight the plate's edges are secret and the game can refuse a move,
-- so a count already placed keeps its spot; out of one it follows the level.
local fighting = false
_G.InCombatLockdown = function() return fighting end
levelPlate.UnitFrame.LevelFrame._right = 150
fighting = true
QuestMobs:Update("nameplate8")
suite.check("in a fight the count keeps its place", label and QuestMobs:LabelFor(levelPlate).frame._point[4] == 4 + 30)
suite.check("and still shows", QuestMobs:Shown(levelPlate) == "0/8")
fighting = false
QuestMobs:Update("nameplate8")
suite.check("out of a fight it follows the level", QuestMobs:LabelFor(levelPlate).frame._point[4] == 4 + 50)
-- Only the words inside our own frame are laid out again for a new side;
-- the frame itself never loses its point.
local cleared = {}
for line in source:gmatch("[^\n]+") do
    if line:find("ClearAllPoints", 1, true) and not line:find("text.ClearAllPoints, text", 1, true)
        and not line:find("^%s*%-%-") then
        cleared[#cleared + 1] = line
    end
end
suite.check("a count's spot is never cleared", #cleared == 0, table.concat(cleared, " | "))
-- Hidden and shown again, the frame keeps its spot (a frame with no points
-- can't be placed in a fight).
QuestMobs:Hide(levelPlate)
fighting = true
QuestMobs:Update("nameplate8")
suite.check("hidden and back in a fight, it still has its spot", QuestMobs:LabelFor(levelPlate).frame._point[4] == 4 + 50)
fighting = false

-- A plate first seen in a fight, whose spot the game refuses without a
-- word (no error, no point), shows once the fight ends.
local refusedPlate = CreateFrame("Frame")
refusedPlate.UnitFrame = { name = Text() }
plates.nameplate13 = refusedPlate
local blocked = true
_G.CreateFrame = function(...)
    local f = realCreate(...)
    f.SetPoint = function(self, ...) if not blocked then self._point = { ... } end end
    f.GetNumPoints = function(self) return rawget(self, "_point") and 1 or 0 end
    return f
end
fighting = true
Mob("nameplate13", "Kobold Geomancer", { "Kobold Geomancer", "Kobold Geomancer slain: 0/10" })
_G.CreateFrame = realCreate
label = QuestMobs:LabelFor(refusedPlate)
suite.check("a refused spot in a fight shows nothing yet", label and rawget(label.frame, "_point") == nil and QuestMobs:Shown(refusedPlate) == "0/10")
suite.check("and is noted for the fight's end", QuestMobs.waiting == true)
blocked, fighting = false, false
QuestMobs:OnEnable()
local handler = _G.BlackthornesFarmerEventFrame:GetScript("OnEvent")
handler(_G.BlackthornesFarmerEventFrame, "PLAYER_REGEN_ENABLED")
label = QuestMobs:LabelFor(refusedPlate)
suite.check("the fight's end places it by the name", label and rawget(label.frame, "_point") and label.frame._point[2] == refusedPlate.UnitFrame.name)
suite.check("and nothing waits any more", not QuestMobs.waiting)

-- Quest Count Position: above, below, left or right of the name. Right
-- is where it always was, so nobody's count moves until they pick.
suite.check("right unless picked", ns.DEFAULTS.questMobCountSide == "right" and QuestMobs:Side() == "right")
ns.db.questMobCountSide = nil
suite.check("a save with no pick reads as right", QuestMobs:Side() == "right")
local sidePlate = CreateFrame("Frame")
local healthBar = env.Stub()
healthBar.GetBottom = function() return 80 end
healthBar.GetEffectiveScale = function() return 1 end
healthBar.IsShown = function() return true end
local sideName = Text()
sideName.GetBottom = function() return 100 end
sideName.GetEffectiveScale = function() return 1 end
sidePlate.UnitFrame = { name = sideName, healthBar = healthBar }
plates.nameplate14 = sidePlate
Mob("nameplate14", "Venture Co. Peon", { "Venture Co. Peon", "Venture Co. Peon slain: 0/9" })
local function Point() return QuestMobs:LabelFor(sidePlate).frame._point end
suite.check("right: past the name", Point()[2] == sideName and Point()[3] == "RIGHT" and Point()[4] > 0)
suite.check("picking a side answers yes", QuestMobs:SetSide("left") == true)
suite.check("left: before the name, clear of it",
    Point()[1] == "LEFT" and Point()[2] == sideName and Point()[3] == "LEFT" and Point()[4] == -(4 + QuestMobs.WIDTH) and Point()[5] == 0)
QuestMobs:SetSide("above")
suite.check("above: over the name", Point()[2] == sideName and Point()[3] == "TOP" and Point()[5] > 0)
QuestMobs:SetSide("below")
suite.check("below: tied to the name, never to a bar", Point()[2] == sideName and Point()[3] == "BOTTOM")
suite.check("and dropped under the bars it read", Point()[5] <= -(QuestMobs.HEIGHT / 2 + 20), Point()[5])
suite.check("the count still shows on every side", QuestMobs:Shown(sidePlate) == "0/9")
suite.check("a side that isn't one is left alone", QuestMobs:SetSide("sideways") == false and ns.db.questMobCountSide == "below")
-- Bars whose edges are secret: the count still goes below, by a set drop.
_G.issecretvalue = function(v) return secrets[v] == true end
healthBar.GetBottom = function() return secretRight end
QuestMobs:SetSide("right")
local okSecret = pcall(QuestMobs.SetSide, QuestMobs, "below")
suite.check("a secret edge raises nothing", okSecret)
suite.check("and the count sits a set drop under the name",
    Point()[2] == sideName and Point()[5] == -(QuestMobs.HEIGHT / 2 + QuestMobs.BELOW_ROOM), Point()[5])
_G.issecretvalue = realIsSecret
-- A side picked in a fight waits for the fight's end, so the frame is
-- never moved while the game might refuse it.
fighting = true
QuestMobs:SetSide("left")
suite.check("picked in a fight, the count keeps its place", Point()[3] == "BOTTOM" and QuestMobs:Shown(sidePlate) == "0/9")
suite.check("and waits for the fight's end", QuestMobs.waiting == true)
fighting = false
handler(_G.BlackthornesFarmerEventFrame, "PLAYER_REGEN_ENABLED")
suite.check("the fight's end moves it", Point()[3] == "LEFT" and Point()[4] < 0)
-- A spot the game refuses on a side still leaves the count by the plate.
local refusedSide = CreateFrame("Frame")
refusedSide.UnitFrame = { name = Text() }
plates.nameplate15 = refusedSide
_G.CreateFrame = function(...) local f = realCreate(...); f.SetPoint = function(self, p, to, ...) if to == refusedSide.UnitFrame.name then error("blocked") end self._point = { p, to, ... } end return f end
local okRefused = pcall(Mob, "nameplate15", "Venture Co. Peon", { "Venture Co. Peon", "Venture Co. Peon slain: 0/9" })
_G.CreateFrame = realCreate
label = QuestMobs:LabelFor(refusedSide)
suite.check("a refused side raises nothing", okRefused)
suite.check("and the count shows by the plate, on its side",
    label and label.frame._point[2] == refusedSide and label.frame._point[3] == "LEFT" and QuestMobs:Shown(refusedSide) == "0/9")
ns.HandleSlash("questcount above")
suite.check("/farm questcount above picks the side", ns.db.questMobCountSide == "above" and ns.db.questMobCount == true)
ns.HandleSlash("questcount right")
suite.check("/farm questcount right puts it back", ns.db.questMobCountSide == "right" and Point()[3] == "RIGHT")

ns.HandleSlash("questcount")
suite.check("/farm questcount turns it off", ns.db.questMobCount == false)
suite.check("and nothing shows", QuestMobs:Update("nameplate7") == nil)
ns.HandleSlash("questcount on")
suite.check("/farm questcount on turns it on", ns.db.questMobCount == true)

ns.SettingsUI:Show()
local box = ns.SettingsUI.controls.questMobCount
suite.check("the settings page shows it on", box:GetChecked())
box:GetScript("OnClick")(box)
suite.check("unticking it turns it off", ns.db.questMobCount == false)
box:GetScript("OnClick")(box)
suite.check("and ticking it back on", ns.db.questMobCount == true)
local questSide = ns.SettingsUI.controls.questMobCountSide
suite.check("Settings shows the side picked", questSide and questSide:GetValue() == 4)
questSide:SetValue(1)
suite.check("the Settings choice picks the side", ns.db.questMobCountSide == "above")
questSide:SetValue(4)
suite.check("and puts it back", ns.db.questMobCountSide == "right")
ns.SettingsUI:Hide()

-- In a group the tooltip names each member before what their quest still
-- wants. By default those counts show; "Only My Quests:" leaves them out.
units.player = { name = "Mira", guid = "Player-1-0000" }
units.party1 = { name = "Ana-Stormreach", guid = "Player-1-0002" }
local partyLines = { "Bristleback", { "Thorny Hides", 17 }, { "Ana", 18 }, { "Bristleback slain: 4/10", 8 } }
suite.check("off by default", ns.DEFAULTS.questMobCountMine == false and QuestMobs:MineOnly() == false)
suite.check("a group member's count shows by default", Mob("nameplate20", "Bristleback", partyLines) == "4/10")
QuestMobs:SetMineOnly(true)
suite.check("only my quests leaves a group member's count out", Mob("nameplate20", "Bristleback", partyLines) == nil)
suite.check("a member named without a type line still counts as theirs",
    Mob("nameplate21", "Bristleback", { "Bristleback", "Ana", "Bristleback slain: 4/10" }) == nil)
suite.check("my own count still shows", Mob("nameplate22", "Bristleback",
    { "Bristleback", { "Thorny Hides", 17 }, { "Mira", 18 }, { "Bristleback slain: 2/10", 8 }, { "Ana", 18 }, { "Bristleback slain: 4/10", 8 } }) == "2/10")
suite.check("a count with no name before it is mine", Mob("nameplate23", "Bristleback",
    { "Bristleback", { "Thorny Hides", 17 }, { "Bristleback slain: 6/10", 8 } }) == "6/10")
suite.check("a new quest title starts over as mine", Mob("nameplate24", "Bristleback",
    { "Bristleback", { "Ana", 18 }, { "Bristleback slain: 4/10", 8 }, { "Other Quest", 17 }, { "Bristleback slain: 1/3", 8 } }) == "1/3")
ns.SettingsUI:Show(); ns.SettingsUI:Refresh()
suite.check("the Settings box shows it on", ns.SettingsUI.controls.questMobCountMine:GetChecked() == true)
ns.HandleSlash("questcount mine off")
suite.check("/farm questcount mine off turns it off", ns.db.questMobCountMine == false)
ns.HandleSlash("questcount mine")
suite.check("/farm questcount mine flips it", ns.db.questMobCountMine == true)
suite.check("the Settings box follows the command", ns.SettingsUI.controls.questMobCountMine:GetChecked() == true)
local mineBox = ns.SettingsUI.controls.questMobCountMine
mineBox:GetScript("OnClick")(mineBox)
suite.check("unticking the box turns it off", ns.db.questMobCountMine == false)
ns.SettingsUI:Hide()
units.player, units.party1 = nil, nil

-- Era's plate puts the level beside the bar, under the name's line: the
-- count stays right beside the name, with no room left for a level.
local function Box(top, bottom, right)
    return { GetTop = function() return top end, GetBottom = function() return bottom end,
        GetRight = function() return right end, GetEffectiveScale = function() return 1 end }
end
local eraName, eraLevel = Box(120, 108, 150), Box(100, 88, 190)
suite.check("a level on another line is not on the name's line", QuestMobs.OnNameLine(eraLevel, eraName) == false)
suite.check("a level on the name's line is", QuestMobs.OnNameLine(Box(119, 109, 190), eraName) == true)
suite.check("a level whose spot can't be read counts as on the line", QuestMobs.OnNameLine({}, eraName) == true)
-- Look-alike names (a player's report, 2026-11-27): "Plaguehound" showed
-- 0/5 from "Frenzied Plaguehound slain", and "Plaguebat" 0/20 from another
-- quest's "Noxious Plaguebat slain" though its own 30/30 was done.
QuestMobs:SetMineOnly(false)
local logObjectives = {}
_G.C_QuestLog = {
    GetNumQuestLogEntries = function() return #logObjectives end,
    GetInfo = function(index) return { questID = index } end,
    GetQuestObjectives = function(questID) return logObjectives[questID] end,
}
logObjectives[1] = {
    { text = "20/20 Plaguehound Runt slain", numFulfilled = 20, numRequired = 20, finished = true },
    { text = "5/5 Plaguehound slain", numFulfilled = 5, numRequired = 5, finished = true },
    { text = "0/5 Frenzied Plaguehound slain", numFulfilled = 0, numRequired = 5, finished = false },
}
logObjectives[2] = {
    { text = "30/30 Plaguebat slain", numFulfilled = 30, numRequired = 30, finished = true },
}
logObjectives[3] = {
    { text = "0/20 Noxious Plaguebat slain", numFulfilled = 0, numRequired = 20, finished = false },
    { text = "0/10 Monstrous Plaguebat slain", numFulfilled = 0, numRequired = 10, finished = false },
}
suite.check("a done count on the tooltip is never swapped for another mob's",
    Mob("nameplate30", "Plaguebat", { "Plaguebat", "Level 54", { "Blood Tinged Skies", 17 }, { "30/30 Plaguebat slain", 8 } }) == nil)
suite.check("a done objective in the log is never swapped for another mob's",
    Mob("nameplate31", "Plaguehound", { "Plaguehound", "Level 55" }) == nil)
suite.check("the longer name still gets its own count",
    Mob("nameplate32", "Frenzied Plaguehound", { "Frenzied Plaguehound" }) == "0/5")
suite.check("a name inside another mob's name is not a match",
    Mob("nameplate33", "Plaguebat", { "Plaguebat" }) == nil)
logObjectives[2][1] = { text = "21/30 Plaguebat slain", numFulfilled = 21, numRequired = 30, finished = false }
suite.check("the exact name wins over a longer one",
    Mob("nameplate34", "Plaguebat", { "Plaguebat" }) == "21/30")
logObjectives[1] = { { text = "Galak Centaur slain: 2/6", numFulfilled = 2, numRequired = 6, finished = false } }
logObjectives[2], logObjectives[3] = nil, nil
suite.check("a count before or after the name both read",
    Mob("nameplate35", "Galak Centaur", { "Galak Centaur" }) == "2/6")

_G.C_QuestLog, _G.C_TooltipInfo = nil, nil
suite.done()
