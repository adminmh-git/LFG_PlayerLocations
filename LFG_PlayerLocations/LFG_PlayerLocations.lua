-- LFG - Player Locations
--
-- Companion for "LFG - How It Should Be" (by Always Fourth). Shows where a
-- listed player (or a group's leader) is right now, on an extra line under the
-- Browse row, instead of only in the hover tooltip:
--
--   Thrall                                     60  [roles]
--   Stratholme
--   ● Eastern Plaguelands · Light's Hope Chapel
--
-- The dot is the host's dungeon-distance dot (portal icon when the player is
-- already in or at the dungeon). The subzone is added only when Blizzard
-- reports one. Listings with a note share that line: the zone in a fixed-width
-- column, a thin divider, then the note, so all notes start at the same x:
--
--   Jaina                                      58  [roles]
--   Scholomance +2
--   ● Tanaris              | [note] LF healer, fast run
--
-- A "Location" column heading sorts by distance to the dungeon: nearest
-- first, farthest first, default order (same cycle as Level/Role). The
-- sorting itself is the host's own, unused "distance" sort; this addon only
-- adds the heading and stores the choice in the host's per-character sort
-- settings, so it is remembered.
--
-- A small filter button left of that heading hides listings that are too far
-- from the dungeon: show all, up to 3 zones away, same zone, or at the dungeon.
-- One setting for both lists, saved per character. The footer's listing count
-- names the active filter, and "Clear filters" also resets it.
--
-- The host addon is never modified. Everything is hooked at runtime:
-- * Row height: the host adds one extra line to rows that have a note
--   (Filters.GetListingNote). For listings with a location but no note this
--   addon reports a blank note, which gives the row its extra line, and hides
--   the host's note icon again. The details panel always sees the real note.
-- * Rows: LFGEnhanced.CreateRoleBadge catches new rows.
-- * Heading: LFGEnhanced.CreateListingPane -> options.createSortButtons.
-- * Filter: LFGEnhanced.Filters.Matches, the host's own listing filter.
-- If a future host version renames these, the addon stays out of the way (one
-- chat note at most); the host's hover tooltip keeps working either way.
--
-- No extra server traffic: the zone comes with every Group Finder search
-- result. No /who lookups are made.

local ADDON_NAME = (...) or "LFG_PlayerLocations"
local HOST_NAME = "LFG - How It Should Be"
local unpack = unpack or table.unpack

local SPACER_NOTE = " "    -- blank "note": gives a row the host's extra line
local DOT_GAP = 5          -- space between dot and zone text
local DIVIDER_GAP = 8      -- space on each side of the zone/note divider
local DIVIDER_HEIGHT = 12
local DIVIDER_COLOR = { 0.91, 0.77, 0.50, 0.45 }
local COLUMN_REFERENCE = "Eastern Plaguelands"  -- zone column fits this; longer names get "..."
local LEVEL_GAP = 8        -- the heading ends this far before the level column
local MIN_WIDTH = 36       -- hide rather than show a few letters
local NOTE_SHARE = 0.45    -- with a real note, the zone column gets at most this much of the row
local ZONE_COLOR = { 0.80, 0.76, 0.69 }
local SUBZONE_HEX = "|cff9a9082"
local FALLBACK_DOT = 8
local FALLBACK_LINE_HEIGHT = 15
local FALLBACK_COLORS = {
    near = { 0.30, 0.90, 0.40 },
    nearby = { 1, 0.78, 0.18 },
    far = { 1, 0.48, 0.12 },
    otherContinent = { 1, 0.30, 0.25 },
    unknown = { 0.56, 0.56, 0.56 },
}

local host
local installed = false
local reportedError = false
local detailsWrapped = false
local filterWrapped = false
local inDetails = false

-- Forever can hide Group Finder values while chat messaging is locked down
-- (same check the host uses before touching a value).
local function Readable(value, kind)
    if canaccessvalue and not canaccessvalue(value) then return nil end
    if kind and type(value) ~= kind then return nil end
    return value
end

local function Text(value)
    value = Readable(value, "string")
    return value and value:find("%S") and value or nil
end

local function Escape(value)
    return (value:gsub("|", "||"))
end

local function ReportError(err)
    if reportedError then return end
    reportedError = true
    LFG_PlayerLocations_LastError = tostring(err)
    print("|cff80b380LFG - Player Locations:|r could not show a location (" .. tostring(err)
        .. "). \"LFG - How It Should Be\" may have changed; its hover tooltip still works.")
