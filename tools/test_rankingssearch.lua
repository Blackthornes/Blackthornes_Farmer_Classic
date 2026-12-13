-- The Rankings search box (2026-12-09).
--
-- What matters: the box sits in the top row and keeps only the mobs whose
-- name, zone, level or a known drop matches; a drop that is not the best
-- shows in the Best Drop cell; mobs keep their rank; nothing matching is one
-- quiet line; every chip works with it; Escape keeps the words and closing
-- the window clears them; typing never builds the board again, and a big
-- board waits for a pause in typing.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("rankingssearch")

local ns = env.Load({ ui = true })
local Rankings = ns.Rankings
local RankingsUI = ns.RankingsUI
local Tracker = ns.Tracker
local UI = ns.UI

local VENDOR = { [5637] = 10, [2934] = 5 }
_G.C_Item = {
    GetItemInfo = function(id)
        return "item", nil, 1, 1, 1, "", "", 1, "", "", VENDOR[id] or 0
    end,
}
local AUCTION = { [5637] = 50, [2934] = 3, [99001] = 200, [99002] = 20 }
_G.BlackthornesTS = {
    Prices = { GetValue = function(_, id) return AUCTION[id] end },
}

local serial = 0
local function Loot(mob, items)
    serial = serial + 1
    env.world.target = { name = mob, level = 8, dead = true, guid = "S-" .. serial }
    env.world.loot = items
    Tracker:OnLoot()
end

local FANG = { name = "Large Fang", id = 5637 }
local SCRAPS = { name = "Ruined Leather Scraps", id = 2934, quantity = 2 }
local COINS = { name = "12 Copper", money = true }

for index = 1, 20 do
    Loot("Mangy Wolf", { COINS, SCRAPS, index <= 5 and FANG or nil })
    Loot("Kobold Vermin", { COINS })
end
for _ = 1, 7 do Loot("Defias Thug", { COINS }) end

ns.DB:RegisterItem({ name = "Ogre Tooth", id = 99001, category = "misc",
    sources = { { name = "Test Ogre", zone = "Nowhere", location = "The Hill",
        minLevel = 30, maxLevel = 32, chance = 40 } } })
ns.DB:RegisterItem({ name = "Troll Tusk", id = 99002, category = "misc",
    sources = { { name = "Test Troll", zone = "Elsewhere", minLevel = 20, chance = 10 } } })

UI:Build()
UI:Show()
UI:ShowTab("rankings")

local box = RankingsUI.search
suite.check("the tab has a search box", box ~= nil and box.editBox ~= nil)
suite.check("its hint is the approved words", box and box.hint:GetText() == "a mob, a zone, a level, or a drop")
suite.check("nothing is filtered at first", RankingsUI.query == nil)

local function Mobs()
    local out = {}
    for _, row in ipairs(RankingsUI.list.data) do
        if row.type == "mob" then out[#out + 1] = row.entry.mob end
    end
    return table.concat(out, ", ")
end
local function RowOf(mob)
    for _, row in ipairs(RankingsUI.list.data) do
        if row.type == "mob" and row.entry.mob == mob then return row end
    end
end

local all = Mobs()
suite.check("the whole board shows with no words", all:find("Mangy Wolf") and all:find("Test Ogre")
    and all:find("Defias Thug"), all)

-- Typing, as the game does: the text, then OnTextChanged with userInput.
local builds = 0
local buildNow = Rankings.BuildNow
Rankings.BuildNow = function(...) builds = builds + 1 return buildNow(...) end

local function Type(text)
    box.editBox:SetText(text)
    box.editBox:GetScript("OnTextChanged")(box.editBox, true)
end

Type("kobold")
suite.check("a mob's name keeps that mob", Mobs() == "Kobold Vermin", Mobs())
suite.check("it keeps its rank", RowOf("Kobold Vermin").entry.rank == 2)
suite.check("typing never builds the board again", builds == 0, builds)

Type("ELSEWHERE")
suite.check("a zone keeps the mobs there, any case", Mobs() == "Test Troll", Mobs())

Type("31")
suite.check("a number keeps the mobs whose levels hold it", Mobs() == "Test Ogre", Mobs())
Type("20")
suite.check("a single level matches too", Mobs() == "Test Troll", Mobs())

Type("large fang")
suite.check("the best drop keeps its mob", Mobs() == "Mangy Wolf", Mobs())
suite.check("and no other drop is named", RowOf("Mangy Wolf").drop == nil)

Type("scraps")
local wolf = RowOf("Mangy Wolf")
suite.check("another drop keeps its mob", Mobs() == "Mangy Wolf", Mobs())
suite.check("and Best Drop shows the drop typed", wolf and wolf.drop == "Ruined Leather Scraps")
local drawn
for _, row in ipairs(RankingsUI.list.rows) do
    if row:IsShown() and row.data and row.data.entry and row.data.entry.mob == "Mangy Wolf" then drawn = row end
end
suite.check("the drawn cell says the drop typed", drawn and drawn.best:GetText() == "Ruined Leather Scraps")

Type("zebra")
local data = RankingsUI.list.data
suite.check("nothing matching is one quiet line",
    #data == 1 and data[1].type == "note" and data[1].text == "No mobs match.")

-- The chips work with the words.
Type("test")
RankingsUI.group = "measured"
RankingsUI:Render()
suite.check("Measured with words: no estimates match there", Mobs() == "" and
    RankingsUI.list.data[1].text == "No mobs match.", Mobs())
RankingsUI.group = "estimate"
RankingsUI:Render()
suite.check("Estimates with words", Mobs() == "Test Ogre, Test Troll" or Mobs() == "Test Troll, Test Ogre", Mobs())
RankingsUI.group = nil
RankingsUI:Render()

-- Escape lets go of the keyboard and keeps the words.
box.editBox:GetScript("OnEscapePressed")(box.editBox)
suite.check("Escape keeps the words", box:GetText() == "test" and RankingsUI.query == "test")

-- The clear button shows the whole board again.
Type("")
suite.check("no words, the whole board again", Mobs() == all, Mobs())

-- Closing the window clears the words, and nothing is saved.
Type("wolf")
UI.frame:GetScript("OnHide")(UI.frame)
suite.check("closing the window clears the words", box:GetText() == "" and RankingsUI.query == nil)
local saved = false
for key, value in pairs(ns.db) do
    if value == "wolf" then saved = key end
end
suite.check("the words are never saved", saved == false, tostring(saved))

-- A big board waits for a pause in typing: one draw for a word typed fast.
UI:Show()
UI:ShowTab("rankings")
local queued = {}
local after = _G.C_Timer.After
_G.C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
local rows = RankingsUI.TYPING_ROWS
RankingsUI.TYPING_ROWS = 1
local draws = 0
local draw = RankingsUI.Draw
RankingsUI.Draw = function(...) draws = draws + 1 return draw(...) end
Type("w"); Type("wo"); Type("wol")
suite.check("a big board does not draw on each key", draws == 0, draws)
for _, fn in ipairs(queued) do fn() end
suite.check("it draws once after the pause", draws == 1, draws)
suite.check("with the last words", Mobs() == "Mangy Wolf", Mobs())
RankingsUI.Draw = draw
RankingsUI.TYPING_ROWS = rows
_G.C_Timer.After = after
Rankings.BuildNow = buildNow

suite.done()
