Config = {}

-- Discord Webhook URL
-- Create one in Discord: Server Settings -> Integrations -> Webhooks -> New Webhook -> Copy Webhook URL
Config.discordWebhookUrl = ""

-- Name the webhook messages are posted as
Config.discordUsername = "VaultFX Name Check"

-- What to log to Discord
Config.logAcceptedNames = true
Config.logRejectedNames = true

-- Discord name check
-- When enabled, a player's name must also match their Discord server nickname.
-- Needs a bot token (Discord developer portal -> your app -> Bot -> Reset Token,
-- with the Server Members Intent enabled) and your guild ID
-- (right click your server in Discord -> Copy Server ID).
Config.requireDiscordNameMatch = true
Config.discordBotToken = ""
Config.discordGuildId = ""

-- How the in-game name has to relate to the Discord nickname (case and extra
-- spaces are always ignored):
--   "exact"      - the in-game name must be the Discord name
--                  (Discord "Dave B." only matches in-game "Dave B.")
--   "contains"   - the in-game name must contain the Discord name anywhere
--                  (Discord "Dave B." matches "[2320] Dave B." and "Dave B. | LSMS")
--                  Font styles (𝓳𝓪𝓬𝓸𝓫𝔂, ＪＥＳＳＩＣＡ, 𝚃𝚎𝚡) count as the plain
--                  letters, and quotation marks, apostrophes, slashes, dots,
--                  spacing and other punctuation are ignored.
--   "startsWith" - the in-game name must start with the Discord name
--                  (Discord "TexCritter" matches in-game "texcritterofficial")
Config.discordNameMatchMode = "contains"

-- What to do when Discord cannot be reached to look the name up:
--   "allow" - let the player in and log the failed lookup
--   "deny"  - reject the player until the lookup works
-- Players who are not in your Discord server are always rejected.
Config.discordLookupFailure = "allow"

-- Minimum and maximum name length, counted in characters (unicode names count
-- the way you see them, so "𝓳𝓪𝓬𝓸𝓫𝔂" is 7 characters, not 28 bytes).
Config.minNameLength = 3
Config.maxNameLength = 64

-- Name format
-- Everything is allowed: letters in any language, fonts like 𝓳𝓪𝓬𝓸𝓫𝔂, emoji 👮‍♂️🚔,
-- brackets [ ] ( ) { } < > 【 】 《 》, separators / \ | - _ . • ~ , quotes ' " `,
-- stars, arrows, hearts and any other symbols or text.
-- Only control characters (tabs, line breaks) and names made only of spaces
-- are refused. Length and the blocked words below are still checked.
-- Set your own Lua pattern here to force a stricter layout, e.g.
-- "^%[%d+%]%%s[%w ]+$" for "[2320] Dave B.". Leave it nil to allow everything.
Config.nameFormat = nil

-- Hate words: a name containing any of these is refused as hateful or
-- offensive language. Matching ignores capital letters, fonts (𝓝𝓲𝓰𝓰𝓮𝓻),
-- spacing, punctuation and censoring ("N i g g e r", "n*gger") and leet swaps
-- ("n1gger"), and a word hidden inside a longer word does not count ("grape",
-- "Pakistan" and "Fagan" are fine). Short entries only match as a whole word.
-- Add your own words, or set Config.bannedWords = {} to turn the filter off.
Config.bannedWords = {
    -- Racial and ethnic
    "nigger", "nigga", "nignog", "jigaboo", "coon", "darkie", "spic",
    "wetback", "beaner", "chink", "ching chong", "gook", "dothead",
    "pajeet", "curry muncher", "paki", "jap", "kike", "heeb", "yid",
    "raghead", "towelhead", "sandnigger", "porch monkey", "camel jockey",
    "jungle bunny", "redskin", "injun", "squaw", "honky", "whitey",
    "cracka", "white trash", "polack", "dago", "wop", "pikey",
    "halfbreed", "tarbaby", "groid", "wigger",
    -- Homophobic and transphobic
    "faggot", "fag", "faggy", "dyke", "tranny", "troon", "shemale",
    "heshe", "batty boy", "fudgepacker", "homo", "poof", "poofter",
    "pillow biter", "carpet muncher", "lesbo",
    -- Ableist
    "retard", "tard", "spastic", "spaz", "spazz", "mong", "mongoloid",
    "midget", "cripple",
    -- Insults
    "cunt", "whore", "slut", "bitch", "skank", "thot", "twat",
    -- Other hate and extremism
    "hitler", "nazi", "sieg heil", "swastika", "kkk", "ku klux",
    "white power", "white supremac", "aryan brotherhood",
    -- Threats and violence
    "kys", "kill yourself", "rape", "rapist",
}


-- Name format examples, only needed if you set Config.nameFormat above

-- ^ ... $    The whole name has to match, not just part of it.
-- [^%c]      Any character except control characters such as tabs or line
--            breaks, so unicode letters, "/", "|" and quotes are allowed.
-- %S         At least one character that is not a space, so a name of only
--            spaces is still rejected.
-- %d+: Represents one or more digits.
-- %s: Represents one whitespace character.
-- [A-Za-z]+: Represents one or more letters (either uppercase or lowercase).
