local ADDON, ns = ...

-- What the character has right now: professions, known recipes (through Compat) and the reverse index of the
-- recipe data. Also remembers each character's professions in the saved settings, so a material your current
-- character cannot use can say which of your other characters can.
local S = {}
ns.State = S

local C, V, Planner = ns.Compat, ns.Verdict, ns.Planner

S.profs = {}   -- [skillLine] = { name, rank, max }
S.ranks = {}   -- [skillLine] = rank (what Verdict.judge reads)
S.caps = {}    -- [skillLine] = max (the same)
S.uses = nil   -- [item] = { spell, ... }
S.me = nil     -- "realm-name" key of this character

function S.ready() return ns.Recipes ~= nil and S.uses ~= nil end

function S.init()
	if ns.Recipes and not S.uses then S.uses = V.buildUses(ns.Recipes) end
	local name, realm = C.fullName(), GetRealmName and GetRealmName()
	if not name then return end
	realm = type(realm) == "string" and not C.secret(realm) and realm or "?"
	S.me = realm .. "-" .. name
	local db = ns.Core and ns.Core.db()
	local short = realm .. "-" .. (name:match("^%S+") or name) -- how the first test version saved it
	if db and short ~= S.me then db.chars[short] = nil end
end

-- What you hold of the item: bags and bank, then the bags alone. Kept for a moment, as a list asks for the same
-- materials over and over; S.forgetHeld() when the bags changed.
local held, heldAt = {}, nil
function S.forgetHeld() held = {} end
function S.held(item)
	local now = GetTime()
	if heldAt == nil or now - heldAt > 2 then held, heldAt = {}, now end
	local h = held[item]
	if not h then
		h = { C.itemCount(item, true), C.itemCount(item, false) }
		held[item] = h
	end
	return h[1], h[2]
end

-- How many times the materials you hold are enough for the recipe: with the bank, then from the bags alone.
function S.crafts(spell)
	local re = ns.Recipes[spell][V.F.REAGENTS]
	local all, bags = math.huge, math.huge
	for i = 1, #re, 2 do
		local a, b = S.held(re[i])
		all, bags = math.min(all, math.floor(a / re[i + 1])), math.min(bags, math.floor(b / re[i + 1]))
	end
	return all, bags
end

-- Re-reads the professions; returns true when something changed.
function S.refreshProfs()
	local now = C.professions()
	local changed = false
	for line, p in pairs(now) do
		local old = S.profs[line]
		if not old or old.rank ~= p.rank or old.max ~= p.max then changed = true end
	end
	for line in pairs(S.profs) do
		if not now[line] then changed = true end
	end
	S.profs = now
	S.ranks, S.caps = {}, {}
	for line, p in pairs(now) do S.ranks[line], S.caps[line] = p.rank, p.max end
	local db = ns.Core and ns.Core.db()
	if db and S.me then
		local rec = db.chars[S.me] or {}
		rec.profs = {}
		for line, p in pairs(now) do rec.profs[line] = p.rank end
		rec.seen = time and time() or 0
		local _, class = UnitClass("player")
		local faction = UnitFactionGroup("player")
		rec.class = not C.secret(class) and class or rec.class
		rec.faction = not C.secret(faction) and faction or rec.faction
		db.chars[S.me] = rec
	end
	return changed
end

S.player = { profs = S.ranks, caps = S.caps, known = function(spell) return C.recipeKnown(spell) end,
	knows = function(spell) return C.recipeKnown(spell) end, crafts = function(spell) return (S.crafts(spell)) end }

-- The specialisation a recipe asks for that you do not have (its name), or nil.
function S.locked(spell)
	local spec = ns.Recipes[spell][V.F.SPEC] or 0
	if spec == 0 or C.recipeKnown(spec) then return nil end
	return C.spellName(spec) or ns.Specs and ns.Specs[spec] or ("#" .. spec)
end

-- A recipe of one of your professions as it is to you: { spell, line, known, state, points = it brings skill points now
-- or later, learnAt, color, chance, crafts, inBags = the same from the bags alone, locked = the specialisation it asks
-- for that you do not have }.
function S.recipe(spell)
	local r = ns.Recipes[spell]
	local line, known = r[V.F.SKILL], C.recipeKnown(spell)
	local rank = S.ranks[line] or 0
	local state = V.recipeState(r, rank, known, S.caps[line])
	local locked = not known and S.locked(spell) or nil
	local points = not locked and V.gives(r, rank)
	local crafts, inBags = S.crafts(spell)
	return { spell = spell, line = line, known = known, state = state, points = points, learnAt = r[V.F.LEARN],
		color = V.color(r, rank), chance = points and V.chance(r, rank) or 0, crafts = crafts, inBags = inBags, locked = locked }
