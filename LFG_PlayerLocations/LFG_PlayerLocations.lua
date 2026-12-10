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
-- first, farthest first, default order (same cycle as Level/Role). This addon
-- re-orders the host's list itself, right before the host draws it, and
-- remembers the choice per character. (Hosts up to 1.9.8 had a usable
-- "distance" sort key; 1.9.10+ ignore it while their own Location column is
-- switched off. If a host version ships that column, this addon leaves the
-- sorting to the host.)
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
-- * Sorting: the pane's SetListings (the host's list, already filtered and
--   sorted) is re-ordered in place before the host draws it.
-- * Filter: LFGEnhanced.Filters.Matches, the host's own listing filter.
-- * "Clear filters": Filters.ClearHiddenListings / HasHiddenListings, which
--   only the host's Clear filters button uses.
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

-- The player's area, or for a group its leader's (leader first, like the
-- host's own distance code since 1.9.12).
local function GetArea(entry)
    if Readable(entry.isDelisted, "boolean") == true then return nil end
    local leader = Readable(entry.leader, "table")
    return (leader and Text(leader.areaName)) or Text(entry.areaName) or nil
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
local panelBody, hostPanel, panelHooked, countApplying = nil, nil, false, false

local function CharDB()
    if type(LFG_PlayerLocationsCharDB) ~= "table" then LFG_PlayerLocationsCharDB = {} end
    return LFG_PlayerLocationsCharDB
end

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

-- The host's footer shows "12 listings"; add the active filter to it. It is
-- built right after the list panes, in the panes' parent frame (the panel).
local function HookPanel()
    if panelHooked or not panelBody then return end
    local frame = type(panelBody.GetParent) == "function" and panelBody:GetParent()
    local count = type(frame) == "table" and frame.resultCount
    if type(count) ~= "table" or type(count.SetText) ~= "function" then return end
    panelHooked = true
    hostPanel = frame
    hooksecurefunc(count, "SetText", function(self, text)
        if countApplying then return end
        local suffix = FilterChoice(GetFilter()).short
        text = Readable(text, "string")
        if not suffix or not text or text == "" then return end
        countApplying = true
        pcall(self.SetText, self, text .. " · " .. suffix)
        countApplying = false
    end)
end

-- quiet = the caller refreshes the lists itself (the host's Clear filters).
local function SetFilter(value, quiet)
    CharDB().locationFilter = value
    UpdateFilterButtons()
    pcall(HookPanel)
    -- Show or hide the host's "Clear filters" button (it asks HasHiddenListings).
    if hostPanel and type(hostPanel.UpdateClearFilters) == "function" then
        pcall(hostPanel.UpdateClearFilters)
    end
    if quiet then return end
    if type(host.OnOptionsChanged) == "function" then
        local ok, err = pcall(host.OnOptionsChanged, FILTER_KEY)
        if not ok then ReportError(err) end
    end
end

-- The host's "Clear filters" button resets its own filters, then calls
-- Filters.ClearHiddenListings and refreshes the lists; whether the button is
-- shown comes from Filters.HasHiddenListings. Both are used only there
-- (host 1.9.7+), so they carry the location filter too.
local function WrapClearFilters()
    local filters = Readable(host.Filters, "table")
    if not filters then return end
    local clear = filters.ClearHiddenListings
    if type(clear) == "function" then
        filters.ClearHiddenListings = function(...)
            local result = clear(...)
            if GetFilter() then
                local ok, err = pcall(SetFilter, nil, true)
                if not ok then ReportError(err) end
            end
            return result
        end
    end
    local has = filters.HasHiddenListings
    if type(has) == "function" then
        filters.HasHiddenListings = function(...)
            if has(...) then return true end
            return GetFilter() ~= nil
        end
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

-- The choice lives in LFG_PlayerLocationsCharDB.sort[kind] = "near" | "far"
-- (nil = the host's order). The host sorts and filters its list as usual;
-- the pane's SetListings is wrapped and re-orders that list in place by
-- distance before the host draws it. Ties keep the host's order.

local SORT_NEAR, SORT_FAR = "near", "far"
local HOST_SORT_KEY = "distance"   -- the host's own (since 1.9.10 switched-off) key
local SORT_LABEL = "Location"
local SORT_HINT = "Sort by how far the player or group leader is from the dungeon: "
    .. "nearest first, then farthest first, then default order. Unknown locations stay at the bottom."
local SORT_ARROW = "Interface\\AddOns\\" .. HOST_NAME .. "\\SortDirection.tga"
local sortControls = {}
local sortPanes = {}
local savedLoaded = false   -- our saved variables have arrived (ADDON_LOADED)

local function GetSort(kind)
    local db = Readable(LFG_PlayerLocationsCharDB, "table")
    local sorts = db and Readable(db.sort, "table")
    local mode = sorts and Readable(sorts[kind], "string")
    if mode == SORT_NEAR or mode == SORT_FAR then return mode end
    return nil
end

local function StoreSort(kind, mode)
    local db = CharDB()
    if type(db.sort) ~= "table" then db.sort = {} end
    db.sort[kind] = mode
end

-- The host's per-character sort for a list kind: { column, descending }.
local function HostSort(kind)
    local db = Readable(LFGEnhancedCharacterDB, "table")
    local sorts = db and Readable(db.listingSort, "table")
    return sorts and Readable(sorts[kind], "table")
end

-- Up to 1.4.0 the choice was stored as the host's "distance" sort, where
-- descending meant nearest first. Hosts 1.9.10+ ignore that key, so move it
-- over once per character and list, and give the host back its default order.
local function MigrateSort(kind)
    if not savedLoaded then return end
    local db = CharDB()
    if type(db.sortMigrated) ~= "table" then db.sortMigrated = {} end
    if db.sortMigrated[kind] then return end
    local sort = HostSort(kind)
    if not sort then return end   -- host settings not there yet: next time
    if sort.column == HOST_SORT_KEY then
        if not GetSort(kind) then StoreSort(kind, sort.descending == true and SORT_NEAR or SORT_FAR) end
        sort.column, sort.descending = nil, nil
    end
    db.sortMigrated[kind] = true
end

-- Sort key, like the host's own distance sort: in the dungeon or at its
-- entrance first, then by zones away, another continent after that.
-- nil = unknown; those always stay at the bottom.
local function DistanceKey(entry)
    entry = Readable(entry, "table")
    local area = entry and GetArea(entry)
    local proximity = area and GetProximity(entry, area)
    if not proximity then return nil end
    local status = Readable(proximity.status, "string")
    if status == "otherContinent" then return math.huge end
    if status == "near" and Readable(proximity.atDungeon, "boolean") == true then return -1 end
    local steps = Readable(proximity.zoneSteps, "number")
    if (status == "near" or status == "nearby" or status == "far")
        and steps and steps >= 0 and steps < math.huge then
        return steps
    end
    if status == "near" then return 0 end
    return nil
end

local function SortByDistance(list, farFirst)
    local keys, positions = {}, {}
    for index, entry in ipairs(list) do
        positions[entry] = positions[entry] or index
        local ok, key = pcall(DistanceKey, entry)
        if ok then keys[entry] = key end
    end
    table.sort(list, function(left, right)
        local leftKey, rightKey = keys[left], keys[right]
        if leftKey ~= rightKey then
            if leftKey == nil then return false end
            if rightKey == nil then return true end
            if farFirst then return leftKey > rightKey end
            return leftKey < rightKey
        end
        return (positions[left] or 0) < (positions[right] or 0)
    end)
end

-- The host calls pane:SetListings(list, ...) with the filtered, sorted list.
local function WrapSetListings(pane, kind)
    local original = type(pane) == "table" and pane.SetListings
    if type(original) ~= "function" then return end
    sortPanes[kind] = pane
    pane.SetListings = function(self, list, ...)
        local mode = GetSort(kind)
        if mode and type(list) == "table" and #list > 1 then
            local ok, err = pcall(SortByDistance, list, mode == SORT_FAR)
            if not ok then ReportError(err) end
        end
        return original(self, list, ...)
    end
end

-- The host skips drawing a list whose entries did not change. After a sort
-- change only the order does, so make it draw the list again.
local function ForgetPresented(kind)
    local pane = sortPanes[kind]
    if type(pane) == "table" then pane.browsePresentedListings = nil end
end

local function UpdateSortIndicator(kind)
    local control = sortControls[kind]
    if not control then return end
    local mode = GetSort(kind)
    control.arrow:SetShown(mode ~= nil)
    if not mode then return end
    -- Nearest first is the normal arrow, farthest first the flipped one.
    local flip = mode == SORT_FAR
    control.arrow.art:SetTexCoord(0, 1, flip and 1 or 0, flip and 0 or 1)
end

local function OnSortClick(kind)
    local mode = GetSort(kind)
    local nextMode = (mode == nil and SORT_NEAR) or (mode == SORT_NEAR and SORT_FAR) or nil
    StoreSort(kind, nextMode)
    if nextMode then
        -- Sort on top of the host's default order, not on top of Level/Role.
        local sort = HostSort(kind)
        if sort then sort.column, sort.descending = nil, nil end
    end
    UpdateSortIndicator(kind)
    ForgetPresented(kind)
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
    -- Clicking Level/Role sorts by that instead: drop ours first. PreClick runs
    -- before the host's OnClick, which sorts and redraws the list.
    for _, hostButton in pairs(hostButtons) do
        if type(hostButton) == "table" and type(hostButton.HookScript) == "function" then
            hostButton:HookScript("PreClick", function()
                if not GetSort(kind) then return end
                StoreSort(kind, nil)
                UpdateSortIndicator(kind)
                ForgetPresented(kind)
            end)
        end
    end

    sortControls[kind] = { button = button, arrow = arrow }
    MigrateSort(kind)
    UpdateSortIndicator(kind)

    -- The filter button sits left of the heading and moves with it.
    if filterWrapped then
        local added, err = pcall(AddFilterButton, header, button, kind)
        if not added then ReportError(err) end
    end
end

-- The Browse panes are built once, at login. Catch the group and player panes
-- (not the whisper list), add the heading next to the host's own ones and
-- take over the distance sorting. A host with its own Location heading (sort
-- button "distance") keeps its sorting; only the filter button is added.
local function WrapListingPanes()
    local original = host.CreateListingPane
    if type(original) ~= "function" then return end
    host.CreateListingPane = function(parent, options)
        local ok, kind = pcall(function()
            if type(options) ~= "table" or options.classLabel ~= nil
                or type(options.createSortButtons) ~= "function" then return nil end
            return options.groupRoles and "group" or "player"
        end)
        if not (ok and kind) then return original(parent, options) end

        local native = false
        local createSortButtons = options.createSortButtons
        options.createSortButtons = function(header)
            local buttons = createSortButtons(header)
            local hostHeading = Readable(buttons, "table") and buttons[HOST_SORT_KEY]
            if type(hostHeading) == "table" then
                native = true
                if filterWrapped then
                    local added, err = pcall(AddFilterButton, header, hostHeading, kind)
                    if not added then ReportError(err) end
                end
            else
                local added, err = pcall(AddSortButton, header, buttons, kind)
                if not added then ReportError(err) end
            end
            return buttons
        end
        -- The footer (listing count, "Clear filters") is built right after
        -- the panes, in the same frame.
        panelBody = type(parent) == "table" and parent or panelBody
        if filterWrapped and C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0, function() pcall(HookPanel) end)
        end

        local pane = original(parent, options)
        if not native then
            local wrapped, err = pcall(WrapSetListings, pane, kind)
            if not wrapped then ReportError(err) end
        end
        return pane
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
    if filterWrapped then WrapClearFilters() end
    WrapListingPanes()
    WrapDetails()
    -- Without the details guard a blank note would show up as an empty note
    -- card there, so the extra line is only used when the guard is in place.
    if detailsWrapped then WrapNotes() end
    return true
end

-- The saved settings arrive after this file has run (ADDON_LOADED for this
-- addon): redraw the buttons and move an old sort choice over.
do
    local saved = CreateFrame("Frame")
    saved:RegisterEvent("ADDON_LOADED")
    saved:SetScript("OnEvent", function(self, _, name)
        if name ~= ADDON_NAME then return end
        self:UnregisterAllEvents()
        savedLoaded = true
        if not host then return end
        pcall(UpdateFilterButtons)
        for kind in pairs(sortControls) do
            local ok, err = pcall(MigrateSort, kind)
            if not ok then ReportError(err) end
            pcall(UpdateSortIndicator, kind)
        end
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
