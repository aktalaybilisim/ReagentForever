local ADDON, ns = ...

-- Pure text / parsing rules with no WoW API calls so unit_test.lua can test them directly.
local Parser = {}
ns.Parser = Parser

-- Strip WoW hyperlinks, textures, atlases and colour escape codes before slicing or logging text.
function Parser.stripEscapes(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("|H.-|h(.-)|h", "%1")
		:gsub("|A.-|a", "")
		:gsub("|T.-|t", "")
		:gsub("|c%x%x%x%x%x%x%x%x", "")
		:gsub("|r", ""))
end

-- Text for searching: no escapes, lower case, and the Turkish letters as the plain ones a player may type for them.
local PLAIN = {
	["\196\177"] = "i", ["\196\176"] = "i", ["\196\159"] = "g", ["\196\158"] = "g", ["\197\159"] = "s", ["\197\158"] = "s",
	["\195\167"] = "c", ["\195\135"] = "c", ["\195\182"] = "o", ["\195\150"] = "o", ["\195\188"] = "u", ["\195\156"] = "u",
}
function Parser.fold(s)
	return (Parser.stripEscapes(s):gsub("[\195-\197][\128-\191]", PLAIN):lower())
end

-- The words of a search, folded.
function Parser.words(s)
	local out = {}
	for word in Parser.fold(s):gmatch("%S+") do out[#out + 1] = word end
	return out
end

-- Are all the words somewhere in the folded text?
function Parser.hasAll(text, words)
	for _, word in ipairs(words) do if not text:find(word, 1, true) then return false end end
	return true
end

-- How long that is, in two units at most and never nothing: "2 d 3 h", "3 h 12 min", "1 min".
function Parser.span(seconds)
	local minutes = math.max(math.ceil(seconds / 60), 1)
	local days, hours = math.floor(minutes / 1440), math.floor(minutes % 1440 / 60)
	local out = {}
	if days > 0 then out[1] = ns.L(days .. " gün", days .. " d") end
	if hours > 0 then out[#out + 1] = ns.L(hours .. " saat", hours .. " h") end
	if days == 0 and minutes % 60 > 0 then out[#out + 1] = ns.L(minutes % 60 .. " dk", minutes % 60 .. " min") end
	return table.concat(out, " ")
end

-- An amount of money as the game's coins: gold, silver, copper. Rounded to what matters next to the largest one: silver from
-- one gold on, gold from a hundred on.
function Parser.coins(copper)
	local c = math.floor(math.abs(copper) + 0.5)
	local unit = c >= 1000000 and 10000 or c >= 10000 and 100 or 1
	c = math.floor(c / unit + 0.5) * unit
	return math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
end

-- Item id from an item link, an "item:123" string or a plain number ("123").
function Parser.itemID(s)
	if type(s) == "number" then return s end
	if type(s) ~= "string" then return nil end
	local id = s:match("item:(%d+)") or s:match("^%s*(%d+)%s*$")
	return id and tonumber(id) or nil
end
