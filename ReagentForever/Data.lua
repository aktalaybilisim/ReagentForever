local ADDON, ns = ...

ns.VERSION = "0.2.0"

-- Game fonts (Friz Quadrata, Arial Narrow) lack ş, ğ, ı, Ş, Ğ, İ and render them as boxes.
-- Route every displayed string through ns.T; ns.realLetters = true keeps native Turkish glyphs.
local LETTERS = {
	["\196\177"] = "i", ["\196\176"] = "I", -- ı İ
	["\196\159"] = "g", ["\196\158"] = "G", -- ğ Ğ
	["\197\159"] = "s", ["\197\158"] = "S", -- ş Ş
}
function ns.T(s)
	if type(s) ~= "string" or ns.realLetters then return s end
	return (s:gsub("[\196\197][\128-\191]", LETTERS))
end

-- Interface language: "en" or "tr"; English until PLAYER_LOGIN reads the settings (Core.lua). Write UI strings
-- inline as ns.L("Türkçe", "English").
ns.lang = "en"
function ns.L(tr, en)
	if ns.lang == "tr" or en == nil then return tr end
	return en
end
function ns.isTr() return ns.lang == "tr" end

-- Default SavedVariables structure (filled recursively at PLAYER_LOGIN without overwriting saved values).
-- No `lang` here: nil means "follow the game client"; only the player's own choice (/rf lang) is saved.
ns.DEFAULTS = {
	enabled = true,
	realLetters = false,
	tooltip = true,      -- verdict lines on item tooltips
	loot = true,         -- one chat line when a useful material lands in the bags
	lootAll = false,     -- also announce materials that are of no use to this character
	cooldown = true,     -- one chat line when the cooldown of a recipe is over and you hold its materials
	cooldownScreen = true, -- and a picture on the screen for what is ready when you enter the game, or becomes so while you play
	trainer = true,      -- routes may use recipes you have not learned yet that a trainer teaches or a vendor sells
	routeBy = "cost",    -- the route takes the cheapest recipes ("cost") or the ones with the fewest materials ("units")
	trackWhen = "always", -- the materials on the screen: "always", "peace" (out of a fight), "outside" (of dungeons and raids)
	trackScale = 1,      -- their size; where they are is trackPlace, and trackPlaces for each Edit Mode layout
	minimap = true,      -- the button at the minimap
	minimapAngle = 245,  -- where it is, in degrees; the other Forever addons' have their own places (the nearest: 230)
	click = true,        -- Ctrl + click on a material: its recipes; Ctrl + right click: its route
	show = {             -- the Recipes page: what is chosen on it; nothing chosen = every recipe
		view = "all", points = false, mats = false, here = false, -- view: all, known, missing
		trainer = false, vendor = false, quest = false, drop = false, other = false,
	},
	chars = {},          -- [realm-name] = { profs = { [skillLine] = rank }, seen = time, cds = { [spell] = when it is over } }
	log = {},
}

-- vendors not everyone finds or may buy from: a route goes to them only when that saves a lot
ns.HARD_VENDORS = {
	[11278] = { "önce Scholomance görevleri", "after the Scholomance quests" }, -- Magnus Frostwake
	[266901] = { "gezgin, her zaman orada değil", "wanders, not always there" }, -- Pexmit
	[15179] = { "Cenarion Circle itibarı ister", "asks for Cenarion Circle reputation" }, -- Mishta
	[13278] = { "Hydraxian Waterlords itibarı ister", "asks for Hydraxian Waterlords reputation" }, -- Duke Hydraxis
}
-- the rods enchanting takes; one of each is enough, and they are not in the costs of a route
ns.RODS = { 7421, 7795, 13628, 13702 }

-- materials that are gathered, though a recipe also makes them of many smaller ones: leathers, Elemental Fire
ns.FOUND = { [2318] = true, [2319] = true, [4234] = true, [4304] = true, [8170] = true, [7068] = true }

-- Skill line ids of the professions the data covers, with fallback names for professions the player lacks
-- (the game only gives localized names for professions the character has).
ns.PROFS = {
	[171] = { "Simya", "Alchemy" },
	[164] = { "Demircilik", "Blacksmithing" },
	[333] = { "Efsunlama", "Enchanting" },
	[202] = { "Mühendislik", "Engineering" },
	[165] = { "Dericilik", "Leatherworking" },
	[197] = { "Terzilik", "Tailoring" },
	[185] = { "Aşçılık", "Cooking" },
	[129] = { "İlk Yardım", "First Aid" },
	[186] = { "Madencilik", "Mining" },
	[182] = { "Bitkicilik", "Herbalism" },
	[393] = { "Deri Yüzme", "Skinning" },
	[356] = { "Balıkçılık", "Fishing" },
	[755] = { "Mücevhercilik", "Jewelcrafting" }, -- Retail only, as the next one
	[773] = { "Hattatlık", "Inscription" },
}
-- Professions whose skill comes from gathering, not from crafting: no route for them.
ns.GATHERING = { [182] = true, [356] = true, [393] = true }
-- Mining has recipes (smelting), but its points come from the veins: no route for it.
ns.NO_ROUTE = { [186] = true }
function ns.profName(skillLine, apiName)
	if type(apiName) == "string" and apiName ~= "" then return apiName end
	local b = ns.Branches and ns.Branches[skillLine] -- Retail: "Outland Tailoring"
	if b then return ns.Compat.branchName(skillLine) or b[3] end
	local p = ns.PROFS[skillLine]
	if not p then return "#" .. tostring(skillLine) end
	return ns.T(ns.L(p[1], p[2]))
end

-- Recipe difficulty colours, as the profession window shows them.
ns.COLORS = {
	orange = { 1.00, 0.50, 0.25 },
	yellow = { 1.00, 1.00, 0.00 },
	green = { 0.25, 0.75, 0.25 },
	grey = { 0.50, 0.50, 0.50 },
}
function ns.hex(color)
	local c = ns.COLORS[color] or { 1, 1, 1 }
	return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
		math.floor(c[3] * 255 + 0.5))
end

-- Key binding labels (Esc > Key Bindings). Re-called at login once db.lang is loaded.
BINDING_HEADER_REAGENTFOREVER = "Reagent Forever"
function ns.setBindingNames()
	_G["BINDING_NAME_REAGENTFOREVER_TOGGLE"] = ns.T(ns.L("Pencereyi aç / kapat", "Open / close the window"))
end
ns.setBindingNames()
