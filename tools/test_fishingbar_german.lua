-- Add Lure on a German client, with Nightcrawlers ("Nachtkriecher").
--
-- A player on a German client moved from "Secret" Bait (no skill needed)
-- to Nightcrawlers (Fishing 50) and Add Lure would not put it on: the row
-- stayed grey and did nothing, though the game's own tooltip line said the
-- skill was enough. Classic's lure list greys nothing by skill, so only
-- the skill read is checked here (2026-11-30):
--   3. The skill read skips an empty line (0) and takes the highest of the
--      lines named for Fishing in the client's language.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("fishingbar_german")

local ns = env.Load({ ui = true, locale = "deDE" })
_G.time = _G.time or os.time
local realCreate = _G.CreateFrame
_G.CreateFrame = function(kind, name, parent, template)
    local frame = realCreate(kind, name, parent, template)
    if type(name) == "string" and name:find("^BlackthornesFarmer") then
        frame._attrs = {}
        frame.SetAttribute = function(self, key, value) self._attrs[key] = value end
        frame.GetAttribute = function(self, key) return self._attrs[key] end
    end
    return frame
end

local WHITE = { r = 1, g = 1, b = 1 }
local RED = { r = 1, g = 0.125, b = 0.125 }
local lineColor = WHITE

local bags = { [6530] = 20 }
_G.GetInventoryItemID = function(_, slot) if slot == 16 then return 6256 end end
_G.C_Item = _G.C_Item or {}
_G.C_Item.GetItemInfoInstant = function(id)
    if id == 6256 then return id, "Waffe", "Angelrute", "INVTYPE_2HWEAPON", 132932, 2, 20 end
    return id, "Handwerkswaren", "Teile", "", 134400, 7, 1
end
_G.C_Item.GetItemCount = function(id) return bags[id] or 0 end
_G.C_Item.GetItemNameByID = function(id) if id == 6530 then return "Nachtkriecher" end end
_G.GetWeaponEnchantInfo = function() return false end
_G.InCombatLockdown = function() return false end
_G.ITEM_MIN_SKILL = "Benötigt %s (%d)"
_G.C_TooltipInfo = { GetItemByID = function(id)
    if id == 6530 then
        return { lines = {
            { leftText = "Nachtkriecher", leftColor = WHITE },
            { leftText = "Benötigt Angeln (50)", leftColor = lineColor },
            { leftText = "Benutzen: Befestigt einen Köder an Eurer Angel.", leftColor = { r = 0, g = 1, b = 0 } },
        } }
    end
    return { lines = { { leftText = "?" } } }
end }
_G.C_Spell = { GetSpellName = function(id) if id == 7620 then return "Angeln" end end }

-- The skill lines as a German client lists them: an empty Angeln line
-- before the real one, as a skill shown on its old and new line can be.
local skillLines = {
    { "Berufe", true },
    { "Kürschnerei", false, nil, 120, nil, nil, 150 },
    { "Sekundäre Fertigkeiten", true },
    { "Angeln", false, nil, 0, nil, nil, 0 },
    { "Angeln", false, nil, 87, nil, nil, 150 },
}
_G.GetProfessions, _G.GetProfessionInfo = nil, nil
_G.GetNumSkillLines = function() return #skillLines end
_G.GetSkillLineInfo = function(index) return unpack(skillLines[index]) end

for _, module in ipairs(ns.moduleOrder) do
    if module.OnEnable then module:OnEnable() end
end

local Bar = ns.FishingBar
local GatherToCap = ns.GatherToCap

-- 3. The skill read, in German.
local skill, most = GatherToCap.ReadSkill("Fishing")
suite.check("Angeln is read past its empty line", skill == 87 and most == 150,
    tostring(skill) .. " / " .. tostring(most))

_G.GetNumSkillLines, _G.GetSkillLineInfo, _G.GetLocale, _G.C_Spell = nil, nil, nil, nil
_G.C_TooltipInfo, _G.ITEM_MIN_SKILL = nil, nil
_G.CreateFrame = realCreate

suite.done()
