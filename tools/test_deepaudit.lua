-- A find from the deep audit (2026-12-07).
-- What must hold:
--   1. Removing an import can be cut short by a reload, a crash or closing
--      the game: it takes the records out over frames and only crossed the
--      import off at the end. Pressing Remove again took the records that
--      were already out a second time, from the player's own counts. Each
--      record is now crossed off as it comes out, so a second Remove takes
--      only what is left.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
_G.time = _G.time or function() return 1000000 end
local suite = env.NewSuite("deepaudit")
local check = suite.check

local ns = env.Load({ ui = true })
local Share, Transfer, Tracker = ns.Share, ns.Transfer, ns.Tracker

check("the modules load", Share and Transfer and Tracker)

--------------------------------------------------------------------------------
-- 1. A removal cut short is safe to run again
--------------------------------------------------------------------------------

local K
for _, section in ipairs(Share.SECTIONS) do
    if section.key == "k" then K = section end
end
check("the kills section is there", K ~= nil)

local function Record(kills)
    return { kills = kills, copper = 0, coinKills = kills, items = {}, qty = {}, stacks = {}, places = {} }
end

local function Own(name, kills)
    local mob = Tracker:GetMob(name)
    mob.kills, mob.coinKills = kills, kills
end

local function Kills(name) return Tracker:GetMob(name).kills end

local slice = Share.SLICE

-- A plain import and removal still takes all of it out.
Own("Audit Boar", 10)
Own("Audit Wolf", 10)
Transfer:Apply({ id = "audit-plain", at = 1, list = {
    { section = K, key = "Audit Boar", record = Record(5) },
    { section = K, key = "Audit Wolf", record = Record(5) },
} }, function() end)
check("the import adds to your own kills", Kills("Audit Boar") == 15 and Kills("Audit Wolf") == 15,
    Kills("Audit Boar") .. " / " .. Kills("Audit Wolf"))
local removed
Transfer:Remove("audit-plain", function(count) removed = count end)
check("Remove takes the import back out", Kills("Audit Boar") == 10 and Kills("Audit Wolf") == 10,
    Kills("Audit Boar") .. " / " .. Kills("Audit Wolf"))
check("Remove counts both records", removed == 2, tostring(removed))
check("the import is off the list", ns.db.shareIn[Transfer.LedgerKey("audit-plain")] == nil)

-- One record a slice, and the game reloads after the first slice.
Own("Audit Boar", 10)
Own("Audit Wolf", 10)
Share.SLICE = 1
Transfer:Apply({ id = "audit-cut", at = 1, list = {
    { section = K, key = "Audit Boar", record = Record(5) },
    { section = K, key = "Audit Wolf", record = Record(5) },
} }, function() end)
check("the second import adds to your own kills", Kills("Audit Boar") == 15 and Kills("Audit Wolf") == 15,
    Kills("Audit Boar") .. " / " .. Kills("Audit Wolf"))

local after = C_Timer.After
C_Timer.After = function() end
Transfer:Remove("audit-cut", function() end)
C_Timer.After = after
check("the first slice took one record out", Kills("Audit Boar") + Kills("Audit Wolf") == 25,
    Kills("Audit Boar") .. " / " .. Kills("Audit Wolf"))
check("the cut-short import is still on the list", ns.db.shareIn[Transfer.LedgerKey("audit-cut")] ~= nil)

-- After the reload nothing is in memory; the player presses Remove again.
Transfer.removing = {}
local second
Transfer:Remove("audit-cut", function(count) second = count end)
check("Remove again leaves your own kills whole", Kills("Audit Boar") == 10 and Kills("Audit Wolf") == 10,
    "Boar " .. Kills("Audit Boar") .. ", Wolf " .. Kills("Audit Wolf") .. " (own 10 each)")
check("Remove again crosses the import off", ns.db.shareIn[Transfer.LedgerKey("audit-cut")] == nil)
check("Remove again counts only the record that was left", second == 1, tostring(second))
Share.SLICE = slice

suite.done()
