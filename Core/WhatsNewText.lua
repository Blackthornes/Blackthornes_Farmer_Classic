-- Core/WhatsNewText.lua
-- Written by tools/make_whatsnew.py from NEWS.md. Never edit it by hand:
-- change NEWS.md and run the tool. UI/WhatsNew.lua shows it.

local _, ns = ...

ns.WHATS_NEW = {
    { version = "0.17.0", lines = {
        "Nameplates can hide the kill count once a mob has 20 kills.",
    } },
    { version = "0.16.0", lines = {
        "A key opens and closes Kills & Loot.",
        "Every window that opens by itself can be turned off.",
        "Search shows the places nearest your level first.",
    } },
    { version = "0.15.0", lines = {
        "Rankings has a search box for mobs, zones, levels and drops.",
        "Lockboxes have their own page on the Grind tab, with chests on the map.",
        "The gather arrow moves on past spots you already reached.",
        "Take Me There is on the Rankings right-click menu.",
        "A lock gem keeps Kills & Loot and the Zone Board in place.",
        "Clams and sacks already in your bags can be opened.",
        "Middle-click the minimap button to bring back Kills & Loot.",
    } },
}
