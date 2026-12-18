local minNameLength = Config.minNameLength
local maxNameLength = Config.maxNameLength
local nameFormat = Config.nameFormat
local bannedWords = Config.bannedWords or {}

local PLACEHOLDER_WEBHOOK = 'YOUR_DISCORD_WEBHOOK_URL'

-- Trimmed config value, or nil when the setting is blank.
local function ConfigString(value)
    if type(value) ~= 'string' then return nil end

    value = value:gsub('^%s+', ''):gsub('%s+$', '')
    if value == '' then return nil end

    return value
end

local function IsWebhookUrlValid(url)
    if url == PLACEHOLDER_WEBHOOK then return false end

    return url:match('^https://discord%.com/api/webhooks/%d+/[%w%-_]+$') ~= nil
        or url:match('^https://discordapp%.com/api/webhooks/%d+/[%w%-_]+$') ~= nil
end

local discordWebhookUrl = ConfigString(Config.discordWebhookUrl)

if not discordWebhookUrl then
    print('^3[vaultfx] Discord logging is off: set Config.discordWebhookUrl in config.lua.^7')
elseif not IsWebhookUrlValid(discordWebhookUrl) then
    print('^3[vaultfx] Config.discordWebhookUrl in config.lua is not a valid Discord webhook URL, Discord logging is off.^7')
    discordWebhookUrl = nil
end

-- Discord answers 204 for a successful webhook post, 429 when rate limited.
-- Retry rate limits and server errors a couple of times before giving up.
local function SendWebhook(payload, attempt)
    attempt = attempt or 1

    PerformHttpRequest(discordWebhookUrl, function(statusCode, body)
        if statusCode == 200 or statusCode == 204 then
            return
        end

        local retryable = statusCode == 429 or (statusCode and statusCode >= 500)
        if retryable and attempt < 3 then
            SetTimeout(2000 * attempt, function()
                SendWebhook(payload, attempt + 1)
            end)
            return
        end

        print(('[vaultfx] Discord log failed (HTTP %s): %s'):format(tostring(statusCode), tostring(body)))
    end, 'POST', json.encode(payload), { ['Content-Type'] = 'application/json' })
end

-- Discord name check -------------------------------------------------------

local discordBotToken = ConfigString(Config.discordBotToken)
local discordGuildId = ConfigString(Config.discordGuildId)

local discordNameCheckEnabled = false

if Config.requireDiscordNameMatch then
    if not discordBotToken then
        print('^3[vaultfx] Discord name match is on but Config.discordBotToken is empty in config.lua, so only the name format is checked.^7')
    elseif not discordGuildId or not discordGuildId:match('^%d+$') then
        print('^3[vaultfx] Discord name match is on but Config.discordGuildId in config.lua is missing or not numeric, so only the name format is checked.^7')
    else
        discordNameCheckEnabled = true
    end
end

