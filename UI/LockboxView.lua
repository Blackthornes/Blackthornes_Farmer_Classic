-- Blackthornes Farmer -- UI/LockboxView.lua
-- The Grind tab's Lockboxes view (Logic/Lockboxes.lua; the owner said
-- "build it with chest pins", 2026-12-10).
--
-- Camps as gold bands ("Alther's Mill, Redridge Mountains"), then one dark
-- glass row per mob or chest and box: MOB, LEVEL, SKILL, BOX, HOW, YOURS.
-- SKILL is the Lockpicking the box needs in the game's skill colors
-- against yours; a box you can't open yet reads "125, you have 95" and the
-- row is greyed. Nearest your skill first; MOB and LEVEL sort each camp
-- by a click, a third click puts it back. A click points the arrow at the
-- row's spots, as Ore and Herbs do.
--
-- Drawn over the Grind tab's list the way UI/RaresView.lua is, and only
-- while it shows; the rows are laid out again only when a key moves.

local _, ns = ...
local L = ns.L

local LockboxView = ns.NewModule("LockboxView")

local Theme = ns.Theme
local Widgets = ns.Widgets
local Util = ns.Util

LockboxView.ROW_H = 20
LockboxView.HEADING_H = 18
LockboxView.GAP = 8

-- Column widths, left to right; YOURS takes what is left.
LockboxView.COLUMNS = {
    { key = "mob", w = 190 },
    { key = "level", w = 56 },
    { key = "skill", w = 150 },
    { key = "box", w = 200 },
    { key = "how", w = 116 },
    { key = "yours", w = 0 },
}

LockboxView.HEADINGS = {
    mob = L["MOB"], level = L["LEVEL"], skill = L["SKILL"], box = L["BOX"], how = L["HOW"], yours = L["YOURS"],
}

-- The skill colors by Lockboxes.Color's answer.
LockboxView.SKILL_COLORS = {
    orange = "skillOrange", yellow = "skillYellow", green = "skillGreen", grey = "skillGrey", short = "muted",
}

local function Lockboxes() return ns.Lockboxes end

local function Upper(text)
    return (tostring(text or ""):upper():gsub("ä", "Ä"):gsub("ö", "Ö"):gsub("ü", "Ü"))
end

--------------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------------

--- A camp's band: "Alther's Mill, Redridge Mountains".
function LockboxView.CampText(camp)
    return ("%s, %s"):format(camp.label, ns.Spots.Show(camp.zone))
end

--- The texts and colors a row shows, by column.
function LockboxView.RowTexts(row, have)
    local Box = Lockboxes()
    local skill, short = Box.SkillText(row.need, have)
    local tone = Box.Color(row.need, have)
    return {
        mob = row.mob,
        level = Box.LevelText(row),
        skill = skill,
        skillColor = LockboxView.SKILL_COLORS[tone or ""] or "text",
        box = Box.ItemName(row.box) or "--",
        how = Box.HowText(row.how),
        yours = Box.YoursText(row),
        short = short,
    }
end

--- The empty list's words.
function LockboxView.EmptyText(low, high)
    return L.Format("Farmer doesn't know any lockboxes from level %d to %d yet.", low, high)
end