end

local function GetArea(entry)
    if Readable(entry.isDelisted, "boolean") == true then return nil end
    local leader = Readable(entry.leader, "table")
    return Text(entry.areaName) or (leader and Text(leader.areaName)) or nil
end

local function GetProximity(entry, area)
    local provider = Readable(host.ActivityProximity, "table")
    if not provider or type(provider.Get) ~= "function" then return nil end
    local activities = Readable(entry.activities, "table")
    if not activities then
        local activity = Text(entry.activity)
        activities = activity and { activity } or nil
    end
    local ok, result = pcall(provider.Get, provider, area, Readable(entry.activityIDs, "table"), activities)
    return ok and Readable(result, "table") or nil
end

-- Returns zone label, subzone label (nil when the reported area is the zone).
local function Labels(area, proximity)
    local parent = proximity and Text(proximity.parentZoneName)
    if parent and parent:lower() ~= area:lower() then
        return Escape(parent), Escape(area)
    end
    return Escape(area), nil
end

-- Returns the horizontal space the dot needs (0 when there is no dot).
local function SetDot(dot, proximity)
    if not proximity then
        dot:Hide()
        return 0
    end
    if type(host.SetActivityProximityIcon) == "function" then
        local ok, width = pcall(host.SetActivityProximityIcon, dot, proximity)
        if ok and type(width) == "number" and width > 0 then
            dot:Show()
            return dot:GetWidth() + DOT_GAP
        end
    end
    local color = FALLBACK_COLORS[Readable(proximity.status, "string") or "unknown"] or FALLBACK_COLORS.unknown
    dot:SetAtlas("CircleMask", false)
    dot:SetSize(FALLBACK_DOT, FALLBACK_DOT)
    dot:SetVertexColor(color[1], color[2], color[3])
    dot:Show()
    return FALLBACK_DOT + DOT_GAP
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

-- Moves the host's note icon and note text right by `shift` px (0 = where the
-- host put them). Uses the positions the host last gave them.
local function ShiftNote(row, shift)
    local loc = row.lfgPlayerLocation
    loc.applying = true
    if loc.iconX then row.noteIcon:SetPoint("TOPLEFT", row, "TOPLEFT", loc.iconX + shift, loc.iconY) end
    if loc.lineX then row.noteLine:SetPoint("TOPLEFT", row, "TOPLEFT", loc.lineX + shift, loc.lineY) end
    loc.applying = false
end

-- Width of the zone column (dot + text) on rows with a note. Measured once in
-- the real font, so it follows the client's font size.
local columnTextWidth
local function ZoneColumnWidth(text)
    if not columnTextWidth then
        text:SetText(COLUMN_REFERENCE)
        local width = text:GetUnboundedStringWidth()
        if type(width) == "number" and width > 0 then columnTextWidth = math.ceil(width) + 1 end
    end
    return (columnTextWidth or 120) + FALLBACK_DOT + DOT_GAP
end

local function HideLine(row)
    local loc = row.lfgPlayerLocation
    loc.text:Hide()
    loc.dot:Hide()
    loc.divider:Hide()
    ShiftNote(row, 0)
end

