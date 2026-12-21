-- Blackthornes Farmer -- UI/Main.lua
-- The window -- a search box, filter chips and a table of results -- plus the
-- minimap button that opens it.
--
-- Results are drawn as columns rather than sentences. A fully researched entry
-- carries a mob, a level band, a landmark, coordinates and a drop rate, and
-- five facts in a sentence is a paragraph nobody scans. In columns your eye
-- goes down the one you care about: the level you can kill, or the best rate.
--
-- Rows are recycled, so a search that matches everything costs the same to
-- draw as one that matches a single item.

local _, ns = ...
local L = ns.L

local UI = ns.NewModule("UI")

-- Farmer's tabs inside the one Blackthornes window (the end of this file).
local FarmerTabs = {}
ns.FarmerTabs = FarmerTabs

local Theme = ns.Theme
local Widgets = ns.Widgets
local Util = ns.Util

-- 660 until the worth column (2026-10-05) added its 58 and a gap.
local WIDTH = 724
-- The tabs hang below the window and the search box sits up beside the
-- portrait now (Titanforged, 2026-10-04), so the window is shorter by what
-- that saved: the lists keep the height they had.
local HEIGHT = 458
local PADDING = 14
local ROW_HEIGHT = 20

-- The row of controls along the top, beside the round portrait that reaches
-- in over the top left corner (UI/Titanforged.lua): where it starts, from
-- the window's left edge and from its top. The Rankings tab lines up its
-- chips on it too.
local HEAD_LEFT = 58
local HEAD_TOP = 26
UI.HEAD_LEFT = HEAD_LEFT
UI.HEAD_TOP = HEAD_TOP

-- The tabs hanging below the window: how far they reach down, and how far
-- in from each corner gem they start.
local TAB_HANG = 28
local TAB_INSET = 34

-- The Rankings tab never draws the window narrower than this either.
UI.BASE_WIDTH = WIDTH

-- Every tab shares one size (the owner, 2026-10-17: the window kept
-- changing width from tab to tab). It is as wide as the widest tab has
-- needed, never narrower than the Grind and Stats tabs' own layouts, and
-- every tab spreads its columns over the room. The widest is kept in
-- `windowWidth` (account wide, never rename it), so it is the same size
-- from the first look next time; Reset window positions lets it go.
-- Most it keeps, so one odd search can't leave the window huge for good.
UI.WIDEST_KEPT = 1600

--- The width every tab draws at: the widest any has needed, at least the
--- Grind and Stats layouts, never wider than the screen.
function UI:WindowWidth()
    local width = math.max(WIDTH, ns.GrindingUI and ns.GrindingUI.WIDTH or 0,
        ns.StatsUI and ns.StatsUI.WIDTH or 0, self.widest or 0,
        tonumber(ns.db and ns.db.windowWidth) or 0, UI.SettingsNeed(1))
    width = math.min(width, UI.WIDEST_KEPT)
    local room = self.ScreenRoom and self:ScreenRoom()
    if room then width = math.max(WIDTH, math.min(width, room)) end
    return math.ceil(width)
end

--- The height every tab draws at: the Stats tab's charts want the most.
function UI:WindowHeight()
    return math.max(HEIGHT, ns.StatsUI and ns.StatsUI.HEIGHT or 0, UI.SettingsNeed(2))
end

--- What the Settings tab needs at least (1 its width, 2 its height), or 0.
function UI.SettingsNeed(index)
    local need = ns.SettingsUI and rawget(ns.SettingsUI, "need")
    return type(need) == "table" and tonumber(need[index]) or 0
end

--- A tab needs this much room: the shared width grows to it (and is kept)
--- if it is more. Returns the shared width, which the tab fills.
function UI:Claim(width)
    width = tonumber(width)
    if width and width > (self.widest or 0) then
        self.widest = math.min(math.ceil(width), UI.WIDEST_KEPT)
        if ns.db and self.widest > (tonumber(ns.db.windowWidth) or 0) then
            ns.db.windowWidth = self.widest
        end
    end
    return self:WindowWidth()
end

--- Size the window to the shared width and height.
function UI:ApplySize()
    if not self.frame then return end
    -- Inside the one window it fills the area, which grows instead.
    if FarmerTabs.area then
        FarmerTabs:Grow()
        return
    end
    local width, height = self:WindowWidth(), self:WindowHeight()
    if self.frame:GetWidth() ~= width then
        self.frame:SetWidth(width)
        -- Settings stays flush with the window's right end.
        if self.tabStrip and self.tabStrip.SetRoom then self.tabStrip:SetRoom(width - 2 * TAB_INSET) end
    end
    if self.frame:GetHeight() ~= height then self.frame:SetHeight(height) end
end

-- The window's tabs, left to right.
local TABS = {
    { key = "search", text = L["Search"] },
    { key = "rankings", text = L["Rankings"] },
    { key = "grind", text = L["Grind"] },
    -- Saved Farms (Logic/SavedFarms.lua), only while ticked in Settings.
    { key = "farms", text = L["Farms"], shown = function()
        return ns.SavedFarms ~= nil and ns.SavedFarms.On()
    end },
    { key = "stats", text = L["Stats"] },
    -- Always last, on the right (the owner, 2026-10-27: "Last tab on bottom
    -- right will always be settings"). It opens Settings in the window's
    -- place, at the same size (UI/Settings.lua).
    { key = "settings", text = L["Settings"], right = true },
}

--- The tabs, for Settings to hang the same ones under itself.
function UI.Tabs() return TABS end

--- Saved Farms was ticked or unticked: the Farms tab comes or goes on the
--- window's tabs and Settings' (the window leaves it if it showed).
function UI:RefreshTabs()
    if self.tabStrip and self.tabStrip.Relayout then self.tabStrip:Relayout() end
    local settings = ns.SettingsUI and rawget(ns.SettingsUI, "tabStrip")
    if settings and settings.Relayout then settings:Relayout() end
    if self.tab == "farms" and not (ns.SavedFarms and ns.SavedFarms.On()) and self.frame then
        self:ShowTab("search")
    end
    if ns.SavedFarmsUI then pcall(ns.SavedFarmsUI.PlaceSearchStrip, ns.SavedFarmsUI) end
end
UI.TAB_INSET = TAB_INSET

-- Column widths, left to right, at their narrowest. The source, where and
-- drop columns widen to fit what a search turns up, and the window with them:
-- the game's font runs wider than widths picked by eye, and names were being
-- cut off. The last slot held Forever's badge; on Classic Era it stays empty
-- and narrow.
-- The map slot holds a mob's Map button (Show on Map), only while the kill
-- heat map is on the world map; otherwise it takes no room at all.
local COLUMN_ORDER = { "kind", "name", "where", "level", "drop", "value", "badge", "map" }
local BASE_WIDTH = { kind = 40, name = 170, where = 196, level = 46, drop = 110, value = 58, badge = 8, map = 0 }
local MAP_BUTTON_WIDTH = 40
-- Save Farm on an item heading (Saved Farms), as wide as its words.
UI.SAVE_FARM_WIDTH = math.max(64, math.ceil(Theme.TextWidth("small", L["Save Farm"]) or 0) + 18)
-- Where has room for the longest place in the data (a zone, a landmark and
-- coordinates) in the game's font; at 400 it cut 47 of them off.
local MAX_WIDTH = { name = 320, where = 520, drop = 220, value = 140 }
local COLUMN_GAP = 6

local DROP_BAR_WIDTH = 46

-- A row is this much narrower than the window: the window's padding, the
-- list's inset in its panel, and the scrollbar beside the rows.
local ROW_INSET = PADDING * 2 + 16 + 14

-- A note sits indented under its item's heading.
local NOTE_INDENT = "     "

-- A zone's heading (By zone) sits under its item's, a little further in.
local ZONE_INDENT = "    "

local function ZoneCount(count)
    return count == 1 and L["1 spot"] or L.Format("%d spots", count)
end

-- How bright the glow round the window sits; it flares brighter as the
-- window opens (Motion:Open). A touch brighter than it was, to read round
-- the gold rim, as Tradeskills' window does.
local HALO_REST = 0.14

--- Column left edges and widths, measured from the list's left edge, for the
--- given widths (any not given are at their narrowest).
local function Columns(widths)
    local columns, x = {}, 0

    for _, key in ipairs(COLUMN_ORDER) do
        local w = widths and widths[key] or BASE_WIDTH[key]
        columns[key] = { x = x, w = w }
        if w > 0 then x = x + w + COLUMN_GAP end
    end

    -- How much wider than the narrowest layout, for the window to grow by.
    columns.extra = x - COLUMN_GAP - (WIDTH - 60)

    return columns
end

local COLUMN = Columns()

--------------------------------------------------------------------------------
-- Colour helpers
--------------------------------------------------------------------------------

--- Level text coloured the way the game colours a target: can I kill this?
-- Falls back to plain text before the player's level is known, which is the
-- case in tests and for a moment at login.
local function DifficultyColor(level)
    -- Read in a pcall, as every client value is.
    local player = 0
    if UnitLevel then
        local ok, value = pcall(UnitLevel, "player")
        player = ok and ns.Harvest.ReadableNumber(value) or 0
    end
    if not level or player <= 0 then return Theme.Unpack("text") end

    local difference = level - player

    if difference >= 5 then return 1.00, 0.35, 0.35 end
    if difference >= 3 then return 1.00, 0.60, 0.30 end
    if difference >= -2 then return 1.00, 0.88, 0.35 end
    if difference >= -7 then return 0.45, 0.88, 0.45 end

    return 0.60, 0.62, 0.66
end

-- The goals panel's Where? list colours its levels the same way.
UI.DifficultyColor = DifficultyColor

-- Each kind of source has its own colour on its tag, so a column of them
-- reads at a glance: red for mobs, green for herbs, copper for ore, blue for
-- fishing.
local KIND_COLORS = {
    mob       = { 0.94, 0.42, 0.36 },
    node      = { 0.90, 0.62, 0.36 },
    herb      = { 0.36, 0.86, 0.52 },
    skinning  = { 0.80, 0.60, 0.40 },
    fishing   = { 0.40, 0.72, 1.00 },
    container = { 0.86, 0.72, 0.38 },
    vendor    = { 0.74, 0.76, 0.82 },
    quest     = { 1.00, 0.84, 0.30 },
}
UI.KIND_COLORS = KIND_COLORS

--- A drop rate worth crossing a continent for should look different from one
-- that is barely worth the trip.
local function DropColor(chance)
    if chance >= 40 then return Theme.Unpack("good") end
    if chance >= 25 then return Theme.Unpack("accent") end
    return Theme.Unpack("muted")
end
UI.DropColor = DropColor

--------------------------------------------------------------------------------
-- Construction
--------------------------------------------------------------------------------

function UI:Build()
    if self.frame then return self.frame end

    self.filterKind = nil
    self.collapsed = {}

    local frame = CreateFrame("Frame", "BlackthornesFarmerFrame", UIParent)
    frame:SetSize(self:WindowWidth(), self:WindowHeight())
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")

    Theme.Fill(frame, "window")

    -- The house frame: the game's own window shape, a gold rim with corner
    -- gems, the pick in a round portrait, the name on a plate and a red
    -- close gem (UI/Titanforged.lua).
    if ns.Titanforged then
        local trim = ns.Titanforged:Dress(frame, {
            title = "Blackthornes Farmer",
            portrait = true,
            close = function() UI:Hide() end,
        })
        self.trim = trim

        -- Kept on the screen whole: the portrait and plate reach out past
        -- the top left, and the tabs hang below.
        local left, right, top = ns.Titanforged.Reach(trim)
        if frame.SetClampRectInsets then
            pcall(frame.SetClampRectInsets, frame, -left, right, top, -TAB_HANG)
        end
    else
        Theme.Border(frame, "borderLit")
    end

    -- The house's neon edge: a soft gold glow round the window that flares
    -- as it opens and settles.
    Theme.Halo(frame, 12, HALO_REST)

    -- The fold gem beside the close gem folds the window down to its plate
    -- (UI/FoldWindow.lua, a player asked, 2026-10-24).
    if ns.FoldWindow then
        ns.FoldWindow:Add(frame, { onToggle = function(folded)
            if ns.GoalsUI then ns.GoalsUI:CheckPicker() end
            if not folded then UI:Refresh() end
        end })
    end

    frame:SetScript("OnDragStart", function(self)
        -- Land an opening still running, or it would pull the window back.
        ns.Motion:Stop(self, "open", true)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        UI:SavePosition()
    end)

    -- Escape closes it, like the game's own windows. Listed here rather
    -- than taking the keyboard: SetPropagateKeyboardInput is protected in
    -- combat on this engine, so a window that called it on every key press
    -- put "Interface action failed because of an AddOn" on screen whenever
    -- it was open in a fight.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "BlackthornesFarmerFrame")
    end

    -- A goal picker opened from a result closes with the window, however it
    -- was closed (Escape, the close gem, the minimap button).
    frame:HookScript("OnHide", function()
        if ns.GoalsUI then ns.GoalsUI:CheckPicker() end
        FarmerTabs:Closed(frame)
    end)
    -- It also stays outside the window's edge as the window widens or narrows.
    frame:HookScript("OnSizeChanged", function()
        if ns.GoalsUI then ns.GoalsUI:CheckPicker() end
    end)

    self.frame = frame
    self:ApplyScale()

    -- The house size grip under the bottom right corner, right of the tabs
    -- (Widgets.CreateSizeGrip): the same size Settings' Search window size
    -- sets, `windowScale`.
    local below = 0
    if self.trim and ns.Titanforged and ns.Titanforged.Reach then
        local _, _, _, bottom = ns.Titanforged.Reach(self.trim)
        if type(bottom) == "number" then below = bottom end
    end
    self.sizeGrip = Widgets.CreateSizeGrip(frame, {
        below = below,
        get = function() return ns.db and ns.db.windowScale end,
        save = function(percent) if ns.db then ns.db.windowScale = percent end end,
        done = function() UI:Resized() end,
    })

    self:BuildHeader()
    self:BuildBody()

    if ns.RankingsUI then
        self.rankingsView = ns.RankingsUI:Build(frame)
    end
    if ns.GrindingUI then
        self.grindView = ns.GrindingUI:Build(frame)
    end
    if ns.StatsUI then
        self.statsView = ns.StatsUI:Build(frame)
    end
    if ns.SavedFarmsUI then
        self.farmsView = ns.SavedFarmsUI:Build(frame)
        -- The Last Farm strip over the Search results, when it shows.
        pcall(ns.SavedFarmsUI.PlaceSearchStrip, ns.SavedFarmsUI)
    end

    self.tab = "search"
    self.tabStrip:Select("search")

    frame:Hide()
    return frame
