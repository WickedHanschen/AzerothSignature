local ADDON_NAME = ...

------------------------------------------------------------
-- Constants
------------------------------------------------------------

local DEFAULT_PREFIX = "<MyMain> "
local WHITE8X8 = "Interface\\Buttons\\WHITE8X8"
local ICON = "Interface\\Icons\\INV_Misc_Note_01"
local MAX_MESSAGE_BYTES = 255
local MAX_PREFIX_LETTERS = 100
local DEFAULT_MINIMAP_ANGLE = 220 -- degrees, lower left of the minimap
local IS_RETAIL = WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE

local COLORS = {
    accent    = { 0.84, 0.69, 0.36, 1 },
    accentHi  = { 0.96, 0.81, 0.47, 1 },
    accentDim = { 0.84, 0.69, 0.36, 0.14 },
    card      = { 0.07, 0.07, 0.09, 0.92 },
    cardEdge  = { 1, 1, 1, 0.08 },
    field     = { 0.02, 0.02, 0.03, 0.95 },
    fieldEdge = { 1, 1, 1, 0.14 },
    text      = { 0.93, 0.93, 0.93, 1 },
    muted     = { 0.58, 0.58, 0.62, 1 },
    off       = { 0.24, 0.24, 0.27, 1 },
    success   = { 0.40, 0.85, 0.50, 1 },
    warning   = { 0.95, 0.75, 0.35, 1 },
    danger    = { 1.00, 0.42, 0.42, 1 },
}

local CHANNELS = {
    { key = "SAY",           label = "Say",             hint = "/s" },
    { key = "YELL",          label = "Yell",            hint = "/y" },
    { key = "PARTY",         label = "Party",           hint = "/p" },
    { key = "RAID",          label = "Raid",            hint = "/raid",
      tooltip = "Also signs Instance Chat, because WoW sends /raid in an instance group as Instance Chat." },
    { key = "INSTANCE_CHAT", label = "Instance",        hint = "/i" },
    { key = "GUILD",         label = "Guild",           hint = "/g" },
    { key = "OFFICER",       label = "Officer",         hint = "/o" },
    { key = "WHISPER",       label = "Whisper",         hint = "/w" },
    { key = "CHANNEL",       label = "Custom channels", hint = "/1, /2..." },
}

local DEFAULTS = {
    prefix = DEFAULT_PREFIX,
    enabled = true,
    excludedCharacter = "",
}

local settingsCategory, legacyPanel

------------------------------------------------------------
-- Helpers
------------------------------------------------------------

local function PrintMessage(message)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(
            "|cffd5b15bAzeroth Signature:|r " .. tostring(message)
        )
    end
end

local function Trim(text)
    return (tostring(text or ""):match("^%s*(.-)%s*$"))
end

-- Character names are compared without their realm and case-insensitively,
-- so "Mage123-Silvermoon" matches the character "Mage123".
local function NameKey(name)
    return (Trim(name):match("^[^%-]*") or ""):lower()
end