end

function S.judge(item)
	if not S.ready() then return nil end
	S.player.profs, S.player.caps = S.ranks, S.caps
	return V.judge(item, S.player, ns.Recipes, S.uses)
end

-- Your other characters of this faction whose professions use the item: { { name, class, line, rank, useful }, ... },
-- the ones it is useful for first. Their recipes are not known here, so useful = some recipe is not grey for them yet,
-- from = the lowest skill such a recipe is learned at.
function S.altsFor(item)
	local out = {}
	local db = ns.Core and ns.Core.db()
	local list = S.uses and S.uses[item]
	if not (db and list) then return out end
	local me = db.chars[S.me] or {}
	for key, rec in pairs(db.chars) do
		if key ~= S.me and type(rec) == "table" and type(rec.profs) == "table"
			and (not rec.faction or not me.faction or rec.faction == me.faction) then
			local best, from = {}, {} -- [skillLine] = one of its recipes can still bring points; the lowest skill one does
			for i = 1, #list do
				local r = ns.Recipes[list[i]]
				local rank = rec.profs[r[V.F.SKILL]]
				if rank then
					local line, gives = r[V.F.SKILL], V.gives(r, rank)
					best[line] = best[line] or gives
					if gives then from[line] = math.min(from[line] or r[V.F.LEARN], r[V.F.LEARN]) end
				end
			end
			for line, gives in pairs(best) do
				out[#out + 1] = { name = key:match("%-([^%-]+)$") or key, class = rec.class, line = line,
					rank = rec.profs[line], useful = gives, from = from[line] or 0 }
			end
		end
	end
	table.sort(out, function(a, b)
		if a.useful ~= b.useful then return a.useful end
		if a.name ~= b.name then return a.name < b.name end
		return a.line < b.line
	end)
	return out
end

-- The route of one profession: { prof, target, plan, needs = { [item] = how many it takes }, train = the next rank is
-- needed first, done = nothing left }, or nil. Kept until S.forgetRoutes(): a skill point, a new recipe, a setting.
local routes = {}
function S.forgetRoutes() routes = {} end
function S.route(line)
	local p = S.profs[line]
	if not p or not ns.Recipes then return nil end
	local route = routes[line]
	if route then return route end
	if p.rank >= V.CAP then
		route = { prof = p, target = V.CAP, done = true, needs = {} }
	else
		local train = p.rank >= p.max
		local target = train and math.min(V.CAP, p.max + 75) or p.max
		local db = ns.Core and ns.Core.db()
		route = { prof = p, target = target, train = train, needs = {}, plan = Planner.plan(line, p.rank, target, ns.Recipes, {
			known = function(spell) return C.recipeKnown(spell) end,
			learnable = db and db.trainer and S.learnable or nil,
		}) }
		for _, step in ipairs(route.plan.steps) do
			for _, re in ipairs(step.reagents) do route.needs[re.item] = (route.needs[re.item] or 0) + re.need end
		end
	end
	routes[line] = route
	return route
end

