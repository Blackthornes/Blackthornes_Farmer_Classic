-- Rankings' "My data only" (the owner, 2026-12-03).
--
-- What matters: off unless ticked, so the board is as it was; ticked, every
-- kill pasted in with Take (a shareIn["import:<id>"] ledger) is left out of
-- each mob before the 20-kill check and the worth, a mob that falls under 20
-- waits on the not-ranked-yet list with the kills it still needs, the saved
-- counts never change, other ledgers stay counted, and the tab's box and
-- Settings write the same key.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("rankingsmine")

local ns = env.Load({ ui = true })
local Rankings = ns.Rankings
local Tracker = ns.Tracker

local serial = 0
local function Loot(mob, copper)
    serial = serial + 1
    env.world.zone, env.world.subZone = "Silverpine Forest", ""
    env.world.target = { name = mob, level = 20, dead = true, guid = "Creature-0-1-2-3-" .. serial .. "-" .. serial }
    env.world.loot = { { name = copper .. " Copper", money = true } }
    ns.Harvest:RecordCorpse()
    Tracker:OnLoot()
end

for _ = 1, 20 do Loot("Own Wolf", 30) end
for _ = 1, 5 do Loot("Friend Bat", 40) end
for _ = 1, 20 do Loot("Guild Boar", 10) end

-- A paste adds to the same tally and keeps what it added in its ledger,
-- as Transfer:Apply does.
local function Paste(ledgerKey, kind, mob, kills, copper)
    local own = Tracker:GetMob(mob)
    own.kills = own.kills + kills
    own.coinKills = (tonumber(own.coinKills) or 0) + kills
    own.copper = (tonumber(own.copper) or 0) + copper
    ns.db.shareIn = ns.db.shareIn or {}
    local held = ns.db.shareIn[ledgerKey] or { kind = kind, at = 1, credit = { k = {} } }
    ns.db.shareIn[ledgerKey] = held
    held.credit.k[mob] = { kills = kills, coinKills = kills, copper = copper }
end
Paste("import:friend1", "import", "Own Wolf", 30, 3000)    -- 100 a kill
Paste("import:friend1", "import", "Friend Bat", 25, 2500)
Paste("import:friend2", "import", "Friend Bat", 10, 1000)
-- The player's other account: not a paste, stays counted.
Paste("acct:other", "account", "Guild Boar", 20, 2000)

local function Find(list, mob)
    for _, entry in ipairs(list) do
        if entry.mob == mob then return entry end
    end
    return nil
end

suite.check("off by default", not Rankings.MineOnly())
local board = Rankings:Build()
local wolf = Find(board.measured, "Own Wolf")
suite.check("off, pasted kills count", wolf and wolf.kills == 50)
suite.check("off, pasted coin counts", wolf and wolf.value == 72)
suite.check("off, the bat is ranked on pasted kills", Find(board.measured, "Friend Bat") ~= nil)

Rankings:SetMineOnly(true)
suite.check("SetMineOnly writes the key", ns.db.rankingsMineOnly == true)
board = Rankings:Build()
wolf = Find(board.measured, "Own Wolf")
suite.check("ticked, only your own kills count", wolf and wolf.kills == 20)
suite.check("ticked, the worth is your own coin", wolf and wolf.value == 30)
suite.check("ticked, the bat is not ranked", Find(board.measured, "Friend Bat") == nil)
local bat = Find(board.pending, "Friend Bat")
suite.check("ticked, the bat waits with 15 kills to go", bat and bat.kills == 5 and bat.needed == 15)
local boar = Find(board.measured, "Guild Boar")
suite.check("ticked, the other account's kills stay", boar and boar.kills == 40)

-- Read only: the saved counts are as they were.
local saved = Tracker:Store()["Own Wolf"]
suite.check("the saved kills never change", saved.kills == 50 and saved.copper == 3600)
suite.check("the tally reads whole outside the board", Tracker:Tally("Own Wolf").kills == 50)
suite.check("nothing is left in mine-only mode", Tracker.mineOnly == nil)

-- The board over frames follows it too.
local soon
local after = _G.C_Timer and _G.C_Timer.After
if _G.C_Timer then _G.C_Timer.After = nil end
Rankings:BuildSoon(function(b) soon = b end)
if _G.C_Timer then _G.C_Timer.After = after end
suite.check("the board over frames leaves pasted kills out",
    soon and Find(soon.pending, "Friend Bat") ~= nil and Find(soon.measured, "Own Wolf").kills == 20)

Rankings:SetMineOnly(false)
suite.check("off again, the bat is back", Find(Rankings:Build().measured, "Friend Bat") ~= nil)

-- The rank on the Kills & Loot cards and the rank-up pop-up read the same
-- board (RankUp), so the tick lays their order out again. It used to keep
-- the old order until the next login (found 2026-12-04).
local RankUp = ns.RankUp
RankUp:Forget()
RankUp:BuildNow()
suite.check("unticked, the bat has a rank on the cards", RankUp:RankOf("Friend Bat") ~= nil)
local wolfWas = RankUp:RankOf("Own Wolf")
Rankings:SetMineOnly(true)
suite.check("ticking it drops the old order at once", RankUp:RankOf("Friend Bat") == nil)
RankUp:BuildNow()
suite.check("ticked, the bat has no rank on the cards", RankUp:RankOf("Friend Bat") == nil)
local onBoard = Rankings:Build()
suite.check("ticked, the cards' rank is the tab's",
    RankUp:RankOf("Own Wolf") == Find(onBoard.measured, "Own Wolf").rank,
    tostring(RankUp:RankOf("Own Wolf")))
Rankings:SetMineOnly(false)
suite.check("unticking it drops the order too", RankUp:RankOf("Own Wolf") == nil)
RankUp:BuildNow()
suite.check("unticked again, the old rank is back", RankUp:RankOf("Own Wolf") == wolfWas)

-- The tab's tick box and Settings say the same.
ns.UI:Show()
ns.UI:ShowTab("rankings")
local box = ns.RankingsUI.mine
suite.check("the tab has the box", box ~= nil)
suite.check("the tab's box shows it off", box and not box:GetChecked())
box:GetScript("OnClick")(box)
suite.check("ticking the tab's box turns it on", Rankings.MineOnly())

ns.SettingsUI:Build()
local switch = ns.SettingsUI.controls.rankingsMineOnly
suite.check("Settings has the switch", switch ~= nil)
ns.SettingsUI.frame:Show()
ns.SettingsUI:Refresh()
suite.check("the switch shows it on", switch and switch:GetChecked() == true)

suite.done()