end

function UI:BuildHeader()
    local frame = self.frame

    -- The window's name is on the plate across the top edge and the close
    -- gem sits on the top right corner (UI/Titanforged.lua), so the top row
    -- holds the search box (or the Rankings chips), clear of the portrait on
    -- the left. Settings is the last tab below the window.
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", HEAD_LEFT, -HEAD_TOP)
    header:SetPoint("TOPRIGHT", -PADDING, -HEAD_TOP)
    header:SetHeight(24)

    -- Hung below the window, as the game's own windows wear their tabs. The
    -- one showing reaches up over the rim and joins the window, and a gold
    -- line slides along the tabs' feet to the one picked.
    local strip = Widgets.CreateTabStrip(frame, TABS, function(key)
        UI:ShowTab(key)
    end, { width = WIDTH - 2 * TAB_INSET, hanging = true })
    strip:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", TAB_INSET, 0)
    self.tabStrip = strip

    self.tabs = {}
    for _, tab in ipairs(strip.tabs) do self.tabs[tab.key] = tab end

    self.header = header
end

function UI:BuildBody()
    -- Everything below the header belongs to the Search tab, so choosing
    -- another tab hides it in one go.
    local frame = CreateFrame("Frame", nil, self.frame)
    frame:SetAllPoints(self.frame)
    self.searchView = frame

    local search = Widgets.CreateSearchBox(frame,
        L["an item, a zone, a mob, or a place"],
        function(text) UI:Search(text, true) end)

    -- Up in the top row, beside the portrait.
    search:SetPoint("TOPLEFT", HEAD_LEFT, -HEAD_TOP)
    search:SetPoint("TOPRIGHT", -PADDING, -HEAD_TOP)
    self.searchBox = search

    -- Names that match show under the box as you type (UI/SearchSuggest.lua).
    if ns.SuggestUI then
        ns.SuggestUI:Attach(search, function(name) UI:Search(name) end)
    end

    -- Filter chips sit between the box and the results, showing only the kinds
    -- the current search actually turned up. Across the whole window, below
    -- the portrait.
    local filters = CreateFrame("Frame", nil, frame)
    filters:SetPoint("TOPLEFT", PADDING, -(HEAD_TOP + 24 + 8))
    filters:SetPoint("TOPRIGHT", -PADDING, -(HEAD_TOP + 24 + 8))
    filters:SetHeight(18)
    self.filters = filters
    self.chips = {}

    -- Section each item's spots by zone (a player's request, 2026-10-05).
    -- A toggle on the right of the chip row, kept in `searchByZone`.
    local byZone = Widgets.CreateChip(filters, L["BY ZONE"], function(clicked)
        if ns.db then ns.db.searchByZone = not (ns.db.searchByZone == true) end
        clicked:SetSelected(ns.db and ns.db.searchByZone == true)
        UI:Render()
    end)
    byZone:SetPoint("RIGHT", filters, "RIGHT", 0, 0)
    byZone:SetWidth(math.max(64, Theme.TextWidth("tiny", L["BY ZONE"]) + 22))
    byZone:SetSelected(ns.db and ns.db.searchByZone == true)
    byZone:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["Group each item's spots by zone"], 1, 1, 1)
        GameTooltip:Show()
    end)
    byZone:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    self.byZoneChip = byZone

    local summary = Theme.CreateLabel(frame, "small", "muted", "RIGHT")
    summary:SetPoint("LEFT", filters, "LEFT", 8, 0)
    summary:SetPoint("RIGHT", byZone, "LEFT", -8, 0)
    self.summary = summary

    local panel = Theme.CreatePanel(frame, "panel", "border")
    panel:SetPoint("TOPLEFT", filters, "BOTTOMLEFT", 0, -8)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PADDING, 36)
    -- Sunk into the window, as the game's inset panels sit (Titanforged).
    if Theme.Recess then Theme.Recess(panel) end
    self.panel = panel

    self:BuildColumnHeadings()

    local list = Widgets.CreateRowList(panel, {
        rowHeight = ROW_HEIGHT,
        createRow = function(row) UI:CreateRow(row) end,
        updateRow = function(row, data, index) UI:UpdateRow(row, data, index) end,
        onClick = function(data, button) UI:OnRowClick(data, button) end,
        onEnter = function(row) UI:ShowValueTooltip(row) end,
        onLeave = function() if GameTooltip then GameTooltip:Hide() end end,
        -- The colour of the well the rows sit in.
        fadeKey = "well",
        -- Scrolled or redrawn: a goal picker open beside a row that now
        -- shows something else closes.
        onRefresh = function() if ns.GoalsUI then ns.GoalsUI:CheckPicker() end end,
    })

    list:SetPoint("TOPLEFT", 8, -24)
    list:SetPoint("BOTTOMRIGHT", -8, 8)
    self.list = list

    -- The installed version, small and faint in the bottom right corner, so
    -- a player can see at a glance which one they run. The footers on every
    -- tab stop short of it. On the window itself, not the Search tab's
    -- view, or the other tabs hid it with the search.
    local version = Theme.CreateLabel(self.frame, "tiny", "dim", "RIGHT")
    version:SetPoint("BOTTOMRIGHT", -PADDING, 6)
    version:SetHeight(26)
    version:SetJustifyV("MIDDLE")
    version:SetText(ns.VersionLabel())
    self.versionLabel = version
    UI.VERSION_ROOM = Theme.TextWidth("tiny", ns.VersionLabel()) + 10

    local footer = Theme.CreateLabel(frame, "tiny", "dim")
    footer:SetPoint("BOTTOMLEFT", PADDING, 6)
    footer:SetPoint("BOTTOMRIGHT", -(PADDING + UI.VERSION_ROOM), 6)
    -- Two lines if it needs them, rather than cut off.
    footer:SetHeight(26)
    footer:SetWordWrap(true)
    footer:SetJustifyV("MIDDLE")
    -- No help line here (2026-10-29): it is the last line of a spot's hover.
    footer:SetText("")
    self.footer = footer

    self:BuildEmpty()