-- What the routes of your professions take of the item: { { line, target, need }, ... }.
function S.routeNeeds(item)
	local out = {}
	for line in pairs(S.profs) do
		local route = not ns.GATHERING[line] and not ns.NO_ROUTE[line] and S.route(line)
		local need = route and route.needs[item]
		if need then out[#out + 1] = { line = line, target = route.target, need = need } end
	end
	table.sort(out, function(a, b) return a.line < b.line end)
	return out
end

function S.recipeName(spell)
	local name = C.spellName(spell)
	if name then return name end
	local r = ns.Recipes and ns.Recipes[spell]
	local made = r and r[V.F.MADE] or 0
	if made > 0 then name = C.itemName(made) end
	return name or ("spell:" .. tostring(spell))
end

-- The made item's picture, as the profession window shows it; the spell's for an enchant.
function S.recipeIcon(spell)
	local r = ns.Recipes and ns.Recipes[spell]
	local made = r and r[V.F.MADE] or 0
	if made > 0 then return C.itemIcon(made) end
	return C.spellIcon(spell)
end

function S.itemName(item)
	return C.itemName(item) or ("item:" .. tostring(item))
end

-- ---------------------------------------------------------------------------------------------
-- Where a recipe is learned

S.KINDS = { "trainer", "vendor", "quest", "drop", "other" } -- in the order they are named; other = not known

-- Is that side ("A", "H", "AH", "" = not known) any good to this character?
local function open(side)
	local mine = C.side()
	return side == "" or mine == nil or side:find(mine, 1, true) ~= nil
end

-- Is one of the rows' ids (every `step`th value) open to this character's side? With a zone: and is it there? A quest is
-- where the one who gives it stands.
local function anyOpen(row, step, names, zone)
	for i = 1, row and #row or 0, step do
		local n = names and names[row[i]]
		if not n or open(n[2]) then
			if not zone then return true end
			local who = n and (names == ns.Quests and (n[4] and ns.Npcs[n[4]]) or names == ns.Npcs and n)
			if who and who[3] == zone then return true end
		end
	end
	return false
end

-- { [kind] = true, ... }: how this character can learn the recipe; with a zone (as C.zone() names it) only what is known
-- to be there. Drops include chests and containers; other = no source is known, or only the other side has it.
function S.sourceKinds(spell, zone)
	local r, kinds = ns.Recipes[spell], {}
	local few = ns.RecipeTrainers and ns.RecipeTrainers[spell]
	if r[V.F.TRAINER] > 0 and (few and anyOpen(few, 1, ns.Npcs, zone) or not few and not zone) then kinds.trainer = true end
	for _, item in ipairs(r[V.F.ITEMS]) do
		if ns.RecipeVendors and anyOpen(ns.RecipeVendors[item], 2, ns.Npcs, zone) then kinds.vendor = true end
		if ns.RecipeQuests and anyOpen(ns.RecipeQuests[item], 1, ns.Quests, zone) then kinds.quest = true end
		local drops = ns.RecipeDrops and ns.RecipeDrops[item]
		if zone then
			for i = 1, drops and #drops or 0, 2 do
				local n = ns.Npcs[drops[i]]
				if n and n[3] == zone then kinds.drop = true end
			end
		elseif drops or ns.RecipeBoxes and ns.RecipeBoxes[item] or ns.RecipeChests and ns.RecipeChests[item] then
			kinds.drop = true
		end
	end
	if not zone and next(kinds) == nil then kinds.other = true end
	return kinds
end

local function zoneName(zone) return C.zoneName(zone) or ns.Zones[zone] end

-- "Annora (Uldaman)"
function S.npcText(npc)
	local n = ns.Npcs and ns.Npcs[npc]
	if not n or n[1] == "" then return "npc:" .. tostring(npc) end
	local zone = n[3] ~= 0 and zoneName(n[3])
	return zone and (n[1] .. " (" .. zone .. ")") or n[1]
end

-- Where to look for the NPC: { name, low, high = its levels (0 = not known), map = UI map, x, y (0 to 1), text = "Azshara
-- 70.3, 85.3", dungeon = the dungeon's name when the spot is its entrance }, or nil when the place is not known.
local ALTERAC_VALLEY = -30
function S.place(npc)
	local n = ns.Npcs and ns.Npcs[npc]
	if not n or n[1] == "" then return nil end
	local map, x, y, dungeon = n[3], n[6], n[7], nil
	if map < 0 then
		local ways = ns.Entrances and ns.Entrances[map]
		if not ways then return nil end
		local at, here = 1, C.playerMap()
		if map == ALTERAC_VALLEY then
			at = C.side() == "H" and 4 or 1 -- each side has its own
		else
			for i = #ways - 2, 1, -3 do if ways[i] == here then at = i end end -- Blackrock has one on two maps
		end
		dungeon = zoneName(map)
		map, x, y = ways[at], ways[at + 1], ways[at + 2]
	end
	if not x then return nil end
	return { name = n[1], low = n[4], high = n[5], map = map, x = x / 1000, y = y / 1000, dungeon = dungeon,
		text = string.format("%s %.1f, %.1f", zoneName(map) or "", x / 10, y / 10) }
end

local function percent(chance) -- as ns.RecipeDrops has it; nil: not known
	if chance == 0 then return nil end
	if chance < 0 then
		local looted, dropped = math.floor(-chance / 100), -chance % 100
		return ns.T(ns.L(looted .. " leşte " .. dropped, dropped .. " in " .. looted .. " kills"))
	end
	if chance >= 1000 then return math.floor(chance / 100 + 0.5) .. "%" end
	return (string.format(chance >= 10 and "%.1f%%" or "%.2f%%", chance / 100))
end

-- Adds the NPCs as detail lines, the ones of your side first and among them the ones outside dungeons; returns the
-- best one's text, whether you can use it, and " +n" for the others you can. note(npc) -> what stands on the right.
local function people(details, npcs, note)
	local order, usable = {}, 0
	for i, npc in ipairs(npcs) do
		local n = ns.Npcs[npc] or {}
		local mine = open(n[2] or "")
		if mine then usable = usable + 1 end
		order[i] = { npc = npc, side = n[2], mine = mine, at = (mine and 0 or 2000) + ((n[3] or 0) < 0 and 1000 or 0) + i }
	end
	table.sort(order, function(a, b) return a.at < b.at end)
	for _, o in ipairs(order) do
		local right = note and note(o.npc) or nil
		if not o.mine then
			right = "|cffff6060" .. ns.T(o.side == "A" and ns.L("yalnız Alliance", "Alliance only") or ns.L("yalnız Horde", "Horde only")) .. "|r"
		end
		details[#details + 1] = { S.npcText(o.npc), right, npc = o.npc }
	end
	return details[1][1], usable > 0, usable > 1 and (" +" .. (usable - 1)) or ""
end

-- sources(spell) -> { { kind, text = one line, ok = open to your side, details = { { left, right, npc = who to find for
-- it }, ... } }, ... } in the order of S.KINDS, ones for the other side last.
function S.sources(spell)
	local L, T = ns.L, ns.T
	local r, out = ns.Recipes[spell], {}
	local items = r[V.F.ITEMS]
	local function add(kind, text, ok, details)
		out[#out + 1] = { kind = kind, text = text, ok = ok and true or false, details = details or {}, at = #out }
	end
	local function plus(details) return #details > 1 and (" +" .. (#details - 1)) or "" end

	if r[V.F.TRAINER] > 0 then
		local who, details = ns.RecipeTrainers and ns.RecipeTrainers[spell], {}
		local spec = S.locked(spell)
		local only = spec and ("  |cffff6060" .. T(L("yalnız " .. spec, "only for " .. spec)) .. "|r") or ""
		if who then
			local first, ok, more = people(details, who)
			add("trainer", T(L("Eğitmen: ", "Trainer: ")) .. first .. (ok and "" or ", " .. details[1][2]) .. more .. only, ok and only == "", details)
		else
			add("trainer", T(L("Meslek eğitmenleri öğretir", "Taught by profession trainers")) .. only, only == "")
		end
	end

	local vendors, limited, quests, mobs, chance, world, boxes = {}, {}, {}, {}, {}, nil, {}
	for _, item in ipairs(items) do
		local rows = ns.RecipeVendors and ns.RecipeVendors[item] or {}
		for i = 1, #rows, 2 do
			if limited[rows[i]] == nil then vendors[#vendors + 1] = rows[i] end
			limited[rows[i]] = rows[i + 1] == 1
		end
		for _, q in ipairs(ns.RecipeQuests and ns.RecipeQuests[item] or {}) do quests[#quests + 1] = q end
		rows = ns.RecipeDrops and ns.RecipeDrops[item] or {}
		for i = 1, #rows, 2 do
			if not chance[rows[i]] then mobs[#mobs + 1] = rows[i] end
			if not chance[rows[i]] or rows[i + 1] > chance[rows[i]] then chance[rows[i]] = rows[i + 1] end
		end
		world = world or (ns.RecipeWorld and ns.RecipeWorld[item])
		for _, box in ipairs(ns.RecipeBoxes and ns.RecipeBoxes[item] or {}) do boxes[#boxes + 1] = S.itemName(box) end
		for _, chest in ipairs(ns.RecipeChests and ns.RecipeChests[item] or {}) do boxes[#boxes + 1] = chest end
	end

	if #vendors > 0 then
		local details, few = {}, T(L("sınırlı stok", "limited stock"))
		local first, ok, more = people(details, vendors, function(npc) return limited[npc] and few or nil end)
		add("vendor", T(L("Satıcı: ", "Vendor: ")) .. first .. (details[1][2] and (", " .. details[1][2]) or "") .. more, ok, details)
	end
	for pass = 1, 2 do
		local details = {}
		for _, q in ipairs(quests) do
			local row = ns.Quests[q]
			if open(row[2]) == (pass == 1) then
				local giver = row[4] and ns.Npcs[row[4]]
				local zone = giver and giver[3] ~= 0 and zoneName(giver[3])
				details[#details + 1] = { (C.questTitle(q) or row[1]) .. (row[3] > 0 and (" (" .. row[3] .. ")") or "") .. (zone and (", " .. zone) or ""),
					pass == 2 and ("|cffff6060" .. T(row[2] == "A" and L("yalnız Alliance", "Alliance only") or L("yalnız Horde", "Horde only")) .. "|r") or nil, npc = row[4] }
			end
		end
		if #details > 0 then
			add("quest", T(L("Görev: ", "Quest: ")) .. details[1][1] .. (details[1][2] and (", " .. details[1][2]) or "") .. plus(details), pass == 1, details)
			break
		end
	end
	if #mobs > 0 then
		local details = {}
		for _, npc in ipairs(mobs) do
			details[#details + 1] = { S.npcText(npc), percent(chance[npc]), npc = npc }
		end
		local text
		if world then
			local levels = world[1] == world[2] and world[1] or (world[1] .. "-" .. world[2])
			text = T(L("Her yerde düşer: " .. levels .. ". seviye canavarlar", "World drop: level " .. levels .. " creatures"))
		else
			text = T(L("Düşürür: ", "Dropped by: ")) .. details[1][1] .. (details[1][2] and (" " .. details[1][2]) or "") .. plus(details)
		end
		add("drop", text, true, details)
	end
	if #boxes > 0 then
		local details = {}
		for _, name in ipairs(boxes) do details[#details + 1] = { name } end
		add("drop", T(L("İçinden çıkar: ", "Found in: ")) .. boxes[1] .. plus(details), true, details)
	end
	if #out == 0 then add("other", T(L("Kaynağı bilinmiyor", "Source not known")), true) end
	table.sort(out, function(a, b)
		if a.ok ~= b.ok then return a.ok end
		return a.at < b.at
	end)
	return out
end

-- The best of them as one short text; with `kinds` the best among those ({ [kind] = true }); with fits(detail) -> boolean
-- the first detail it takes, if there is one: the one in your zone, or the one that was searched for.
function S.sourceText(spell, kinds, fits)
	local list, best = S.sources(spell), nil
	for _, s in ipairs(list) do
		if not kinds or kinds[s.ok and s.kind or "other"] then
			best = best or s
			for _, d in ipairs(fits and s.details or {}) do
				if fits(d) then
					if s.text:find(d[1], 1, true) then return s.text, s end
					return (s.text:match("^[^:]+: ") or "") .. d[1] .. (d[2] and ((s.kind == "drop" and " " or ", ") .. d[2]) or ""), s
				end
			end
		end
	end
	best = best or list[1]
	return best.text, best
end

-- Everything a search looks at, folded: the recipe, what sort of thing it makes, its materials, who sells, teaches, gives
-- or drops it, and where. Kept until S.forgetTexts(): names can arrive late.
local texts = {}
function S.forgetTexts() texts = {} end
function S.searchText(spell)
	if texts[spell] then return texts[spell] end
	local r = ns.Recipes[spell]
	local made, re = r[V.F.MADE], r[V.F.REAGENTS]
	local parts = { S.recipeName(spell), made > 0 and S.itemName(made) or nil }
	parts[#parts + 1] = made > 0 and C.itemKind(made) or nil
	for i = 1, #re, 2 do parts[#parts + 1] = S.itemName(re[i]) end
	for _, s in ipairs(S.sources(spell)) do
		parts[#parts + 1] = s.text
		for _, d in ipairs(s.details) do
			parts[#parts + 1] = d[1]
			if d.npc then parts[#parts + 1] = S.npcText(d.npc) end
		end
	end
	texts[spell] = ns.Parser.fold(table.concat(parts, "\n"))
	return texts[spell]
end

-- How you could learn a recipe you miss, other than by luck: "trainer", "vendor" (one of your side sells it), or nil.
function S.learnable(spell)
	if S.locked(spell) then return nil end
	local kinds = S.sourceKinds(spell)
	return kinds.trainer and "trainer" or kinds.vendor and "vendor" or nil
end

-- How the next rank of the profession is learned when not every trainer teaches it: a text and its kind -
-- "Annora (Uldaman)", "trainer"; "Expert Cookbook - Wulan (Desolace)", "book"; "To Gadgetzan You Go! - Zamja
-- (Orgrimmar)", "quest" (the first quest of the chain). nil when any trainer teaches it, or only the other side does.
function S.nextRank(line)
	local p = S.profs[line]
	if not p then return nil end
	local step = math.floor(p.max / 75) + 1
	local function of(t) return t and t[line] and t[line][step] end
	local who, book = of(ns.RankTrainers), of(ns.RankBooks)
	if who then
		local first, ok = people({}, who)
		return ok and first or nil, "trainer"
	end
	if book then
		local sellers = {}
		for i = 3, #book do sellers[#sellers + 1] = book[i] end
		local first, ok = people({}, sellers)
		if ok then return (C.itemName(book[1]) or book[2]) .. " - " .. first, "book" end
	end
	for _, q in ipairs(of(ns.RankQuests) or {}) do
		local row = ns.Quests[q]
		if row and open(row[2]) then
			return (C.questTitle(q) or row[1]) .. (row[4] and (" - " .. S.npcText(row[4])) or ""), "quest"
		end
	end
	return nil
end