local function Layout(row)
    local loc = row.lfgPlayerLocation
    local text, dot, divider = loc.text, loc.dot, loc.divider
    -- Only draw when the host actually gave this row its extra line (it does
    -- for any row with a note, including our blank one).
    if not loc.zone or row.noteText == nil or loc.lineY == nil then
        HideLine(row)
        return
    end
    local realNote = row.noteText ~= SPACER_NOTE
    local left = loc.iconX or 8
    local rowWidth = row:GetWidth() or 0
    -- Space for dot + zone: a fixed column next to a real note, else the line.
    local columnWidth
    if realNote then
        columnWidth = ZoneColumnWidth(text)
        if rowWidth > 0 then columnWidth = math.min(columnWidth, math.floor(rowWidth * NOTE_SHARE)) end
    elseif rowWidth > 0 then
        columnWidth = rowWidth - left - 8
    end
    text:SetText(realNote and loc.zone or loc.full)
    local width = math.ceil(text:GetUnboundedStringWidth() or 0) + 1
    if columnWidth then
        local available = columnWidth - loc.dotWidth
        if available < MIN_WIDTH then
            HideLine(row)
            return
        end
        width = math.min(width, math.floor(available))
    end
    local lineHeight = row.noteLine:GetHeight()
    if type(lineHeight) ~= "number" or lineHeight <= 0 then lineHeight = FALLBACK_LINE_HEIGHT end
    local centerY = loc.lineY - lineHeight / 2
    text:ClearAllPoints()
    text:SetPoint("LEFT", row, "TOPLEFT", left + loc.dotWidth, centerY)
    text:SetWidth(width)  -- longer labels get cut with "..." by the client
    text:Show()
    dot:ClearAllPoints()
    dot:SetPoint("RIGHT", text, "LEFT", -DOT_GAP, 0)
    dot:SetShown(loc.dotWidth > 0)
    if realNote then
        local dividerX = left + columnWidth + DIVIDER_GAP
        divider:ClearAllPoints()
        divider:SetPoint("LEFT", row, "TOPLEFT", dividerX, centerY)
        divider:Show()
        ShiftNote(row, dividerX + 1 + DIVIDER_GAP - left)
    else
        divider:Hide()
        ShiftNote(row, 0)
    end
end

local function Update(row)
    local loc = row.lfgPlayerLocation
    -- The host shows its note icon for any note, including our blank one.
    if row.noteText == SPACER_NOTE then
        row.noteIcon:Hide()
        row.noteLine:Hide()
    end
    loc.zone, loc.full, loc.dotWidth = nil, nil, 0
    local entry = Readable(row.entry, "table")
    local area = entry and GetArea(entry)
    if area then
        local proximity = GetProximity(entry, area)
        local zone, subzone = Labels(area, proximity)
        loc.zone = zone
        loc.full = subzone and (zone .. " " .. SUBZONE_HEX .. "· " .. subzone .. "|r") or zone
        loc.dotWidth = SetDot(loc.dot, proximity)
    end
    Layout(row)
end

local function Hide(row)
    local loc = row.lfgPlayerLocation
    loc.zone, loc.full = nil, nil
    loc.text:Hide()
    loc.dot:Hide()
    loc.divider:Hide()
    loc.applying = false
    pcall(ShiftNote, row, 0)
end

local function Safe(fn, row)
    local ok, err = pcall(fn, row)
    if not ok then
        pcall(Hide, row)
        ReportError(err)
    end
end

-- Remembers where the host puts its note icon/text (TOPLEFT x, y on the row).
local function NotePointHook(row, key)
    return function(_, point, a, b, c, d)
        local loc = row.lfgPlayerLocation
        if loc.applying or point ~= "TOPLEFT" then return end
        local x, y
        if type(a) == "number" then x, y = a, b else x, y = c, d end
        if type(x) ~= "number" or type(y) ~= "number" then return end
        loc[key .. "X"], loc[key .. "Y"] = x, y
        Safe(Layout, row)
    end
end

local function Attach(row)
    -- Browse rows only; the whisper list has its own layout.
    if row.lfgPlayerLocation or row.isWhisper ~= false then return end
    local activity, noteIcon, noteLine = row.activity, row.noteIcon, row.noteLine
    if type(activity) ~= "table" or type(activity.SetText) ~= "function"
        or type(noteIcon) ~= "table" or type(noteIcon.SetPoint) ~= "function"
        or type(noteLine) ~= "table" or type(noteLine.GetUnboundedStringWidth) ~= "function" then return end

    local text = row:CreateFontString(nil, "ARTWORK")
    text:SetFontObject(activity:GetFontObject() or GameFontHighlightSmall)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(false)
    text:SetMaxLines(1)
    text:SetTextColor(ZONE_COLOR[1], ZONE_COLOR[2], ZONE_COLOR[3])
    text:Hide()
    local dot = row:CreateTexture(nil, "ARTWORK")
    dot:SetSize(FALLBACK_DOT, FALLBACK_DOT)
    dot:Hide()
    local divider = row:CreateTexture(nil, "ARTWORK")
    divider:SetSize(1, DIVIDER_HEIGHT)
    divider:SetColorTexture(DIVIDER_COLOR[1], DIVIDER_COLOR[2], DIVIDER_COLOR[3], DIVIDER_COLOR[4])
    divider:Hide()
    row.lfgPlayerLocation = { text = text, dot = dot, divider = divider, dotWidth = 0 }

    -- The host fills a row (row.entry, note, then the activity text), places
    -- the note line in its row layout, and resizes rows with the window.
    hooksecurefunc(activity, "SetText", function() Safe(Update, row) end)
    hooksecurefunc(noteIcon, "SetPoint", NotePointHook(row, "icon"))
    hooksecurefunc(noteLine, "SetPoint", NotePointHook(row, "line"))
    row:HookScript("OnSizeChanged", function() Safe(Layout, row) end)
