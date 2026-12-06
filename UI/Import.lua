-- Blackthornes Farmer -- UI/Import.lua
-- The window where another player's data string is pasted (Logic/Transfer.lua).
--
-- Paste, read what it would add, press Apply. Nothing changes before Apply,
-- and an import can be taken back out from the list underneath.

local _, ns = ...
local L = ns.L

local UI = ns.UI

local Theme = ns.Theme
local Widgets = ns.Widgets

local WIDTH = 560
local HEIGHT = 480
local PADDING = 14
local ROWS = 4
local BOX_HEIGHT = 32
local CHIP_ROW = 24
local CHECK = [[|TInterface\RaidFrame\ReadyCheck-Ready:12:12|t]]

-- Letters the box itself may hold. A paste is caught letter by letter
-- (OnChar) before the box lays it out; if the game turns out not to hand
-- every letter over that way, the box takes the whole line instead
-- (UI.importWide, for the session), one line that never wraps.
UI.CATCH_LIMIT = 256

function UI:BuildImport()
    if self.importFrame then return self.importFrame end

    local frame = CreateFrame("Frame", "BlackthornesFarmerImportFrame", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER", 0, 20)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")

    Theme.Fill(frame, "window")
    local trim
    if ns.Titanforged then
        trim = ns.Titanforged:Dress(frame, {
            title = L["Take data"],
            close = function() UI:HideImport() end,
        })
        local left, right, top, bottom = ns.Titanforged.Reach(trim)
        if frame.SetClampRectInsets then
            pcall(frame.SetClampRectInsets, frame, -left, right, top, -bottom)
        end
    else
        Theme.Border(frame, "borderLit")
    end
    Theme.Halo(frame, 8, 0.10)

    frame:SetScript("OnDragStart", function(self)
        ns.Motion:Stop(self, "open", true)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "BlackthornesFarmerImportFrame")
    end
    self.importFrame = frame

    Widgets.ApplySize(frame, ns.db and ns.db.importScale)
    self.importGrip = Widgets.CreateSizeGrip(frame, {
        below = trim and select(4, ns.Titanforged.Reach(trim)) or 0,
        get = function() return ns.db and ns.db.importScale end,
        save = function(percent) if ns.db then ns.db.importScale = percent end end,
    })

    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", 8, -32)
    rule:SetPoint("TOPRIGHT", -8, -32)
    rule:SetHeight(1)
    Theme.SetGradientAlpha(rule, "HORIZONTAL", "accent", 0.6, 0.05)

    local hint = Theme.CreateLabel(frame, "small", "muted")
    hint:SetPoint("TOPLEFT", PADDING, -42)
    hint:SetPoint("TOPRIGHT", -PADDING, -42)
    hint:SetWordWrap(true)
    hint:SetText(L["Click the box and press Ctrl+V. Paste every part, one after the other. You don't have to wait. Nothing is added until you press Apply."])
    -- A longer hint (German runs about 30% longer) pushes the rest down
    -- and the window grows, so nothing lies over it.
    local down = math.max(0, Theme.WrappedHeight(hint, "small", WIDTH - PADDING * 2) - 32)
    frame:SetHeight(HEIGHT + down)

    -- The paste box. It never holds the big text: a part is about 190,000
    -- letters, and the game froze for seconds laying them out. The letters
    -- are caught as they come in (OnChar) and kept aside; the box holds at
    -- most CATCH_LIMIT and is emptied once the paste is in.
    local panel = Theme.CreatePanel(frame, "panel", "border")
    panel:SetPoint("TOPLEFT", PADDING, -76 - down)
    panel:SetPoint("TOPRIGHT", -PADDING, -76 - down)
    panel:SetHeight(BOX_HEIGHT)
    self.importPanel = panel

    local status = Theme.CreateLabel(panel, "small", "good")
    status:SetPoint("LEFT", 10, 0)
    status:SetText("")
    self.importStatus = status

    local edit = CreateFrame("EditBox", nil, panel)
    edit:SetMultiLine(false)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(UI.importWide and 0 or UI.CATCH_LIMIT)
    edit:SetFont(Theme.FONT, Theme.sizes.small, "")
    edit:SetTextColor(Theme.Unpack("text"))
    edit:SetPoint("TOPLEFT", status, "TOPRIGHT", 4, 4)
    edit:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 4)
    edit:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    edit:SetScript("OnChar", function(_, letter) UI:ImportCatch(letter) end)
    edit:SetScript("OnTextChanged", function(_, userInput)
        if userInput then UI:ImportCatch() end
    end)
    -- A click anywhere in the panel is a click in the box.
    panel:EnableMouse(true)
    panel:SetScript("OnMouseDown", function() edit:SetFocus() end)
    self.importEdit = edit

    -- Ends a paste: the game hands every letter of one paste over in the
    -- same frame, so the next frame's update has all of it.
    local catcher = CreateFrame("Frame", nil, frame)
    self.importCatcher = catcher

    -- One chip a part, made as needed (UI:ImportChips).
    self.importChipList = {}
    self.importQueue = self.importQueue or {}
    self.importStamp = self.importStamp or 0

    -- How far along reading or adding is.
    local barLabel = Theme.CreateLabel(frame, "small", "text")
    barLabel:SetPoint("TOPLEFT", PADDING, -114 - down)
    barLabel:Hide()
    self.importBarLabel = barLabel

    local bar = CreateFrame("Frame", nil, frame)
    bar:SetHeight(6)
    bar:SetPoint("TOPLEFT", barLabel, "BOTTOMLEFT", 0, -4)
    bar:SetWidth(WIDTH - PADDING * 2)
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(bar)
    back:SetColorTexture(Theme.Unpack("glassAlt"))
    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT")
    fill:SetPoint("BOTTOMLEFT")
    fill:SetColorTexture(Theme.Unpack("accent"))
    bar.fill = fill
    function bar:SetShare(share)
        self.share = math.min(1, math.max(0, tonumber(share) or 0))
        self.fill:SetWidth(math.max(1, (WIDTH - PADDING * 2) * self.share))
    end
    bar:SetShare(0)
    bar:Hide()
    self.importBar = bar

    -- A part pasted twice, or from someone else.
    local note = Theme.CreateLabel(frame, "small", "warn")
    note:SetPoint("TOPLEFT", PADDING, -114 - down)
    note:SetPoint("TOPRIGHT", -PADDING, -114 - down)
    note:SetJustifyV("TOP")
    note:SetWordWrap(true)
    note:SetText("")
    self.importNote = note

    -- What it would do.
    local preview = Theme.CreateLabel(frame, "small", "text")
    preview:SetPoint("TOPLEFT", PADDING, -114 - down)
    preview:SetPoint("TOPRIGHT", -PADDING, -114 - down)
    preview:SetHeight(100)
    preview:SetJustifyV("TOP")
    preview:SetWordWrap(true)
    self.importPreview = preview
    self.importDown = down

    -- Taken in before.
    local heading = Theme.CreateLabel(frame, "small", "accent")
    heading:SetPoint("TOPLEFT", PADDING, -296 - down)
    self.importHeading = heading
    heading:SetText(L["TAKEN IN BEFORE"])
    self.importRows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, frame)
        row:SetPoint("TOPLEFT", PADDING, -316 - down - (i - 1) * 26)
        row:SetPoint("TOPRIGHT", -PADDING, -316 - down - (i - 1) * 26)
        row.place = i
        row:SetHeight(24)
        row.label = Theme.CreateLabel(row, "small", "text")
        row.label:SetPoint("LEFT", 0, 0)
        row.label:SetPoint("RIGHT", row, "RIGHT", -100, 0)
        row.remove = Widgets.CreateButton(row, L["Remove"], function() UI:ImportRemove(row) end,
            { width = 90, height = 22 })
        row.remove:SetPoint("RIGHT", 0, 0)
        row.confirming = false
        row:Hide()
        self.importRows[i] = row
    end
    local none = Theme.CreateLabel(frame, "small", "dim")
    none:SetPoint("TOPLEFT", PADDING, -316)
    none:SetText(L["Nothing yet."])
    self.importNone = none

    local more = Theme.CreateLabel(frame, "tiny", "dim")
    more:SetPoint("TOPLEFT", PADDING, -316 - ROWS * 26)
    more:SetPoint("TOPRIGHT", -PADDING, -316 - ROWS * 26)
    more:SetWordWrap(true)
    more:SetText(L["Remove takes back exactly what that text added. Your own counts are never touched."])
    self.importMore = more

    -- Footer.
    local apply = Widgets.CreateButton(frame, L["Apply"], function() UI:ImportApply() end,
        { width = 90, height = 22, primary = true })
    apply:SetPoint("BOTTOMLEFT", PADDING, 12)
    apply:Hide()
    self.importApply = apply

    local clear = Widgets.CreateButton(frame, L["Clear"], function() UI:ImportClear() end,
        { width = 70, height = 22 })
    clear:SetPoint("LEFT", apply, "RIGHT", 8, 0)
    self.importClear = clear

    local done = Widgets.CreateButton(frame, L["Close"], function() UI:HideImport() end,
        { width = 70, height = 22 })
    done:SetPoint("BOTTOMRIGHT", -PADDING, 12)

    self.importHeight = HEIGHT + down
    frame:Hide()
    if ns.SharedWindow and ns.SharedWindow.KeepSpot then ns.SharedWindow.KeepSpot(frame, "farmer.import") end
    return frame