local function ParseNames(text)
    local names, seen = {}, {}
    for name in tostring(text or ""):gmatch("[^,]+") do
        name = Trim(name)
        local key = NameKey(name)
        if key ~= "" and not seen[key] then
            seen[key] = true
            names[#names + 1] = name
        end
    end
    return names
end

local function EscapeText(text)
    return (tostring(text):gsub("|", "||"))
end

local function GetAddOnVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local version = getMetadata and getMetadata(ADDON_NAME, "Version")
    if type(version) == "string" and version ~= "" and not version:find("^@") then
        return version
    end
end

local function PlayClick(on)
    if PlaySound and SOUNDKIT then
        PlaySound(on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
            or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
end

------------------------------------------------------------
-- Saved variables
------------------------------------------------------------

local function Initialize()
    AzerothSignatureDB = AzerothSignatureDB or {}

    for key, value in pairs(DEFAULTS) do
        if AzerothSignatureDB[key] == nil then
            AzerothSignatureDB[key] = value
        end
    end

    if type(AzerothSignatureDB.channels) ~= "table" then
        AzerothSignatureDB.channels = {}
    end

    for _, channel in ipairs(CHANNELS) do
        if AzerothSignatureDB.channels[channel.key] == nil then
            AzerothSignatureDB.channels[channel.key] = true
        end
    end

    if type(AzerothSignatureDB.minimap) ~= "table" then
        AzerothSignatureDB.minimap = {}
    end
    if type(AzerothSignatureDB.minimap.angle) ~= "number" then
        AzerothSignatureDB.minimap.angle = DEFAULT_MINIMAP_ANGLE
    end
    AzerothSignatureDB.minimap.hide = AzerothSignatureDB.minimap.hide == true
end

------------------------------------------------------------
-- Core logic
------------------------------------------------------------

local function IsCharacterExcluded()
    local playerName = UnitName("player")
    if not playerName then
        return false
    end
    local playerKey = NameKey(playerName)

    for _, name in ipairs(ParseNames(AzerothSignatureDB.excludedCharacter)) do
        if NameKey(name) == playerKey then
            return true
        end
    end

    return false
end

local function GetChatType(editBox)
    local chatType

    pcall(function()
        chatType = editBox:GetAttribute("chatType")
    end)

    if not chatType then
        pcall(function()
            chatType = editBox.chatType
        end)
    end

    return chatType
end

local function IsChatLocked()
    -- Never modify outgoing chat text during combat (Retail restrictions).
    if InCombatLockdown and InCombatLockdown() then
        return true
    end
    -- Retail 12.x can lock chat messaging during encounters.
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and locked then
            return true
        end
    end
    return false
end

local function OnPreSendText(_, editBox)
    local db = AzerothSignatureDB
    if not db or not db.enabled then
        return
    end

    if IsChatLocked() then
        return
    end

    if IsCharacterExcluded() then
        return
    end

    -- Fall back to the active edit box if the callback didn't provide one.
    if type(editBox) ~= "table" and type(editBox) ~= "userdata" then
        editBox = nil
    end
    if not editBox or type(editBox.GetText) ~= "function" then
        editBox = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    end
    if not editBox or type(editBox.GetText) ~= "function" then
        return
    end

    local chatType = GetChatType(editBox)
    if not chatType then
        return
    end

    local channels = db.channels or {}
    local enabled = channels[chatType]

    -- /raid inside an instance group is reported as INSTANCE_CHAT.
    if chatType == "INSTANCE_CHAT" and channels.RAID then
        enabled = true
    end
    if not enabled then
        return
    end

    local prefix = db.prefix or DEFAULT_PREFIX
    if prefix == "" then
        return
    end

    local ok, text = pcall(editBox.GetText, editBox)
    if not ok then
        return
    end
    -- Secret (protected) strings can't be compared or changed by addons,
    -- so check for them before touching the text at all.
    if issecretvalue and issecretvalue(text) then
        return
    end
    if type(text) ~= "string" or text == "" then
        return
    end

    -- Don't break slash commands (e.g. /dance, /roll) or double-sign.
    if text:sub(1, 1) == "/" or text:sub(1, #prefix) == prefix then
        return
    end

    -- Chat messages are capped at 255 bytes; signing a long message would
    -- silently cut off its end, so leave it unsigned instead.
    if #prefix + #text > MAX_MESSAGE_BYTES then
        return
    end

    local success, err = pcall(editBox.SetText, editBox, prefix .. text)
    if not success then
        PrintMessage("Could not update chat text: " .. tostring(err))
    end
end

------------------------------------------------------------
-- On/off switch, options window, minimap button
------------------------------------------------------------

local minimapButton
local panelRefresh -- set by the options panel so it follows outside changes

local function OpenOptions()
    if settingsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(settingsCategory:GetID())
    elseif legacyPanel and InterfaceOptionsFrame_OpenToCategory then
        -- Called twice: the legacy frame often ignores the first call.
        InterfaceOptionsFrame_OpenToCategory(legacyPanel)
        InterfaceOptionsFrame_OpenToCategory(legacyPanel)
    end
end

local function UpdateMinimapIcon()
    if not minimapButton then
        return
    end
    local on = AzerothSignatureDB.enabled
    minimapButton.icon:SetDesaturated(not on)
    if on then
        minimapButton.icon:SetVertexColor(1, 1, 1)
    else
        minimapButton.icon:SetVertexColor(0.6, 0.6, 0.6)
    end
end

local function SetSigningEnabled(value, announce)
    AzerothSignatureDB.enabled = value and true or false
    UpdateMinimapIcon()
    if panelRefresh then
        panelRefresh()
    end
    if announce then
        PrintMessage(AzerothSignatureDB.enabled
            and "Signature |cff66dd77on|r."
            or "Signature |cffff6666off|r.")
    end
end

local function SetMinimapButtonShown(show, announce)
    AzerothSignatureDB.minimap.hide = not show
    if minimapButton then
        minimapButton:SetShown(show)
    end
    if panelRefresh then
        panelRefresh()
    end
    if announce then
        PrintMessage(show and "Minimap button shown."
            or "Minimap button hidden. Type /azsig minimap to bring it back.")
    end
end

local function PositionMinimapButton()
    local angle = math.rad(AzerothSignatureDB.minimap.angle or DEFAULT_MINIMAP_ANGLE)
    local x, y = math.cos(angle), math.sin(angle)
    local radius = Minimap:GetWidth() / 2 + (IS_RETAIL and 5 or 10)

    -- Square minimaps (set by some UI addons): push the button to the edge.
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        x = math.max(-1, math.min(1, x * 1.42))
        y = math.max(-1, math.min(1, y * 1.42))
    end

    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function ShowMinimapTooltip(owner)
    local db = AzerothSignatureDB
    local muted = COLORS.muted

    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:SetText("Azeroth Signature", COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
    GameTooltip:AddDoubleLine("Status",
        db.enabled and "|cff66dd77On|r" or "|cffff6666Off|r",
        muted[1], muted[2], muted[3], 1, 1, 1)

    local signature = Trim(db.prefix)
    if signature ~= "" then
        GameTooltip:AddDoubleLine("Signature", EscapeText(signature),
            muted[1], muted[2], muted[3], 1, 1, 1)
    end
    if db.enabled and IsCharacterExcluded() then
        GameTooltip:AddLine("This character is excluded, so it doesn't sign.",
            COLORS.warning[1], COLORS.warning[2], COLORS.warning[3], true)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cffffffffLeft-click|r to turn the signature on or off", muted[1], muted[2], muted[3])
    GameTooltip:AddLine("|cffffffffRight-click|r to open the settings", muted[1], muted[2], muted[3])
    GameTooltip:AddLine("|cffffffffDrag|r to move this button", muted[1], muted[2], muted[3])
    GameTooltip:Show()
end

-- Standard round minimap button, built without libraries. It has a global
-- name so minimap-button collectors can pick it up.
local function CreateMinimapButton()
    if minimapButton or not Minimap then
        return
    end

    local button = CreateFrame("Button", "AzerothSignatureMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture(136477) -- UI-Minimap-ZoomButton-Highlight

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture(136467) -- UI-Minimap-Background

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture(136430) -- MiniMap-TrackingBorder

    if IS_RETAIL then
        background:SetSize(24, 24)
        background:SetPoint("CENTER")
        icon:SetSize(18, 18)
        icon:SetPoint("CENTER")
        border:SetSize(50, 50)
        border:SetPoint("TOPLEFT")
    else
        background:SetSize(20, 20)
        background:SetPoint("TOPLEFT", 7, -5)
        icon:SetSize(17, 17)
        icon:SetPoint("TOPLEFT", 7, -6)
        border:SetSize(53, 53)
        border:SetPoint("TOPLEFT")
    end

    button:SetScript("OnClick", function(self, mouseButton)
        -- A drag ends with a mouse-up; don't treat it as a click.
        if self.dragStoppedAt and GetTime() - self.dragStoppedAt < 0.2 then
            return
        end
        if mouseButton == "RightButton" then
            OpenOptions()
            return
        end
        SetSigningEnabled(not AzerothSignatureDB.enabled, true)
        PlayClick(AzerothSignatureDB.enabled)
        ShowMinimapTooltip(self)
    end)

    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            px, py = px / scale, py / scale
            AzerothSignatureDB.minimap.angle = math.deg(math.atan2(py - my, px - mx)) % 360
            PositionMinimapButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self)
        self.dragging = false
        self.dragStoppedAt = GetTime()
        self:SetScript("OnUpdate", nil)
    end)

    button:SetScript("OnEnter", function(self)
        if not self.dragging then
            ShowMinimapTooltip(self)
        end
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    minimapButton = button
    PositionMinimapButton()
    UpdateMinimapIcon()
    button:SetShown(not AzerothSignatureDB.minimap.hide)
end

------------------------------------------------------------
-- GUI building blocks
------------------------------------------------------------

local function ApplyBackdrop(frame, bg, edge)
    frame:SetBackdrop({ bgFile = WHITE8X8, edgeFile = WHITE8X8, edgeSize = 1 })
    frame:SetBackdropColor(unpack(bg))
    frame:SetBackdropBorderColor(unpack(edge))
end

local function AttachTooltip(frame, title, body)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        if body then
            GameTooltip:AddLine(body, COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], true)
        end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

local function CreateCard(parent, titleText, subtitleText)
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    ApplyBackdrop(card, COLORS.card, COLORS.cardEdge)

    -- Thin accent stripe on the left edge.
    local stripe = card:CreateTexture(nil, "ARTWORK")
    stripe:SetColorTexture(unpack(COLORS.accent))
    stripe:SetWidth(2)
    stripe:SetPoint("TOPLEFT", 1, -1)
    stripe:SetPoint("BOTTOMLEFT", 1, 1)

    card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    card.title:SetPoint("TOPLEFT", 16, -12)
    card.title:SetText(titleText)
    card.title:SetTextColor(unpack(COLORS.accent))

    if subtitleText then
        card.subtitle = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        card.subtitle:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
        card.subtitle:SetText(subtitleText)
        card.subtitle:SetTextColor(unpack(COLORS.muted))
    end

    return card
end

local function CreateFieldLabel(parent, text)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(text:upper())
    label:SetTextColor(unpack(COLORS.muted))
    return label
end

-- Flat on/off switch with a label; the whole row is clickable.
local function CreateSwitch(parent, labelText, hintText)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(24)

    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetColorTexture(1, 1, 1, 0.04)
    hover:SetPoint("TOPLEFT", -6, 2)
    hover:SetPoint("BOTTOMRIGHT", 6, -2)

    local track = row:CreateTexture(nil, "BACKGROUND")
    track:SetSize(30, 16)
    track:SetPoint("LEFT", 0, 0)

    local knob = row:CreateTexture(nil, "ARTWORK")
    knob:SetSize(12, 12)
    knob:SetColorTexture(1, 1, 1, 1)

    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.label:SetPoint("LEFT", track, "RIGHT", 10, 0)
    row.label:SetText(labelText)

    if hintText then
        row.hint = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.hint:SetPoint("LEFT", row.label, "RIGHT", 6, 0)
        row.hint:SetText(hintText)
        row.hint:SetTextColor(unpack(COLORS.muted))
    end

    function row:SetChecked(value)
        self.checked = value and true or false
        knob:ClearAllPoints()
        if self.checked then
            track:SetColorTexture(unpack(COLORS.accent))
            knob:SetPoint("RIGHT", track, "RIGHT", -2, 0)
            self.label:SetTextColor(unpack(COLORS.text))
        else
            track:SetColorTexture(unpack(COLORS.off))
            knob:SetPoint("LEFT", track, "LEFT", 2, 0)
            self.label:SetTextColor(unpack(COLORS.muted))
        end
    end

    function row:GetChecked()
        return self.checked
    end

    function row:FitWidth()
        local width = 40 + self.label:GetStringWidth()
        if self.hint then
            width = width + 6 + self.hint:GetStringWidth()
        end
        self:SetWidth(width)
    end

    row:SetScript("OnClick", function(self)
        self:SetChecked(not self.checked)
        PlayClick(self.checked)
        if self.onChange then
            self.onChange(self.checked)
        end
    end)

    row:SetChecked(false)
    return row
end

-- Flat button. style = "primary" (filled gold) or "ghost" (outlined).
local function CreateFlatButton(parent, text, width, style)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width, 24)

    button.text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.text:SetPoint("CENTER")
    button.text:SetText(text)

    local function Paint(hovered)
        if style == "primary" then
            local c = hovered and COLORS.accentHi or COLORS.accent
            ApplyBackdrop(button, c, c)
            button.text:SetTextColor(0.10, 0.08, 0.03)
        else
            ApplyBackdrop(button,
                { 1, 1, 1, hovered and 0.10 or 0.04 },
                { 1, 1, 1, hovered and 0.30 or 0.15 })
            button.text:SetTextColor(unpack(COLORS.text))
        end
    end

    button:SetScript("OnEnter", function() Paint(true) end)
    button:SetScript("OnLeave", function() Paint(false) end)
    button:SetScript("OnMouseDown", function()
        button.text:ClearAllPoints()
        button.text:SetPoint("CENTER", 0, -1)
    end)
    button:SetScript("OnMouseUp", function()
        button.text:ClearAllPoints()
        button.text:SetPoint("CENTER")
    end)

    function button:SetLabel(value)
        self.text:SetText(value)
    end

    Paint(false)
    return button
end

-- Flat text field with a placeholder and an accent border on focus.
local function CreateFlatInput(parent, placeholderText)
    local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    box:SetHeight(26)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetTextInsets(9, 9, 0, 0)
    ApplyBackdrop(box, COLORS.field, COLORS.fieldEdge)

    box.placeholder = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.placeholder:SetPoint("LEFT", 10, 0)
    box.placeholder:SetText(placeholderText or "")
    box.placeholder:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 0.7)

    local function RefreshPlaceholder()
        box.placeholder:SetShown(box:GetText() == "" and not box:HasFocus())
    end

    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:HookScript("OnEditFocusGained", function(self)
        self:SetBackdropBorderColor(unpack(COLORS.accent))
        RefreshPlaceholder()
    end)
    box:HookScript("OnEditFocusLost", function(self)
        self:SetBackdropBorderColor(unpack(COLORS.fieldEdge))
        RefreshPlaceholder()
    end)
    box:HookScript("OnTextChanged", RefreshPlaceholder)

    return box
end

-- Removable "tag" used for excluded character names.
local function CreateChip(parent, onRemove)
    local chip = CreateFrame("Button", nil, parent, "BackdropTemplate")
    chip:SetHeight(22)
    ApplyBackdrop(chip, COLORS.accentDim,
        { COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.45 })

    chip.text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    chip.text:SetPoint("LEFT", 9, 0)

    chip.close = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    chip.close:SetPoint("RIGHT", -7, 0)
    chip.close:SetText("\195\151") -- multiplication sign
    chip.close:SetTextColor(unpack(COLORS.muted))

    function chip:SetLabel(name)
        self.name = name
        self.text:SetText(EscapeText(name))
        self:SetWidth(self.text:GetStringWidth() + 32)
    end

    chip:SetScript("OnEnter", function(self)
        self.close:SetTextColor(unpack(COLORS.danger))
        self:SetBackdropBorderColor(unpack(COLORS.danger))
    end)
    chip:SetScript("OnLeave", function(self)
        self.close:SetTextColor(unpack(COLORS.muted))
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.45)
    end)
    chip:SetScript("OnClick", function(self)
        onRemove(self.name)
    end)
    AttachTooltip(chip, "Remove", "Click to sign messages on this character again.")

    return chip