end

--- What the results panel shows before you have typed anything: what to
--- type, and a few materials that suit your level to start from.
function UI:BuildEmpty()
    local empty = CreateFrame("Frame", nil, self.panel)
    empty:SetPoint("TOPLEFT", 8, -24)
    empty:SetPoint("BOTTOMRIGHT", -8, 8)
    self.empty = empty

    local icon = empty:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOP", 0, -40)
    icon:SetTexture([[Interface\Icons\Trade_Mining]])
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetAlpha(0.85)
    self.emptyIcon = icon

    -- A gold ring round the icon, drawn as its own small frame so the
    -- border helper has something to wrap.
    local ring = CreateFrame("Frame", nil, empty)
    ring:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2)
    ring:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
    Theme.Border(ring, "accent", 0.6)

    -- In gold, as every heading in the house is.
    local line = Theme.CreateLabel(empty, "large", "accent", "CENTER")
    line:SetPoint("TOP", icon, "BOTTOM", 0, -14)
    line:SetText(L["Search for something to farm"])
    self.emptyLine = line

    local hint = Theme.CreateLabel(empty, "small", "muted", "CENTER")
    hint:SetPoint("TOP", line, "BOTTOM", 0, -6)
    hint:SetText(L["Type an item, a zone, a mob or a place."])

    local caption = Theme.CreateLabel(empty, "tiny", "dim", "CENTER")
    caption:SetPoint("TOP", hint, "BOTTOM", 0, -22)
    self.emptyCaption = caption

    self.suggestRow = CreateFrame("Frame", nil, empty)
    self.suggestRow:SetHeight(20)
    self.suggestRow:SetPoint("TOP", caption, "BOTTOM", 0, -8)
    self.suggestChips = {}

    empty:Hide()
end

