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
    { key = "BN_WHISPER",    label = "Battle.net",      hint = "whispers", default = false },
    { key = "CHANNEL",       label = "Custom channels", hint = "/1, /2..." },
}

-- Communities are stored next to the channels, as "CLUB:<club id>".
local CLUB_KEY = "CLUB:"

local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

local EXTRAS = {
    { key = "guildGroup", label = "Sign in groups with guildmates",
      tooltip = "Signs Party, Raid and Instance chat, even if they're off above, while at least one guild member is in your group." },
    { key = "skipOwnName", label = "Don't sign with my own name",
      tooltip = "Leaves messages unsigned when the shared signature is the name of the character you're playing, such as <Aldric> on Aldric." },
    { key = "pausedNotice", label = "Tell me when signing is paused",
      tooltip = "Prints a note in chat, once per session, when the game stops addons from changing chat (boss fights, Mythic+, PvP matches)." },
    { key = "hideIncoming", label = "Hide other players' signatures",
      tooltip = "Removes a [signature], (signature), <signature> or {signature} from the start of other players' messages. Any other text in brackets at the start is removed too. Public channels aren't affected." },
}

local DEFAULTS = {
    prefix = DEFAULT_PREFIX,
    enabled = true,
    excludedCharacter = "",
    guildGroup = false,
    skipOwnName = false,
    pausedNotice = false,
    hideIncoming = false,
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
            AzerothSignatureDB.channels[channel.key] = channel.default ~= false
        end
    end

    if type(AzerothSignatureDB.minimap) ~= "table" then
        AzerothSignatureDB.minimap = {}
    end
    if type(AzerothSignatureDB.minimap.angle) ~= "number" then
        AzerothSignatureDB.minimap.angle = DEFAULT_MINIMAP_ANGLE
    end
    AzerothSignatureDB.minimap.hide = AzerothSignatureDB.minimap.hide == true

    -- { [channel key] = prefix }; channels without an entry use the main one.
    if type(AzerothSignatureDB.channelPrefixes) ~= "table" then
        AzerothSignatureDB.channelPrefixes = {}
    end

    -- { ["Name-Realm"] = { enabled = bool, prefix = string, channelPrefixes = {} } }
    if type(AzerothSignatureDB.characters) ~= "table" then
        AzerothSignatureDB.characters = {}
    end
end

------------------------------------------------------------
-- Core logic
------------------------------------------------------------

-- Returns the first name and the full name. WoW Forever has the surname as a
-- second value of UnitName; on Retail it is nil and both names are the same.
local function GetPlayerNames()
    local name, surname = UnitName("player")
    if type(name) ~= "string" or name == "" then
        return nil
    end
    if type(surname) == "string" and surname ~= "" then
        return name, name .. " " .. surname
    end
    return name, name
end

local function GetCharacterKey()
    local _, fullName = GetPlayerNames()
    return fullName and (fullName .. "-" .. (GetRealmName() or ""))
end

-- This character's own signature entry, or nil if it uses the shared one.
local function GetOwnSignature()
    local key = GetCharacterKey()
    local entry = key and AzerothSignatureDB.characters[key]
    if type(entry) == "table" and entry.enabled then
        return entry
    end
end

-- The table holding this character's signatures (prefix and channelPrefixes):
-- its own entry, or the saved variables themselves for the shared ones.
local function GetSignatures()
    local signatures = GetOwnSignature() or AzerothSignatureDB
    if type(signatures.channelPrefixes) ~= "table" then
        signatures.channelPrefixes = {}
    end
    return signatures
end

-- Communities follow Custom channels until they are switched on their own.
local function IsChannelEnabled(channelKey)
    local channels = AzerothSignatureDB.channels
    local enabled = channels[channelKey]
    if enabled == nil and channelKey:sub(1, #CLUB_KEY) == CLUB_KEY then
        enabled = channels.CHANNEL
    end
    return enabled == true
end

-- The signature for a channel, or the main one if channelKey is nil or the
-- channel has none of its own.
local function GetPrefix(channelKey)
    local signatures = GetSignatures()
    local prefixes = signatures.channelPrefixes
    local prefix = channelKey and prefixes[channelKey]

    -- /raid inside an instance group arrives as INSTANCE_CHAT, so Raid's
    -- signature applies there unless Instance is on and has its own.
    if channelKey == "INSTANCE_CHAT" then
        local channels = AzerothSignatureDB.channels
        if not channels.INSTANCE_CHAT then
            prefix = nil
        end
        if not prefix and channels.RAID then
            prefix = prefixes.RAID
        end
    elseif not prefix and channelKey and channelKey:sub(1, #CLUB_KEY) == CLUB_KEY then
        prefix = prefixes.CHANNEL
    end

    return prefix or signatures.prefix or DEFAULT_PREFIX
end

-- Saves the typed text as a signature; an empty channel signature goes back
-- to the main one.
local function SetPrefix(text, channelKey)
    local signature = Trim(text)
    local prefix = signature == "" and "" or (signature .. " ")
    local signatures = GetSignatures()
    if channelKey then
        signatures.channelPrefixes[channelKey] = prefix ~= "" and prefix or nil
    else
        signatures.prefix = prefix
    end
end

-- Turning this off keeps the character's text, so it's there if it is
-- turned on again. The first time, it starts from the shared signatures.
local function SetOwnSignatureEnabled(value)
    local key = GetCharacterKey()
    if not key then
        return
    end
    local characters = AzerothSignatureDB.characters
    if type(characters[key]) ~= "table" then
        if not value then
            return
        end
        local channelPrefixes = {}
        for channelKey, prefix in pairs(AzerothSignatureDB.channelPrefixes) do
            channelPrefixes[channelKey] = prefix
        end
        characters[key] = {
            prefix = AzerothSignatureDB.prefix or DEFAULT_PREFIX,
            channelPrefixes = channelPrefixes,
        }
    end
    characters[key].enabled = value and true or false
end

local function IsCharacterExcluded()
    local firstName, fullName = GetPlayerNames()
    if not firstName then
        return false
    end
    local firstKey, fullKey = NameKey(firstName), NameKey(fullName)

    -- On WoW Forever, "First" excludes every character with that first name
    -- and "First Surname" only that one.
    for _, name in ipairs(ParseNames(AzerothSignatureDB.excludedCharacter)) do
        local key = NameKey(name)
        if key == firstKey or key == fullKey then
            return true
        end
    end

    return false
end

-- True if the shared signature is just this character's name, ignoring
-- brackets and other punctuation around it: "<Aldric>" on Aldric.
local function IsOwnName(prefix)
    local firstName, fullName = GetPlayerNames()
    if not firstName or GetOwnSignature() then
        return false
    end
    local text = prefix:gsub("^[%p%s]+", ""):gsub("[%p%s]+$", ""):lower()
    return text == firstName:lower() or text == fullName:lower()
end

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end

local function IsGroupedWithGuildmate()
    if not (IsInGroup and UnitIsInMyGuild and IsInGroup()) then
        return false
    end
    local raid = IsInRaid()
    local count = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
    for i = 1, count do
        local unit = (raid and "raid" or "party") .. i
        if not UnitIsUnit(unit, "player") then
            local inGuild = UnitIsInMyGuild(unit)
            if not IsSecret(inGuild) and inGuild then
                return true
            end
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

-- The game can stop addons from touching chat (boss fights, Mythic+, PvP
-- matches). Nothing is signed until it lifts.
local function IsChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and locked then
            return true
        end
    end
    return false
end

-- Returns the signed text, or nil if the message must be sent as typed.
local function SignText(text, channelKey)
    local db = AzerothSignatureDB
    if not db or not db.enabled or IsChatLocked() or IsCharacterExcluded() then
        return
    end

    -- Secret (protected) strings can't be compared or changed by addons,
    -- so check for them before touching the text at all.
    if IsSecret(text) or type(text) ~= "string" or text == "" then
        return
    end

    local enabled = IsChannelEnabled(channelKey)
    -- /raid inside an instance group is reported as INSTANCE_CHAT.
    if channelKey == "INSTANCE_CHAT" and db.channels.RAID then
        enabled = true
    end
    if not enabled and db.guildGroup and GROUP_CHANNELS[channelKey] then
        enabled = IsGroupedWithGuildmate()
    end
    if not enabled then
        return
    end

    local prefix = GetPrefix(channelKey)
    if prefix == "" or (db.skipOwnName and IsOwnName(prefix)) then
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

    return prefix .. text
end

-- Community channels are named "Community:<club id>:<stream id>".
local function GetCommunityKey(editBox)
    local ok, clubId = pcall(function()
        local target = editBox:GetAttribute("channelTarget")
        local _, name = GetChannelName(target)
        if not IsSecret(name) and type(name) == "string" then
            return name:match("^Community:([^:]+):")
        end
    end)
    if ok and clubId then
        return CLUB_KEY .. clubId
    end
end

local function OnPreSendText(_, editBox)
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
    if IsSecret(chatType) or type(chatType) ~= "string" then
        return
    end
    if chatType == "CHANNEL" then
        chatType = GetCommunityKey(editBox) or chatType
    end

    local ok, text = pcall(editBox.GetText, editBox)
    local signed = ok and SignText(text, chatType)
    if not signed then
        return
    end

    local success, err = pcall(editBox.SetText, editBox, signed)
    if not success then
        PrintMessage("Could not update chat text: " .. tostring(err))
    end
end

------------------------------------------------------------
-- Guild & Communities window
------------------------------------------------------------

-- The window shows guild and officer chat too; those follow their channels.
local function GetClubChannelKey(clubId, streamId)
    local club = C_Club.GetClubInfo(clubId)
    if club and club.clubType == Enum.ClubType.Guild then
        local stream = C_Club.GetStreamInfo(clubId, streamId)
        if stream and stream.streamType == Enum.ClubStreamType.Officer then
            return "OFFICER"
        end
        return "GUILD"
    end
    return CLUB_KEY .. tostring(clubId)
end

-- The window's chat box doesn't trigger the "before send" callback: it sends
-- through C_Club.SendMessage. Whatever happens here, the message goes out.
local function HookCommunities()
    if not C_Club or type(C_Club.SendMessage) ~= "function" then
        return
    end
    local original = C_Club.SendMessage
    C_Club.SendMessage = function(clubId, streamId, message, ...)
        if AzerothSignatureDB.enabled and not IsChatLocked() then
            local ok, signed = pcall(function()
                return SignText(message, GetClubChannelKey(clubId, streamId))
            end)
            if ok and signed then
                message = signed
            end
        end
        return original(clubId, streamId, message, ...)
    end
end

local lastCommunities = {}

-- The player's communities as { key, name }, without the guild. While the
-- game hides the data, the last readable list is returned.
local function GetCommunities()
    if not C_Club or not C_Club.GetSubscribedClubs then
        return lastCommunities
    end
    local ok, clubs = pcall(C_Club.GetSubscribedClubs)
    if not ok or IsSecret(clubs) or type(clubs) ~= "table" then
        return lastCommunities
    end
    local list = {}
    for _, club in ipairs(clubs) do
        if IsSecret(club.clubId) or IsSecret(club.clubType) or IsSecret(club.name) then
            return lastCommunities
        end
        if club.clubType == Enum.ClubType.BattleNet
            or club.clubType == Enum.ClubType.Character then
            list[#list + 1] = {
                key = CLUB_KEY .. tostring(club.clubId),
                name = club.name or tostring(club.clubId),
            }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    lastCommunities = list
    return list
end

------------------------------------------------------------
-- Test message
------------------------------------------------------------

-- Whispers yourself the main signature, whatever the channel settings are.
local function SendTestMessage()
    local _, fullName = GetPlayerNames()
    local prefix = GetPrefix()
    if not fullName then
        return
    elseif prefix == "" then
        PrintMessage("Type a signature first.")
        return
    elseif IsChatLocked() then
        PrintMessage("The game is restricting chat right now. Try again later.")
        return
    end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send or not pcall(send, prefix .. "Hello, Azeroth!", "WHISPER", nil, fullName) then
        PrintMessage("Could not send the test message.")
    end
end

------------------------------------------------------------
-- Hiding other players' signatures
------------------------------------------------------------

-- Public channels are left out: "[LFM]" and the like are common there.
local INCOMING_EVENTS = {
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER",
    "CHAT_MSG_COMMUNITIES_CHANNEL",
}

-- "((" comes first, so "(( OOC )) hi" isn't read as a single bracket.
local INCOMING_PATTERNS = {
    "^%(%(([^%(%)|]+)%)%) +(.+)$",
    "^%(([^%(%)|]+)%) +(.+)$",
    "^%[([^%[%]|]+)%] +(.+)$",
    "^<([^<>|]+)> +(.+)$",
    "^{([^{}|]+)} +(.+)$",
}

local RAID_MARKERS = {
    star = true, circle = true, diamond = true, triangle = true,
    moon = true, square = true, cross = true, x = true, skull = true,
}

local function IsRaidMarker(name)
    name = name:lower()
    return RAID_MARKERS[name] or name:match("^rt[1-8]$") ~= nil
        or (type(ICON_TAG_LIST) == "table" and ICON_TAG_LIST[name] ~= nil)
end

local function StripSignature(text)
    for _, pattern in ipairs(INCOMING_PATTERNS) do
        local name, rest = text:match(pattern)
        if name then
            if #name > MAX_PREFIX_LETTERS
                or (text:sub(1, 1) == "{" and IsRaidMarker(name)) then
                return
            end
            return rest
        end
    end
end

local function IncomingFilter(_, _, text, author, ...)
    if not AzerothSignatureDB.hideIncoming or IsChatLocked()
        or IsSecret(text) or type(text) ~= "string" then
        return false
    end
    local guid = select(10, ...) -- 12th argument of the chat events
    if IsSecret(guid) or (guid and guid == UnitGUID("player")) then
        return false
    end
    local stripped = StripSignature(text)
    if stripped then
        return false, stripped, author, ...
    end
    return false
end

-- The filter is only registered while the option is on.
local filterActive = false
local function UpdateIncomingFilter()
    local wanted = AzerothSignatureDB.hideIncoming and true or false
    if wanted == filterActive then
        return
    end
    local utils = ChatFrameUtil or {}
    local add = utils.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    local remove = utils.RemoveMessageEventFilter or ChatFrame_RemoveMessageEventFilter
    local change = wanted and add or remove
    if not change then
        return
    end
    for _, event in ipairs(INCOMING_EVENTS) do
        change(event, IncomingFilter)
    end
    filterActive = wanted
end

------------------------------------------------------------
-- On/off switch, options window, minimap button
------------------------------------------------------------

local minimapButton
local paused = false -- true while the game keeps addons out of chat
local pausedNoticeShown = false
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
    local on = AzerothSignatureDB.enabled and not paused
    minimapButton.icon:SetDesaturated(not on)
    if on then
        minimapButton.icon:SetVertexColor(1, 1, 1)
    else
        minimapButton.icon:SetVertexColor(0.6, 0.6, 0.6)
    end
end

local function UpdatePaused()
    local locked = IsChatLocked()
    if locked == paused then
        return
    end
    paused = locked
    UpdateMinimapIcon()
    if panelRefresh then
        panelRefresh()
    end
    local db = AzerothSignatureDB
    if paused and db.enabled and db.pausedNotice and not pausedNoticeShown then
        pausedNoticeShown = true
        PrintMessage("Signing is paused while the game restricts chat. "
            .. "It resumes automatically.")
    end
end

-- Chat is only restricted inside instances, so it's only checked there.
local pausedTicker
local function WatchPaused()
    if IsInInstance() then
        pausedTicker = pausedTicker or C_Timer.NewTicker(1, UpdatePaused)
    elseif pausedTicker then
        pausedTicker:Cancel()
        pausedTicker = nil
    end
    UpdatePaused()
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

    local signature = Trim(GetPrefix())
    if signature ~= "" then
        GameTooltip:AddDoubleLine(
            GetOwnSignature() and "Signature (this character)" or "Signature",
            EscapeText(signature),
            muted[1], muted[2], muted[3], 1, 1, 1)
    end
    if db.enabled and paused then
        GameTooltip:AddLine("Paused: the game is restricting chat. Signing resumes automatically.",
            COLORS.warning[1], COLORS.warning[2], COLORS.warning[3], true)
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
    box.placeholder:SetPoint("RIGHT", -10, 0)
    box.placeholder:SetJustifyH("LEFT")
    box.placeholder:SetWordWrap(false)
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

    -- Cards scroll between the header and the footer ---------
    local scroll = CreateFrame("ScrollFrame", "AzerothSignatureOptionsScroll", panel,
        "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -70)
    scroll:SetPoint("BOTTOMRIGHT", -30, 78)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(600, 1)
    scroll:SetScrollChild(content)

    local sigCard, exclCard, chanCard, commCard, extraCard

    -- Fits the scroll area to the cards; the bar only shows when needed.
    local function UpdateScroll()
        if not extraCard then
            return
        end
        local height = sigCard:GetHeight() + 10 + exclCard:GetHeight() + 10
            + chanCard:GetHeight() + 10 + extraCard:GetHeight()
        if commCard:IsShown() then
            height = height + 10 + commCard:GetHeight()
        end
        content:SetHeight(height)
        local overflows = height > scroll:GetHeight() + 1
        if not overflows then
            scroll:SetVerticalScroll(0)
        end
        local bar = scroll.ScrollBar or _G.AzerothSignatureOptionsScrollScrollBar
        if bar then
            bar:SetShown(overflows)
        end
    end
    scroll:HookScript("OnSizeChanged", function(_, width)
        if width and width > 0 then
            content:SetWidth(width)
        end
        UpdateScroll()
    end)

    -- Card 1: Signature -------------------------------------
    sigCard = CreateCard(content, "Signature",
        "Added in front of every message you send in the channels below.")
    sigCard:SetHeight(128)
    sigCard:SetPoint("TOPLEFT", 0, 0)
    sigCard:SetPoint("TOPRIGHT", 0, 0)

    local enabled = CreateSwitch(sigCard, "Enabled")
    enabled:FitWidth()
    enabled:SetPoint("TOPRIGHT", -14, -12)

    local testButton = CreateFlatButton(sigCard, "Try it", 56, "ghost")
    testButton:SetPoint("RIGHT", enabled, "LEFT", -12, 0)
    testButton:SetScript("OnClick", function(self)
        SendTestMessage()
        self:Disable()
        C_Timer.After(1.5, function() self:Enable() end)
    end)
    AttachTooltip(testButton, "Try it",
        "Whispers yourself a message with the main signature, so you see it in chat.")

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

    local ownSwitch = CreateSwitch(sigCard, "Own signature for this character")
    ownSwitch:FitWidth()
    ownSwitch:SetPoint("TOPLEFT", sigCard, "TOP", 8, -100)
    AttachTooltip(ownSwitch, "Own signature for this character",
        "On: the signatures you type here and under the channels are used only by the "
        .. "character you're playing. Off: this character uses the signatures shared by "
        .. "all your characters.")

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

    -- Set by the Channels card.
    local RefreshChannelInputs, LoadChannelInputs

    local function UpdatePreview()
        local signature = Trim(prefixInput:GetText())
        counter:SetFormattedText("%d / %d", prefixInput:GetNumLetters(), MAX_PREFIX_LETTERS)

        if not enabled:GetChecked() then
            preview:SetText("Signing is turned off.")
            preview:SetTextColor(unpack(COLORS.muted))
        elseif paused then
            preview:SetText("Paused while the game restricts chat.")
            preview:SetTextColor(unpack(COLORS.warning))
        elseif signature == "" then
            preview:SetText("No signature set, so messages are sent as typed.")
            preview:SetTextColor(unpack(COLORS.warning))
        else
            local name = UnitName("player") or "You"
            preview:SetText(("[%s] says: %s Hello, Azeroth!"):format(
                EscapeText(name), EscapeText(signature)))
            preview:SetTextColor(1, 1, 1)
        end

        if RefreshChannelInputs then
            RefreshChannelInputs()
        end
    end

    enabled.onChange = function(value)
        SetSigningEnabled(value)
    end

    prefixInput:HookScript("OnTextChanged", function(self, userInput)
        if userInput then
            SetPrefix(self:GetText())
        end
        UpdatePreview()
    end)

    -- Shows the signatures this character uses: its own or the shared ones.
    local function LoadSignature()
        ownSwitch:SetChecked(GetOwnSignature() ~= nil)
        prefixInput:SetText(Trim(GetPrefix()))
        prefixInput:SetCursorPosition(0)
        LoadChannelInputs()
        UpdatePreview()
    end

    ownSwitch.onChange = function(value)
        prefixInput:ClearFocus()
        SetOwnSignatureEnabled(value)
        LoadSignature()
    end

    -- Card 2: Exclusions ------------------------------------
    exclCard = CreateCard(content, "Excluded characters",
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
        UpdateScroll()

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
        local _, fullName = GetPlayerNames()
        if fullName then
            AddNames(fullName)
        end
    end)
    AttachTooltip(addCurrent, "Add current character",
        "Adds the character you're playing right now to the list.")

    -- Card 3: Channels --------------------------------------
    chanCard = CreateCard(content, "Channels",
        "Type a signature under a channel to use a different one there.")
    chanCard:SetPoint("TOPLEFT", exclCard, "BOTTOMLEFT", 0, -10)
    chanCard:SetPoint("TOPRIGHT", exclCard, "BOTTOMRIGHT", 0, -10)

    -- Card 4: Communities (only shown if there are any) ------
    commCard = CreateCard(content, "Communities",
        "These follow Custom channels until you change them here.")
    commCard:SetPoint("TOPLEFT", chanCard, "BOTTOMLEFT", 0, -10)
    commCard:SetPoint("TOPRIGHT", chanCard, "BOTTOMRIGHT", 0, -10)
    commCard:Hide()

    -- A cell is a switch with a signature field below it. cell.key is the
    -- channel or community it belongs to.
    local channelCells, communityCells, communityPool = {}, {}, {}

    local function CreateCell(card, label, hint)
        local cell = {}
        cell.switch = CreateSwitch(card, label, hint)
        cell.switch.onChange = function(value)
            db.channels[cell.key] = value
            RefreshChannelInputs()
        end

        cell.input = CreateFlatInput(card)
        cell.input:SetMaxLetters(MAX_PREFIX_LETTERS)
        cell.input:SetScript("OnEnterPressed", cell.input.ClearFocus)
        cell.input:HookScript("OnTextChanged", function(self, userInput)
            if userInput then
                SetPrefix(self:GetText(), cell.key)
                RefreshChannelInputs()
            end
        end)
        return cell
    end

    for i, channel in ipairs(CHANNELS) do
        local cell = CreateCell(chanCard, channel.label, channel.hint)
        cell.key = channel.key
        if channel.tooltip then
            AttachTooltip(cell.switch, channel.label, channel.tooltip)
        end
        channelCells[i] = cell
    end

    -- Empty fields show the signature that is used instead; the fields of
    -- channels that are off are dimmed.
    RefreshChannelInputs = function()
        for _, cells in ipairs({ channelCells, communityCells }) do
            for _, cell in ipairs(cells) do
                local on = IsChannelEnabled(cell.key)
                local signature = Trim(GetPrefix(cell.key))
                cell.switch:SetChecked(on)
                cell.input.placeholder:SetText(signature == "" and "No signature"
                    or ("Uses " .. EscapeText(signature)))
                cell.input:SetAlpha(on and 1 or 0.45)
            end
        end
    end

    LoadChannelInputs = function()
        local prefixes = GetSignatures().channelPrefixes
        for _, cells in ipairs({ channelCells, communityCells }) do
            for _, cell in ipairs(cells) do
                cell.input:ClearFocus()
                cell.input:SetText(Trim(prefixes[cell.key]))
                cell.input:SetCursorPosition(0)
            end
        end
    end

    local function LayoutCells(card, cells)
        local width = card:GetWidth()
        local cols = (width and width >= 560) and 3 or 2
        local colWidth = ((width and width > 0) and (width - 32) or 600) / cols
        for i, cell in ipairs(cells) do
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            cell.switch:ClearAllPoints()
            cell.switch:SetPoint("TOPLEFT", 16 + col * colWidth, -54 - row * 62)
            cell.switch:SetWidth(colWidth - 14)
            if cell.isCommunity then
                cell.switch.label:SetWidth(colWidth - 54)
            end
            cell.input:ClearAllPoints()
            cell.input:SetPoint("TOPLEFT", cell.switch, "BOTTOMLEFT", 0, -2)
            cell.input:SetWidth(colWidth - 14)
        end
        card:SetHeight(54 + math.ceil(#cells / cols) * 62 + 4)
        UpdateScroll()
    end
    LayoutCells(chanCard, channelCells)
    chanCard:SetScript("OnSizeChanged", function()
        LayoutCells(chanCard, channelCells)
    end)
    commCard:SetScript("OnSizeChanged", function()
        LayoutCells(commCard, communityCells)
    end)

    -- Matches the cells to the communities the player is in right now.
    local function LoadCommunities()
        wipe(communityCells)
        for i, community in ipairs(GetCommunities()) do
            local cell = communityPool[i]
            if not cell then
                cell = CreateCell(commCard, "")
                cell.isCommunity = true
                cell.switch.label:SetJustifyH("LEFT")
                cell.switch.label:SetWordWrap(false)
                communityPool[i] = cell
            end
            cell.key = community.key
            cell.switch.label:SetText(EscapeText(community.name))
            communityCells[i] = cell
        end
        for i, cell in ipairs(communityPool) do
            cell.switch:SetShown(i <= #communityCells)
            cell.input:SetShown(i <= #communityCells)
        end

        local any = #communityCells > 0
        commCard:SetShown(any)
        extraCard:ClearAllPoints()
        extraCard:SetPoint("TOPLEFT", any and commCard or chanCard, "BOTTOMLEFT", 0, -10)
        extraCard:SetPoint("TOPRIGHT", any and commCard or chanCard, "BOTTOMRIGHT", 0, -10)
        LayoutCells(commCard, communityCells)
    end

    local function SetAllChannels(value)
        for _, channel in ipairs(CHANNELS) do
            db.channels[channel.key] = value
        end
        RefreshChannelInputs()
        PlayClick(value)
    end

    local selectNone = CreateFlatButton(chanCard, "None", 56, "ghost")
    selectNone:SetPoint("TOPRIGHT", -16, -14)
    selectNone:SetScript("OnClick", function() SetAllChannels(false) end)

    local selectAll = CreateFlatButton(chanCard, "All", 56, "ghost")
    selectAll:SetPoint("RIGHT", selectNone, "LEFT", -6, 0)
    selectAll:SetScript("OnClick", function() SetAllChannels(true) end)

    -- Card 5: Extras ----------------------------------------
    extraCard = CreateCard(content, "Extras")
    extraCard:SetPoint("TOPLEFT", chanCard, "BOTTOMLEFT", 0, -10)
    extraCard:SetPoint("TOPRIGHT", chanCard, "BOTTOMRIGHT", 0, -10)
    extraCard:SetHeight(38 + math.ceil(#EXTRAS / 2) * 28 + 8)

    local extraSwitches = {}
    for i, extra in ipairs(EXTRAS) do
        local switch = CreateSwitch(extraCard, extra.label)
        local y = -38 - math.floor((i - 1) / 2) * 28
        if i % 2 == 1 then
            switch:SetPoint("TOPLEFT", 16, y)
            switch:SetPoint("TOPRIGHT", extraCard, "TOP", -8, y)
        else
            switch:SetPoint("TOPLEFT", extraCard, "TOP", 8, y)
            switch:SetPoint("TOPRIGHT", -16, y)
        end
        switch.onChange = function(value)
            db[extra.key] = value
            UpdateIncomingFilter()
        end
        AttachTooltip(switch, extra.label, extra.tooltip)
        extraSwitches[extra.key] = switch
    end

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
        LoadCommunities()
        LoadSignature()
        nameInput:SetText("")

        for key, switch in pairs(extraSwitches) do
            switch:SetChecked(db[key])
        end

        LayoutChips()
    end

    -- Reset asks for a second click, so a stray click can't wipe the
    -- exclusion list or the channels' and characters' own signatures.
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
        for key, value in pairs(DEFAULTS) do
            db[key] = value
        end
        wipe(db.channelPrefixes)
        wipe(db.characters)
        SetSigningEnabled(DEFAULTS.enabled)
        UpdateIncomingFilter()
        wipe(db.channels)
        for _, channel in ipairs(CHANNELS) do
            db.channels[channel.key] = channel.default ~= false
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
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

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
        HookCommunities()
        UpdateIncomingFilter()

    elseif event == "PLAYER_ENTERING_WORLD" then
        WatchPaused()
    end
end)