end

------------------------------------------------------------
-- Options panel
------------------------------------------------------------

local function CreateOptions()
    local db = AzerothSignatureDB
    local panel = CreateFrame("Frame")
    panel.name = "Azeroth Signature"

    -- Header ------------------------------------------------
    local iconFrame = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    iconFrame:SetSize(40, 40)
    iconFrame:SetPoint("TOPLEFT", 16, -14)
    ApplyBackdrop(iconFrame, { 0, 0, 0, 1 }, COLORS.accent)

    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 12, -3)
    title:SetText("Azeroth Signature")
    title:SetTextColor(unpack(COLORS.accent))

    local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    subtitle:SetTextColor(unpack(COLORS.muted))
    subtitle:SetText("Automatically sign your messages with a custom prefix.")

    local version = GetAddOnVersion()
    if version then
        local versionText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        versionText:SetPoint("TOPRIGHT", -18, -18)
        versionText:SetText("v" .. version:gsub("^v", ""))
        versionText:SetTextColor(unpack(COLORS.muted))
    end

    -- Card 1: Signature -------------------------------------
    local sigCard = CreateCard(panel, "Signature",
        "Added in front of every message you send in the channels below.")
    sigCard:SetHeight(128)
    sigCard:SetPoint("TOPLEFT", 16, -70)
    sigCard:SetPoint("TOPRIGHT", -16, -70)

    local enabled = CreateSwitch(sigCard, "Enabled")
    enabled:FitWidth()
    enabled:SetPoint("TOPRIGHT", -14, -12)

    local prefixLabel = CreateFieldLabel(sigCard, "Signature")
    prefixLabel:SetPoint("TOPLEFT", 16, -56)

    local counter = sigCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    counter:SetPoint("TOPRIGHT", sigCard, "TOP", -8, -56)
    counter:SetTextColor(unpack(COLORS.muted))

    local prefixInput = CreateFlatInput(sigCard, "e.g. <MyMain> or (( OOC ))")
    prefixInput:SetPoint("TOPLEFT", 16, -70)
    prefixInput:SetPoint("TOPRIGHT", sigCard, "TOP", -8, -70)
    prefixInput:SetMaxLetters(MAX_PREFIX_LETTERS)
    prefixInput:SetScript("OnEnterPressed", prefixInput.ClearFocus)

    local spaceHint = sigCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    spaceHint:SetPoint("TOPLEFT", prefixInput, "BOTTOMLEFT", 1, -7)
    spaceHint:SetText("A space is added after your signature automatically.")
    spaceHint:SetTextColor(unpack(COLORS.muted))

    local previewLabel = CreateFieldLabel(sigCard, "Preview")
    previewLabel:SetPoint("TOPLEFT", sigCard, "TOP", 8, -56)

    local previewBox = CreateFrame("Frame", nil, sigCard, "BackdropTemplate")
    previewBox:SetPoint("TOPLEFT", sigCard, "TOP", 8, -70)
    previewBox:SetPoint("TOPRIGHT", -16, -70)
    previewBox:SetHeight(26)
    ApplyBackdrop(previewBox, { 0, 0, 0, 0.55 }, { 1, 1, 1, 0.06 })

    local preview = previewBox:CreateFontString(nil, "OVERLAY", "ChatFontNormal")
    preview:SetPoint("LEFT", 9, 0)
    preview:SetPoint("RIGHT", -9, 0)
    preview:SetJustifyH("LEFT")
    preview:SetWordWrap(false)

    local function UpdatePreview()
        local signature = Trim(prefixInput:GetText())
        counter:SetFormattedText("%d / %d", prefixInput:GetNumLetters(), MAX_PREFIX_LETTERS)

        if not enabled:GetChecked() then
            preview:SetText("Signing is turned off.")
            preview:SetTextColor(unpack(COLORS.muted))
        elseif signature == "" then
            preview:SetText("No signature set, so messages are sent as typed.")
            preview:SetTextColor(unpack(COLORS.warning))
        else
            local name = UnitName("player") or "You"
            preview:SetText(("[%s] says: %s Hello, Azeroth!"):format(
                EscapeText(name), EscapeText(signature)))
            preview:SetTextColor(1, 1, 1)
        end
    end

    enabled.onChange = function(value)
        SetSigningEnabled(value)
    end

    prefixInput:HookScript("OnTextChanged", function(self, userInput)
        if userInput then
            local signature = Trim(self:GetText())
            db.prefix = signature == "" and "" or (signature .. " ")
        end
        UpdatePreview()
    end)

    -- Card 2: Exclusions ------------------------------------
    local exclCard = CreateCard(panel, "Excluded characters",
        "Messages from these characters are never signed.")
    exclCard:SetHeight(140)
    exclCard:SetPoint("TOPLEFT", sigCard, "BOTTOMLEFT", 0, -10)
    exclCard:SetPoint("TOPRIGHT", sigCard, "BOTTOMRIGHT", 0, -10)

    local addCurrent = CreateFlatButton(exclCard, "Add current", 104, "ghost")
    addCurrent:SetPoint("TOPRIGHT", -16, -55)

    local addButton = CreateFlatButton(exclCard, "Add", 64, "primary")
    addButton:SetPoint("RIGHT", addCurrent, "LEFT", -6, 0)

    local nameInput = CreateFlatInput(exclCard, "Character name (comma-separate several)")
    nameInput:SetPoint("TOPLEFT", 16, -54)
    nameInput:SetPoint("RIGHT", addButton, "LEFT", -8, 0)
    nameInput:SetMaxLetters(255)

    local chipArea = CreateFrame("Frame", nil, exclCard)
    chipArea:SetPoint("TOPLEFT", 16, -92)
    chipArea:SetPoint("TOPRIGHT", -16, -92)
    chipArea:SetHeight(22)

    local emptyText = chipArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyText:SetPoint("TOPLEFT", 0, -3)
    emptyText:SetText("No excluded characters. Every character signs its messages.")
    emptyText:SetTextColor(unpack(COLORS.muted))

    local chipPool, activeChips = {}, {}
    local laying = false
    local RemoveName

    local function LayoutChips()
        local width = chipArea:GetWidth()
        if laying or not width or width <= 0 then
            return
        end
        laying = true

        for _, chip in ipairs(activeChips) do
            chip:Hide()
            chipPool[#chipPool + 1] = chip
        end
        wipe(activeChips)

        local names = ParseNames(db.excludedCharacter)
        local x, y, gap, chipHeight = 0, 0, 6, 22
        for _, name in ipairs(names) do
            local chip = table.remove(chipPool) or CreateChip(chipArea, RemoveName)
            chip:SetLabel(name)
            if x > 0 and x + chip:GetWidth() > width then
                x, y = 0, y + chipHeight + gap
            end
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", x, -y)
            chip:Show()
            x = x + chip:GetWidth() + gap
            activeChips[#activeChips + 1] = chip
        end

        emptyText:SetShown(#names == 0)
        local areaHeight = #names == 0 and 16 or (y + chipHeight)
        chipArea:SetHeight(areaHeight)
        exclCard:SetHeight(92 + areaHeight + 16)

        laying = false
    end
    chipArea:SetScript("OnSizeChanged", LayoutChips)

    local function SaveNames(names)
        db.excludedCharacter = table.concat(names, ", ")
        LayoutChips()
    end

    RemoveName = function(name)
        local key = NameKey(name)
        local kept = {}
        for _, existing in ipairs(ParseNames(db.excludedCharacter)) do
            if NameKey(existing) ~= key then
                kept[#kept + 1] = existing
            end
        end
        PlayClick(false)
        SaveNames(kept)
    end

    local function AddNames(text)
        local names = ParseNames(db.excludedCharacter)
        local list = table.concat(names, ",") .. "," .. tostring(text or "")
        local merged = ParseNames(list)
        if #merged ~= #names then
            PlayClick(true)
        end
        SaveNames(merged)
    end

    local function AddFromInput()
        AddNames(nameInput:GetText())
        nameInput:SetText("")
    end
    addButton:SetScript("OnClick", AddFromInput)
    nameInput:SetScript("OnEnterPressed", AddFromInput)

    addCurrent:SetScript("OnClick", function()
        local name = UnitName("player")
        if name then
            AddNames(name)
        end
    end)
    AttachTooltip(addCurrent, "Add current character",
        "Adds the character you're playing right now to the list.")

    -- Card 3: Channels --------------------------------------
    local chanCard = CreateCard(panel, "Channels",
        "Choose where your signature is added.")
    chanCard:SetPoint("TOPLEFT", exclCard, "BOTTOMLEFT", 0, -10)
    chanCard:SetPoint("TOPRIGHT", exclCard, "BOTTOMRIGHT", 0, -10)

    local switches = {}
    for _, channel in ipairs(CHANNELS) do
        local switch = CreateSwitch(chanCard, channel.label, channel.hint)
        switch.onChange = function(value)
            db.channels[channel.key] = value
        end
        if channel.tooltip then
            AttachTooltip(switch, channel.label, channel.tooltip)
        end
        switches[channel.key] = switch
    end

    local function LayoutChannels()
        local width = chanCard:GetWidth()
        local cols = (width and width >= 560) and 3 or 2
        local colWidth = ((width and width > 0) and (width - 32) or 600) / cols
        for i, channel in ipairs(CHANNELS) do
            local switch = switches[channel.key]
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            switch:ClearAllPoints()
            switch:SetPoint("TOPLEFT", 16 + col * colWidth, -58 - row * 30)
            switch:SetWidth(colWidth - 14)
        end
        chanCard:SetHeight(58 + math.ceil(#CHANNELS / cols) * 30 + 6)
    end
    LayoutChannels()
    chanCard:SetScript("OnSizeChanged", LayoutChannels)

    local function SetAllChannels(value)
        for _, channel in ipairs(CHANNELS) do
            switches[channel.key]:SetChecked(value)
            db.channels[channel.key] = value
        end
        PlayClick(value)
    end

    local selectNone = CreateFlatButton(chanCard, "None", 56, "ghost")
    selectNone:SetPoint("TOPRIGHT", -16, -14)
    selectNone:SetScript("OnClick", function() SetAllChannels(false) end)

    local selectAll = CreateFlatButton(chanCard, "All", 56, "ghost")
    selectAll:SetPoint("RIGHT", selectNone, "LEFT", -6, 0)
    selectAll:SetScript("OnClick", function() SetAllChannels(true) end)

    -- Footer ------------------------------------------------
    local minimapSwitch = CreateSwitch(panel, "Minimap button", "left-click turns the signature on or off")
    minimapSwitch:FitWidth()
    minimapSwitch:SetPoint("BOTTOMLEFT", 18, 44)
    minimapSwitch.onChange = function(value)
        SetMinimapButtonShown(value)
    end

    local savedNote = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    savedNote:SetPoint("BOTTOMLEFT", 18, 22)
    savedNote:SetText("Changes are saved automatically.")
    savedNote:SetTextColor(unpack(COLORS.muted))

    local resetButton = CreateFlatButton(panel, "Reset to defaults", 150, "ghost")
    resetButton:SetPoint("BOTTOMRIGHT", -16, 16)

    local status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("RIGHT", resetButton, "LEFT", -12, 0)

    local statusToken = 0
    local function ShowStatus(text, color)
        statusToken = statusToken + 1
        local token = statusToken
        status:SetText(text)
        status:SetTextColor(unpack(color))
        C_Timer.After(3, function()
            if token == statusToken then
                status:SetText("")
            end
        end)
    end

    -- Load ---------------------------------------------------
    -- Keeps the panel in step when the signature or the minimap button is
    -- switched from the minimap or a slash command.
    panelRefresh = function()
        enabled:SetChecked(db.enabled)
        minimapSwitch:SetChecked(not db.minimap.hide)
        UpdatePreview()
    end

    local function LoadSettings()
        panelRefresh()
        prefixInput:SetText(Trim(db.prefix or DEFAULT_PREFIX))
        prefixInput:SetCursorPosition(0)
        nameInput:SetText("")

        for _, channel in ipairs(CHANNELS) do
            switches[channel.key]:SetChecked(db.channels[channel.key] == true)
        end

        UpdatePreview()
        LayoutChips()
    end

    -- Reset asks for a second click, so a stray click can't wipe the
    -- exclusion list.
    local resetArmed = false
    local function DisarmReset()
        resetArmed = false
        resetButton:SetLabel("Reset to defaults")
    end

    resetButton:SetScript("OnClick", function()
        if not resetArmed then
            resetArmed = true
            resetButton:SetLabel("Click again to reset")
            C_Timer.After(3, function()
                if resetArmed then
                    DisarmReset()
                end
            end)
            return
        end

        DisarmReset()
        db.prefix = DEFAULTS.prefix
        SetSigningEnabled(DEFAULTS.enabled)
        db.excludedCharacter = DEFAULTS.excludedCharacter
        for _, channel in ipairs(CHANNELS) do
            db.channels[channel.key] = true
        end
        LoadSettings()
        ShowStatus("Defaults restored.", COLORS.success)
    end)

    panel:SetScript("OnShow", LoadSettings)
    panel:SetScript("OnHide", DisarmReset)

    -- Retail and WoW Forever use the Settings API; older clients only have
    -- the legacy Interface Options list.
    if Settings and Settings.RegisterCanvasLayoutCategory then
        settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(settingsCategory)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        legacyPanel = panel
    end
end

------------------------------------------------------------
-- Chat hook & slash command
------------------------------------------------------------

local function RegisterChatHook()
    if not EventRegistry or not EventRegistry.RegisterCallback then
        PrintMessage("Retail chat callback API unavailable.")
        return
    end

    EventRegistry:RegisterCallback(
        "ChatFrame.OnEditBoxPreSendText",
        OnPreSendText,
        ADDON_NAME
    )
end

SLASH_AZEROTHSIGNATURE1 = "/azsig"
SlashCmdList["AZEROTHSIGNATURE"] = function(message)
    local command = Trim(message):lower()
    local db = AzerothSignatureDB

    if command == "" then
        OpenOptions()
    elseif command == "on" then
        SetSigningEnabled(true, true)
    elseif command == "off" then
        SetSigningEnabled(false, true)
    elseif command == "toggle" then
        SetSigningEnabled(not db.enabled, true)
    elseif command == "minimap" then
        SetMinimapButtonShown(db.minimap.hide, true)
    else
        PrintMessage("Commands: /azsig (settings), /azsig on, /azsig off, "
            .. "/azsig toggle, /azsig minimap (show or hide the minimap button)")
    end
end

------------------------------------------------------------
-- Events
------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

local initialized, hookRegistered = false, false

frame:SetScript("OnEvent", function(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName ~= ADDON_NAME or initialized then
            return
        end
        initialized = true
        Initialize()
        CreateOptions()
        CreateMinimapButton()

    elseif event == "PLAYER_LOGIN" then
        if hookRegistered then
            return
        end
        hookRegistered = true
        RegisterChatHook()
    end
end)