-- First identifier of a type ("license", "discord", ...) for a player source.
local function FindIdentifier(playerSource, prefix)
    if type(GetPlayerIdentifiers) ~= 'function' then return nil end

    local identifiers = GetPlayerIdentifiers(playerSource)
    if type(identifiers) ~= 'table' then return nil end

    for _, identifier in ipairs(identifiers) do
        if type(identifier) == 'string' and identifier:sub(1, #prefix + 1) == prefix .. ':' then
            return identifier
        end
    end

    return nil
end

local function GetPlayerDiscordId(playerSource)
    local identifier = FindIdentifier(playerSource, 'discord')
    if not identifier then return nil end

    return identifier:match('^discord:(%d+)$')
end

-- Calls back with the player's server nickname, or with a failure status.
local function FetchDiscordMemberName(discordId, callback)
    local url = ('https://discord.com/api/v10/guilds/%s/members/%s'):format(discordGuildId, discordId)

    PerformHttpRequest(url, function(statusCode, body)
        if statusCode ~= 200 then
            callback(nil, statusCode)
            return
        end

        local ok, member = pcall(json.decode, body or '')
        if not ok or type(member) ~= 'table' then
            callback(nil, 'invalid response')
            return
        end

        local name = member.nick
        if type(name) ~= 'string' or name == '' then
            local user = member.user
            if type(user) == 'table' then
                name = user.global_name
                if type(name) ~= 'string' or name == '' then
                    name = user.username
                end
            end
        end

        if type(name) ~= 'string' or name == '' then
            callback(nil, 'no name on member')
            return
        end

        callback(name, nil)
    end, 'GET', '', { ['Authorization'] = 'Bot ' .. discordBotToken })
end

-- Unicode "font" styles (bold, script, fraktur, monospace, ...) are separate
-- code points for the same letter, so they are folded back to ASCII before names
-- are compared. First code point of each block, then its first character.
local foldBlocks = {
    { 0x1D400, 'A' }, { 0x1D41A, 'a' }, -- bold
    { 0x1D434, 'A' }, { 0x1D44E, 'a' }, -- italic
    { 0x1D468, 'A' }, { 0x1D482, 'a' }, -- bold italic
    { 0x1D49C, 'A' }, { 0x1D4B6, 'a' }, -- script
    { 0x1D4D0, 'A' }, { 0x1D4EA, 'a' }, -- bold script
    { 0x1D504, 'A' }, { 0x1D51E, 'a' }, -- fraktur
    { 0x1D538, 'A' }, { 0x1D552, 'a' }, -- double-struck
    { 0x1D56C, 'A' }, { 0x1D586, 'a' }, -- bold fraktur
    { 0x1D5A0, 'A' }, { 0x1D5BA, 'a' }, -- sans-serif
    { 0x1D5D4, 'A' }, { 0x1D5EE, 'a' }, -- sans-serif bold
    { 0x1D608, 'A' }, { 0x1D622, 'a' }, -- sans-serif italic
    { 0x1D63C, 'A' }, { 0x1D656, 'a' }, -- sans-serif bold italic
    { 0x1D670, 'A' }, { 0x1D68A, 'a' }, -- monospace
    { 0x24B6, 'A' }, { 0x24D0, 'a' },   -- circled
    { 0x1F130, 'A' }, { 0x1F150, 'A' }, -- squared
    { 0x1F170, 'A' },                   -- negative squared
    { 0xFF21, 'A' }, { 0xFF41, 'a' }, { 0xFF10, '0' }, -- fullwidth
    { 0x1D7CE, '0' }, { 0x1D7D8, '0' }, { 0x1D7E2, '0' }, { 0x1D7EC, '0' }, { 0x1D7F6, '0' },
}

-- Letters that live outside their font block (script e, italic h, ...)
local foldExceptions = {
    [0x2102] = 'C', [0x210A] = 'g', [0x210B] = 'H', [0x210C] = 'H',
    [0x210D] = 'H', [0x210E] = 'h', [0x2110] = 'I', [0x2111] = 'I',
    [0x2112] = 'L', [0x2113] = 'l', [0x2115] = 'N', [0x2119] = 'P',
    [0x211A] = 'Q', [0x211B] = 'R', [0x211C] = 'R', [0x211D] = 'R',
    [0x2124] = 'Z', [0x2128] = 'Z', [0x212C] = 'B', [0x212D] = 'C',
    [0x212F] = 'e', [0x2134] = 'o',
}

local function FoldCodePoint(code)
    local exception = foldExceptions[code]
    if exception then return exception end

    for i = 1, #foldBlocks do
        local start = foldBlocks[i][1]
        local base = foldBlocks[i][2]
        local width = base == '0' and 10 or 26

        if code >= start and code < start + width then
            return string.char(string.byte(base) + (code - start))
        end
    end

    return utf8.char(code)
end

local function FoldFonts(text)
    if not (utf8 and utf8.codes and utf8.char) then return text end

    local ok, folded = pcall(function()
        local parts = {}
        for _, code in utf8.codes(text) do
            parts[#parts + 1] = FoldCodePoint(code)
        end

        return table.concat(parts)
    end)

    if ok and type(folded) == 'string' then return folded end
    return text
end

local function NormalizeName(value)
    if type(value) ~= 'string' then return '' end

    value = FoldFonts(value):lower():gsub('%s+', ' ')
    return (value:gsub('^%s*(.-)%s*$', '%1'))
end

-- Letters and digits only, so slashes, dots and spacing do not block a match.
local function NameKey(value)
    return (NormalizeName(value):gsub('[^%w]', ''))
end

-- Leet swaps people use to slip a blocked word past a plain search.
local leetSets = {
    a = 'a4@', b = 'b8', c = 'c(', e = 'e3', g = 'g96', i = 'i1!|',
    l = 'l1|', o = 'o0', s = 's5$', t = 't7', u = 'u(v', z = 'z2',
}

-- Builds one Lua pattern per blocked word. Separators between the letters are
-- optional, so "N i g g e r", "n*gger" and "𝓝𝓲𝓰𝓰𝓮𝓻" all match the same entry.
-- The match has to start a word, so "grape" is not read as "rape".
local function BuildBannedPattern(word)
    local folded = FoldFonts(tostring(word)):lower()
    local pieces = {}

    for i = 1, #folded do
        local char = folded:sub(i, i)
        if char:find('%w') then
            local set = leetSets[char] or char
            if #pieces == 0 then
                pieces[#pieces + 1] = '[' .. set .. ']'
            else
                -- A censored letter ("n*gger") is a non-alphanumeric in its place.
                pieces[#pieces + 1] = '[' .. set .. '%W]'
            end
        end
    end

    if #pieces == 0 then return nil, false end

    local pattern = '%f[%a]' .. table.concat(pieces, '[^%w]*')
    -- Short entries ("fag", "jap", "paki") only match as a whole word, so
    -- names like "Fagan" and "Pakistan" are left alone.
    return pattern, #pieces <= 4
end

local bannedPatterns = {}
for _, word in ipairs(bannedWords) do
    local pattern, wholeWord = BuildBannedPattern(word)
    if pattern then
        bannedPatterns[#bannedPatterns + 1] = { pattern = pattern, wholeWord = wholeWord }
    end
end

-- True when the name holds one of the blocked words, however it is written.
local function ContainsBannedWord(name)
    if #bannedPatterns == 0 then return false end

    local folded = FoldFonts(name):lower()

    for _, entry in ipairs(bannedPatterns) do
        local startIndex, endIndex = folded:find(entry.pattern)

        if startIndex then
            if not entry.wholeWord then return true end

            -- Letters straight after the word mean it is part of a longer word,
            -- except for a plain plural: "coons" and "japs" still count.
            local after = folded:sub(endIndex + 1, endIndex + 1)
            if after == '' or not after:find('%a') then return true end

            if after == 's' then
                local rest = folded:sub(endIndex + 2, endIndex + 2)
                if rest == '' or not rest:find('%a') then return true end
            end
        end
    end

    return false
end

local function NamesMatch(playerName, discordName)
    local name = NormalizeName(playerName)
    local expected = NormalizeName(discordName)

    if expected == '' then return false end
    if name == expected then return true end

    -- Letters and digits only, so quotation marks, apostrophes, slashes, dots,
    -- spacing and other punctuation in either name cannot block the match.
    local nameKey = NameKey(playerName)
    local expectedKey = NameKey(discordName)

    if expectedKey ~= '' and nameKey == expectedKey then
        return true
    end

    local mode = Config.discordNameMatchMode

    if mode == 'exact' then
        return false
    end

    if mode == 'startsWith' then
        return name:sub(1, #expected) == expected
            or (expectedKey ~= '' and nameKey:sub(1, #expectedKey) == expectedKey)
    end

    -- "contains", anywhere in the name so tags and RP layouts still match
    if name:find(expected, 1, true) ~= nil then
        return true
    end

    -- Short Discord names ("AJ", "A.J.") still have to match somewhere in the name
    if #expectedKey < 3 then return false end

    return nameKey:find(expectedKey, 1, true) ~= nil
end

-- Player IDs ----------------------------------------------------------------
--
-- playerConnecting only has a temporary connection ID: the real in-game server
-- ID (the number in the player list) is handed out later. Accepted checks are
-- therefore remembered and logged from playerJoining, where source is the
-- actual server ID.

local pendingLogs = {}
local pendingLogTtl = 120

local function PrunePendingLogs()
    local now = os.time()

    for _, entry in pairs(pendingLogs) do
        if now - entry.time > pendingLogTtl then
            pendingLogs[entry.key] = nil
            -- They never finished joining, so log what was checked anyway.
            LogValidationAttempt(entry.name, true, entry.reason, entry.playerSource, entry.discordName)
        end
    end
end

local function PendingLogKey(playerSource)
    local license = FindIdentifier(playerSource, 'license')
    if license then return license end
    if playerSource == nil then return nil end

    return 'temp:' .. tostring(playerSource)
end

-- Accepted names are logged once the player has their real server ID.
local function QueueAcceptedLog(playerSource, name, reason, discordName)
    local key = PendingLogKey(playerSource)

    if not key then
        LogValidationAttempt(name, true, reason, playerSource, discordName)
        return
    end

    PrunePendingLogs()

    pendingLogs[key] = {
        key = key,
        name = name,
        reason = reason,
        discordName = discordName,
        playerSource = playerSource,
        time = os.time(),
    }
end

local function TakePendingLog(playerSource, oldId)
    local license = FindIdentifier(playerSource, 'license')
    local entry = license and pendingLogs[license]

    if not entry and (type(oldId) == 'string' or type(oldId) == 'number') then
        entry = pendingLogs['temp:' .. tostring(oldId)]
    end

    if not entry then return nil end

    pendingLogs[entry.key] = nil
    return entry
end

AddEventHandler('playerJoining', function(oldId)
    local playerSource = source
    if playerSource == nil then return end

    local entry = TakePendingLog(playerSource, oldId)
    if not entry then return end

    LogValidationAttempt(entry.name, true, entry.reason, playerSource, entry.discordName)
end)

-- Players ------------------------------------------------------------------

AddEventHandler('playerConnecting', function(name, setCallback, deferrals)
    local playerSource = source
    local isValidName, errorMsg = IsNameValid(name)

    if not discordNameCheckEnabled then
        if isValidName then
            QueueAcceptedLog(playerSource, name, errorMsg, nil)
            deferrals.done()
        else
            deferrals.done(errorMsg)
            LogValidationAttempt(name, false, errorMsg, playerSource)
        end

        return
    end

    -- Fail fast on the name format before spending a Discord request.
    if not isValidName then
        deferrals.done(errorMsg)
        LogValidationAttempt(name, false, errorMsg, playerSource)
        return
    end

    deferrals.defer()
    deferrals.update('Checking your name against your Discord name...')

    local discordId = GetPlayerDiscordId(playerSource)
    if not discordId then
        local message = 'No Discord account found. Have Discord open and linked to your FiveM account, then reconnect.'
        deferrals.done(message)
        LogValidationAttempt(name, false, message, playerSource)
        return
    end

    FetchDiscordMemberName(discordId, function(discordName, failureStatus)
        if failureStatus then
            if failureStatus == 404 then
                local message = 'You are not a member of this server\'s Discord. Join it, then reconnect.'
                deferrals.done(message)
                LogValidationAttempt(name, false, message, playerSource)
                return
            end

            if Config.discordLookupFailure == 'deny' then
                local message = 'Your Discord name could not be checked right now. Please reconnect in a moment.'
                deferrals.done(message)
                LogValidationAttempt(name, false, message, playerSource)
                return
            end

            print(('[vaultfx] Discord member lookup failed (%s) for %s, letting them in without the name match.'):format(tostring(failureStatus), name))
            QueueAcceptedLog(playerSource, name, 'Name accepted, but the Discord name could not be checked (' .. tostring(failureStatus) .. ').', nil)
            deferrals.done()
            return
        end

        if NamesMatch(name, discordName) then
            QueueAcceptedLog(playerSource, name, 'Name accepted and matches the Discord name.', discordName)
            deferrals.done()
            return
        end

        local message = ('Your name must match your Discord nickname ("%s"). Change one of them, then reconnect.'):format(discordName)
        deferrals.done(message)
        LogValidationAttempt(name, false, message, playerSource, discordName)
    end)
end)

-- Character count, so unicode names are measured the way they are displayed
-- instead of by their UTF-8 byte size.
local function NameLength(name)
    if utf8 and utf8.len then
        local length = utf8.len(name)
        if length then return length end
    end

    return #name
end

-- Control characters (tabs, line breaks) break the UI and the Discord embed.
-- Everything else is allowed: emoji, fonts, brackets, symbols, any language.
local function HasControlCharacter(name)
    if utf8 and utf8.codes then
        local ok, hasControl = pcall(function()
            for _, code in utf8.codes(name) do
                if code < 0x20 or code == 0x7F or (code >= 0x80 and code <= 0x9F) then
                    return true
                end
            end

            return false
        end)

        if ok then return hasControl end
    end

    return name:find('[%z\1-\31\127]') ~= nil
end

function IsNameValid(name)
    if type(nameFormat) == 'string' and nameFormat ~= '' and not string.match(name, nameFormat) then
        return false, 'Your name does not match the required format. Example: [2320] Dave B.'
    end

    if name:match('^%s*$') then
        return false, 'Your name cannot be empty or made only of spaces.'
    end

    if HasControlCharacter(name) then
        return false, 'Your name contains a character that is not allowed. Remove line breaks and tabs.'
    end

    local nameLength = NameLength(name)
    if nameLength < minNameLength or nameLength > maxNameLength then
        return false, 'Your name must be between ' .. minNameLength .. ' and ' .. maxNameLength .. ' characters long.'
    end

    if ContainsBannedWord(name) then
        return false, 'Your name contains hateful or offensive language.'
    end

    return true, 'Name accepted.'
end

-- ISO 8601 UTC, the format Discord renders in an embed. Some Lua builds ignore the
-- '!' UTC marker and prefix it literally, so fall back to a plain time field there.
local function GetTimestamp()
    local stamp = os.date('!%Y-%m-%dT%H:%M:%SZ')
    if type(stamp) == 'string' and stamp:sub(1, 1) ~= '!' then
        return stamp
    end

    return nil
end

function LogValidationAttempt(name, isValid, reason, playerSource, discordName)
    if not discordWebhookUrl then
        return
    end

    if isValid and Config.logAcceptedNames == false then
        return
    end

    if not isValid and Config.logRejectedNames == false then
        return
    end

    local fields = {
        { name = 'Result', value = isValid and 'Passed' or 'Rejected', inline = true },
        { name = 'Player ID', value = tostring(playerSource or 'unknown'), inline = true },
    }

    if type(discordName) == 'string' and discordName ~= '' then
        fields[#fields + 1] = { name = 'Discord name', value = discordName, inline = true }
    end

    local timestamp = GetTimestamp()
    if not timestamp then
        fields[#fields + 1] = { name = 'Checked', value = os.date('%Y-%m-%d %H:%M:%S'), inline = true }
    end

    local embed = {
        {
            ['color'] = isValid and 65280 or 16711680,
            ['title'] = name,
            ['description'] = reason or '',
            ['timestamp'] = timestamp,
            ['fields'] = fields,
            ['footer'] = {
                ['text'] = isValid and 'Validation Successful' or 'Validation Failed',
            },
        }
    }

    SendWebhook({
        username = Config.discordUsername or 'Server',
        embeds = embed,
    })
end
