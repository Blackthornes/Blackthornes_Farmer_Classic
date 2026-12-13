-- The chat line when Kills & Loot is closed (the owner picked it, 2026-12-09).
--
-- What matters: closing the panel with its close gem, or with /farm tracker
-- off, says how to bring it back with the minimap button, and the panel
-- still leaves the screen. Farmer hands the shared minimap button its own
-- middle-click line, so the hover says it in the player's language.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("closeline")

local ns = env.Load({ ui = true })
local TUI, UI = ns.TrackerUI, ns.UI
local L = ns.L

TUI:OnEnable()
TUI:Build()

local LINE = "Kills & Loot is closed. Middle-click the minimap button to bring it back."
local printed = {}
local basePrint = ns.Print
ns.Print = function(text) printed[#printed + 1] = tostring(text) end

ns.db.trackerHidden = false
local close = TUI.gems and TUI.gems.close
suite.check("Kills & Loot has a close gem", close ~= nil)
if close then close:GetScript("OnClick")(close) end
suite.check("the close gem hides the panel", ns.db.trackerHidden == true)
suite.check("the close gem says how to bring it back", printed[#printed] == L[LINE], printed[#printed])

ns.db.trackerHidden = false
printed = {}
local cmd = ns.commands.tracker
cmd.fn("off")
suite.check("/farm tracker off says the same", ns.db.trackerHidden == true and printed[#printed] == L[LINE],
    printed[#printed])
cmd.fn("on")
suite.check("/farm tracker on keeps its line", printed[#printed] == L["kill and loot panel shown. /farm tracker hides it."])

-- Farmer's entry on the shared minimap button carries its middle-click line.
local joined
local baseJoin = ns.SharedMinimap and ns.SharedMinimap.Join
if ns.SharedMinimap then ns.SharedMinimap.Join = function(_, entry) joined = entry end end
UI:BuildMinimapButton()
UI:JoinSharedMinimap()
suite.check("the shared button gets Farmer's middle-click line",
    joined and joined.middleTip == L["Middle-click for Kills & Loot."] and type(joined.middle) == "function")
if ns.SharedMinimap then ns.SharedMinimap.Join = baseJoin end

-- Every language has the new line.
for _, lang in ipairs({ "deDE", "frFR", "esES", "ruRU", "zhCN" }) do
    local f = io.open(lfs_cwd .. "/Locale/" .. lang .. ".lua")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    suite.check(lang .. " has the line", text:find('L["' .. LINE .. '"]', 1, true) ~= nil)
end

ns.Print = basePrint
suite.done()