end

--------------------------------------------------------------------------------
-- Reading what is pasted
--------------------------------------------------------------------------------

-- The parts pasted so far, all one player's (session only; nothing is saved
-- before Apply): importSet = { id, of, last, parts = { [n] = { text, plan } } }.
-- importQueue holds part numbers waiting to be read, one at a time.

--- A line about the last paste (a part twice, someone else's, damaged).
function UI:ImportSay(text)
    self.importNoteBase = text or ""
end

local function Got(set)
    local count = 0
    for _ in pairs(set.parts) do count = count + 1 end
    return count
end

--- One letter came into the box, or (no letter) its text changed. Either
--- way the paste is taken on the next frame, when all of it is in.
function UI:ImportCatch(letter)
    if letter then
        local caught = self.importCaught or {}
        self.importCaught = caught
        caught[#caught + 1] = letter
    end
    if not self.importCatching then
        self.importCatching = true
        self.importCatcher:SetScript("OnUpdate", function() UI:ImportCaught() end)
    end
end

--- The paste is in: take it from the letters caught, or from the box when
--- that holds more. The box is emptied either way.
function UI:ImportCaught()
    self.importCatcher:SetScript("OnUpdate", nil)
    self.importCatching = nil
    local caught = table.concat(self.importCaught or {})
    self.importCaught = nil
    local boxed = self.importEdit:GetText() or ""
    self.importEdit:SetText("")
    -- The box is full and no more letters were caught than it holds: the
    -- game stopped handing letters over at the box's limit, so the paste
    -- was cut. From now on the box takes the whole line.
    if not UI.importWide and #boxed >= UI.CATCH_LIMIT and #caught <= #boxed then
        UI.importWide = true
        self.importEdit:SetMaxLetters(0)
        UI:ImportSay(L["Part of the text got lost in copying. Copy the whole line again."])
        self:ImportShow()
        return
    end
    self:ImportTake(#caught >= #boxed and caught or boxed)
end

--- Take pasted text in: every part in it, checked by its first line.
function UI:ImportTake(text)
    if self.importAdding then
        -- Pasted while parts go in: kept, and read once they are in.
        self.importHeld = self.importHeld or {}
        self.importHeld[#self.importHeld + 1] = text
        return
    end
    UI:ImportSay("")
    for _, piece in ipairs(ns.Transfer.Split(text)) do self:ImportPiece(piece) end
    self:ImportShow()
    self:ImportNext()
end

function UI:ImportPiece(piece)
    local Transfer = ns.Transfer
    local id, n, of = Transfer.Header(piece)
    if not id then
        -- Not a part: Parse says why, from the first line alone.
        Transfer:Parse(piece, function(_, why) UI:ImportSay(why or "") end)
        return
    end
    if id == Transfer:SourceId() then
        UI:ImportSay(L["That's your own data, so there's nothing to take."])
        return
    end
    local set = self.importSet
    if set and (set.id ~= id or set.of ~= of) then
        UI:ImportSay(L["That part is from someone else's data, so it's left out. Paste one player's parts at a time."])
        return
    end
    if not set then
        set = { id = id, of = of, parts = {} }
        self.importSet = set
        self.importDone = nil
    end
    if set.parts[n] then
        UI:ImportSay(L.Format("You pasted part %d twice. It only counts once.", n))
        return
    end
    set.parts[n] = { text = piece }
    set.last = n
    self.importQueue[#self.importQueue + 1] = n
end

--- Read the next part waiting, a bit each frame. Nothing changes yet.
function UI:ImportNext()
    local set = self.importSet
    if self.importReading or not set then return self:ImportShow() end
    local n = table.remove(self.importQueue, 1)
    if not n then return self:ImportShow() end
    local part = set.parts[n]
    if not part or part.plan then return self:ImportNext() end
    self.importReading = n
    self.importBar:SetShare(0)
    self:ImportShow()
    local stamp = self.importStamp
    ns.Transfer:Parse(part.text, function(plan, why)
        if stamp ~= UI.importStamp then return end
        UI.importReading = nil
        if plan then
            part.plan = plan
            part.text = nil
        else
            -- Checksum or shape wrong: left out, so it can be pasted again.
            set.parts[n] = nil
            UI:ImportSay(why or "")
            if not next(set.parts) then UI.importSet = nil end
        end
        UI:ImportNext()
    end, function(share)
        if stamp == UI.importStamp then UI.importBar:SetShare(share) end
    end)
end

--- The parts read so far, in part order, with their numbers.
function UI:ImportPlans()
    local plans, order = {}, {}
    local set = self.importSet
    for n = 1, set and set.of or 0 do
        local part = set.parts[n]
        if part and part.plan then
            plans[#plans + 1] = part.plan
            order[#order + 1] = n
        end
    end
    return plans, order
end

--- Add every part read, one after another, into the same "Imported" entry
--- (Transfer:Apply), so Remove takes back exactly what went in.
function UI:ImportApply()
    local set = self.importSet
    if not set or self.importAdding or self.importReading or #self.importQueue > 0 then return end
    local plans, order = self:ImportPlans()
    if #plans == 0 then return end
    ns.Transfer.ShareNames(plans)
    local adding = { taken = 0, of = set.of }
    self.importAdding = adding

    local function Finish()
        UI.importAdding = nil
        UI:ImportShow()
        UI:ImportList()
        -- What was pasted meanwhile is read now.
        local held = UI.importHeld
        UI.importHeld = nil
        for _, text in ipairs(held or {}) do UI:ImportTake(text) end
    end

    local function Next(i)
        if i > #plans then
            UI.importSet = nil
            UI.importDone = adding.taken
            return Finish()
        end
        adding.part = order[i]
        UI.importBar:SetShare(0)
        UI:ImportShow()
        ns.Transfer:Apply(plans[i], function(taken, why)
            if why == "busy" then
                -- Nothing of this part went in; the parts left wait for
                -- another Apply.
                UI:ImportSay(L["Still working on the last one. Try again in a moment."])
                return Finish()
            end
            adding.taken = adding.taken + (taken or 0)
            set.parts[order[i]] = nil
            Next(i + 1)
        end, function(share) UI.importBar:SetShare(share) end)
    end
    Next(1)
end

function UI:ImportClear()
    if self.importAdding then return end
    self.importStamp = (self.importStamp or 0) + 1
    self.importSet = nil
    self.importQueue = {}
    self.importReading = nil
    self.importDone = nil
    self.importCaught = nil
    UI:ImportSay("")
    self.importEdit:SetText("")
    self:ImportShow()
end

--------------------------------------------------------------------------------
-- Drawing what is there
--------------------------------------------------------------------------------

--- One chip a part: lit once pasted, with a check once read.
function UI:ImportChips(set)
    local chips = self.importChipList
    local count = set and set.of > 1 and set.of or 0
    local width = WIDTH - PADDING * 2
    local x, rows = 0, count > 0 and 1 or 0
    for n = 1, math.max(count, #chips) do
        local chip = chips[n]
        if n <= count then
            if not chip then
                chip = Widgets.CreateChip(self.importFrame, "", function() end)
                chips[n] = chip
            end
            local part = set.parts[n]
            local name = L.Format("Part %d", n)
            chip.label:SetText(part and part.plan and (name .. " " .. CHECK) or name)
            chip:SetWidth(Theme.TextWidth("tiny", name) + 32)
            chip:SetSelected(part ~= nil)
            if x > 0 and x + chip:GetWidth() > width then
                x, rows = 0, rows + 1
            end
            chip.x, chip.row = x, rows
            x = x + chip:GetWidth() + 6
            chip:Show()
        elseif chip then
            chip:Hide()
        end
    end
    return count, rows
end

--- Put the window's lines where they belong for what it shows now.
function UI:ImportShow()
    if not self.importFrame then return end
    local set, adding, reading = self.importSet, self.importAdding, self.importReading
    local Transfer = ns.Transfer

    -- The line in the box.
    local status = ""
    if set and not adding then
        local got = Got(set)
        status = (got == set.of and set.of > 1) and L.Format("Got all %d parts.", set.of)
            or L.Format("Got part %d of %d.", set.last or 1, set.of)
        status = CHECK .. " " .. status
    end
    self.importStatus:SetText(status)

    -- The bar, while a part is read or added.
    local barText
    if adding then
        barText = L.Format("Adding part %d of %d...", adding.part or 1, adding.of)
    elseif reading and set then
        barText = L.Format("Reading part %d of %d...", reading, set.of)
    end
    self.importBarLabel:SetText(barText or "")
    self.importBarLabel:SetShown(barText ~= nil)
    self.importBar:SetShown(barText ~= nil)

    -- What it would add, once every part pasted is read.
    local preview, note, canApply = "", self.importNoteBase or "", false
    local settled = set and not adding and not reading and #self.importQueue == 0
    if self.importDone and not set then
        local taken = self.importDone
        preview = taken == 1 and L.Format("Done. %d entry added to your own.", taken)
            or L.Format("Done. %d entries added to your own.", taken)
        self.importPreview:SetTextColor(Theme.Unpack("good"))
    else
        self.importPreview:SetTextColor(Theme.Unpack("text"))
    end
    if settled then
        local plans = self:ImportPlans()
        if #plans > 0 then
            local all = Transfer.Combine(plans)
            local head
            if #plans < set.of then
                local missing = 1
                while set.parts[missing] do missing = missing + 1 end
                local line = L.Format("Part %d isn't here yet. Paste it, or press Apply to add the %d parts you have.",
                    missing, #plans)
                note = note ~= "" and (note .. "\n" .. line) or line
                head = false
            elseif set.of > 1 then
                head = L.Format("From data made %s, all %d parts.",
                    all.at and Transfer.ShortDate(all.at) or L["an unknown date"], set.of)
            else
                all.part = 1
            end
            preview = Transfer.Describe(all, head)
            canApply = #all.list > 0 and not Transfer.applying
        end
    end
    self.importNoteLine = note
    self.importPreview:SetText(preview)
    self.importApply:SetShown(canApply)

    self:ImportLayout(note)
end

--- Stack chips, bar, note and preview under the box; the list below moves
--- down (and the window grows) only when they need the room.
function UI:ImportLayout(note)
    local down = self.importDown or 0
    local width = WIDTH - PADDING * 2
    local y = -76 - down - BOX_HEIGHT - 6

    local count, rows = self:ImportChips(self.importSet)
    for n = 1, count do
        local chip = self.importChipList[n]
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", self.importFrame, "TOPLEFT", PADDING + chip.x, y - (chip.row - 1) * CHIP_ROW)
    end
    if rows > 0 then y = y - rows * CHIP_ROW - 4 end

    if self.importBar:IsShown() then
        self.importBarLabel:ClearAllPoints()
        self.importBarLabel:SetPoint("TOPLEFT", PADDING, y)
        y = y - 30
    end

    note = note or self.importNoteLine or ""
    self.importNote:SetText(note)
    self.importNote:ClearAllPoints()
    self.importNote:SetPoint("TOPLEFT", PADDING, y)
    self.importNote:SetPoint("TOPRIGHT", -PADDING, y)
    if note ~= "" then
        local h = Theme.WrappedHeight(self.importNote, "small", width)
        self.importNote:SetHeight(h)
        y = y - h - 6
    end

    local previewHeight = Theme.WrappedHeight(self.importPreview, "small", width)
    self.importPreview:ClearAllPoints()
    self.importPreview:SetPoint("TOPLEFT", PADDING, y)
    self.importPreview:SetPoint("TOPRIGHT", -PADDING, y)
    self.importPreview:SetHeight(math.max(1, previewHeight))

    local fixed = -296 - down
    local extra = math.max(0, fixed - (y - previewHeight - 8))
    self.importHeading:ClearAllPoints()
    self.importHeading:SetPoint("TOPLEFT", PADDING, fixed - extra)
    for i, row in ipairs(self.importRows) do
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", PADDING, -316 - down - extra - (i - 1) * 26)
        row:SetPoint("TOPRIGHT", -PADDING, -316 - down - extra - (i - 1) * 26)
    end
    self.importNone:ClearAllPoints()
    self.importNone:SetPoint("TOPLEFT", PADDING, -316 - down - extra)
    self.importMore:ClearAllPoints()
    self.importMore:SetPoint("TOPLEFT", PADDING, -316 - down - extra - ROWS * 26)
    self.importMore:SetPoint("TOPRIGHT", -PADDING, -316 - down - extra - ROWS * 26)
    self.importFrame:SetHeight((self.importHeight or HEIGHT) + extra)
    self.importExtra = extra
end

--- A first click asks; a second, within a few seconds, takes it back out.
function UI:ImportRemove(row)
    if not row.importId or rawget(row, "busy") then return end
    if row.confirming then
        local id = row.importId
        row.confirming = false
        row.busy = true
        row.remove:SetText(L["Removing..."])
        ns.Transfer:Remove(id, function(count, why)
            row.busy = nil
            if why == "busy" then
                row.remove:SetText(L["Remove"])
                UI.importPreview:SetText(L["Still working on the last one. Try again in a moment."])
                return
            end
            UI.importPreview:SetText(count == 1
                and L.Format("Took back what that text added (%d entry).", count)
                or L.Format("Took back what that text added (%d entries).", count))
            UI:ImportList()
        end)
        return
    end
    row.confirming = true
    row.remove:SetText(L["Confirm"])
    C_Timer.After(4, function()
        if row.confirming then
            row.confirming = false
            row.remove:SetText(L["Remove"])
        end
    end)
end

function UI:ImportList()
    if not self.importFrame then return end
    local list = ns.Transfer:List()
    for i, row in ipairs(self.importRows) do
        local item = list[i]
        row.confirming = false
        if item then
            row.importId = item.id
            row.remove:SetText(L["Remove"])
            local when = item.at > 0 and date("%d %b", item.at) or L["earlier"]
            row.label:SetText(item.records == 1
                and L.Format("From %s, taken in %s, %d entry", item.id:sub(1, 6), when, item.records)
                or L.Format("From %s, taken in %s, %d entries", item.id:sub(1, 6), when, item.records))
            row:Show()
        else
            row.importId = nil
            row:Hide()
        end
    end
    self.importNone:SetShown(#list == 0)
end

--------------------------------------------------------------------------------
-- Showing
--------------------------------------------------------------------------------

function UI:ShowImport()
    self:BuildImport()
    self:ImportList()
    self:ImportShow()
    if not self.importFrame:IsShown() then
        self.importFrame:Show()
        ns.Motion:Open(self.importFrame)
    end
    self.importEdit:SetFocus()
    return self.importFrame
end

function UI:HideImport()
    if not self.importFrame then return end
    self.importEdit:ClearFocus()
    self.importFrame:Hide()
end
