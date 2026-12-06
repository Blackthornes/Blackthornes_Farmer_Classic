-- Coin in a language whose coin words are not plain English letters (bug
-- pass, 2026-12-01). The coin words were read with a pattern that only
-- knows A to Z and needs a space, so on a Russian or Chinese client no coin
-- text was read: your share of a group's coin never counted and the loot
-- feed showed no coin.
--
-- The words below stand in for the client's; what matters is their shape:
-- letters outside A to Z, a dot inside a word, no space after the number,
-- more than one word, and the game's own "|4one:few:many;" form.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("coinwords")

local function Client(copper, silver, gold)
    local ns = env.Load({ ui = true })
    _G.COPPER_AMOUNT, _G.SILVER_AMOUNT, _G.GOLD_AMOUNT = copper, silver, gold
    return ns
end

-- English first: nothing changes.
local ns = Client(nil, nil, nil)
local Tracker, Harvest = ns.Tracker, ns.Harvest
suite.check("English coin reads", Tracker.CoinCopper("1 Gold 2 Silver 3 Copper") == 10203)
suite.check("English coin on two lines reads", Tracker.CoinCopper("2 Silver\n3 Copper") == 203)
suite.check("Copper Ore is an item", not Harvest:NameLooksLikeMoney("Copper Ore"))
suite.check("10 Pound Sledge is an item", not Harvest:NameLooksLikeMoney("10 Pound Sledge"))
suite.check("1 Golden Pearl is an item", not Harvest:NameLooksLikeMoney("1 Golden Pearl"))
suite.check("12 Gold Bar is an item", not Harvest:NameLooksLikeMoney("12 Gold Bar"))
suite.check("an item's coin is nothing", Tracker.CoinCopper("Copper Ore") == nil)

-- Short Russian words, with a dot.
ns = Client("%d медн.", "%d сер.", "%d зол.")
Tracker, Harvest = ns.Tracker, ns.Harvest
suite.check("Russian coin is money", Harvest:NameLooksLikeMoney("2 сер. 3 медн."))
suite.check("Russian coin reads", Tracker.CoinCopper("1 зол. 2 сер. 3 медн.") == 10203,
    Tracker.CoinCopper("1 зол. 2 сер. 3 медн."))
suite.check("a Russian item is no coin", not Harvest:NameLooksLikeMoney("Медная руда"))
_G.LOOT_MONEY_SPLIT = "Ваша доля добычи: %s."
suite.check("a Russian share line reads",
    Tracker.ParseMoneyLine("Ваша доля добычи: 2 сер., 3 медн..") == 203,
    Tracker.ParseMoneyLine("Ваша доля добычи: 2 сер., 3 медн.."))

-- Your share counts in a group.
do
    local group = _G.IsInGroup
    _G.IsInGroup = function() return true end
    Tracker:OnEnable()
    local before = Tracker.sessionCopper
    ns.eventFrame:GetScript("OnEvent")(ns.eventFrame, "CHAT_MSG_MONEY", "Ваша доля добычи: 40 медн..")
    suite.check("a Russian share counts in a group", Tracker.sessionCopper == before + 40,
        Tracker.sessionCopper, before)
    _G.IsInGroup = group
end
_G.LOOT_MONEY_SPLIT = nil

-- Long Russian words in the game's own one, few, many form: the text may
-- come with the form as written, or with one of its words.
ns = Client("%d |4медная монета:медные монеты:медных монет;",
    "%d |4серебряная монета:серебряные монеты:серебряных монет;",
    "%d |4золотая монета:золотые монеты:золотых монет;")
Tracker, Harvest = ns.Tracker, ns.Harvest
suite.check("a few silver, many copper", Tracker.CoinCopper("2 серебряные монеты 30 медных монет") == 230,
    Tracker.CoinCopper("2 серебряные монеты 30 медных монет"))
suite.check("the form as written reads",
    Tracker.CoinCopper("1 |4золотая монета:золотые монеты:золотых монет;") == 10000)

-- Chinese: no space, no A to Z.
ns = Client("%d铜", "%d银", "%d金")
Tracker, Harvest = ns.Tracker, ns.Harvest
suite.check("Chinese coin is money", Harvest:NameLooksLikeMoney("2银3铜"))
suite.check("Chinese coin reads", Tracker.CoinCopper("1金2银3铜") == 10203, Tracker.CoinCopper("1金2银3铜"))
_G.LOOT_MONEY_SPLIT = "你分到%s。"
suite.check("a Chinese share line reads", Tracker.ParseMoneyLine("你分到2银3铜。") == 203,
    Tracker.ParseMoneyLine("你分到2银3铜。"))
_G.LOOT_MONEY_SPLIT = nil
suite.check("English coin still reads beside it", Tracker.CoinCopper("2 Silver 3 Copper") == 203)

-- German, as before.
ns = Client("%d Kupfer", "%d Silber", "%d Gold")
suite.check("German coin reads", ns.Tracker.CoinCopper("1 Gold 2 Silber 3 Kupfer") == 10203)
suite.check("Kupfererz is an item", not ns.Harvest:NameLooksLikeMoney("Kupfererz"))

_G.COPPER_AMOUNT, _G.SILVER_AMOUNT, _G.GOLD_AMOUNT = nil, nil, nil
suite.done()