end

-- Every Browse row creates its role badges right after its name, level,
-- activity and note cells, so the badge factory is where new rows are caught.
local function OnRoleBadge(parent)
    local ok, err = pcall(function()
        local row = type(parent) == "table" and type(parent.GetParent) == "function" and parent:GetParent()
        if type(row) == "table" and row.roleBar == parent then Attach(row) end
    end)
    if not ok then ReportError(err) end
end

---------------------------------------------------------------------------
-- Extra line: blank note for listings with a location
---------------------------------------------------------------------------

-- The details panel shows any note it gets as a note card, so it must only
-- ever see real notes: flag its update while it runs.
local function WrapDetails()
    local original = host.CreateListingDetails
    if type(original) ~= "function" then return end
    host.CreateListingDetails = function(...)
        local drawer = original(...)
        local ok, err = pcall(function()
            local update = drawer.UpdateListing
            if type(update) ~= "function" then return end
            drawer.UpdateListing = function(self, ...)
                local previous = inDetails
                inDetails = true
                local results = { pcall(update, self, ...) }
                inDetails = previous
                if not results[1] then error(results[2], 0) end
                return unpack(results, 2)
            end
        end)
        if not ok then ReportError(err) end
        return drawer
    end
    detailsWrapped = true
end

local function WrapNotes()
    local filters = Readable(host.Filters, "table")
    local original = filters and filters.GetListingNote
    if type(original) ~= "function" then return end
    filters.GetListingNote = function(entry, ...)
        local note = original(entry, ...)
        if note ~= nil or inDetails then return note end
        local ok, area = pcall(function()
            local listing = Readable(entry, "table")
            return listing and Readable(listing.isWhisper, "boolean") ~= true and GetArea(listing) or nil
        end)
        if ok and area then return SPACER_NOTE end
        return note
    end
end

---------------------------------------------------------------------------
-- Location filter: only show listings near the dungeon
---------------------------------------------------------------------------

-- One setting for both lists, saved per character in
-- LFG_PlayerLocationsCharDB.locationFilter. Each level keeps everything closer.
local FILTER_KEY = "lfgPlayerLocationsFilter"
local FILTER_TITLE = "Location filter"
local FILTER_SIZE = 20
local FILTER_GAP = 6       -- space between the filter button and the heading
local FILTER_CHOICES = {
    { label = "All locations" },
    { value = "nearby", label = "Up to 3 zones away", short = "Within 3 zones",
        where = "in the dungeon's zone or up to 3 zones away", proximity = { status = "nearby" } },
    { value = "zone", label = "Same zone as dungeon", short = "Same zone only",
        where = "in the dungeon's zone", proximity = { status = "near" } },
    { value = "dungeon", label = "In dungeon or at entrance", short = "At dungeon only",
        where = "in the dungeon or at its entrance", proximity = { status = "near", atDungeon = true } },
}
local FILTER_OFF_DOT = { status = "unknown" }
local FILTER_LOOK = {   -- the host's filter button colours: selected / not selected
    on = { border = { 0.96, 0.73, 0.37 }, fill = { 0.52, 0.36, 0.195 } },
    off = { border = { 0.54, 0.42, 0.29 }, fill = { 0.19, 0.155, 0.125 } },
}
local filterControls = {}
local panelBody, panelHooked, countApplying = nil, false, false
local SetFilter  -- defined below; HookPanel's "Clear filters" hook needs it

local function FilterChoice(value)
    for _, choice in ipairs(FILTER_CHOICES) do
        if value ~= nil and choice.value == value then return choice end
    end
    return FILTER_CHOICES[1]
end

local function GetFilter()
    local db = Readable(LFG_PlayerLocationsCharDB, "table")
    return FilterChoice(db and Readable(db.locationFilter, "string")).value
end

