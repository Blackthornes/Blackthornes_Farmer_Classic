-- Using an item from the bags must never be blocked by this addon.
--
-- What matters (2026-12-12: a sister addon was named when the game blocked
-- a scroll used from the bags, through its hook on
-- C_Container.UseContainerItem; this addon watched the same call to learn
-- which clam was opened): every bag click runs through that call, so
-- nothing here may hook or write it. A clam opened is still counted, from
-- the item the game locks while its window is open (ITEM_LOCK_CHANGED), and
-- from the loot window's own item source.
--   1. No file the game loads hooks or writes C_Container or the old
--      UseContainerItem.
--   2. Setting the module up hooks neither.
--   3. A clam the game locks, then its window: an opening.
--   4. A clam picked up on the cursor is no opening.
--   5. A clam locked and freed again with no window (a bag sort) is no
--      opening: the corpse looted next is the corpse's.
--   6. A lock on a worn item (no bag slot) and a secret slot do nothing.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("baguse_notaint")

--------------------------------------------------------------------------------
-- 1. The files
--------------------------------------------------------------------------------

local root = lfs_cwd .. "/"
local toc = assert(io.open(root .. "Blackthornes_Farmer.toc", "r"))
local bad, files = {}, 0
for line in toc:lines() do
    local path = line:match("^%s*([^#%s][^\r\n]-%.lua)%s*$")
    if path then
        path = path:gsub("\\", "/")
        local file = io.open(root .. path, "r")
        if file then
            files = files + 1
            local text = file:read("*a")
            file:close()
            local number = 0
            for row in (text .. "\n"):gmatch("([^\n]*)\n") do
                number = number + 1
                local code = row:gsub("%-%-.*$", "")
                if code:find("hooksecurefunc%s*,?%s*%(?%s*C_Container")
                    or code:find("hooksecurefunc%s*%(%s*C_Container")
                    or code:find("C_Container%.[%w_]+%s*=[^=]")
                    or code:find("C_Container%s*%[[^%]]+%]%s*=[^=]")
                    or code:find("hooksecurefunc%s*,?%s*%(?%s*\"UseContainerItem\"")
                    or code:find("hooksecurefunc%s*,?%s*%(?%s*\"PickupContainerItem\"") then
                    bad[#bad + 1] = path .. ":" .. number
                end
            end
        end
    end
end
toc:close()
suite.check("the files were read", files > 100, files)
suite.check("no file hooks or writes the bag-use call", #bad == 0, table.concat(bad, ", "))

--------------------------------------------------------------------------------
-- 2. The module, set up the way the game sets it up
--------------------------------------------------------------------------------

local clock = 1000
local ns = env.Load({ ui = true })
local Containers, Tracker, Harvest = ns.Containers, ns.Tracker, ns.Harvest

_G.GetTime = function() return clock end

-- The bags: slot 1 a clam, slot 2 a potion.
local SLOTS = {
    [1] = { itemID = 5524, hyperlink = "|cffffffff|Hitem:5524::|h[Thick-shelled Clam]|h|r", hasLoot = true },
    [2] = { itemID = 118, hyperlink = "|cffffffff|Hitem:118::|h[Minor Healing Potion]|h|r", hasLoot = false },
}
local function UseFromBags() end
_G.C_Container = {
    GetContainerItemInfo = function(_, slot) return SLOTS[slot] end,
    UseContainerItem = UseFromBags,
}
_G.UseContainerItem = UseFromBags

local hooked = {}
local realHook = _G.hooksecurefunc
_G.hooksecurefunc = function(target, name)
    if target == _G.C_Container then
        hooked[#hooked + 1] = "C_Container." .. tostring(name)
    elseif type(target) == "string" then
        hooked[#hooked + 1] = target
    end
end

local cursor
_G.GetCursorInfo = function() return cursor end

Harvest:OnEnable()
Tracker:OnEnable()
ns.Fishing:OnEnable()
ns.Gathering:OnEnable()
Containers:OnEnable()

local function Hooked(name)
    for _, found in ipairs(hooked) do
        if found == name then return true end
    end
    return false
end
suite.check("the bag-use call is not hooked", not Hooked("C_Container.UseContainerItem"),
    table.concat(hooked, ", "))
suite.check("nor the old one", not Hooked("UseContainerItem"), table.concat(hooked, ", "))
suite.check("the call is the game's own still", C_Container.UseContainerItem == UseFromBags
    and _G.UseContainerItem == UseFromBags)

--------------------------------------------------------------------------------
-- 3 to 6. The item lock
--------------------------------------------------------------------------------

local fire = ns.eventFrame:GetScript("OnEvent")

local PEARL = { name = "Iridescent Pearl", id = 5500 }
local MEAT = { name = "Tangy Clam Meat", id = 5504 }
local CLAM = { name = "Thick-shelled Clam", id = 5524 }

local function Open(items)
    env.world.loot = items
    fire(ns.eventFrame, "LOOT_OPENED")
    fire(ns.eventFrame, "LOOT_CLOSED")
end

local function Lock(slot, locked)
    SLOTS[slot].isLocked = locked
    fire(ns.eventFrame, "ITEM_LOCK_CHANGED", 0, slot)
end

local function Opens()
    local clam = Containers:Store()["Thick-shelled Clam"]
    return clam and clam.opens or 0
end

local function Kills()
    local murloc = Tracker:Store()["Bluegill Murloc"]
    return murloc and murloc.kills or 0
end

local corpse = 0
local function Corpse()
    corpse = corpse + 1
    env.world.target = { name = "Bluegill Murloc", level = 21, dead = true,
        guid = "Creature-0-1-2-3-1024-" .. corpse }
end

env.world.zone, env.world.subZone = "Wetlands", "Bluegill Marsh"
_G.GetLootSourceInfo = nil

Corpse()
Open({ CLAM })
suite.check("the murloc is a kill", Kills() == 1, Kills())

-- The clam used: the game locks it, its window opens, then it is freed.
Lock(1, true)
clock = clock + 1
Open({ PEARL, MEAT })
Lock(1, nil)
suite.check("a clam the game locked is an opening", Opens() == 1, Opens())
suite.check("not another kill", Kills() == 1, Kills())
clock = clock + 10

-- A potion drunk holds no loot.
Corpse()
Lock(2, true)
Open({ CLAM })
Lock(2, nil)
suite.check("a potion locked, then a corpse: a kill", Kills() == 2, Kills())
suite.check("and no opening", Opens() == 1, Opens())
clock = clock + 10

-- The clam picked up to move it.
Corpse()
cursor = "item"
Lock(1, true)
Open({ CLAM })
cursor = nil
Lock(1, nil)
suite.check("a clam on the cursor is no opening", Opens() == 1, Opens())
suite.check("the corpse is the corpse's", Kills() == 3, Kills())
clock = clock + 10

-- A bag sort: locked and freed at once, then a corpse looted.
Corpse()
Lock(1, true)
Lock(1, nil)
Open({ CLAM })
suite.check("a clam locked and freed with no window is no opening", Opens() == 1, Opens())
suite.check("the corpse after a bag sort is the corpse's", Kills() == 4, Kills())
clock = clock + 10

-- A worn item's lock names no bag slot; a secret slot is never read.
local fine = pcall(fire, ns.eventFrame, "ITEM_LOCK_CHANGED", 16)
suite.check("a worn item's lock is taken quietly", fine)
fine = pcall(fire, ns.eventFrame, "ITEM_LOCK_CHANGED", env.Secret(0), env.Secret(1))
suite.check("a secret slot is taken quietly", fine)
Corpse()
Open({ CLAM })
suite.check("and neither is an opening", Opens() == 1 and Kills() == 5, Opens() .. " " .. Kills())

-- A second clam opens as the first did.
clock = clock + 10
Lock(1, true)
Open({ PEARL })
Lock(1, nil)
suite.check("the next clam counts too", Opens() == 2, Opens())

_G.hooksecurefunc = realHook
suite.done()
