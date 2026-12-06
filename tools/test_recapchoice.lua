-- Run Recap: Card, Chat Line or Off (UI/Recap.lua, RecapUI:Deliver). The
-- owner said build it from the mockup farmer-run-recap-choice, 2026-12-03,
-- after a player asked to turn the Your Run card off or have a chat line.
--
-- What matters: the card stays the default; Chat Line prints one line with
-- the time, the zone, gold, gold an hour, kills and the best drop as a
-- link, and shows no card; Off shows nothing; a player who turned
-- Milestone Fanfare off before starts on Off; the session timer's Stop and
-- the "Last time" recap at login follow the same choice; the Settings row
-- writes `recapShow` and greys Run Recap Stays unless Card is picked.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("recapchoice")

local ns = env.Load({ ui = true })
local Recap = ns.RecapUI
local Strip = ns.Util.StripColor

local summary = { kills = 30, copper = 14700, seconds = 1980, rate = 26800, zone = "Stranglethorn Vale",
    best = "Elder's Boots of the Sorcerer",
    items = { { name = "Elder's Boots of the Sorcerer", count = 1, worth = 1994 } }, rest = 14600 }

local function Said(text)
    for _, line in ipairs(env.chat) do
        if Strip(line):find(text, 1, true) then return line end
    end
    return nil
end
local function ClearChat() for index = #env.chat, 1, -1 do env.chat[index] = nil end end

suite.check("the card by default", Recap.Mode() == "card" and ns.db.recapShow == nil)
ClearChat()
Recap:Deliver(summary, "YOUR RUN")
suite.check("the default shows the card", Recap:IsShown() and #env.chat == 0)
Recap:Hide()

Recap:SetMode("chat")
suite.check("Chat Line is saved", ns.db.recapShow == "chat" and Recap.Mode() == "chat")
ClearChat()
Recap:Deliver(summary, "YOUR RUN")
local line = Said("Your run:")
suite.check("Chat Line prints one line", line ~= nil and #env.chat == 1, tostring(line))
suite.check("and shows no card", not Recap:IsShown())
suite.check("the line says time, zone, gold, an hour and kills",
    line and Strip(line):find("33m in Stranglethorn Vale.", 1, true)
    and Strip(line):find("an hour, 30 kills.", 1, true), line and Strip(line))
suite.check("it names the best drop", line and Strip(line):find("Best: [Elder's Boots of the Sorcerer]", 1, true),
    line and Strip(line))
suite.check("it starts with Farmer", line and Strip(line):find("^Farmer ") ~= nil, line and Strip(line))

-- With the item's ID known, the best drop is a real link.
local looks = ns.Tracker:Looks()
looks["Elder's Boots of the Sorcerer"] = { color = "ff1eff00", id = 7470 }
local linked = Recap.ChatLine(summary)
suite.check("the best drop is a link once its ID is known",
    linked:find("|Hitem:7470|h[Elder's Boots of the Sorcerer]|h", 1, true) ~= nil, linked)

-- A run with no drops ends after the kills.
local plain = Strip(Recap.ChatLine({ kills = 12, copper = 500, seconds = 900, rate = 2000 }))
suite.check("no best drop, the line ends after the kills", plain:find("12 kills.$") ~= nil, plain)

-- Picking Chat Line while the card shows puts it away.
Recap:SetMode("card")
Recap:Show(summary, "YOUR RUN")
Recap:SetMode("chat")
suite.check("switching to Chat Line closes the card", not Recap:IsShown())

Recap:SetMode("off")
ClearChat()
Recap:Deliver(summary, "YOUR RUN")
suite.check("Off shows nothing", not Recap:IsShown() and #env.chat == 0)

-- A player who turned Milestone Fanfare off before starts on Off.
ns.db.recapShow = nil
ns.db.trackerCelebrate = false
suite.check("fanfare off before, the recap starts on Off", Recap.Mode() == "off")
Recap:SetMode("card")
suite.check("picking Card shows it even with the fanfare off", Recap.Mode() == "card")
ClearChat()
ns.Moments.run = nil
ns.db.lastRecap = { kills = 30, copper = 14700, seconds = 1980, rate = 26800, zone = "Duskwood" }
ns.Moments:ShowLast()
suite.check("the Last time card follows the choice, not the fanfare", Recap:IsShown())
Recap:Hide()
ns.db.trackerCelebrate = nil

-- The run a logout ended, as a chat line.
Recap:SetMode("chat")
ClearChat()
ns.db.lastRecap = { kills = 30, copper = 14700, seconds = 1980, rate = 26800, zone = "Duskwood" }
ns.Moments:ShowLast()
suite.check("Last time prints as a chat line", Said("Last time: 33m in Duskwood.") ~= nil and not Recap:IsShown())

-- The session timer's Stop follows the choice.
ns.db.sessionTimer = true
local Timer = ns.SessionTimer
ClearChat()
Timer:Start()
Timer:Stop()
suite.check("Stop on the session timer prints the line", Said("Your run:") ~= nil and not Recap:IsShown())
Recap:SetMode("off")
ClearChat()
Timer:Start()
Timer:Stop()
suite.check("Stop with Off shows nothing", #env.chat == 0 and not Recap:IsShown())

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

Recap:SetMode("chat")
ns.SettingsUI:Show()
local controls = ns.SettingsUI.controls
suite.check("it has its row", controls.recapShow ~= nil)
ns.SettingsUI:Refresh()
suite.check("the row shows the choice", controls.recapShow:GetValue() == 2, tostring(controls.recapShow:GetValue()))
controls.recapShow:Pick(3)
suite.check("picking Off saves it", ns.db.recapShow == "off")
Recap:SetMode("card")

-- Stop on the session timer asks for the recap, so the card shows for a
-- player with Milestone Fanfare off who never picked a Run Recap. It showed
-- before the choice went in, and then stopped (found 2026-12-04).
ns.db.recapShow = nil
ns.db.trackerCelebrate = false
Recap:Hide()
ClearChat()
Timer:SetOn(true)
Timer:Start()
Timer:Stop()
suite.check("Stop shows the card with the fanfare off", Recap:IsShown() and #env.chat == 0)
Recap:Hide()
Recap:Deliver(summary, "YOUR RUN")
suite.check("a run that ends by itself still shows nothing then", not Recap:IsShown() and #env.chat == 0)
ns.db.recapShow = "off"
Timer:Start()
Timer:Stop()
suite.check("Stop follows Off once it is picked", not Recap:IsShown() and #env.chat == 0)
ns.db.recapShow = "chat"
Timer:Start()
Timer:Stop()
suite.check("Stop follows Chat Line once it is picked", Said("Your run:") ~= nil and not Recap:IsShown())
ns.db.recapShow = nil
ns.db.trackerCelebrate = nil

suite.done()
