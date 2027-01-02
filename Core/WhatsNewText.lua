-- Core/WhatsNewText.lua
-- Written by tools/make_whatsnew.py from NEWS.md. Never edit it by hand:
-- change NEWS.md and run the tool. UI/WhatsNew.lua shows it.

local _, ns = ...

ns.WHATS_NEW = {
    { version = "0.18.0", lines = {
        "Rankings show a loading bar while your list is built.",
    } },
    { version = "0.17.0", lines = {
        "Nameplates can hide the kill count once a mob has 20 kills.",
    } },
    { version = "0.16.0", lines = {
        "A key opens and closes Kills & Loot.",
        "Every window that opens by itself can be turned off.",
        "Search shows the places nearest your level first.",
    } },
}