-- Is the player (or group leader) close enough to the listed dungeon?
-- Unknown distances never pass an active filter.
local function NearEnough(listing, filter)
    local entry = Readable(listing, "table")
    local area = entry and GetArea(entry)
    local proximity = area and GetProximity(entry, area)
    if not proximity then return false end
    local status = Readable(proximity.status, "string")
    if filter == "dungeon" then
        return status == "near" and Readable(proximity.atDungeon, "boolean") == true
    elseif filter == "zone" then
        return status == "near"
    end
    return status == "near" or status == "nearby"
end

local function UpdateFilterButtons()
    local choice = FilterChoice(GetFilter())
    local look = choice.value and FILTER_LOOK.on or FILTER_LOOK.off
    for _, control in pairs(filterControls) do
        control.border:SetColorTexture(look.border[1], look.border[2], look.border[3], 1)
        control.fill:SetColorTexture(look.fill[1], look.fill[2], look.fill[3], 1)
        SetDot(control.icon, choice.proximity or FILTER_OFF_DOT)
        control.icon:SetAlpha(choice.value and 1 or 0.6)
    end
end

-- The host's footer shows "12 listings"; add the active filter to it, and let
-- "Clear filters" reset it too. Both are built right after the list panes.
local function HookPanel()
    if panelHooked or not panelBody then return end
    local frame = type(panelBody.GetParent) == "function" and panelBody:GetParent()
    local count = type(frame) == "table" and frame.resultCount
    if type(count) ~= "table" or type(count.SetText) ~= "function" then return end
    panelHooked = true
    hooksecurefunc(count, "SetText", function(self, text)
        if countApplying then return end
        local suffix = FilterChoice(GetFilter()).short
        text = Readable(text, "string")
        if not suffix or not text or text == "" then return end
        countApplying = true
        pcall(self.SetText, self, text .. " · " .. suffix)
        countApplying = false
    end)
    local clear = frame.clearFiltersButton
    if type(clear) == "table" and type(clear.HookScript) == "function" then
        clear:HookScript("OnClick", function()
            if GetFilter() then SetFilter(nil) end
        end)
    end
end

SetFilter = function(value)
    if type(LFG_PlayerLocationsCharDB) ~= "table" then LFG_PlayerLocationsCharDB = {} end
    LFG_PlayerLocationsCharDB.locationFilter = value
    UpdateFilterButtons()
    pcall(HookPanel)
    if type(host.OnOptionsChanged) == "function" then
        local ok, err = pcall(host.OnOptionsChanged, FILTER_KEY)
        if not ok then ReportError(err) end
    end
end

local function ChoiceText(choice)
    local text = choice.label
    if choice.proximity and type(host.ActivityProximityMarkup) == "function" then
        local ok, markup = pcall(host.ActivityProximityMarkup, choice.proximity)
        if ok and type(markup) == "string" then text = markup .. "  " .. text end
    end
    return text
end

local function OpenFilterMenu(owner)
    if not (MenuUtil and type(MenuUtil.CreateContextMenu) == "function") then
        -- No menu API: step through the choices instead.
        local current = GetFilter()
        for index, choice in ipairs(FILTER_CHOICES) do
            if choice.value == current then
                SetFilter((FILTER_CHOICES[index + 1] or FILTER_CHOICES[1]).value)
                return
            end
        end
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(FILTER_TITLE)
        for index, choice in ipairs(FILTER_CHOICES) do
            root:CreateRadio(ChoiceText(choice),
                function() return GetFilter() == choice.value end,
                function() SetFilter(choice.value) end, index)
        end
    end)
end

