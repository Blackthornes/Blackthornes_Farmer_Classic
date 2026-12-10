-- Words over the world are outlined, and an outline makes a word wider.
-- Kills & Loot sized its columns from the plain word, so with the mouse off
-- the panel "#16 of 300" showed as "#16 of 3...", "This session" as
-- "This sessi..." and "1 in 123 kills" as "1 in 123 ki...". Words are
-- measured outlined now, so a column fits them with or without the glass.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("outlinewidth")

local ns = env.Load({ ui = true })
local Theme = ns.Theme

-- A label as wide as the game draws it: 6 pixels a character, one more
-- each with an outline.
local ownCreate = Theme.CreateLabel
Theme.CreateLabel = function(...)
    local label = ownCreate(...)
    label.flags = ""
    label.SetFont = function(self, font, size, flags) self.flags = flags or "" end
    label.GetUnboundedStringWidth = function(self)
        local n = #(self._text or "")
        local outlined = type(self.flags) == "string" and self.flags:find("OUTLINE") ~= nil
        return n * 6 + (outlined and n or 0)
    end
    return label
end

for _, text in ipairs({ "#16 of 300", "This session", "1 in 123 kills" }) do
    local n = #text
    suite.check(text .. " is measured as wide as its outline draws it",
        Theme.TextWidth(17, text) >= n * 7, Theme.TextWidth(17, text))
end
Theme.CreateLabel = ownCreate

suite.done()
