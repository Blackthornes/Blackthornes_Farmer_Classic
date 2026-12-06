-- Core/WhatsNewText.lua
-- Written by tools/make_whatsnew.py from NEWS.md. Never edit it by hand:
-- change NEWS.md and run the tool. UI/WhatsNew.lua shows it.

local _, ns = ...

ns.WHATS_NEW = {
    { version = "0.14.0", lines = {
        "Kill Time shows how long you take to kill a mob.",
        "Click a mob on the Zone Board to target it.",
        "Run Recap can be a card, a chat line or off.",
        "Kills & Loot can grow upward.",
        "The way there walks around zones too high for you.",
        "The way there leads a ghost back to its body.",
    } },
    { version = "0.13.0", lines = {
        "Gather Route plans a short loop through your herb and ore spots.",
        "A session timer sits under Kills & Loot.",
        "Saved Farms keeps your favorite farms and how each run went.",
        "The Zone Board lists the mobs in the zone you stand in.",
        "Rankings can leave out drops by rarity.",
        "Map markers come in three sizes.",
    } },
    { version = "0.11.0", lines = {
        "The Top 15 window can be dragged anywhere and remembers its place.",
    } },
}
