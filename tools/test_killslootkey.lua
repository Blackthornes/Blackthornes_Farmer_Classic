-- The Kills & Loot key: one entry on the game's Key Bindings page that opens
-- the panel and closes it again. No key is set for the player.
--
-- What must hold:
--   1. The key is in Bindings.xml with no default key, and has a name.
--   2. A press closes the panel, the next opens it, with no chat line.
--   3. A panel folded into its round button opens on one press, closed
--      before or not, and its round button goes.
--   4. It works in a fight, and before the addon has loaded raises nothing.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("killslootkey")

local ns = env.Load({ ui = true })
local TUI, FoldWindow = ns.TrackerUI, ns.FoldWindow
TUI:OnEnable()

-- 1. Bindings.xml.
local handle = assert(io.open(lfs_cwd .. "/Bindings.xml", "r"))
local xml = handle:read("*a")
handle:close()
local attrs, body = xml:match('<Binding name="BLACKTHORNESFARMER_KILLSLOOT"([^>]*)>(.-)</Binding>')
suite.check("the key is in Bindings.xml", body ~= nil)
suite.check("no key is set for the player", attrs and not attrs:find("default", 1, true), attrs)
suite.check("the key has a name",
    _G.BINDING_NAME_BLACKTHORNESFARMER_KILLSLOOT == "Open or Close Kills & Loot",
    tostring(_G.BINDING_NAME_BLACKTHORNESFARMER_KILLSLOOT))
local press = assert(loadstring(body))

-- 2. Close and open.
local printed = 0
local basePrint = ns.Print
ns.Print = function() printed = printed + 1 end
ns.db.trackerHidden = false
TUI:Refresh()
local frame = TUI.frame
suite.check("the panel starts up", frame:IsShown())
press()
suite.check("a press closes it", not frame:IsShown() and ns.db.trackerHidden == true)
press()
suite.check("the next opens it", frame:IsShown() and ns.db.trackerHidden == false)
suite.check("no chat line", printed == 0, printed)

-- 3. Folded into its round button.
frame._left, frame._top = 100, 600
local function Fold()
    TUI.gems.fold:GetScript("OnClick")(TUI.gems.fold)
    return TUI:IsFoldedAway()
end
local round
suite.check("the panel folds", Fold())
round = FoldWindow.rounds["Blackthornes_Farmer:KillsAndLoot"]
press()
suite.check("a press opens a folded panel", not TUI:IsFoldedAway() and frame:IsShown()
    and ns.db.trackerHidden == false and not round.button:IsShown())
suite.check("it folds again", Fold())
ns.db.trackerHidden = true
TUI:Refresh()
press()
suite.check("a press opens one closed while folded", not TUI:IsFoldedAway() and frame:IsShown()
    and ns.db.trackerHidden == false and not round.button:IsShown())
press()
suite.check("and the next closes it", not frame:IsShown() and ns.db.trackerHidden == true)

-- 4. In a fight, and too early.
local baseCombat = _G.InCombatLockdown
_G.InCombatLockdown = function() return true end
press()
suite.check("it opens in a fight", frame:IsShown())
press()
suite.check("it closes in a fight", not frame:IsShown())
_G.InCombatLockdown = baseCombat
ns.Print = basePrint

local saved = _G.BlackthornesFarmer
_G.BlackthornesFarmer = nil
suite.check("before the addon loads, a press raises nothing", pcall(press))
_G.BlackthornesFarmer = {}
suite.check("before the panel's code loads, a press raises nothing", pcall(press))
_G.BlackthornesFarmer = saved

suite.done()