--- Fill the empty panel's suggestions for the player's level, and bring it in.
function UI:ShowEmpty()
    local empty = self.empty
    if not empty then return end

    -- Read in a pcall, as every client value is: inside an instance the
    -- client can hand back one that raises when touched.
    local level = 0
    if UnitLevel then
        local ok, value = pcall(UnitLevel, "player")
        level = ok and ns.Harvest.ReadableNumber(value) or 0
    end
    local picks = level > 0 and ns.Search:ForLevel(level) or {}

    for _, chip in ipairs(self.suggestChips) do chip:Hide() end
    self.emptyWaiting = {}
    self:WatchEmptyNames()

    local total = 0
    for index, item in ipairs(picks) do
        local chip = self.suggestChips[index]
        if not chip then
            chip = Widgets.CreateButton(self.suggestRow, "", function(clicked)
                UI:Search(clicked.itemName)
            end, { height = 20, width = 60 })
            chip.icon = Theme.CreateItemIcon(chip, 14)
            chip.icon:SetPoint("LEFT", 5, 0)
            chip.label:ClearAllPoints()
            chip.label:SetPoint("LEFT", chip.icon, "RIGHT", 5, 0)
            self.suggestChips[index] = chip
        end

        -- The client's own name, so a German client reads "Leinenstoff".
        -- One it has not loaded yet shows the data's name until it comes in.
        local shown = ns.DB:ShowName(item)
        if not ns.DB:HasShownName(item) then self.emptyWaiting[item.id] = true end
        chip.itemName = shown
        chip:SetText(shown)
        chip:SetWidth(Theme.TextWidth("small", shown) + 32)
        Theme.SetItemIcon(chip.icon, item.id)

        chip:ClearAllPoints()
        chip:SetPoint("LEFT", self.suggestRow, "LEFT", total, 0)
        chip:Show()
        total = total + chip:GetWidth() + 6
    end

    self.suggestRow:SetWidth(math.max(1, total - 6))
    self.emptyCaption:SetText(#picks > 0 and L.Format("GOOD AT LEVEL %d", level) or "")
    self.suggestRow:SetShown(#picks > 0)

    if not empty:IsShown() then
        empty:Show()
        ns.Motion:Run(empty, "fade", 0.25, function(p) empty:SetAlpha(p) end)
    end
end

--- Draw the suggestions again once the client names one that was still
--- loading. Only while the empty panel shows; only for those items.
function UI:WatchEmptyNames()
    if self.watchingEmptyNames then return end
    self.watchingEmptyNames = true
    ns.RegisterEvent(self, "GET_ITEM_INFO_RECEIVED", function(_, _, itemID)
        local waiting = UI.emptyWaiting
        local id = ns.Harvest and ns.Harvest.ReadableNumber(itemID)
        if not (id and waiting and waiting[id]) then return end
        if not (UI.empty and UI.empty:IsShown()) then return end
        waiting[id] = nil
        UI:ShowEmpty()
    end)
end

function UI:PlaceHeadings()
    for key, label in pairs(self.headings) do
        local column = self.columns[key]
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", 8 + column.x, -8)
        label:SetWidth(column.w)
    end
end

--- Row `row`'s columns where the current layout puts them.
function UI:PlaceRow(row)
    local columns = self.columns or COLUMN
    if row.layout == columns then return end
    row.layout = columns

    local function Place(region, column, offset, width)
        region:ClearAllPoints()
        region:SetPoint("LEFT", column.x + (offset or 0), 0)
        if width then region:SetWidth(width) end
    end

    Place(row.kindChip, columns.kind)
    row.kindChip:SetWidth(columns.kind.w - 6)
    Place(row.kind, columns.kind, 0, columns.kind.w - 6)
    Place(row.name, columns.name, 0, columns.name.w)
    Place(row.where, columns.where, 0, columns.where.w)
    Place(row.level, columns.level, 0, columns.level.w)
    Place(row.dropTrack, columns.drop)
    Place(row.dropFill, columns.drop)
    Place(row.drop, columns.drop, DROP_BAR_WIDTH + 6, columns.drop.w - DROP_BAR_WIDTH - 6)
    Place(row.value, columns.value, 0, columns.value.w)
    Place(row.badge, columns.badge, 0, columns.badge.w)
end

--- The text a source row shows in each column that can grow.
local function SourceTexts(source)
    local where = ns.DB:WhereText(source)

    return source.name or source.requires or ns.DB:KindLabel(source.kind),
        where and (ns.Spots.Show(source.zone) .. Util.Colored("dim", " / ") .. where) or ns.Spots.Show(source.zone),
        not source.chance and (source.dropText
            or (source.requires and source.name and source.requires)) or nil
end

--- Widen the columns, and the window, to fit these rows; never narrower
--- than the base layout.
function UI:FitColumns(rows)
    local widths = { kind = BASE_WIDTH.kind, name = BASE_WIDTH.name, where = BASE_WIDTH.where,
        drop = BASE_WIDTH.drop, value = BASE_WIDTH.value, badge = BASE_WIDTH.badge, map = 0 }
    local note = 0

    for _, row in ipairs(rows) do
        if row.type == "source" then
            local name, where, drop = SourceTexts(row.source)
            -- The kind's tag, in capitals, fits its chip: "QUEST" was "QU...".
            widths.kind = math.max(widths.kind,
                Theme.TextWidth("tiny", ns.DB:KindTag(row.source.kind)) + 14)
            widths.name = math.max(widths.name, Theme.TextWidth("small", name) + 8)
            widths.where = math.max(widths.where, Theme.TextWidth("small", where) + 8)
            if drop then
                widths.drop = math.max(widths.drop,
                    Theme.TextWidth("small", drop) + DROP_BAR_WIDTH + 12)
            end
            local worth = self:WorthText(row.source)
            if worth then
                widths.value = math.max(widths.value, Theme.TextWidth("small", worth) + 6)
            end
            if UI.MapsMob(row.source) then widths.map = MAP_BUTTON_WIDTH end
        elseif row.type == "zone" then
            -- A zone's heading takes the where column's room and more; it
            -- only needs not to run past the row.
            note = math.max(note, Theme.TextWidth("small", ZONE_INDENT .. ns.Spots.Show(row.zone) .. "  " .. ZoneCount(row.count)) + 4)
        elseif row.type == "note" then
            -- A note is one line across the whole row.
            note = math.max(note, Theme.TextWidth("small", NOTE_INDENT .. row.text) + 4)
        end
    end

    for key, most in pairs(MAX_WIDTH) do
        widths[key] = math.min(most, math.ceil(widths[key]))
    end

    -- A note longer than the row widens the window too: the where column
    -- takes the extra room, up to its cap.
    local short = note - (WIDTH - ROW_INSET + Columns(widths).extra)
    if short > 0 then
        widths.where = math.min(MAX_WIDTH.where, widths.where + short)
    end

    -- Never wider than the screen: on a small screen, or with the window
    -- scaled up, the widest columns give back room (their text ends in
    -- "...") before the close button goes off the edge.
    local room = self:ScreenRoom()
    if room then
        local over = (WIDTH + Columns(widths).extra) - room
        for _, key in ipairs({ "where", "name", "drop", "value" }) do
            if over <= 0 then break end
            local give = math.min(over, widths[key] - BASE_WIDTH[key])
            if give > 0 then
                widths[key] = widths[key] - give
                over = over - give
            end
        end
    end

    -- Every tab shares one width: the room past what the columns need goes
    -- to the source and where columns, so nothing sits empty at the right.
    local shared = self:Claim(WIDTH + Columns(widths).extra)
    local spare = shared - (WIDTH + Columns(widths).extra)
    if spare > 0 then
        local half = math.floor(spare / 2)
        widths.name = widths.name + half
        widths.where = widths.where + (spare - half)
    end

    local current = self.columns or COLUMN
    if current.kind.w == widths.kind and current.name.w == widths.name and current.where.w == widths.where
        and current.drop.w == widths.drop and current.value.w == widths.value
        and current.badge.w == widths.badge and current.map.w == widths.map then
        return
    end

    self.columns = Columns(widths)
    self:PlaceHeadings()

    if self.tab ~= "rankings" and self.tab ~= "grind" and self.tab ~= "stats" and self.tab ~= "farms" then
        self:ApplySize()
    end
end

--- How wide the window can be and still fit on screen, in its own units;
--- nil before the screen's size is known.
function UI:ScreenRoom()
    local ok, width, scale = pcall(function()
        return UIParent:GetWidth(), self.frame and self.frame:GetScale() or 1
    end)
    if not (ok and type(width) == "number" and width > 0 and type(scale) == "number" and scale > 0) then
        return nil
    end
    return math.floor(width / scale) - 40
end

function UI:BuildColumnHeadings()
    local panel = self.panel

    self.headings = {}

    local function Heading(key, text, justify)
        local label = Theme.CreateLabel(panel, "tiny", "dim", justify)
        label:SetText(text)
        self.headings[key] = label
    end

    Heading("kind", "")
    Heading("name", L["SOURCE"])
    Heading("where", L["WHERE"])
    Heading("level", L["LEVEL"])
    Heading("drop", L["DROP"])
    Heading("value", L["PER KILL"])

    self.columns = COLUMN
    self:PlaceHeadings()

    -- Click a heading to sort each item's spots by it (a player's request,
    -- 2026-10-05), as Tradeskills' lists sort. Kept for the next search and
    -- the next session in `searchSort`.
    local saved = ns.db and type(ns.db.searchSort) == "table" and ns.db.searchSort or {}
    self.sorter = Widgets.SortableHeadings(self.headings, {
        name = L["Sort by name, A to Z."],
        where = L["Closest to you first: your zone, then zones nearest your level."],
        level = L["Sort by level, lowest first."],
        drop = L["Sort by drop rate, best first."],
        value = L["Sort by worth per kill, best first."],
    }, function(key, ascending)
        if ns.db then ns.db.searchSort = { key = key, ascending = ascending } end
        UI:Render()
    end, {
        startsLow = ns.Search.SORT_STARTS_LOW,
        key = ns.Search.SORT_KEYS[saved.key] and saved.key or nil,
        ascending = saved.ascending,
    })

    local rule = Theme.CreateDivider(panel, "border")
    rule:SetPoint("TOPLEFT", 8, -20)
    rule:SetPoint("TOPRIGHT", -8, -20)
end

--------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------

--- What a kill of a spot's mob is worth, in coin colours: "~" in front for
--- an estimate from the database's rates. Nil for anything with no worth.
function UI:WorthText(source)
    local worth, sure = ns.Search:Worth(source, self.worthCache)
    if not worth then return nil end
    local coins = ns.Value.Coins(worth)
    if sure == 2 then return coins end
    return Util.Colored("dim", "~") .. coins
end

--- Hovering a mob's row says what a kill is worth, priced by Tradeskills.
-- Only a mob's: "open water" has catches with rates too, but nothing to kill.
-- A source with no kind is a mob, as the database reads it.
function UI:ShowValueTooltip(row)
    local data = row and row.data
    if not (data and data.type == "source" and data.source.name
        and (data.source.kind or "mob") == "mob") then
        return
    end

    -- A mob killed in more than one zone: this row's zone's line.
    local key = data.source.name
    if ns.Tracker then key = ns.Tracker:KeyFor(key, data.source.zone) end
    self:ShowMobTooltip(row, key)
end

--- What a kill of `mobName` is worth and what makes it up, beside `owner`.
--- Shows nothing for a mob with no value.
--- `colored` names the drops in their rarity colour (Rankings and Grind);
--- the search window keeps its own look (the owner, 2026-10-18).
--- `entry`, when given, is a Rankings entry whose worth (one with Uncommon
--- and better drops left out, say) is shown instead of the mob's own.
function UI:ShowMobTooltip(owner, mobName, colored, entry)
    if not (GameTooltip and ns.Value) then return end

    local worth, details
    if entry and entry.value and entry.details then
        worth, details = entry.value, entry.details
    else
        worth, details = ns.Value:ForMob(mobName)
    end
    if not worth then return end

    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.Tracker and ns.Tracker.ShowKey(mobName) or mobName)
    GameTooltip:AddLine(L.Format("Worth about %s a kill", ns.Value.Coins(worth)),
        Theme.Unpack("good"))

    for index = 1, math.min(#details.priced, 4) do
        local entry = details.priced[index]
        GameTooltip:AddLine(("  %s  %s"):format(colored and Util.ColorItem(entry.name, entry.id) or entry.name, ns.Value.Coins(entry.perKill)),
            Theme.Unpack("muted"))
    end

    -- A Rankings estimate has your coin for mobs of its level in it.
    local coin = details.basis ~= "tally" and tonumber(details.coin) or 0
    if coin > 0 then
        GameTooltip:AddLine(("  %s  %s"):format(L["Coin"], ns.Value.Coins(coin)), Theme.Unpack("muted"))
    end
    local note
    if details.basis == "tally" then
        note = L.Format("From your %d kills.", details.kills)
    elseif coin > 0 then
        note = L["From the usual drop rates plus your coin at that level."]
    else
        note = L["A guess from known drop rates. Coin not counted."]
    end
    GameTooltip:AddLine(note, Theme.Unpack("muted"))
    GameTooltip:Show()
end

function UI:CreateRow(row)
    -- An item heading: full width on a band of its own, with the item's
    -- icon, so it reads as a break in the list.
    row.band = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.band:SetAllPoints(row)
    row.band:SetColorTexture(Theme.Unpack("header"))

    -- A gold wash fading across the band from its stripe, the house glow.
    row.bandGlow = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.bandGlow:SetAllPoints(row)
    row.bandGlow:SetColorTexture(1, 1, 1, 1)
    do
        local r, g, b = Theme.Unpack("accent")
        local ok = type(CreateColor) == "function" and pcall(row.bandGlow.SetGradient, row.bandGlow,
            "HORIZONTAL", CreateColor(r, g, b, 0.16), CreateColor(r, g, b, 0))
        if not ok then row.bandGlow:SetColorTexture(r, g, b, 0.05) end
    end
    row.bandGlow:Hide()

    row.bandStripe = row:CreateTexture(nil, "ARTWORK")
    row.bandStripe:SetPoint("TOPLEFT")
    row.bandStripe:SetPoint("BOTTOMLEFT")
    row.bandStripe:SetWidth(2)
    row.bandStripe:SetColorTexture(Theme.Unpack("accent", 0.8))

    row.fold = Theme.CreateLabel(row, "small", "muted", "CENTER")
    row.fold:SetPoint("LEFT", 4, 0)
    row.fold:SetWidth(10)

    row.itemIcon = Theme.CreateItemIcon(row, 16)
    row.itemIcon:SetPoint("LEFT", 16, 0)

    row.heading = Theme.CreateLabel(row, "small", "accent")
    row.heading:SetPoint("LEFT", 2, 0)
    row.heading:SetPoint("RIGHT", -64, 0)

    -- Set a gathering goal for the item (UI/Goals.lua).
    row.goal = Widgets.CreateButton(row, L["Goal"], function(self)
        local data = row.data
        if data and data.type == "item" and ns.GoalsUI then
            local name = data.item.name
            ns.GoalsUI:OpenPicker(name, self, function()
                local now = row.data
                return row:IsShown() and UI.frame and UI.frame:IsShown()
                    and now and now.type == "item" and now.item.name == name
            end, UI.frame)
        end
    end, { width = 44, height = 15 })
    row.goal:SetPoint("RIGHT", -2, 0)
    row.goal:Hide()

    -- Save Farm (UI/SavedFarms.lua), right of Goal while Saved Farms is on.
    row.saveFarm = Widgets.CreateButton(row, L["Save Farm"], function()
        local data = row.data
        if data and data.type == "item" and ns.SavedFarmsUI then
            ns.SavedFarmsUI:SaveItem(data.item.name)
        end
    end, { width = UI.SAVE_FARM_WIDTH, height = 15, primary = true })
    row.saveFarm:SetPoint("RIGHT", -2, 0)
    row.saveFarm:Hide()

    -- Show on Map: the kill heat map's glow for this mob or item.
    row.map = Widgets.CreateButton(row, L["Map"], function()
        local kind, name = UI.MapTarget(row.data)
        if not (kind and ns.Heat) then return end
        if not UI.MapHasSpots(kind, name) then return end
        ns.Heat:ShowOnMap(kind, name)
        UI:Render()
    end, { width = MAP_BUTTON_WIDTH, height = 15 })
    row.map:HookScript("OnEnter", function(self)
        local kind, name = UI.MapTarget(row.data)
        if not (kind and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(UI.MapHasSpots(kind, name)
            and L["Show where you find this on your map."]
            or L["Kill a few first and it will show here."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.map:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    row.map:Hide()

    row.kindChip = row:CreateTexture(nil, "ARTWORK")
    row.kindChip:SetSize(BASE_WIDTH.kind - 6, 13)

    -- A bright edge down the tag's left, in its kind's colour.
    row.kindEdge = row:CreateTexture(nil, "OVERLAY")
    row.kindEdge:SetSize(2, 13)
    row.kindEdge:SetPoint("LEFT", row.kindChip, "LEFT", 0, 0)
    row.kindEdge:Hide()

    row.kind = Theme.CreateLabel(row, "tiny", "text", "CENTER")

    row.name = Theme.CreateLabel(row, "small", "text")

    row.where = Theme.CreateLabel(row, "small", "muted")

    row.level = Theme.CreateLabel(row, "small", "text", "CENTER")

    row.dropTrack = row:CreateTexture(nil, "ARTWORK")
    row.dropTrack:SetSize(DROP_BAR_WIDTH, 6)
    row.dropTrack:SetColorTexture(Theme.Unpack("row"))

    row.dropFill = row:CreateTexture(nil, "OVERLAY")
    row.dropFill:SetHeight(6)

    row.drop = Theme.CreateLabel(row, "small", "muted")

    row.value = Theme.CreateLabel(row, "small", "text")

    -- Placed in its own slot after the drop column (PlaceRow).
    row.badge = Theme.CreateLabel(row, "tiny", "good", "RIGHT")

    self:PlaceRow(row)
end

--- Does a search row's source get a Map button? Mobs only, while the heat
--- map is on the world map.
function UI.MapsMob(source)
    return ns.Heat ~= nil and ns.Heat.WorldOn() and type(source) == "table"
        and type(source.name) == "string" and (source.kind or "mob") == "mob"
end

--- What a row's Map button shows: "mob" or "item", and its name.
function UI.MapTarget(data)
    if type(data) ~= "table" then return nil end
    if data.type == "source" and UI.MapsMob(data.source) then return "mob", data.source.name end
    if data.type == "item" and data.item and not data.item.worldDrops
        and ns.Heat and ns.Heat.WorldOn() then
        return "item", data.item.name
    end
    return nil
end

--- Is there any glow to show for it yet?
function UI.MapHasSpots(kind, name)
    if not ns.Heat then return false end
    if kind == "item" then return ns.Heat:ItemHasSpots(name) end
    return ns.Heat:HasSpots(name)
end

--- Light the button gold while it is what the map shows; dim with no spots.
local function DressMapButton(row, kind, name)
    local Heat = ns.Heat
    local current = (kind == "item" and Heat:Item() == name) or (kind == "mob" and Heat:Mob() == name)
    if current then
        row.map:SetLabelColor("accent")
    elseif not UI.MapHasSpots(kind, name) then
        row.map:SetLabelColor("dim")
    else
        row.map:SetLabelColor(nil)
    end
    row.map:Show()
end

local function HideSourceColumns(row)
    row.kindChip:Hide()
    row.kindEdge:Hide()
    row.kind:Hide()
    row.name:Hide()
    row.where:Hide()
    row.level:Hide()
    row.dropTrack:Hide()
    row.dropFill:Hide()
    row.drop:Hide()
    row.value:Hide()
    row.badge:Hide()
end

--- Where a heading's text starts and ends: after the icon on an item and
--- short of its Goal button; on a note, which has no button, across the row.
local function PlaceHeading(row, left, right)
    row.heading:ClearAllPoints()
    row.heading:SetPoint("LEFT", left, 0)
    row.heading:SetPoint("RIGHT", -(right or 64), 0)
end

function UI:UpdateRow(row, data, index)
    self:PlaceRow(row)
    row.heading:Hide()
    row.goal:Hide()
    if row.saveFarm then row.saveFarm:Hide() end
    row.map:Hide()
    row.band:Hide()
    row.bandGlow:Hide()
    row.bandStripe:Hide()
    row.fold:Hide()
    row.itemIcon:Hide()
    HideSourceColumns(row)

    if data.type == "item" then
        row.band:Show()
        row.bandGlow:Show()
        row.bandStripe:Show()

        row.fold:SetText(self.collapsed[data.item.name] and "+" or "-")
        row.fold:Show()
        Theme.SetItemIcon(row.itemIcon, data.item.id)

        -- Set every time: this row may have drawn a muted note a moment ago,
        -- and a recycled row keeps whatever the last one left on it.
        PlaceHeading(row, data.item.id and 38 or 18)
        row.heading:SetTextColor(Theme.Unpack("accent"))
        row.heading:SetText(("%s  %s"):format(Util.ColorItemOr("accent", data.item.name, data.item.id, ns.DB:ShowName(data.item)),
            Util.Colored("muted", ("(%s, %s)"):format(
                ns.DB:CategoryLabel(data.item), ns.Search:SpotsText(data.count, #data.item.sources)))))
        row.heading:Show()

        -- Show on Map sits left of Goal, or at the end with no Goal. Save
        -- Farm, while Saved Farms is on, is last, Goal left of it.
        local mapKind, mapName = UI.MapTarget(data)
        local hasGoal = not (data.item.worldDrops or data.item.found)
        local saving = hasGoal and ns.SavedFarms ~= nil and ns.SavedFarms.On()
        local saveRoom = saving and (UI.SAVE_FARM_WIDTH + 4) or 0
        row.goal:ClearAllPoints()
        if saving then
            row.goal:SetPoint("RIGHT", row.saveFarm, "LEFT", -4, 0)
            row.saveFarm:Show()
            PlaceHeading(row, data.item.id and 38 or 18, 64 + saveRoom)
        else
            row.goal:SetPoint("RIGHT", -2, 0)
        end
        if mapKind then
            row.map:ClearAllPoints()
            if hasGoal then
                row.map:SetPoint("RIGHT", row.goal, "LEFT", -4, 0)
            else
                row.map:SetPoint("RIGHT", -2, 0)
            end
            DressMapButton(row, mapKind, mapName)
            PlaceHeading(row, data.item.id and 38 or 18,
                (hasGoal and 64 or 22) + MAP_BUTTON_WIDTH + 4 + saveRoom)
        end

        -- "23/40" once it has a goal, so the list shows where you are.
        -- The world drops result is no item to gather toward, and a find
        -- the data does not know (Search:FoundItems) is no goal's item.
        if not hasGoal then return end

        local goal = ns.Goals and ns.Goals:Find(data.item.name)
        if goal and not goal.done then
            row.goal:SetText(("%d/%d"):format(goal.have or 0, goal.target or 0))
            row.goal:SetLabelColor("accent")
        else
            row.goal:SetText(L["Goal"])
            row.goal:SetLabelColor(nil)
        end
        row.goal:Show()
        return
    end

    if data.type == "zone" then
        PlaceHeading(row, 2, 2)
        row.bandStripe:Show()
        row.heading:SetTextColor(Theme.Unpack("accentHi"))
        row.heading:SetText(ZONE_INDENT .. ns.Spots.Show(data.zone) .. "  " .. Util.Colored("dim", ZoneCount(data.count)))
        row.heading:Show()
        return
    end

    if data.type == "note" or data.type == "more" then
        PlaceHeading(row, 2, 2)
        row.heading:SetTextColor(Theme.Unpack(data.type == "more" and "dim" or "muted"))
        row.heading:SetText(NOTE_INDENT .. data.text)
        row.heading:Show()
        return
    end

    if data.type ~= "source" then return end

    local source = data.source

    local tint = KIND_COLORS[ns.DB.KindOf(source)]
    if tint then
        row.kindChip:SetColorTexture(tint[1], tint[2], tint[3], 0.16)
        row.kindEdge:SetColorTexture(tint[1], tint[2], tint[3], 0.9)
        row.kindEdge:Show()
    else
        row.kindChip:SetColorTexture(Theme.Unpack("row"))
    end
    row.kindChip:Show()

    row.kind:SetText(ns.DB:KindTag(source.kind))
    if tint then
        row.kind:SetTextColor(tint[1], tint[2], tint[3], 1)
    else
        row.kind:SetTextColor(Theme.Unpack("muted"))
    end
    row.kind:Show()

    -- A node named after the thing it holds tells you nothing twice, so show
    -- what it needs instead.
    local name, where = SourceTexts(source)

    row.name:SetText(name)
    row.name:SetTextColor(Theme.Unpack("text"))
    row.name:Show()

    row.where:SetText(where)
    row.where:Show()

    row.level:SetText(ns.Search:LevelText(source))
    row.level:SetTextColor(DifficultyColor(source.maxLevel or source.minLevel))
    row.level:Show()

    if source.chance then
        row.dropTrack:Show()

        local width = math.max(1, DROP_BAR_WIDTH * (source.chance / 100))
        row.dropFill:SetColorTexture(DropColor(source.chance))
        row.dropFill:Show()

        -- New results grow their bars from nothing, a beat behind their row.
        local fill = row.dropFill
        if self.arriving and index then
            ns.Motion:Run(row, "bar", 0.45, function(p)
                fill:SetWidth(math.max(1, width * p))
            end, { delay = 0.08 + math.min(index - 1, 14) * 0.02 })
        else
            ns.Motion:Stop(row, "bar")
            fill:SetWidth(width)
        end

        -- "<1%" for a rare drop, which "%d" showed as "0%".
        row.drop:SetText(source.dropText or ns.Tracker.FormatChance(source.chance))
        row.drop:SetTextColor(DropColor(source.chance))
        row.drop:Show()
    elseif source.dropText then
        -- One of your own finds with too few behind it for a rate yet:
        -- how many it came from ("7 in 12").
        row.drop:SetTextColor(Theme.Unpack("muted"))
        row.drop:SetText(source.dropText)
        row.drop:Show()
    elseif source.requires and source.name then
        -- Nothing to say about a drop rate, but the skill gate matters.
        row.drop:SetTextColor(Theme.Unpack("dim"))
        row.drop:SetText(source.requires)
        row.drop:Show()
    end

    local worth = self:WorthText(source)
    if worth then
        row.value:SetText(worth)
        row.value:Show()
    end

    -- Classic Era shows no Forever tag (docs/CLASSIC_DIFFERENCES.md).

    local mapKind, mapName = UI.MapTarget(data)
    if mapKind and (self.columns or COLUMN).map.w > 0 then
        row.map:ClearAllPoints()
        row.map:SetPoint("LEFT", (self.columns or COLUMN).map.x, 0)
        DressMapButton(row, mapKind, mapName)
    end
end

--- Clicking a row prints it to chat, which is how you paste a spot to someone
--- or keep it in the log while you fly there.
function UI:OnRowClick(data, button)
    -- Right-click offers to hide the mob or node, or the item (HideMenu).
    if button == "RightButton" then
        if data.type == "source" or data.type == "item" then
            local choices = {}
            if data.type == "source" and data.source.name then
                choices[1] = { kind = "source", name = data.source.name }
            end
            if not data.item.worldDrops then
                choices[#choices + 1] = { kind = "item", name = data.item.name }
            end
            if #choices > 0 then ns.HideMenu:Open(choices) end
        end
        return
    end

    if data.type == "item" then
        self.collapsed[data.item.name] = not self.collapsed[data.item.name]
        self:Render()
        return
    end

    if data.type ~= "source" then return end

    local source = data.source
    local parts = { source.name or ns.DB:KindLabel(source.kind), ns.Spots.Show(source.zone) }

    local where = ns.DB:WhereText(source)
    if where then parts[#parts + 1] = where end

    parts[#parts + 1] = L.Format("level %s", ns.Search:LevelText(source))

    if source.chance then
        parts[#parts + 1] = ns.Search:ChanceText(source.chance)
    elseif source.dropText then
        parts[#parts + 1] = source.dropText
    end

    ns.Print(("%s: %s"):format(
        Util.Colored("accent", ns.DB:ShowName(data.item)), table.concat(parts, ", ")))
end

--------------------------------------------------------------------------------
-- Searching
--------------------------------------------------------------------------------

function UI:Search(query, typed)
    self:Build()
    -- This draws the list itself below, so opening the window or the tab
    -- on the way does not draw it first (twice, on the first open).
    self.searching = true
    self:Show()

    -- A search from chat is an answer wanted now, whichever tab was open.
    if self.tab ~= "search" then self:ShowTab("search") end
    self.searching = nil

    query = Util.Trim(query or "")

    if not typed then
        self.searchBox:SetText(query)
    end

    if ns.db then
        ns.db.lastSearch = query
    end

    -- A new search starts fresh: last search's filter and collapsed items are
    -- not answers to this one.
    if query ~= self.lastQuery then
        self.filterKind = nil
        self.collapsed = {}
        self.lastQuery = query
    end

    self:BuildChips(query)
    self:Render()
end

--- Counts changed elsewhere (a partner's shared counts, a handout taken):
--- the search list follows while it shows, or is marked stale.
function UI:RefreshActive()
    if ns.GoalsUI and ns.GoalsUI.RedrawSearch then ns.GoalsUI:RedrawSearch() end
end

function UI:Render()
    local query = self.lastQuery or ""
    -- Drawn now, so whatever went stale out of sight is caught up.
    self.searchStale = nil

    if query == "" then
        self.list:SetData({})
        self.lastShape = nil
        -- Back to its own width over the empty panel, not the width the
        -- last search's long names needed.
        self:FitColumns({})
        self.summary:SetText(("%s, %s"):format(
            Util.Plural(ns.DB:CountItems(), L["item"], L["items"]),
            Util.Plural(ns.DB:CountSources(), L["spot"], L["spots"])))
        if self.noResults then self.noResults:Hide() end
        self:ShowEmpty()
        return
    end

    if self.empty then self.empty:Hide() end
    if self.noResults then self.noResults:Hide() end

    -- Worth is asked once a mob per draw: it walks the whole database.
    self.worthCache = {}

    local sorter = self.sorter
    local rows, total = ns.Search:BuildRows(query, {
        kind = self.filterKind,
        sort = sorter and sorter.key and { key = sorter.key, ascending = sorter.ascending } or nil,
        byZone = ns.db and ns.db.searchByZone == true,
        worth = self.worthCache,
    })

    -- Collapsing hides an item's sources but keeps its heading, so the list
    -- stays navigable when a search turns up a lot.
    local visible = {}
    for _, row in ipairs(rows) do
        local hidden = ((row.type == "source" or row.type == "zone") and self.collapsed[row.item.name])
            or (row.type == "note" and false)

        if not hidden then
            visible[#visible + 1] = row
        end
    end

    self:FitColumns(visible)

    -- New results come in row by row, with their drop bars growing; the
    -- same results redrawn (another letter typed that finds the same items,
    -- a heading folded) just redraw. The items found are what decides it.
    local names = {}
    for _, row in ipairs(visible) do
        if row.type == "item" then names[#names + 1] = row.item.name end
    end
    local shape = table.concat(names, "\n") .. "|" .. tostring(self.filterKind)
        .. "|" .. tostring(sorter and sorter.key) .. tostring(sorter and sorter.ascending)
        .. "|" .. tostring(ns.db and ns.db.searchByZone)
    self.arriving = shape ~= self.lastShape
    self.lastShape = shape

    -- The same results redrawn (a heading folded, a goal's count moving)
    -- keep your place in the list; new ones start from the top.
    self.list:SetData(visible, not self.arriving)
    if self.arriving then self.list:Arrive() end
    self.arriving = false

    if total == 0 then
        -- Said when hiding (skinning, the hide list) is what emptied it.
        self.summary:SetText(Util.Colored("muted", ns.Search.hidHit
            and L["nothing found, because the matches are hidden"] or L["nothing found"]))
        -- The house empty block, with a way out (2026-10-29).
        if not self.noResults and Widgets.CreateEmpty then
            self.noResults = Widgets.CreateEmpty(self.panel, { width = 300 })
            self.noResults:SetPoint("TOP", self.panel, "TOP", 0, -60)
        end
        if self.noResults then
            self.noResults:Set(L["Nothing found."], L["Clear Search"], function() UI:Search("") end)
            self.noResults:Show()
        end
    else
        self.summary:SetText(L.Format("%s matching", Util.Plural(total, L["item"], L["items"])))
    end
end

--- "Hide skinning" moved (DB:SetShowSkinning): the chips and the rows are
--- the search's again, drawn now while the Search tab shows, else marked
--- stale for when it does. The search always lists skinning, so a
--- Skinning chip picked stays; only the worth beside its rows moves.
function UI:SkinningChanged()
    if not (self.frame and self.list) then return end
    if self.lastQuery == nil then return end
    if self.frame:IsShown() and self.tab == "search" then
        self:BuildChips(self.lastQuery)
        self:Render()
    else
        self:BuildChips(self.lastQuery)
        self.searchStale = true
    end
end

ns.DB.hideWatchers.search = function() UI:SkinningChanged() end

--- Chips for the source kinds this search turned up, plus All.
function UI:BuildChips(query)
    for _, chip in ipairs(self.chips) do
        chip:Hide()
    end
    self.chipsWidth = 0
    self:PlaceSummary()

    if query == "" then return end

    local kinds = ns.Search:KindsInResults(query)

    -- One kind is not a choice, so there is nothing to offer.
    if #kinds < 2 then return end

    local entries = { { label = L["ALL"], kind = nil } }
    for _, kind in ipairs(kinds) do
        entries[#entries + 1] = { label = ns.DB:KindTag(kind), kind = kind }
    end

    local offset = 0

    for index, entry in ipairs(entries) do
        local chip = self.chips[index]

        if not chip then
            -- The handler's argument is the chip, not this module; naming it
            -- self here would read as if it were UI.
            chip = Widgets.CreateChip(self.filters, entry.label, function(clicked)
                UI.filterKind = clicked:GetFilterKind()
                UI:Render()
                UI:RefreshChipStates()
            end)
            self.chips[index] = chip
        end

        chip.label:SetText(entry.label)
        chip:SetWidth(math.max(34, Theme.TextWidth("tiny", entry.label) + 16))

        -- Stored as false rather than nil for the All chip, so "no filter" is
        -- a value the chip actually holds rather than an absent field.
        chip.filterKind = entry.kind or false

        chip:ClearAllPoints()
        chip:SetPoint("LEFT", self.filters, "LEFT", offset, 0)
        chip:Show()

        offset = offset + chip:GetWidth() + 4
    end
    self.chipsWidth = offset
    self:PlaceSummary()

    self:RefreshChipStates()
end

--- The count on the right of the chips starts after the last chip, so a
--- long row of them never runs under it.
function UI:PlaceSummary()
    self.summary:ClearAllPoints()
    self.summary:SetPoint("LEFT", self.filters, "LEFT", (self.chipsWidth or 0) + 8, 0)
    self.summary:SetPoint("RIGHT", self.byZoneChip or self.filters, self.byZoneChip and "LEFT" or "RIGHT", -8, 0)
end

function UI:RefreshChipStates()
    for _, chip in ipairs(self.chips) do
        if chip:IsShown() then
            chip:SetSelected(chip:GetFilterKind() == self.filterKind)
        end
    end
end

function UI:Refresh()
    if self.frame and self.frame:IsShown() then
        self:Render()
    end
end

--------------------------------------------------------------------------------
-- Tabs
--------------------------------------------------------------------------------

--- Switch the window to a tab: "search", "rankings", "grind" or "stats".
--- Remembered for the next time the window opens. "settings" opens
--- Settings in the window's place.
function UI:ShowTab(key)
    -- One switch draws a whole tab in one go: inside one pass each item is
    -- priced once (Value:BeginPass), and the pass always ends.
    local Value = ns.Value
    local mine = Value and Value.BeginPass and Value:BeginPass()
    local ok, problem = pcall(self.ShowTabNow, self, key)
    if mine then Value:EndPass() end
    if not ok then error(problem, 0) end
end

--- ShowTab, done now.
function UI:ShowTabNow(key)
    self:Build()
    if key == "settings" and ns.SettingsUI then
        if self.tabStrip then self.tabStrip:Select(self.tab or "search") end
        ns.SettingsUI:Show()
        return
    end
    local views = { rankings = self.rankingsView, grind = self.grindView, stats = self.statsView,
        farms = self.farmsView }
    if key == "farms" and not (ns.SavedFarms and ns.SavedFarms.On()) then key = "search" end
    if not views[key] then key = "search" end

    self.tab = key
    if ns.db then ns.db.lastTab = key end

    self.tabStrip:Select(key)

    self.searchView:SetShown(key == "search")
    if self.rankingsView then self.rankingsView:SetShown(key == "rankings") end
    if self.grindView then self.grindView:SetShown(key == "grind") end
    if self.statsView then self.statsView:SetShown(key == "stats") end
    if self.farmsView then self.farmsView:SetShown(key == "farms") end

    -- One size for every tab.
    self:ApplySize()

    if key == "rankings" then
        -- A hidden search box keeping the keyboard would eat your keys.
        self.searchBox:ClearFocus()
        ns.RankingsUI:Render(true)
    elseif key == "grind" then
        self.searchBox:ClearFocus()
        ns.GrindingUI:Render(true)
    elseif key == "stats" then
        self.searchBox:ClearFocus()
        ns.StatsUI:Render(true)
    elseif key == "farms" then
        self.searchBox:ClearFocus()
        ns.SavedFarmsUI:Render()
    else
        if ns.SavedFarmsUI then pcall(ns.SavedFarmsUI.PlaceSearchStrip, ns.SavedFarmsUI) end
        self:DrawUnsearched()
    end
end

--- The Search tab before anything was searched shows what to type, not a
--- blank panel. It is only drawn by a search, and two ways reach it without
--- one: the window opened on Rankings, and a goal's "Set another".
function UI:DrawUnsearched()
    -- Also redrawn when a goal's count moved while it was out of sight
    -- (GoalsUI:RedrawSearch), so its Goal buttons read right.
    if self.searching then return end
    if self.lastQuery == nil or self.searchStale then
        self.searchStale = nil
        self:Render()
    end
end

--------------------------------------------------------------------------------
-- Position
--------------------------------------------------------------------------------

function UI:SavePosition()
    if not (ns.db and self.frame) or FarmerTabs.area then return end

    local point, _, relativePoint, x, y = self.frame:GetPoint()

    ns.db.point = point
    ns.db.relativePoint = relativePoint
    ns.db.x = x
    ns.db.y = y
end

function UI:RestorePosition()
    if not self.frame then return end

    local db = ns.db or {}

    -- The open tween re-places the window each step; stopped, or its last
    -- step would put the window back where it was.
    if ns.Motion then ns.Motion:Stop(self.frame, "open", true) end
    self.frame:ClearAllPoints()
    self.frame:SetPoint(db.point or "CENTER", UIParent,
        db.relativePoint or "CENTER", db.x or 0, db.y or 40)
end

--- The window's size, as chosen on the settings page or with its grip.
function UI:ApplyScale()
    -- The one window has its own scale.
    if self.frame and not FarmerTabs.area then
        self.frame:SetScale(((ns.db and ns.db.windowScale) or 100) / 100)
    end
end

--- After the grip let go: keep the spot the window is at now, and draw the
--- list once at the new size (its columns are capped to what fits on the
--- screen), never while dragging.
function UI:Resized()
    self:SavePosition()
    if ns.GoalsUI then ns.GoalsUI:CheckPicker() end
    if ns.SettingsUI and ns.SettingsUI.Refresh then pcall(ns.SettingsUI.Refresh, ns.SettingsUI) end
    if not (self.frame and self.frame:IsShown()) then return end
    if self.tab == "rankings" and ns.RankingsUI then
        pcall(ns.RankingsUI.Render, ns.RankingsUI)
    elseif self.tab == "stats" and ns.StatsUI then
        pcall(ns.StatsUI.Render, ns.StatsUI)
    elseif self.tab == "grind" and ns.GrindingUI then
        pcall(ns.GrindingUI.Render, ns.GrindingUI)
    elseif self.tab == "farms" and ns.SavedFarmsUI then
        pcall(ns.SavedFarmsUI.Render, ns.SavedFarmsUI)
    elseif self.tab == "search" and self.Render then
        pcall(self.Render, self)
    end
end

--------------------------------------------------------------------------------
-- Visibility
--------------------------------------------------------------------------------

function UI:Show()
    -- With "One Window:" ticked, the one window opens on Farmer instead,
    -- and lays this window in.
    if FarmerTabs:Route() then return end
    self:Build()

    -- Asked for again while folded: open it full.
    if self.frame:IsShown() then
        if ns.FoldWindow then ns.FoldWindow:Unfold(self.frame) end
        return
    end

    -- Settings up as the window's tab: it steps aside, and this opens in its
    -- place (the same spot keys, size and scale), without the opening rise.
    local settings = ns.SettingsUI and rawget(ns.SettingsUI, "frame")
    local switching = settings and settings:IsShown()
    if switching then
        ns.SettingsUI.switching, FarmerTabs.switching = true, true
        pcall(ns.SettingsUI.SavePosition, ns.SettingsUI)
        settings:Hide()
        ns.SettingsUI.switching, FarmerTabs.switching = false, false
    end

    if FarmerTabs.area then
        FarmerTabs:LayIn(self)
        self:ApplySize()
        self.frame:Show()
    else
        self:ApplySize()
        self:RestorePosition()
        self.frame:Show()
        if not switching then ns.Motion:Open(self.frame) end
    end
    -- A light runs round the portrait as it opens.
    if ns.Titanforged then ns.Titanforged:Opened(self.frame) end

    if self.tab == "search" then self:DrawUnsearched() end
end

function UI:Hide()
    if self.frame then
        self.frame:Hide()
    end
end

function UI:Toggle()
    self:Build()

    if self.frame:IsShown() then
        self:Hide()
        return
    end

    -- Settings showing is the window too: the button closes it.
    local settings = ns.SettingsUI and rawget(ns.SettingsUI, "frame")
    if settings and settings:IsShown() then
        ns.SettingsUI:Hide()
        return
    end

    -- Whichever tab it opens on is drawn just below, so Show does not
    -- draw the search first.
    self.searching = true
    self:Show()
    self.searching = nil

    local farms = ns.db and ns.db.lastTab == "farms" and ns.SavedFarms and ns.SavedFarms.On()
    if ns.db and (ns.db.lastTab == "rankings" or ns.db.lastTab == "grind" or ns.db.lastTab == "stats" or farms) then
        self:ShowTab(ns.db.lastTab)
        return
    end

    self:Search(ns.db and ns.db.lastSearch or "")
    self.searchBox:SetFocus()
end

function UI:OnEnable()
    self:Build()
    self:BuildMinimapButton()

    -- The minimap's final size is not always settled at login, and other addons
    -- resize it afterwards, so re-seat the button once things have calmed down.
    if C_Timer and C_Timer.After then
        C_Timer.After(1, function() UI:RepositionMinimapButton() end)
    end

    -- Cheap enough to check, and catches a minimap resized at any point.
    if C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(5, function()
            if Minimap and UI.lastMinimapWidth ~= Minimap:GetWidth() then
                UI:RepositionMinimapButton()
            end
        end)
    end
end

--------------------------------------------------------------------------------
-- Minimap button
--
-- Ported from Blackthornes Tradeskills so the two behave identically: drag it
-- around the ring, left-click to open. The orbit radius is derived from the
-- minimap's real size rather than assumed, because a fixed radius only clears
-- the ring on a default 140px minimap and anyone running a larger one gets the
-- button sitting on top of the map.
--------------------------------------------------------------------------------

local DEFAULT_ANGLE = math.rad(200)

function UI:BuildMinimapButton()
    if self.minimapButton or not Minimap then return end

    local button = CreateFrame("Button", "BlackthornesFarmerMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetPoint("CENTER")
    background:SetColorTexture(Theme.Unpack("window"))

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexture([[Interface\Icons\Trade_Mining]])
    icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture([[Interface\Minimap\MiniMap-TrackingBorder]])

    -- The game's own round glow under the mouse, as every minimap button has.
    if button.SetHighlightTexture then
        pcall(button.SetHighlightTexture, button,
            [[Interface\Minimap\UI-Minimap-ZoomButton-Highlight]], "ADD")
    end

    -- The icon swells a little under the mouse and dips when pressed.
    local function IconSize(size)
        icon:SetSize(size, size)
    end
    button:SetScript("OnMouseDown", function() IconSize(16) end)
    button:SetScript("OnMouseUp", function()
        -- Back to its hover size if the mouse is still on it, else its own.
        local target = 18 + 2 * ns.Motion:Value(button, "hover")
        ns.Motion:Run(button, "press", 0.2, function(p) IconSize(16 + (target - 16) * p) end,
            { ease = ns.Motion.EaseOutBack })
    end)

    local function GetOrbitRadius()
        local size = Minimap:GetWidth()
        if not size or size <= 0 then size = 140 end

        -- Centre the button on the ring, where other minimap buttons sit:
        -- 5 pixels past the map's edge. A saved minimapGap is kept but no
        -- longer read; its 16 pixels left the button floating off the ring.
        return (size / 2) + 5
    end

    local function UpdatePosition(angle)
        -- A button drawer moved it (UI/SharedMinimap.lua): leave it there.
        if ns.SharedMinimap and ns.SharedMinimap.TakenAway and ns.SharedMinimap.TakenAway(button) then return end
        local radius = GetOrbitRadius()

        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER",
            math.cos(angle) * radius, math.sin(angle) * radius)
    end

    button.UpdatePosition = UpdatePosition
    UpdatePosition((ns.db and ns.db.minimapAngle) or DEFAULT_ANGLE)

    -- Dragging around the minimap edge is the expected behaviour for these.
    button:SetMovable(true)
    button:RegisterForDrag("LeftButton")

    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        self:SetScript("OnUpdate", function()
            -- The minimap's centre is in its own units, and many layouts
            -- scale the minimap apart from the rest of the UI, so the cursor
            -- is brought into the minimap's units rather than UIParent's.
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()

            local newAngle = math.atan2((cy / scale) - my, (cx / scale) - mx)
            UpdatePosition(newAngle)

            if ns.db then ns.db.minimapAngle = newAngle end
        end)
    end)

    button:SetScript("OnDragStop", function(self)
        self.dragging = false
        self:SetScript("OnUpdate", nil)
    end)

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "LeftButton" and UI.OpenZoneBoard() then return end
        if mouseButton == "RightButton" and ns.SettingsUI then
            ns.SettingsUI:Toggle()
        elseif mouseButton == "MiddleButton" then
            UI:BringBackPanels()
        else
            UI:Toggle()
        end
    end)

    button:SetScript("OnEnter", function(self)
        ns.Motion:Blend(self, "hover", 1, 0.12, function(v) IconSize(18 + 2 * v) end)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Blackthornes Farmer")
        -- Which version is installed, so a player can say when reporting.
        GameTooltip:AddLine(ns.VersionLabel(), 0.5, 0.5, 0.5)
        GameTooltip:AddLine(L["Click to open"], 0.7, 0.7, 0.7)
        GameTooltip:AddLine(L["Right-click for settings"], 0.7, 0.7, 0.7)
        GameTooltip:AddLine(L["Middle-click to bring back your panels"], 0.7, 0.7, 0.7)
        if ns.ZoneBoard and ns.ZoneBoard.IsOn() then
            GameTooltip:AddLine(L["Shift-click for the Zone Board"], 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine(L["Drag to move it round the minimap"], 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)

    button:SetScript("OnLeave", function(self)
        ns.Motion:Blend(self, "hover", 0, 0.18, function(v) IconSize(18 + 2 * v) end)
        GameTooltip:Hide()
    end)

    self.minimapButton = button
    self.lastMinimapWidth = Minimap:GetWidth()

    self:ApplyMinimapVisibility()
    self:JoinSharedMinimap()
end

--- Middle-click: bring back the Kills & Loot panel when it was closed, and
--- the goals when they were closed. With neither closed, the goals toggle as
--- before, which also says how to make one when there are none.
function UI:BringBackPanels()
    local brought = false
    if ns.db and ns.db.trackerHidden and ns.SettingsUI and ns.SettingsUI.SetTrackerShown then
        ns.SettingsUI:SetTrackerShown(true)
        brought = true
    end
    local GoalsUI = ns.GoalsUI
    if GoalsUI and #GoalsUI:List() > 0 and not (GoalsUI.frame and GoalsUI.frame:IsShown()) then
        GoalsUI:Show()
        brought = true
    end
    if not brought and GoalsUI then GoalsUI:ToggleOrHint() end
end

--- Shift-click on the minimap button: the Zone Board, while it is ticked.
--- True when it opened or closed. `shifted` says Shift is known held.
function UI.OpenZoneBoard(shifted)
    if not shifted then
        local ok, held = pcall(function() return IsShiftKeyDown and IsShiftKeyDown() end)
        shifted = ok and held
    end
    if not (shifted and ns.ZoneBoard and ns.ZoneBoard.IsOn() and ns.ZoneBoardUI) then return false end
    ns.ZoneBoardUI:Toggle()
    return true
end

--- Sign up for the shared Blackthornes button (UI/SharedMinimap.lua).
function UI:JoinSharedMinimap()
    if not ns.SharedMinimap or not self.minimapButton then return end
    ns.SharedMinimap:Join({
        key = "farmer", order = 1, name = "Blackthornes Farmer",
        icon = [[Interface\Icons\Trade_Mining]],
        blurb = L["Where to farm and what it's worth"],
        button = self.minimapButton,
        angle = function() return (ns.db and ns.db.minimapAngle) or DEFAULT_ANGLE end,
        open = function() UI:Toggle() end,
        settings = function() if ns.SettingsUI then ns.SettingsUI:Toggle() end end,
        middle = function() UI:BringBackPanels() end,
        -- The shared button's hover line for it (UI/SharedMinimap.lua v6).
        middleTip = L["Middle-click for Kills & Loot."],
        -- Shift-click opens the Zone Board while it is ticked, else Farmer.
        shift = function() if not UI.OpenZoneBoard(true) then UI:Toggle() end end,
        db = function() return ns.db end,
    })

    -- And for the one Blackthornes window (UI/SharedWindow.lua).
    if ns.SharedWindow then
        ns.SharedWindow:Join({
            key = "farmer", order = 1, name = "Farmer", icon = [[Interface\Icons\Trade_Mining]],
            open = function() UI:Toggle() end,
            settings = function() if ns.SettingsUI then ns.SettingsUI:Show() end end,
            db = function() return ns.db end,
            -- The Search, Rankings, Grind, Stats and Settings tabs show in it.
            host = FarmerTabs.host,
        })
    end
end

--- Re-seat the button at its stored angle, using the current radius.
function UI:RepositionMinimapButton()
    local button = self.minimapButton
    if not button or not button.UpdatePosition then return end

    button.UpdatePosition((ns.db and ns.db.minimapAngle) or DEFAULT_ANGLE)
    self.lastMinimapWidth = Minimap and Minimap:GetWidth()
end

--- The button always shows (the owner, 2026-10-15), unless it is folded
--- into the shared Blackthornes button. A saved minimapHidden from before
--- is kept in the save but no longer read.
function UI:ApplyMinimapVisibility()
    local button = self.minimapButton
    if not button then return end

    if ns.SharedMinimap and ns.SharedMinimap.Hides("farmer") then
        button:Hide()
    else
        button:Show()
    end
end

--------------------------------------------------------------------------------
-- The one window
--
-- With "One Window:" ticked (UI/SharedWindow.lua, the owner said build it,
-- 2026-10-30), Farmer's tabs show inside the one Blackthornes window: the
-- main window (Search, Rankings, Grind, Stats) and Settings are laid into
-- its area, filling it, without their own rim, plate, portrait, gems or
-- size grip, since the one window has its own. Their tabs still hang below,
-- under the one window's edge. Unticked, or when another addon is picked on
-- the rail, they go back to their own place, size and scale. The panels
-- that stay up while you play (Kills & Loot, Goals, the arrow and the rest)
-- stay their own.
--------------------------------------------------------------------------------

-- The one window's area while Farmer's tabs are in it, else nil.
FarmerTabs.area = nil
-- The tab to show when the one window lays Farmer in.
FarmerTabs.wanted = nil
-- True while the tabs go back, or one steps aside for another, so their
-- OnHide does not close the one window too.
FarmerTabs.leaving = false
FarmerTabs.switching = false

-- Farmer's two windows: the main one and Settings.
local function Windows()
    return { UI, ns.SettingsUI }
end

local function FrameOf(window)
    return window and rawget(window, "frame")
end

local function Shown(frame)
    if not frame then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and shown == true
end

--- The copy of the one window that draws it, or nil.
function FarmerTabs.One()
    local SharedWindow = ns.SharedWindow
    if not (SharedWindow and SharedWindow.Drawer) then return nil end
    local ok, drawer = pcall(SharedWindow.Drawer)
    local api = ok and type(drawer) == "table" and drawer.api or nil
    return type(api) == "table" and api or nil
end

--- True while Farmer's tabs show in the one window.
function FarmerTabs:Hosted()
    return self.area ~= nil
end

-- What a window wears, put out of sight inside the one window and back
-- after: the trim (plate, portrait, close and fold gems, corners), the size
-- grip and the rim drawn on the frame itself.
local function Bare(window, bare)
    local frame = FrameOf(window)
    if not frame then return end
    local trim = rawget(window, "trim") or rawget(frame, "titan")
    if trim and trim.SetShown then trim:SetShown(not bare) end
    local grip = rawget(window, "sizeGrip")
    if grip and grip.SetShown then grip:SetShown(not bare) end
    if bare then
        if rawget(window, "bareRim") then return end
        local kept = {}
        local ok, regions = pcall(function() return { frame:GetRegions() } end)
        for _, region in ipairs(ok and regions or {}) do
            local okLayer, layer = pcall(region.GetDrawLayer, region)
            if okLayer and layer == "BORDER" and region:IsShown() then
                region:Hide()
                kept[#kept + 1] = region
            end
        end
        window.bareRim = kept
        pcall(frame.RegisterForDrag, frame)
    else
        for _, region in ipairs(rawget(window, "bareRim") or {}) do region:Show() end
        window.bareRim = nil
        pcall(frame.RegisterForDrag, frame, "LeftButton")
    end
end

--- Lay one window into the area, filling it.
function FarmerTabs:LayIn(window)
    local frame, area = FrameOf(window), self.area
    if not (frame and area) then return end
    if frame:GetParent() ~= area then frame:SetParent(area) end
    frame:ClearAllPoints()
    frame:SetAllPoints(area)
    frame:SetScale(1)
    Bare(window, true)
    local strip = rawget(window, "tabStrip")
    if strip then
        -- Hung from the one window's own bottom edge, not the area's.
        local one = area:GetParent()
        local drop = 8
        if one then
            local okA, a = pcall(area.GetBottom, area)
            local okO, o = pcall(one.GetBottom, one)
            if okA and okO and type(a) == "number" and type(o) == "number" then drop = a - o end
        end
        strip:ClearAllPoints()
        strip:SetPoint("TOPLEFT", area, "BOTTOMLEFT", TAB_INSET, -drop)
        local ok, width = pcall(area.GetWidth, area)
        if ok and type(width) == "number" and width > 0 and strip.SetRoom then
            strip:SetRoom(width - 2 * TAB_INSET)
        end
    end
end

--- Give one window back its own place, size and scale.
function FarmerTabs:LayOut(window)
    local frame = FrameOf(window)
    if not frame then return end
    frame:SetParent(UIParent)
    Bare(window, false)
    local strip = rawget(window, "tabStrip")
    if strip then
        strip:ClearAllPoints()
        strip:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", TAB_INSET, 0)
    end
    if window.RestorePosition then pcall(window.RestorePosition, window) end
    -- The size is asked for afresh, so the tabs' room follows it too.
    frame:SetWidth(1)
    if window == UI then
        UI:ApplyScale()
        UI:ApplySize()
    else
        if Widgets.ApplySize then Widgets.ApplySize(frame, ns.db and ns.db.windowScale) end
        if window.TakeWindowSize then pcall(window.TakeWindowSize, window) end
    end
end

--- Grow the one window until its area holds the size every tab shares.
function FarmerTabs:Grow()
    local area = self.area
    local one = area and area:GetParent()
    if not one then return end
    local width, height = UI:WindowWidth(), UI:WindowHeight()
    local okW, areaW = pcall(area.GetWidth, area)
    local okH, areaH = pcall(area.GetHeight, area)
    if okW and type(areaW) == "number" and areaW > 0 and areaW < width then
        one:SetWidth(one:GetWidth() + (width - areaW))
    end
    if okH and type(areaH) == "number" and areaH > 0 and areaH < height then
        one:SetHeight(one:GetHeight() + (height - areaH))
    end
end

--- Open a tab inside the one window.
function FarmerTabs:Open(key)
    if key == "settings" and ns.SettingsUI then
        ns.SettingsUI:Show()
        return
    end
    key = key or (ns.db and ns.db.lastTab) or "search"
    UI.searching = key ~= "search" or nil
    UI:Show()
    UI.searching = nil
    UI:ShowTab(key)
end

--- Farmer's tabs go into the one window: called by it (host.enter).
function FarmerTabs:Enter(area)
    if not area then return end
    self.area = area
    UI:Build()
    for _, window in ipairs(Windows()) do
        if FrameOf(window) then FarmerTabs:LayIn(window) end
    end
    FarmerTabs:Grow()
    local key = self.wanted
    self.wanted = nil
    FarmerTabs:Open(key)
end

--- Farmer's tabs go back: called by the one window (host.leave).
function FarmerTabs:Leave()
    if not self.area then return end
    self.leaving = true
    for _, window in ipairs(Windows()) do
        local frame = FrameOf(window)
        if Shown(frame) then
            local ok, err = pcall(frame.Hide, frame)
            if not ok and ns.Debug then ns.Debug("one window leave:", tostring(err)) end
        end
    end
    self.area = nil
    for _, window in ipairs(Windows()) do
        if FrameOf(window) then FarmerTabs:LayOut(window) end
    end
    self.leaving = false
end

--- What Farmer gives the one window when it joins.
FarmerTabs.host = {
    enter = function(area) FarmerTabs:Enter(area) end,
    leave = function() FarmerTabs:Leave() end,
}

--- A Farmer tab is asked to open. With "One Window:" ticked and Farmer not
--- in it yet, the one window opens on Farmer instead, on that tab. True when
--- it did, so the caller stops there.
function FarmerTabs:Route(key)
    if self.area then return false end
    local One = FarmerTabs.One()
    if not (One and One.Hosts and One.Hosts("farmer")) then return false end
    self.wanted = key
    local ok, opened = pcall(One.Open, "farmer")
    if ok and opened then return true end
    self.wanted = nil
    return false
end

--- One of Farmer's windows closed by itself (Escape, its close gem):
--- inside the one window, the one window closes with it.
function FarmerTabs:Closed(frame)
    if not self.area or self.leaving or self.switching then return end
    -- A window built for the first time hides itself before it is laid
    -- in, and that is no close: only one inside the area counts.
    if frame and frame.GetParent and frame:GetParent() ~= self.area then return end
    local One = FarmerTabs.One()
    if One and One.Close then pcall(One.Close) end
end