local function ShowFilterTooltip(owner)
    local choice = FilterChoice(GetFilter())
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(FILTER_TITLE)
    if choice.value then
        GameTooltip:AddLine("Showing only players and groups whose player or leader is "
            .. choice.where .. ". Unknown locations are hidden.", 1, 1, 1, true)
    else
        GameTooltip:AddLine("Showing all locations.", 1, 1, 1, true)
    end
    GameTooltip:AddLine("Click to choose, right-click to show all. Applies to Groups and Solo Players.",
        0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

local function AddFilterButton(header, heading, kind)
    local button = CreateFrame("Button", nil, header)
    button:SetSize(FILTER_SIZE, FILTER_SIZE)
    button:SetPoint("RIGHT", heading, "LEFT", -FILTER_GAP, 0)
    if type(button.RegisterForClicks) == "function" then button:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    local border = button:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    local fill = button:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.79, 0.51, 0.28)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER")

    button:SetScript("OnClick", function(self, mouseButton)
        GameTooltip:Hide()
        if mouseButton == "RightButton" then
            if GetFilter() then SetFilter(nil) end
        else
            OpenFilterMenu(self)
        end
    end)
    button:SetScript("OnEnter", ShowFilterTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button.border, button.fill, button.icon = border, fill, icon
    filterControls[kind] = { button = button, border = border, fill = fill, icon = icon }
    UpdateFilterButtons()
end

-- Hooks the host's own listing filter. Runs for each loaded listing on every
-- refresh, after the host's role, level, class and playstyle checks.
local function WrapMatches()
    local filters = Readable(host.Filters, "table")
    local original = filters and filters.Matches
    if type(original) ~= "function" then return end
    filters.Matches = function(listing, ...)
        local matches = original(listing, ...)
        if not matches then return matches end
        if not panelHooked then pcall(HookPanel) end
        local filter = GetFilter()
        if not filter then return matches end
        local ok, near = pcall(NearEnough, listing, filter)
        if not ok then
            ReportError(near)
            return matches
        end
        return near
    end
    filterWrapped = true
end

---------------------------------------------------------------------------
-- "Location" heading: sort by distance
---------------------------------------------------------------------------

local SORT_KEY = "distance"
local SORT_LABEL = "Location"
local SORT_HINT = "Sort by how far the player or group leader is from the dungeon: "
    .. "nearest first, then farthest first, then default order. Unknown locations stay at the bottom."
local SORT_ARROW = "Interface\\AddOns\\" .. HOST_NAME .. "\\SortDirection.tga"
local sortControls = {}

local function GetSort(kind)
    local db = Readable(LFGEnhancedCharacterDB, "table")
    local sorts = db and Readable(db.listingSort, "table")
    return sorts and Readable(sorts[kind], "table")
end

local function HideHostArrows(hostButtons)
    for _, hostButton in pairs(hostButtons) do
        if type(hostButton) == "table" and type(hostButton.GetChildren) == "function" then
            for _, child in ipairs({ hostButton:GetChildren() }) do
                if type(child.SetDescending) == "function" then child:Hide() end
            end
        end
    end
end

local function UpdateSortIndicator(kind)
    local control = sortControls[kind]
    if not control then return end
    local sort = GetSort(kind)
    local active = sort ~= nil and sort.column == SORT_KEY
    control.arrow:SetShown(active)
    if not active then return end
    -- The host's "descending" for distance means descending closeness, i.e.
    -- nearest first; draw that as the normal (ascending) arrow.
    local flip = sort.descending ~= true
    control.arrow.art:SetTexCoord(0, 1, flip and 1 or 0, flip and 0 or 1)
    HideHostArrows(control.hostButtons)
end

local function OnSortClick(kind)
    local sort = GetSort(kind)
    if not sort then return end
    if sort.column ~= SORT_KEY then
        sort.column, sort.descending = SORT_KEY, true
    elseif sort.descending then
        sort.descending = false
    else
        sort.column, sort.descending = nil, nil
    end
    UpdateSortIndicator(kind)
    if type(host.OnOptionsChanged) == "function" then
        local ok, err = pcall(host.OnOptionsChanged, "lfgPlayerLocationsSort")
        if not ok then ReportError(err) end
    end
end

local function AddSortButton(header, hostButtons, kind)
    local level = Readable(hostButtons, "table") and hostButtons.level
    if type(level) ~= "table" or type(level.SetPoint) ~= "function" then return end

    local button = CreateFrame("Button", nil, header)
    local label = button:CreateFontString(nil, "ARTWORK")
    label:SetFontObject(_G.LFGEnhancedHeadingFont or GameFontNormal)
    label:SetText(SORT_LABEL)
    label:SetPoint("LEFT", 0, 0)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    label:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
    local arrow = CreateFrame("Frame", nil, button)
    arrow:SetSize(14, 14)
    arrow:SetPoint("LEFT", label, "RIGHT", 3, 0)
    arrow:EnableMouse(false)
    arrow.art = arrow:CreateTexture(nil, "OVERLAY")
    arrow.art:SetAllPoints()
    arrow.art:SetTexture(SORT_ARROW)
    arrow.art:SetVertexColor(1, 0.82, 0, 1)
    arrow:Hide()
    button:SetSize(math.ceil(label:GetUnboundedStringWidth() or 60) + 3 + 14, 22)

    button:SetScript("OnClick", function() OnSortClick(kind) end)
    button:SetScript("OnEnter", function(self)
        label:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(SORT_LABEL)
        GameTooltip:AddLine(SORT_HINT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        label:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
        GameTooltip:Hide()
    end)

    -- Sits just before the level column, which the host places with
    -- SetPoint("TOPLEFT", x, y).
    hooksecurefunc(level, "SetPoint", function(_, point, x, y)
        if point ~= "TOPLEFT" or type(x) ~= "number" or type(y) ~= "number" then return end
        button:ClearAllPoints()
        button:SetPoint("TOPRIGHT", header, "TOPLEFT", x - LEVEL_GAP, y)
        local height = level:GetHeight()
        if type(height) == "number" and height > 0 then button:SetHeight(height) end
    end)
    -- Clicking Level/Role switches away from distance: hide our arrow.
    for _, hostButton in pairs(hostButtons) do
        if type(hostButton) == "table" and type(hostButton.HookScript) == "function" then
            hostButton:HookScript("OnClick", function() UpdateSortIndicator(kind) end)
        end
    end

    sortControls[kind] = { button = button, arrow = arrow, hostButtons = hostButtons }
    UpdateSortIndicator(kind)

    -- The filter button sits left of the heading and moves with it.
    if filterWrapped then
        local added, err = pcall(AddFilterButton, header, button, kind)
        if not added then ReportError(err) end
    end
end

-- The Browse panes are built once, at login. Catch the group and player panes
-- (not the whisper list) and add the heading next to the host's own ones.
local function WrapListingPanes()
    local original = host.CreateListingPane
    if type(original) ~= "function" then return end
    host.CreateListingPane = function(parent, options)
        local ok, kind = pcall(function()
            if type(options) ~= "table" or options.classLabel ~= nil
                or type(options.createSortButtons) ~= "function" then return nil end
            return options.groupRoles and "group" or "player"
        end)
        if ok and kind then
            local createSortButtons = options.createSortButtons
            options.createSortButtons = function(header)
                local buttons = createSortButtons(header)
                local added, err = pcall(AddSortButton, header, buttons, kind)
                if not added then ReportError(err) end
                return buttons
            end
            -- The footer (listing count, "Clear filters") is built right
            -- after the panes, in the same frame.
            panelBody = type(parent) == "table" and parent or panelBody
            if filterWrapped and C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0, function() pcall(HookPanel) end)
            end
        end
        return original(parent, options)
    end
end

---------------------------------------------------------------------------
-- Install
---------------------------------------------------------------------------

local function Install()
    if installed then return true end
    host = Readable(LFGEnhanced, "table")
    if not host or type(host.CreateRoleBadge) ~= "function" then return false end
    installed = true
    hooksecurefunc(host, "CreateRoleBadge", OnRoleBadge)
    WrapMatches()  -- before the panes, so they only get a filter button when it works
    WrapListingPanes()
    WrapDetails()
    -- Without the details guard a blank note would show up as an empty note
    -- card there, so the extra line is only used when the guard is in place.
    if detailsWrapped then WrapNotes() end
    return true
end

-- The saved filter arrives after this file has run (ADDON_LOADED for this
-- addon); redraw the filter buttons in case they already exist.
do
    local saved = CreateFrame("Frame")
    saved:RegisterEvent("ADDON_LOADED")
    saved:SetScript("OnEvent", function(self, _, name)
        if name ~= ADDON_NAME then return end
        self:UnregisterAllEvents()
        if host then pcall(UpdateFilterButtons) end
    end)
end

-- Normally the host loads first (OptionalDeps). If not, hook as soon as it has
-- loaded; its Browse panel is only built at login or later.
if not Install() then
    local events = CreateFrame("Frame")
    events:RegisterEvent("ADDON_LOADED")
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function(self, event, name)
        if (event == "ADDON_LOADED" and name == HOST_NAME) or event == "PLAYER_LOGIN" then
            if Install() or event == "PLAYER_LOGIN" then
                self:UnregisterAllEvents()
            end
        end
    end)
end
