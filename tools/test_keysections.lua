-- Key Bindings page sections (a player's report, 2026-12-16): on the game's
-- Key Bindings page every addon key sat in one AddOns list with no name
-- over it, so five rows all read "Open or close the window". The client's
-- page makes one titled section per binding category, titled with the
-- global the category names (or the raw word when none is set), and draws
-- a header="..." line as a blank spacer, never as words.
--
-- What must hold:
--   1. Every key in Bindings.xml sits in this addon's own section.
--   2. The section is titled with the addon's name, not a raw word.
--   3. No blank spacer row from a header line.
--   4. Every row has a name.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("keysections")
env.Load({ ui = true })
local ADDON_NAME = "Blackthornes Farmer"

local function ReadBindings(path)
    local handle = assert(io.open(path, "r"))
    local xml = handle:read("*a")
    handle:close()
    local list = {}
    for attrs in xml:gmatch("<Binding%s+([^>]-)/?>") do
        list[#list + 1] = {
            name = attrs:match('name="([^"]*)"'),
            category = attrs:match('category="([^"]*)"'),
            header = attrs:match('header="([^"]*)"'),
        }
    end
    return list
end

-- The page as the client builds it: a section per category, rows in order.
local function BuildPage(bindings)
    local sections, order = {}, {}
    local function Section(title)
        if not sections[title] then
            sections[title] = {}
            order[#order + 1] = title
        end
        return sections[title]
    end
    for _, b in ipairs(bindings) do
        local title = "Other"
        if b.category then
            local named = _G[b.category]
            title = type(named) == "string" and named or b.category
        end
        local rows = Section(title)
        if b.header then rows[#rows + 1] = { spacer = true } end
        rows[#rows + 1] = { action = b.name, text = _G["BINDING_NAME_" .. b.name] }
    end
    return sections, order
end

local bindings = ReadBindings(lfs_cwd .. "/Bindings.xml")
local sections, order = BuildPage(bindings)

suite.check("Bindings.xml has keys", #bindings > 0, #bindings)
suite.check("1. every key sits in one section", #order == 1, table.concat(order, ", "))
suite.check("2. the section is the addon's name", order[1] == ADDON_NAME, tostring(order[1]))
local spacers, unnamed = 0, {}
for _, row in ipairs(sections[order[1]] or {}) do
    if row.spacer then
        spacers = spacers + 1
    elseif type(row.text) ~= "string" or row.text == "" then
        unnamed[#unnamed + 1] = tostring(row.action)
    end
end
suite.check("3. no blank spacer row", spacers == 0, spacers)
suite.check("4. every row has a name", #unnamed == 0, table.concat(unnamed, ", "))

suite.done()