--- A row's hover: its name, where and how many spots, what it gave you,
--- and the click.
function LockboxView.FillTooltip(tooltip, row)
    tooltip:AddLine(row.mob, Theme.Unpack("accent"))
    local place = row.location or ns.Spots.Show(row.zone)
    if row.how == "chest" then
        local spots = #Lockboxes().ChestSpots(row.mob, row.zone)
        if spots > 0 then place = ("%s, %s"):format(place, Util.Plural(spots, L["spot"], L["spots"])) end
    end
    tooltip:AddLine(place, Theme.Unpack("muted"))
    if row.how == "chest" and type(row.items) == "table" then
        local list = {}
        for name, entry in pairs(row.items) do
            list[#list + 1] = { name = name, count = tonumber(type(entry) == "table" and entry.count) or 0 }
        end
        table.sort(list, function(a, b)
            if a.count ~= b.count then return a.count > b.count end
            return a.name < b.name
        end)
        for index, entry in ipairs(list) do
            if index > 5 then break end
            tooltip:AddLine(("%s, %d"):format(entry.name, entry.count), Theme.Unpack("text"))
        end
    end
    tooltip:AddLine(L["Click to point the arrow at your spots."], Theme.Unpack("dim"))
end

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------

function LockboxView:Build(panel)
    if self.frame then return self.frame end
    local frame = CreateFrame("Frame", nil, panel)
    frame:SetPoint("TOPLEFT", 8, -2)
    frame:SetPoint("BOTTOMRIGHT", -8, 26)
    frame:Hide()
    self.frame = frame

    local headings = CreateFrame("Frame", nil, frame)
    headings:SetPoint("TOPLEFT", 0, 0)
    headings:SetPoint("TOPRIGHT", 0, 0)
    headings:SetHeight(self.HEADING_H)
    self.headings = headings

    self.labels = {}
    local x = 8
    for _, column in ipairs(self.COLUMNS) do
        local label = Theme.CreateLabel(headings, "tiny", "heading")
        label:SetText(Upper(self.HEADINGS[column.key]))
        label:SetPoint("LEFT", x, 0)
        if column.w > 0 then label:SetWidth(column.w) end
        self.labels[column.key] = label
        column.x = x
        x = x + column.w + self.GAP
    end

    -- MOB and LEVEL sort each camp; the usual order is nearest your skill.
    local saved = type(ns.db.lockboxColumns) == "table" and ns.db.lockboxColumns or {}
    self.sorter = Widgets.SortableHeadings({ mob = self.labels.mob, level = self.labels.level }, {
        mob = L["Sort each camp's mobs by name."],
        level = L["Sort each camp's mobs by level."],
    }, function(key, ascending)
        ns.db.lockboxColumns = key and { key = key, ascending = ascending } or nil
        LockboxView.key = nil
        LockboxView:Update()
    end, {
        startsLow = { mob = true, level = true },
        key = (saved.key == "mob" or saved.key == "level") and saved.key or nil,
        ascending = saved.ascending,
    })

    local rule = Theme.CreateDivider(frame, "border")
    rule:SetPoint("TOPLEFT", headings, "BOTTOMLEFT", 0, 0)
    rule:SetPoint("TOPRIGHT", headings, "BOTTOMRIGHT", 0, 0)

    local list = Widgets.CreateRowList(frame, {
        rowHeight = self.ROW_H,
        createRow = function(row) LockboxView:CreateRow(row) end,
        updateRow = function(row, data) LockboxView:FillRow(row, data) end,
        onClick = function(data, button)
            if button == "LeftButton" then LockboxView:ShowWay(data) end
        end,
        onEnter = function(row, data)
            if not GameTooltip or data.type ~= "row" then return end
            pcall(GameTooltip.SetOwner, GameTooltip, row, "ANCHOR_RIGHT")
            LockboxView.FillTooltip(GameTooltip, data.row)
            GameTooltip:Show()
        end,
        onLeave = function() if GameTooltip then GameTooltip:Hide() end end,
    })
    list:SetPoint("TOPLEFT", headings, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    self.list = list

    local empty = Theme.CreateLabel(frame, "small", "muted")
    empty:SetPoint("TOPLEFT", headings, "BOTTOMLEFT", 12, -14)
    empty:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
    empty:SetWordWrap(true)
    empty:Hide()
    self.empty = empty
    return frame
end

function LockboxView:CreateRow(row)
    row.band = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.band:SetAllPoints(row)
    row.band:SetColorTexture(Theme.Unpack("header"))
    row.bandStripe = row:CreateTexture(nil, "ARTWORK")
    row.bandStripe:SetPoint("TOPLEFT")
    row.bandStripe:SetPoint("BOTTOMLEFT")
    row.bandStripe:SetWidth(2)
    row.bandStripe:SetColorTexture(Theme.Unpack("accent", 0.8))

    -- The row the arrow follows: a bright gold edge down its left.
    row.active = row:CreateTexture(nil, "OVERLAY", nil, 1)
    row.active:SetPoint("TOPLEFT")
    row.active:SetPoint("BOTTOMLEFT")
    row.active:SetWidth(2)
    row.active:SetColorTexture(Theme.Unpack("accentHi"))

    row.heading = Theme.CreateLabel(row, "small", "accent")
    row.heading:SetPoint("LEFT", 8, 0)
    row.heading:SetPoint("RIGHT", -8, 0)

    row.cells = {}
    for _, column in ipairs(self.COLUMNS) do
        local cell = Theme.CreateLabel(row, "small", "text")
        cell:SetPoint("LEFT", column.x or 8, 0)
        if column.w > 0 then cell:SetWidth(column.w) else cell:SetPoint("RIGHT", -6, 0) end
        row.cells[column.key] = cell
    end
end

--- Is the arrow following this row?
function LockboxView.Followed(row)
    local camp = ns.Arrow and ns.Arrow.grind
    return type(camp) == "table" and camp.lockbox ~= nil and camp.lockbox == LockboxView.RowKey(row)
end

function LockboxView.RowKey(row)
    return ("%s|%s|%s|%s"):format(row.how, row.mob, tostring(row.zone), tostring(row.box))
end

function LockboxView:FillRow(row, data)
    local band = data.type == "camp"
    row.band:SetShown(band)
    row.bandStripe:SetShown(band)
    row.heading:SetShown(band)
    for _, cell in pairs(row.cells) do cell:SetShown(not band) end
    row.active:Hide()
    if band then
        row.heading:SetText(LockboxView.CampText(data.camp))
        return
    end

    local texts = LockboxView.RowTexts(data.row, self.have)
    local followed = LockboxView.Followed(data.row)
    row.active:SetShown(followed)
    if followed then row.stripe:SetColorTexture(Theme.Unpack("glassActive")) end
    for key, cell in pairs(row.cells) do
        cell:SetText(texts[key] or "")
        cell:SetTextColor(Theme.Unpack(texts.short and "muted" or "text"))
    end
    if not texts.short then row.cells.skill:SetTextColor(Theme.Unpack(texts.skillColor)) end
    if texts.level == "--" and not texts.short then row.cells.level:SetTextColor(Theme.Unpack("muted")) end
end

--- Point the arrow at a row's spots.
function LockboxView:ShowWay(data)
    if type(data) ~= "table" or data.type ~= "row" or not ns.Arrow then return end
    local camp = Lockboxes().ArrowCamp(data.row)
    camp.lockbox = LockboxView.RowKey(data.row)
    ns.Arrow:Grind(camp)
    if self.list then self.list:Refresh() end
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

--- Show or hide the view, and the Grind tab's own list under it.
function LockboxView:Toggle(grinding, on)
    if not self.frame then return end
    local wasOn = self.frame:IsShown()
    self.frame:SetShown(on)
    if grinding and (on or wasOn) then
        local listOn = not on and not grinding.routeShown and not grinding.levelUpShown and not grinding.raresShown
        for _, piece in ipairs({ grinding.list, grinding.rule }) do
            if type(piece) == "table" and piece.SetShown then piece:SetShown(listOn) end
        end
        if on then
            for _, label in pairs(type(grinding.headings) == "table" and grinding.headings or {}) do
                if type(label) == "table" and label.Hide then label:Hide() end
            end
            local buttons = type(grinding.sorter) == "table" and grinding.sorter.buttons
            for _, button in pairs(type(buttons) == "table" and buttons or {}) do
                if type(button) == "table" and button.Hide then button:Hide() end
            end
        end
    end
    self.key = nil
end

--- Order a camp's rows by the picked heading, else nearest your skill.
function LockboxView.SortRows(rows, key, ascending)
    if key ~= "mob" and key ~= "level" then return rows end
    table.sort(rows, function(a, b)
        local va, vb
        if key == "mob" then va, vb = a.mob, b.mob else va, vb = a.minLevel or 0, b.minLevel or 0 end
        if va ~= vb then
            if ascending then return va < vb end
            return va > vb
        end
        return a.near < b.near
    end)
    return rows
end

--- The list's rows: each camp's band, then its rows.
function LockboxView.Lines(camps, key, ascending)
    local lines = {}
    for _, camp in ipairs(camps) do
        lines[#lines + 1] = { type = "camp", camp = camp }
        for _, row in ipairs(LockboxView.SortRows(camp.rows, key, ascending)) do
            lines[#lines + 1] = { type = "row", row = row, camp = camp }
        end
    end
    return lines
end

--- Draw the view. Returns the footer's words.
function LockboxView:Update()
    if not (self.frame and self.frame:IsShown()) then return "" end
    local Box = Lockboxes()
    local have = Box.Skill()
    local low, high = ns.Grinding:Range()
    local saved = type(ns.db.lockboxColumns) == "table" and ns.db.lockboxColumns or {}
    local version = (Box.version or 0) + (ns.Gathering.spotsVersion or 0)
        + (ns.Harvest and ns.Harvest.CountCorpses and ns.Harvest:CountCorpses() or 0)
    local key = table.concat({ tostring(have), low, high, tostring(saved.key), tostring(saved.ascending),
        version }, "|")
    local footer = have and L.Format("Your %s: %d.", L["Lockpicking"], have) or ""
    if key == self.key then return footer end
    self.key, self.have = key, have

    local camps = Box:Camps(low, high, have)
    self.camps = camps
    self.list:SetData(LockboxView.Lines(camps, saved.key, saved.ascending), true)
    self.empty:SetShown(#camps == 0)
    self.empty:SetText(#camps == 0 and LockboxView.EmptyText(low, high) or "")
    return footer
end

-- A box's name came in late: the rows on screen take it.
ns.Util.OnRarity("lockboxes", function()
    local list = LockboxView.list
    if LockboxView.frame and LockboxView.frame:IsShown() and list then list:Refresh() end
end)
