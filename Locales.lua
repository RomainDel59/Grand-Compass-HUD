local ADDON, ns = ...

-- Localization table. Keys are the English texts, so English needs no entries. A text that has
-- no translation in the client's language is returned unchanged, which makes English the fallback.
-- Translations live in Locales/<locale>.lua and fill this table when the client locale matches.
ns.L = setmetatable({}, { __index = function(_, key) return key end })
