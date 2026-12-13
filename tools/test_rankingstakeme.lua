-- Rankings: right-click a mob for Take Me There.
--
-- What matters: the menu offers Take Me There between Open Loot Table and
-- the hide line when the mob has a spot, and picking it points the arrow
-- (Arrow:Grind, which follows the "Arrow:" choice) at the Where column's
-- place. A mob with no spot at all gets no Take Me There.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("rankingstakeme")

local ns = env.Load({ ui = true })
local Rankings = ns.Rankings
local RankingsUI = ns.RankingsUI

_G.C_Item = {
    GetItemInfo = function() return "item", nil, 1, 1, 1, "", "", 1, "", "", 0 end,
}
_G.BlackthornesTS = { Prices = { GetValue = function() return 100 end } }

ns.DB:RegisterItem({ name = "Whelp Scale", id = 99101, category = "misc",
    sources = { { name = "Test Whelp", zone = "Redridge Mountains", location = "Lakeridge Highway",
        coords = { 30.1, 71.0 }, minLevel = 17, maxLevel = 18, chance = 30 } } })

local whelp = Rankings:Entry("Test Whelp")
suite.check("the whelp is on the board with its spot", whelp and whelp.spot ~= nil)

local choices
local realOpen = ns.HideMenu.Open
ns.HideMenu.Open = function(_, list) choices = list end
RankingsUI:OnRowClick({ entry = whelp }, "RightButton")
ns.HideMenu.Open = realOpen

suite.check("right-click offers three lines", choices and #choices == 3, choices and #choices)
suite.check("Open Loot Table comes first", choices and choices[1].text == "Open Loot Table")
suite.check("then Take Me There", choices and choices[2].kind == "action"
    and choices[2].text == "Take Me There")
suite.check("then the hide line", choices and choices[3].kind == "source"
    and choices[3].name == "Test Whelp")

ns.Arrow.grind = nil
choices[2].run()
local camp = ns.Arrow.grind
suite.check("Take Me There points the arrow", type(camp) == "table")
local mob = camp and camp.mobs and camp.mobs[1]
suite.check("at the mob's zone", camp and camp.zone == "Redridge Mountains", camp and camp.zone)
suite.check("at the Where column's spot", mob and mob.name == "Test Whelp" and mob.coords
    and mob.coords[1] == 30.1 and mob.coords[2] == 71.0)
suite.check("named for its place", camp and camp.label == "Lakeridge Highway", camp and camp.label)

-- A mob with no spot and no place of yours has nowhere to go.
suite.check("no spot, no camp", Rankings:Camp({ mob = "Nobody Knows" }) == nil)
suite.check("and Take Me There does nothing", Rankings:TakeMeThere({ mob = "Nobody Knows" }) == false)
choices = nil
ns.HideMenu.Open = function(_, list) choices = list end
RankingsUI:OnRowClick({ entry = { mob = "Nobody Knows" } }, "RightButton")
ns.HideMenu.Open = realOpen
suite.check("its menu leaves Take Me There out", choices and #choices == 2
    and choices[2].kind == "source", choices and #choices)

return suite
