local ADDON, ns = ...

-- What the character has right now: professions, known recipes (through Compat) and the reverse index of the
-- recipe data. Also remembers each character's professions in the saved settings, so a material your current
-- character cannot use can say which of your other characters can.
local S = {}
ns.State = S

local C, V, Planner = ns.Compat, ns.Verdict, ns.Planner

-- On Retail a skill line is a branch's (Outland Tailoring): its row also has parent = the profession, parentName and
-- learned; every branch of your professions is there, one you have not learned with skill 0.
S.profs = {}   -- [skillLine] = { name, rank, max }
S.ranks = {}   -- [skillLine] = rank (what Verdict.judge reads)
S.caps = {}    -- [skillLine] = max until the next rank is trained (the same); not on Retail, where nothing is trained
S.tops = {}    -- [skillLine] = the highest skill there is (the same): Retail's branches
S.unread = {}  -- [profession] = its name: Retail's that neither the game nor what was saved tells the skills of
S.given = {}   -- [profession] = Retail's as the game lists them, before they are split into branches
S.told = {}    -- [profession] = true: the game told the skills of its branches in this session
S.uses = nil   -- [item] = { spell, ... }
S.wanted = nil -- [item] = true for every material, in every quality
S.me = nil     -- "realm-name" key of this character
-- What has a cooldown, by its spell: { seconds, shared = the others marked so of the same profession wait with it, line }.
-- A thing that is used, not crafted (the Salt Shaker) also has item, skill = what it asks for, made and takes = the
-- reagents. Empty on Retail, whose data has no cooldowns yet.
S.timed = {}

function S.ready() return ns.Recipes ~= nil and S.uses ~= nil end

-- Retail: the qualities of a reagent are one material here, and its lowest one stands for them.
local lowest = {}
function S.lowest(item) return item and (lowest[item] or item) end

local rankAfter = {} -- [spell] = the next rank of the recipe (Retail)
local makers = {}    -- [item] = { spell, ... }: the recipes that make it

function S.init()
	if ns.Recipes and not S.uses then
		S.uses = V.buildUses(ns.Recipes)
		S.wanted = S.uses
		if ns.Qualities then
			S.wanted = {}
			for item in pairs(S.uses) do S.wanted[item] = true end
			for first, better in pairs(ns.Qualities) do
				for _, item in ipairs(better) do lowest[item], S.wanted[item] = first, true end
			end
		end
		for spell, before in pairs(ns.RankBefore or {}) do rankAfter[before] = spell end
		for spell, r in pairs(ns.Recipes) do
			local made = S.lowest(r[V.F.MADE])
			if made > 0 and S.wanted[made] then
				makers[made] = makers[made] or {}
				table.insert(makers[made], spell)
			end
		end
		for spell, cd in pairs(ns.Cooldowns or {}) do
			S.timed[spell] = { seconds = cd[1], shared = cd[2] == 1, line = ns.Recipes[spell][V.F.SKILL] }
		end
		for item, t in pairs(ns.TimedItems or {}) do
			S.timed[t[2]] = { seconds = t[1], shared = false, line = t[5], item = item, skill = t[6], made = t[3], takes = t[4] }
		end
	end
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
local shops = {} -- [skillLine] = { route = S.shopping(line), [to] = S.shopping(line, to), ... }
local looks = 0 -- goes up when the bags changed
function S.forgetHeld() held, shops, looks = {}, {}, looks + 1 end
function S.held(item)
	local now = GetTime()
	if heldAt == nil or now - heldAt > 2 then held, heldAt = {}, now end
	item = S.lowest(item)
	local h = held[item]
	if not h then
		h = { C.itemCounts(item) }
		for _, better in ipairs(ns.Qualities and ns.Qualities[item] or {}) do
			local all, bags = C.itemCounts(better)
			h[1], h[2] = h[1] + all, h[2] + bags
		end
		held[item] = h
	end
	return h[1], h[2]
end

-- The materials in the bags: { [item] = count }.
function S.bags()
	local out = {}
	for item, n in pairs(C.bagCounts(S.wanted, {})) do
		item = S.lowest(item)
		out[item] = (out[item] or 0) + n
	end
	return out
end

-- What one craft takes: { item, count, ... }, as the data has it. On Retail a place in a recipe can take any of several
-- materials, which only the game can tell from ones that are all needed: the one you could craft the most with stands
-- for them.
local places = {} -- [spell] = the recipe's places, each { { material, count }, ... }; flat = the list when none has a choice
local function placesOf(spell)
	local own = C.recipeSlots(spell)
	if not own then return nil end
	for i, fits in ipairs(own) do
		local out, seen = {}, {}
		for _, f in ipairs(fits) do
			local item = S.lowest(f[1])
			if not seen[item] then seen[item], out[#out + 1] = true, { item, f[2] } end
		end
		own[i], own.choice = out, own.choice or #out > 1
	end
	return own
end
function S.reagents(spell)
	if S.timed[spell] and S.timed[spell].takes then return S.timed[spell].takes end
	if not C.isRetail then return ns.Recipes[spell][V.F.REAGENTS] end
	local own = places[spell] or placesOf(spell)
	places[spell] = own
	if not own then return ns.Recipes[spell][V.F.REAGENTS] end
	if own.flat then return own.flat end
	local out, at = {}, {}
	for _, fits in ipairs(own) do
		local best, most = fits[1], -1
		for _, f in ipairs(#fits > 1 and fits or {}) do
			local n = S.held(f[1]) / f[2]
			if n > most then best, most = f, n end
		end
		local item, count = best[1], best[2]
		if at[item] then
			out[at[item]] = out[at[item]] + count
		else
			out[#out + 1], out[#out + 2] = item, count
			at[item] = #out
		end
	end
	if not own.choice then own.flat = out end
	return out
end

-- Retail: is the recipe of no use to show? One nobody can learn any more, and of a recipe with ranks, the ones below the
-- rank you have and the ones after the next.
function S.skip(spell, known)
	if not known then
		if ns.Recipes[spell][V.F.TRAINER] < 0 then return true end
		local before = ns.RankBefore and ns.RankBefore[spell]
		if before and not C.recipeKnown(before) then return true end
	end
	local after = rankAfter[spell]
	while after do
		if C.recipeKnown(after) then return true end
		after = rankAfter[after]
	end
	return false
end

-- How many times the materials you hold are enough for the recipe: with the bank, then from the bags alone.
function S.crafts(spell)
	local re = S.reagents(spell)
	local all, bags = math.huge, math.huge
	for i = 1, #re, 2 do
		local a, b = S.held(re[i])
		all, bags = math.min(all, math.floor(a / re[i + 1])), math.min(bags, math.floor(b / re[i + 1]))
	end
	for _, c in ipairs(places[spell] and places[spell].currencies or {}) do
		local n = math.floor(C.currency(c[1]) / c[2])
		all, bags = math.min(all, n), math.min(bags, n)
	end
	return all, bags
end

-- Re-reads the professions; returns true when something changed.

-- Retail tells the skills of the branches, and maybe the recipes you know, only once the profession window was open. So
-- what it showed is saved: rec.read[profession] = true, rec.known[spell] = true, and the skills as for every character.
-- Fills in the professions the game tells nothing of now.
local had = false -- the game listed a profession in this session
local function fromSaved(rec, now, unread, waiting, given)
	rec.read, rec.known = rec.read or {}, rec.known or {}
	had = had or next(given) ~= nil
	for prof in pairs(rec.read) do
		if had and not given[prof] then -- unlearned
			rec.read[prof] = nil
			for spell in pairs(rec.known) do
				local r = ns.Recipes[spell]
				if not r or ns.Branches[r[V.F.SKILL]][1] == prof then rec.known[spell] = nil end
			end
		end
	end
	S.given, S.told = given, {}
	for prof in pairs(given) do S.told[prof] = not waiting[prof] or nil end
	for prof, of in pairs(waiting) do
		local any = false
		for line, b in pairs(of) do
			local rank, top = rec.read[prof] and rec.profs and rec.profs[line], rec.tops and rec.tops[line]
			if type(rank) == "number" and rank > 0 then
				b.rank, b.max, b.learned, any = rank, type(top) == "number" and top >= rank and top or V.CAP, true, true
			end
		end
		if any then
			for line, b in pairs(of) do now[line] = b end
			unread[prof] = nil
		end
	end
	C.savedKnown = rec.known
end

local function myRecord()
	local db = ns.Core and ns.Core.db()
	return db and S.me and db.chars[S.me] or nil
end

-- Retail: is the profession's window worth reading: it has recipes, and nothing of it was saved?
function S.unsaved(prof)
	local rec = myRecord()
	if not (rec and prof) or rec.read and rec.read[prof] then return false end
	for _, line in ipairs(C.branchesOf(prof)) do
		if ns.Branches[line][4] > 0 then return true end
	end
	return false
end

-- Retail: saves the recipes you know of the profession whose window is open, some of them a frame.
local reading
local READ = 200
function S.readRecipes()
	local rec, prof = myRecord(), C.openProfession()
	if not (rec and rec.known and prof and S.told[prof]) or reading == prof then return end
	local spells, at, any = {}, 0, false
	for _, line in ipairs(C.branchesOf(prof)) do
		for _, spell in ipairs(Planner.recipesOf(ns.Recipes, line)) do spells[#spells + 1] = spell end
	end
	reading = prof
	local function look()
		if reading ~= prof then return end -- another one was opened
		for _ = 1, READ do
			at = at + 1
			local spell = spells[at]
			if not spell then
				reading = nil
				rec.read[prof] = any or rec.read[prof] -- none at all: its list was not there yet
				return
			end
			if C.recipeKnown(spell) then rec.known[spell], any = true, true end
		end
		C_Timer.After(0, look)
	end
	look()
end

function S.learnedRecipe(spell)
	local rec = myRecord()
	if C.isRetail and rec and rec.known and not C.secret(spell) and ns.Recipes[spell or 0] then rec.known[spell] = true end
end

function S.refreshProfs()
	local now, unread, waiting, given = C.professions()
	local changed = false
	local mine = ns.Core and ns.Core.db()
	if C.isRetail and given and mine and S.me then
		mine.chars[S.me] = mine.chars[S.me] or {}
		fromSaved(mine.chars[S.me], now, unread, waiting, given)
	end
	for line, p in pairs(now) do
		local old = S.profs[line]
		if not old or old.rank ~= p.rank or old.max ~= p.max then changed = true end
	end
	for line in pairs(S.profs) do
		if not now[line] then changed = true end
	end
	S.profs, S.unread = now, unread or {}
	S.ranks, S.caps, S.tops = {}, {}, {}
	for line, p in pairs(now) do
		S.ranks[line] = p.rank
		if not C.isRetail then S.caps[line] = p.max elseif p.learned then S.tops[line] = p.max end
	end
	local db = ns.Core and ns.Core.db()
	if db and S.me then
		local rec = db.chars[S.me] or {}
		local profs, tops, old, oldTops = {}, C.isRetail and {} or nil, rec.profs or {}, rec.tops or {}
		for line, p in pairs(now) do
			if p.learned ~= false then profs[line] = p.rank end
			if p.learned then tops[line] = p.max end
		end
		for line, rank in pairs(C.isRetail and old or {}) do -- as it was seen last
			local b = ns.Branches[line]
			if b and (S.unread[b[1]] or not had) then profs[line], tops[line] = rank, oldTops[line] end
		end
		rec.profs, rec.tops = profs, tops
		rec.seen = time and time() or 0
		local _, class = UnitClass("player")
		local faction = UnitFactionGroup("player")
		rec.class = not C.secret(class) and class or rec.class
		rec.faction = not C.secret(faction) and faction or rec.faction
		db.chars[S.me] = rec
	end
	return changed
end

S.player = { profs = S.ranks, caps = S.caps, tops = S.tops, known = function(spell) return C.recipeKnown(spell) end,
	knows = function(spell) return C.recipeKnown(spell) end, crafts = function(spell) return (S.crafts(spell)) end,
	skip = C.isRetail and S.skip or nil }

-- ---------------------------------------------------------------------------------------------
-- Cooldowns. The game may not tell them before the profession window was open, and never those of your other characters,
-- so each character's are saved: rec.cds[spell] = the moment it is over, in server time. A moment that has passed stays
-- until S.due() has told it: then it is TOLD. 0 = ready, and never seen to wait: perhaps you never make it. No entry: you
-- cannot make it, or the game has not said anything yet.

local TOLD = 1
local NEAR = 5      -- seconds that two looks at the same cooldown can differ by
local GRACE = 10    -- seconds after a craft in which "no cooldown" only means that the game has not told it yet
local SURE = 3      -- seconds between two looks that both find no cooldown before one that is saved is given up early
local doubted = {}  -- [spell] = when the first of those looks was
local crafted = {}  -- [spell] = when it was made last in this session
local tells = {}    -- [skillLine] = true: the game named a cooldown of it from before this session by the spell itself, for which
                    -- it needs no window: it would name the others too

-- When it can be made again: a moment in server time, 0 = now, nil = not known.
local function moment(at)
	if type(at) ~= "number" then return nil end
	return at > C.serverTime() and at or 0
end
function S.readyAt(spell)
	local rec = myRecord()
	return rec and rec.cds and moment(rec.cds[spell]) or nil
end

-- Can this character make it: is the recipe known, or is the thing there and the skill enough?
local function canMake(spell)
	local t = S.timed[spell]
	if not t.item then return S.ranks[t.line] ~= nil and C.recipeKnown(spell) end
	local all, bags = S.held(t.item)
	return (S.ranks[t.line] or 0) >= t.skill and (bags > 0 or all > 0 and S.readyAt(spell) ~= nil)
end

-- Asks the game for the cooldowns of this character; returns whether something changed, and whether to look again soon.
function S.readCooldowns()
	local rec = next(S.timed) and myRecord()
	if not rec then return false, false end
	rec.cds = type(rec.cds) == "table" and rec.cds or {}
	local now, changed, again = C.serverTime(), false, false
	for spell, t in pairs(S.timed) do
		local was = rec.cds[spell]
		local is, p = was, S.profs[t.line]
		if p and canMake(spell) then
			local byRecipe, bySpell, hidden = C.cooldownLeft(spell, t.item)
			local left = (byRecipe or bySpell) and math.max(byRecipe or 0, bySpell or 0)
			local at, doubt = left and now + math.ceil(left), nil
			if left and left < 60 and not (was and math.abs(at - was) < 60) then at = nil end -- the pause after any spell
			if at then
				if bySpell and not t.item and not crafted[spell] then tells[t.line] = true end
				if not was or math.abs(at - was) > NEAR then is = at end
			elseif left or hidden or now - (crafted[spell] or 0) <= GRACE then
				is = was
			elseif t.item and select(2, S.held(t.item)) > 0 or not t.item and C.windowShows(t.line, p.name) then
				if (was or 0) <= now + NEAR then
					is = was and math.min(was, now) or 0 -- it is over
				else -- much too early: the game had not loaded it yet, or it never shared this cooldown. No end to tell of
					doubt = doubted[spell] or now
					if now - doubt >= SURE then is, doubt = 0, nil else again = true end
				end
			elseif not was and tells[t.line] then
				is = 0
			end
			doubted[spell] = doubt
		elseif not p and next(S.profs) or t.item and (was or 0) <= now then
			is = nil -- the profession was unlearned; the thing is gone
		end
		if is ~= was then rec.cds[spell], changed = is, true end
	end
	return changed, again
end

-- It was made just now: it waits, and the ones that share its cooldown with it, if they do not wait longer already. The
-- next look at the game corrects it.
function S.startCooldown(spell)
	local t, rec = S.timed[spell], myRecord()
	if not (t and rec) then return false end
	rec.cds = type(rec.cds) == "table" and rec.cds or {}
	local now = C.serverTime()
	for other, o in pairs(S.timed) do
		if other == spell or t.shared and o.shared and o.line == t.line and canMake(other) then
			rec.cds[other] = other == spell and now + t.seconds or math.max(rec.cds[other] or 0, now + t.seconds)
			crafted[other] = now
		end
	end
	return true
end

-- The next moment one of this character's is over, or nil.
function S.nextReady()
	local rec, now, best = myRecord(), C.serverTime(), nil
	for spell, at in pairs(rec and rec.cds or {}) do
		if S.timed[spell] and at > now and (not best or at < best) then best = at end
	end
	return best
end

-- What waits together is one row: { spell = the best of them, spells = all of them, the best first, at = S.readyAt or
-- false, shared }. at = { [spell] = S.readyAt or false }; crafts[spell] = for how many the materials are there.
local function together(at, crafts)
	local order, out = {}, {}
	for spell in pairs(at) do order[#order + 1] = spell end
	table.sort(order, function(a, b)
		local ma, mb = (crafts[a] or 0) > 0, (crafts[b] or 0) > 0
		if ma ~= mb then return ma end
		if S.timed[a].seconds ~= S.timed[b].seconds then return S.timed[a].seconds > S.timed[b].seconds end
		return a < b
	end)
	for _, spell in ipairs(order) do
		local t, when, with = S.timed[spell], at[spell], nil
		for _, row in ipairs(t.shared and out or {}) do
			if row.shared == t.line and (row.at == when or row.at and when and math.abs(row.at - when) <= NEAR) then with = row end
		end
		if with then
			with.spells[#with.spells + 1] = spell
		else
			out[#out + 1] = { spell = spell, spells = { spell }, at = when, shared = t.shared and t.line }
		end
	end
	return out
end

-- This character's cooldowns, as the rows above with crafts and inBags (S.crafts) of the best one and more = how many of
-- the others you hold the materials for too: the ready ones first, with materials before without, then the next ones.
function S.cooldowns()
	local at, crafts, bags = {}, {}, {}
	for spell in pairs(S.timed) do
		if canMake(spell) then
			at[spell] = S.readyAt(spell) or false
			crafts[spell], bags[spell] = S.crafts(spell)
		end
	end
	local out = together(at, crafts)
	for _, row in ipairs(out) do
		row.crafts, row.inBags, row.more = crafts[row.spell], bags[row.spell], 0
		for i = 2, #row.spells do if crafts[row.spells[i]] > 0 then row.more = row.more + 1 end end
	end
	local function group(row) return row.at == 0 and (row.crafts > 0 and 1 or 2) or row.at and 4 or 3 end
	table.sort(out, function(a, b)
		if group(a) ~= group(b) then return group(a) < group(b) end
		if a.at ~= b.at then return (a.at or 0) < (b.at or 0) end
		return a.spell < b.spell
	end)
	return out
end

-- The ones that came to an end since the last look and whose materials you hold, as rows; each of them is given once.
function S.due()
	local rec, now, out, any = myRecord(), C.serverTime(), {}, false
	for spell, at in pairs(rec and rec.cds or {}) do any = any or S.timed[spell] and at > TOLD and at <= now end
	for _, row in ipairs(any and S.cooldowns() or {}) do
		local over = false
		for _, spell in ipairs(row.spells) do over = over or (rec.cds[spell] or 0) > TOLD end
		if row.at == 0 and row.crafts > 0 and over then
			for _, spell in ipairs(row.spells) do rec.cds[spell] = TOLD end
			out[#out + 1] = row
		end
	end
	return out
end

-- What to show on the screen, as rows: what came to an end after `since` (server time); when you just entered the game also
-- what is ready already, if you hold its materials or its end was not told yet, and what is ready of your other characters,
-- if they have made it before. Each once, until it has waited again.
local onScreen = {}
function S.forScreen(since, entered)
	local rec, now, out, any = myRecord(), C.serverTime(), {}, entered
	for spell, at in pairs(rec and rec.cds or {}) do
		if at > now then onScreen[spell] = nil elseif at > since and not onScreen[spell] then any = true end
	end
	for _, row in ipairs(any and S.cooldowns() or {}) do
		local show, seen = entered and row.crafts > 0, false
		for _, spell in ipairs(row.spells) do
			show = show or (rec.cds[spell] or 0) > (entered and TOLD or since)
			seen = seen or onScreen[spell]
		end
		if row.at == 0 and show and not seen then
			for _, spell in ipairs(row.spells) do onScreen[spell] = true end
			out[#out + 1] = row
		end
	end
	for _, row in ipairs(entered and S.altCooldowns() or {}) do
		local id = row.key .. " " .. row.spell
		if row.at == 0 and row.waited and not onScreen[id] then
			onScreen[id] = true
			out[#out + 1] = row
		end
	end
	return out
end

local function takes(spell, item)
	local re = S.reagents(spell)
	for i = 1, #re, 2 do if re[i] == item then return true end end
	return false
end

-- The spells of this character with a cooldown that take the item, the longest cooldown first.
function S.timedWith(item)
	local out = {}
	for spell in pairs(S.timed) do
		if takes(spell, item) and canMake(spell) then out[#out + 1] = spell end
	end
	table.sort(out, function(a, b)
		if S.timed[a].seconds ~= S.timed[b].seconds then return S.timed[a].seconds > S.timed[b].seconds end
		return a < b
	end)
	return out
end

-- Can the character of that record be sent something? On Retail the warband bank is one for both sides.
local function sameSide(rec)
	local me = myRecord() or {}
	return C.isRetail or not rec.faction or not me.faction or rec.faction == me.faction
end

local function shortName(key) return key:match("%-([^%-]+)$") or key end

-- The cooldowns of your other characters as they were seen last, as rows with name, class, key (in db.chars) and waited (one
-- of them has been seen to wait: that character makes it), the ready ones first. With an item only what takes it, and only of characters you can send it to.
function S.altCooldowns(item)
	local out, db = {}, ns.Core and ns.Core.db()
	for key, rec in pairs(db and db.chars or {}) do
		if key ~= S.me and type(rec) == "table" and type(rec.cds) == "table" and (not item or sameSide(rec)) then
			local at = {}
			for spell, v in pairs(rec.cds) do
				if S.timed[spell] and (not item or takes(spell, item)) then at[spell] = moment(v) end
			end
			for _, row in ipairs(together(at, {})) do
				row.name, row.class, row.key = shortName(key), rec.class, key
				for _, spell in ipairs(row.spells) do row.waited = row.waited or rec.cds[spell] > 0 end
				out[#out + 1] = row
			end
		end
	end
	table.sort(out, function(a, b)
		if a.at ~= b.at then return a.at < b.at end
		if a.name ~= b.name then return a.name < b.name end
		return a.spell < b.spell
	end)
	return out
end

-- The names of your characters that could have cooldowns and were not played since the addon looks for them.
function S.altsUnseen()
	local lines, out, db = {}, {}, ns.Core and ns.Core.db()
	for _, t in pairs(S.timed) do lines[t.line] = true end
	for key, rec in pairs(db and db.chars or {}) do
		if key ~= S.me and type(rec) == "table" and type(rec.profs) == "table" and rec.cds == nil then
			for line in pairs(rec.profs) do if lines[line] then out[#out + 1] = shortName(key) break end end
		end
	end
	table.sort(out)
	return out
end

-- ---------------------------------------------------------------------------------------------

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
	local state = V.recipeState(r, rank, known, S.caps[line], S.tops[line])
	local locked = not known and S.locked(spell) or nil
	local points = not locked and V.gives(r, rank, S.tops[line])
	local crafts, inBags = S.crafts(spell)
	return { spell = spell, line = line, known = known, state = state, points = points, learnAt = r[V.F.LEARN],
		color = V.color(r, rank), chance = points and V.chance(r, rank) or 0, crafts = crafts, inBags = inBags, locked = locked }
end

-- Retail: the names of your professions that use the item and whose skills are not known yet, or nil.
function S.untold(item)
	local names, seen = {}, {}
	for _, spell in ipairs(next(S.unread) and S.uses[S.lowest(item)] or {}) do
		local prof = ns.Branches[ns.Recipes[spell][V.F.SKILL]][1]
		if S.unread[prof] and not seen[prof] then seen[prof], names[#names + 1] = true, S.unread[prof] end
	end
	table.sort(names)
	return names[1] and names or nil
end

-- The verdict (Verdict.lua), or nil: no recipe uses the item, or S.untold.
function S.judge(item)
	if not S.ready() then return nil end
	item = S.lowest(item)
	if S.untold(item) then return nil end
	S.player.profs, S.player.caps, S.player.tops = S.ranks, S.caps, S.tops
	return V.judge(item, S.player, ns.Recipes, S.uses)
end

-- Your other characters of this faction (on Retail of both: the warband bank is one) whose professions use the item:
-- { { name, class, line, rank, useful }, ... },
-- the ones it is useful for first. Their recipes are not known here, so useful = some recipe is not grey for them yet,
-- from = the lowest skill such a recipe is learned at.
function S.altsFor(item)
	local out = {}
	local db = ns.Core and ns.Core.db()
	local list = S.uses and S.uses[S.lowest(item)]
	if not (db and list) then return out end
	for key, rec in pairs(db.chars) do
		if key ~= S.me and type(rec) == "table" and type(rec.profs) == "table" and sameSide(rec) then
			local best, from = {}, {} -- [skillLine] = one of its recipes can still bring points; the lowest skill one does
			for i = 1, #list do
				local r = ns.Recipes[list[i]]
				local rank = rec.profs[r[V.F.SKILL]]
				if rank and r[V.F.TRAINER] >= 0 then
					local line = r[V.F.SKILL]
					local gives = V.gives(r, rank, type(rec.tops) == "table" and rec.tops[line] or nil)
					best[line] = best[line] or gives
					if gives then from[line] = math.min(from[line] or r[V.F.LEARN], r[V.F.LEARN]) end
				end
			end
			for line, gives in pairs(best) do
				out[#out + 1] = { name = shortName(key), class = rec.class, line = line,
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

-- ---------------------------------------------------------------------------------------------
-- Prices, in copper. All of them are estimates, and nil means that nobody knows it, never that it is free.

local WORTH = 0.8        -- the auction house has to be this much cheaper than a vendor, who always has it
local AFTER_CUT = 0.95   -- what the auction house leaves of a sale
local HARD = 200000       -- and for getting to a vendor of ns.HARD_VENDORS
local RESALE = 0.7        -- what a route counts of your auction house's price for a material it makes: the cut, and not all of it sells
local EFFORT = 100       -- and for the work of one craft, so that it does not ask for fifty of them for a few points
local TRIP = 1           -- and for the way to a recipe that is still to be learned: times the square of the skill it asks
local HAND = 0.4         -- the part of its cost that counts for a material you hold already
local REUSED = 0.5       -- the part of its cost that counts for a recipe that makes a material of its own profession: it is not for nothing
local FIRST = 75         -- below this skill such a recipe goes first: stones, bolts and the like give most of the points there
local WISH = 0.95        -- a plan that has to drop is worth a word when those points cost less than this part with it
local PART = 3           -- and when it gives at least so many of the step's points
local MINE = 3           -- so many recipes of your own with their materials at hand are listed under the first step
local LEAST = 0.1        -- a craft counts for this much of its cost, however much its product sells for
local OTHER_COIN = 50000 -- what a route counts for a recipe whose price is not known, or not in money

local prices, costs, taught, raws = {}, {}, {}, {}
function S.forgetPrices()
	prices, costs, taught, raws = {}, {}, {}, {}
	S.forgetRoutes()
end

-- Are there any at all? On Retail only from an addon that knows the auction house.
function S.priced() return not C.isRetail or C.priceAddon() ~= nil end

-- On the auction house: your own, as an addon has scanned it ("auction"), else a middle one of WoW Forever ("estimate").
local function market(item)
	local best = C.marketPrice(item)
	for _, better in ipairs(ns.Qualities and ns.Qualities[item] or {}) do
		local price = C.marketPrice(better)
		if price and (not best or price < best) then best = price end
	end
	if best then return best, "auction" end
	best = ns.MarketPrices and ns.MarketPrices[item]
	return best, best and "estimate"
end

-- Recipes that are learned together with the profession (the trainer flag 2). Among them is each profession's first camp
-- item, whose colours all lie at one skill: no route counts on one that you do not have.
local STARTER = 2
local function campItem(r) return r[V.F.TRAINER] == STARTER and r[V.F.YELLOW] == r[V.F.GREY] end
local function starter(spell)
	local r = ns.Recipes[spell]
	return r[V.F.TRAINER] == STARTER and not campItem(r)
end

S.starts = starter

-- Who levels the profession `line` has learned this recipe by skill `at`: its trainers teach it.
local function willKnow(spell, line, at)
	local r = ns.Recipes[spell]
	if r[V.F.SKILL] ~= line or r[V.F.LEARN] > at then return false end
	if taught[spell] == nil then
		local db = ns.Core and ns.Core.db()
		taught[spell] = db ~= nil and db.trainer and S.learnable(spell) == "trainer" or not S.profs[line] and starter(spell)
	end
	return taught[spell]
end

local function sum(spell, line, at)
	local re, total, unknown = S.reagents(spell), 0, nil
	for i = 1, #re, 2 do
		local price = S.price(re[i], line, at)
		if price then total = total + price * re[i + 1] else unknown = unknown or re[i] end
	end
	return not unknown and total or nil, unknown
end

-- What one of the material costs you, and where it is had for that: "vendor", "auction", "estimate", or "craft": you make
-- it yourself with the third value, a recipe you know. On the way through a profession (`line`) also one that you will know
-- by skill `at`.
local busy = {}
function S.price(item, line, at)
	item = S.lowest(item)
	if line and makers[item] and not busy[item] then
		local best, how, spell = S.price(item)
		busy[item] = true -- for what is made of something that is made of it
		for _, maker in ipairs(makers[item]) do
			if not S.timed[maker] and (C.recipeKnown(maker) or willKnow(maker, line, at)) then
				local cost = sum(maker, line, at)
				cost = cost and cost / C.yield(maker)
				if cost and (not best or cost < best) then best, how, spell = cost, "craft", maker end
			end
		end
		busy[item] = nil
		return best, how, spell
	end
	local p = prices[item]
	if p == nil then
		local best, how, spell = ns.VendorPrices and ns.VendorPrices[item], "vendor", nil
		local sold, where = market(item)
		if sold and (not best or sold < best * WORTH) then best, how = sold, where end
		prices[item] = best and { best, how } or false -- for a recipe that takes, on some way, what it makes
		for _, maker in ipairs(makers[item] or {}) do
			if not S.timed[maker] and C.recipeKnown(maker) then
				local cost = sum(maker)
				cost = cost and cost / C.yield(maker)
				if cost and (not best or cost < best) then best, how, spell = cost, "craft", maker end
			end
		end
		p = best and { best, how, spell } or false
		prices[item] = p
	end
	if p then return p[1], p[2], p[3] end
end

-- The recipe to make the material with: when that is the cheapest way, or the only one that is known. `line` and `at` as
-- S.price has them.
function S.maker(item, line, at)
	if S.byUnits() then return select(2, S.raw(item, line, at)) end
	local price, _, spell = S.price(item, line, at)
	if price or spell then return spell end
	for _, maker in ipairs(makers[S.lowest(item)] or {}) do
		if not S.timed[maker] and (C.recipeKnown(maker) or line and willKnow(maker, line, at)) then return maker end
	end
end

-- "Fewest materials": how many one craft uses up, whatever they cost. What you make yourself counts as what it is made of
-- (a bolt of linen as two pieces of cloth), what vendors always have as next to nothing.
local AT_VENDOR = 0.1
local CHANGE = 0.25 -- the least a route can take is not more than some 4% below what this gives, without tiny steps
function S.byUnits()
	local db = ns.Core and ns.Core.db()
	return db ~= nil and db.routeBy == "units"
end
-- For one of the material; and the recipe to make it with, nil: it is got as it is.
function S.raw(item, line, at)
	if ns.VendorPrices and ns.VendorPrices[item] then return AT_VENDOR end
	local best, spell
	for _, maker in ipairs(not (busy[item] or ns.FOUND[item]) and makers[item] or {}) do
		if not S.timed[maker] and (C.recipeKnown(maker) or line and willKnow(maker, line, at)) then
			busy[item] = true
			local n = S.units(maker, line, at) / C.yield(maker)
			busy[item] = nil
			if not best or n < best then best, spell = n, maker end
		end
	end
	return best or 1, spell
end
function S.units(spell, line, at)
	local re, total = S.reagents(spell), 0
	for i = 1, #re, 2 do total = total + S.raw(re[i], line, at) * re[i + 1] end
	return total
end

-- What the materials of one craft cost; nil and the first material whose price is not known. With `line` to someone who
-- levels that profession: what its trainers teach by then is made, not bought.
function S.cost(spell, line)
	local by = costs[line or 0]
	if not by then by = {}; costs[line or 0] = by end
	local c = by[spell]
	if not c then
		c = { sum(spell, line, ns.Recipes[spell][V.F.LEARN]) }
		by[spell] = c
	end
	return c[1], c[2]
end

-- What a vendor gives for what one craft makes, or nil.
function S.vendorGives(spell)
	local made = ns.Recipes[spell][V.F.MADE]
	local price = made > 0 and (ns.SellPrices and ns.SellPrices[made] or C.sellPrice(made)) or nil
	return price and price * C.yield(spell)
end

-- What one craft brings at most, and where: "vendor", "auction" or "estimate" as above, there after the house's cut.
function S.sale(spell)
	local made = ns.Recipes[spell][V.F.MADE]
	if made == 0 then return nil end
	local best, how = S.vendorGives(spell), "vendor"
	local sold, where = market(S.lowest(made))
	sold = sold and sold * C.yield(spell) * AFTER_CUT
	if sold and (not best or sold > best) then best, how = sold, where end
	return best, best and how
end

-- What its vendor asks for the recipe; nil: none sells it, or not for money, or it is not known.
function S.recipePrice(spell)
	local best
	for _, item in ipairs(ns.Recipes[spell][V.F.ITEMS]) do
		local price = ns.RecipePrices and ns.RecipePrices[item] or 0
		if price > 0 and (not best or price < best) then best = price end
	end
	return best
end

-- ---------------------------------------------------------------------------------------------

-- The way to 300, and the route: its first stretch, to the next skill cap. Both are kept until S.forgetRoutes(): a skill
-- point, a new recipe, other prices, a setting. There are none on Retail.
local routes, guides = {}, {}
local keeps = {} -- [skillLine] = S.keep(line)
function S.forgetRoutes() routes, guides, shops, keeps = {}, {}, {}, {} end
function S.hasRoute(line)
	return not C.isRetail and ns.Recipes ~= nil and not ns.GATHERING[line] and not ns.NO_ROUTE[line] and Planner.recipesOf(ns.Recipes, line)[1] ~= nil
end

-- What a route counts on for what one craft makes: a vendor's price, or for a material that other recipes take, such as
-- grinding stones, part of what your own auction house asks for it. And whether it is that.
function S.brings(spell)
	local best, made = S.vendorGives(spell), S.lowest(ns.Recipes[spell][V.F.MADE])
	local sold = made and S.wanted[made] and C.marketPrice(made)
	sold = sold and sold * C.yield(spell) * RESALE
	if sold and sold > (best or 0) then return sold, true end
	return best, false
end
local function reused(spell) -- a grinding stone, a bolt of cloth: other recipes of the profession take it
	local r = ns.Recipes[spell]
	for _, rod in ipairs(ns.RODS) do if rod == spell then return false end end
	for _, use in ipairs(r[V.F.MADE] > 0 and S.uses[S.lowest(r[V.F.MADE])] or {}) do
		if use ~= spell and ns.Recipes[use][V.F.SKILL] == r[V.F.SKILL] and ns.Recipes[use][V.F.GREY] > r[V.F.YELLOW] then return true end
	end
	return false
end
-- function(n): the part of a recipe's cost that counts for craft n + 1, when what you hold goes into the first ones; nil:
-- all of it for every craft.
local function shareLeft(spell)
	local re, all, own = S.reagents(spell), 0, nil
	for i = 1, #re, 2 do
		local cost = re[i + 1] * (S.price(re[i]) or 1)
		local crafts = math.floor((S.held(re[i])) / re[i + 1])
		all = all + cost
		if crafts > 0 and cost > 0 then
			own = own or {}
			own[#own + 1] = { crafts, cost }
		end
	end
	return own and function(n)
		local saved = 0
		for i = 1, #own do if n < own[i][1] then saved = saved + own[i][2] end end
		return 1 - (1 - HAND) * saved / all
	end
end
local function routeCost(spell, line) -- what is not bought back
	local cost = S.cost(spell, line)
	if not cost then return nil end
	local again = reused(spell)
	if again and ns.Recipes[spell][V.F.LEARN] < FIRST then return cost * LEAST + EFFORT / 2 end
	return math.max(math.min(cost - (S.brings(spell) or 0), again and cost * REUSED or cost), cost * LEAST) + EFFORT
end
-- What one point costs with a recipe that has this chance, less what its product brings, as a route counts it.
function S.pointCost(spell, chance, line)
	local cost = chance > 0 and S.cost(spell, line)
	return cost and math.max(cost - (S.brings(spell) or 0), cost * LEAST) / chance or nil
end
-- Is that side ("A", "H", "AH", "" = not known) any good to this character?
local function open(side)
	local mine = C.side()
	return side == "" or mine == nil or side:find(mine, 1, true) ~= nil
end

-- When every vendor of the recipe is hard to get to: why (ns.HARD_VENDORS), else nil.
function S.hardToGet(spell)
	local why
	for _, item in ipairs(ns.Recipes[spell][V.F.ITEMS]) do
		local rows = ns.RecipeVendors and ns.RecipeVendors[item] or {}
		for i = 1, #rows, 2 do
			if open(ns.Npcs[rows[i]][2]) then
				local hard = ns.HARD_VENDORS[rows[i]]
				if not hard then return nil end
				why = why or hard
			end
		end
	end
	return why and ns.T(ns.L(why[1], why[2]))
end

-- A recipe that drops is no use for a route, unless your own auction house has it: its price there and its item.
function S.recipeAtAuction(spell)
	if S.locked(spell) then return nil end
	local best, which
	for _, item in ipairs(ns.Recipes[spell][V.F.ITEMS]) do
		local price = C.marketPrice(item)
		if price and (not best or price < best) then best, which = price, item end
	end
	return best, which
end
-- The plan or recipe is in your bags or bank, only not learned yet.
local function planHeld(spell)
	for _, item in ipairs(ns.Recipes[spell][V.F.ITEMS]) do if S.held(item) > 0 then return true end end
	return false
end
local function routeLearnable(spell)
	if not S.locked(spell) and planHeld(spell) then return "held" end
	return S.learnable(spell) or S.recipeAtAuction(spell) and "auction" or nil
end
local plans -- the plans held when the bags were last looked at
function S.lookAtPlans() -- a route is worked out again when one came or went
	if C.isRetail or not ns.Recipes then return end
	local now = {}
	for line in pairs(S.profs) do
		for _, spell in ipairs(S.hasRoute(line) and Planner.recipesOf(ns.Recipes, line) or {}) do
			if ns.Recipes[spell][V.F.ITEMS][1] and not C.recipeKnown(spell) and planHeld(spell) then now[#now + 1] = spell end
		end
	end
	table.sort(now)
	now = table.concat(now, " ")
	if now ~= plans then
		plans = now
		S.forgetRoutes()
	end
end
-- What learning the recipe costs that way; nil: not known.
local function learnPrice(spell, how)
	if how == "vendor" then return S.recipePrice(spell) end
	if how == "auction" then return (S.recipeAtAuction(spell)) end
	if how == "held" then return 0 end
	return ns.TrainerFees and ns.TrainerFees[spell]
end
S.learnPrice = learnPrice
local function routePrice(spell, how)
	if how == "held" then return 0 end
	return (learnPrice(spell, how) or how == "vendor" and OTHER_COIN or 0) + (how == "vendor" and S.hardToGet(spell) and HARD or 0)
		+ ns.Recipes[spell][V.F.LEARN] ^ 2 * TRIP
end
-- The recipes the player chose for a route: [skill] = spell, for each character and profession.
local function picksOf(line)
	local db = ns.Core and ns.Core.db()
	local rec = db and S.me and db.chars[S.me]
	return rec and rec.picks and rec.picks[line], rec
end
-- How many points of the way still ahead the player chose the recipe for; `clear`: none any more.
function S.picked(line, clear)
	local picks, rec = picksOf(line)
	if not picks then return 0 end
	if clear then
		rec.picks[line] = nil
		S.forgetRoutes()
		return 0
	end
	local n, rank = 0, S.profs[line] and S.profs[line].rank or 1
	for skill in pairs(picks) do if skill >= rank then n = n + 1 end end
	return n
end
-- What a stretch of points costs with a recipe, as the route counts it; nil: a price is not known.
local function worthOf(line, spell, how, from, to)
	local byUnits, rank = S.byUnits(), S.profs[line] and S.profs[line].rank or 1
	local each = byUnits and S.units(spell, line, ns.Recipes[spell][V.F.LEARN]) * (reused(spell) and REUSED or 1) or routeCost(spell, line)
	if not each then return nil end
	local sum, left = 0, shareLeft(spell)
	for at = from, to - 1 do sum = sum + each * (left and left(at - rank) or 1) / V.chance(ns.Recipes[spell], at) end
	return sum + (how and not byUnits and routePrice(spell, how) or 0)
end
local function otherSide(spell) -- it is known where it is from, and none of that is for this character
	local _, best = S.sourceText(spell)
	return best and not best.ok and best.kind ~= "other"
end
-- Every recipe that gives points in a step before it turns green, whether you know it, hold its materials or have yet to
-- find it: { { spell, from, to, crafts, cost = nil: a price is not known, how, plan = it only drops or comes from a quest,
-- hand = for how many you hold the materials, each = what one point costs: materials less what the product brings, and the
-- recipe itself; nil: not known }, ... }, the cheapest point first, not known last. The step's own recipe is not among
-- them, nor what only the other side can learn.
function S.every(line, step)
	if step.every and step.seen == looks then return step.every end
	local out = {}
	step.every, step.seen = out, looks
	for _, spell in ipairs(Planner.recipesOf(ns.Recipes, line)) do
		local r = ns.Recipes[spell]
		local from, to = math.max(step.from, r[V.F.LEARN]), math.min(step.to, r[V.F.GREEN])
		if spell ~= step.spell and to > from and not S.timed[spell] then
			local known = C.recipeKnown(spell) or not S.profs[line] and starter(spell)
			local how = not known and routeLearnable(spell) or nil
			if known or how or not S.locked(spell) and not campItem(r) and not otherSide(spell) then
				local crafts = 0
				for at = from, to - 1 do crafts = crafts + 1 / V.chance(r, at) end
				crafts = math.ceil(crafts - 1e-9)
				local cost, learn = S.cost(spell, line), how and S.learnPrice(spell, how) or 0
				local sum = cost and (how ~= "vendor" or S.learnPrice(spell, how)) and learn or nil
				for at = from, sum and to - 1 or 0 do sum = sum + S.pointCost(spell, V.chance(r, at), line) end
				out[#out + 1] = { spell = spell, from = from, to = to, crafts = crafts, cost = cost and cost * crafts, how = how, plan = not known and not how,
					hand = S.profs[line] and S.crafts(spell) or 0, each = sum and sum / (to - from) }
			end
		end
	end
	table.sort(out, function(a, b)
		local x, y = a.each or math.huge, b.each or math.huge
		if x ~= y then return x < y end
		return a.spell < b.spell
	end)
	return out
end
-- What else could be made all through a step: { { spell, crafts, cost, how }, ... }, at most two, the best for the route first.
-- And step.wish = { spell, crafts, cost, saves }: one that only drops or comes from a quest, when it would be cheaper still;
-- step.ready: such a one that you hold materials for right now ({ hand = for how many }).
-- step.mine: under the first step, what you know or hold the plan of and have the materials for, though it does not last to
-- the end of the step or is not among the best two: { from, to = the points those materials give, hand, ... }, at most MINE.
function S.others(line, step)
	if step.others and step.looks == looks then return step.others end
	step.looks = looks
	local out, db = {}, ns.Core and ns.Core.db()
	local byUnits = S.byUnits()
	local rank = S.profs[line] and S.profs[line].rank or 1
	local function worth(spell, how, from, to)
		return worthOf(line, spell, how, from, to)
	end
	local now, wish, ready = worth(step.spell, step.learn and step.how, step.from, step.to), nil, nil
	local current = S.profs[line] and step.from == rank
	local mine = {}
	local function atHand(spell, r, known)
		local how = not known and not S.locked(spell) and planHeld(spell) and "held" or nil
		local hand = (known or how) and V.chance(r, rank) > 0 and S.crafts(spell) or 0
		if hand == 0 then return end
		local crafts, to = 0, rank
		while to < step.to and V.chance(r, to) > 0 and crafts + 1 / V.chance(r, to) <= hand + 1e-9 do
			crafts, to = crafts + 1 / V.chance(r, to), to + 1
		end
		if to == rank then return end
		crafts = math.ceil(crafts - 1e-9)
		local cost, sum = S.cost(spell, line), worth(spell, how, rank, to)
		mine[#mine + 1] = { spell = spell, crafts = crafts, how = how, cost = cost and cost * crafts, hand = hand, from = rank, to = to,
			green = rank >= r[V.F.GREEN], worth = sum and sum / (to - rank) or math.huge }
	end
	for _, spell in ipairs(Planner.recipesOf(ns.Recipes, line)) do
		local r = ns.Recipes[spell]
		local past = step.to > r[V.F.GREEN] and step.to <= ns.Recipes[step.spell][V.F.GREEN] -- green before the step ends
		local all = not past and V.chance(r, step.from) > 0 and V.chance(r, step.to - 1) > 0
		local from, to = step.from, step.to -- a plan that drops may be good for a part of it only
		if not all then from, to = math.max(from, r[V.F.LEARN]), math.min(to, r[V.F.GREEN]) end
		if spell ~= step.spell and to - from >= math.min(PART, step.to - step.from) and not S.timed[spell] then
			local known = C.recipeKnown(spell) or not S.profs[line] and starter(spell)
			local how = not known and db and db.trainer and routeLearnable(spell) or nil
			if current then atHand(spell, r, known) end
			local plan = false
			if not known and not how and not S.locked(spell) and not campItem(r) and not routeLearnable(spell) then
				local kinds = S.sourceKinds(spell)
				plan = kinds.drop or kinds.quest
			end
			local cost = (all and (known or how) or plan) and S.cost(spell, line)
			if cost then
				local crafts = 0
				for at = from, to - 1 do crafts = crafts + 1 / V.chance(r, at) end
				local o = { spell = spell, crafts = math.ceil(crafts - 1e-9), how = how, cost = cost * math.ceil(crafts - 1e-9), worth = worth(spell, how, from, to), from = from, to = to }
				if not plan then
					out[#out + 1] = o
				else
					local instead = all and now or worth(step.spell, nil, from, to)
					o.less = instead and instead - o.worth or 0
					if instead and o.worth < instead * WISH and (not wish or o.less > wish.less) then
						wish, o.saves = o, not byUnits and math.floor(o.less) or nil
					end
				end
				if plan and current then
					o.hand = math.min((S.crafts(spell)), o.crafts)
					if o.hand > 0 and (not ready or o.hand > ready.hand or o.hand == ready.hand and o.worth < ready.worth) then ready = o end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.worth ~= b.worth then return a.worth < b.worth end
		return a.spell < b.spell
	end)
	table.sort(mine, function(a, b)
		if a.green ~= b.green then return b.green end
		if a.worth ~= b.worth then return a.worth < b.worth end
		return a.spell < b.spell
	end)
	step.others, step.wish, step.ready, step.mine = { out[1], out[2] }, wish, ready ~= wish and ready or nil, {}
	for _, o in ipairs(mine) do
		local listed = false
		for _, other in ipairs(step.others) do
			if other.spell == o.spell then other.hand, listed = o.hand, true end
		end
		if not listed and #step.mine < MINE then step.mine[#step.mine + 1] = o end
	end
	return step.others
end
-- Takes one of them for the points of that step, or for those from `from` up to `to`; the rest of the route is worked out
-- around it.
function S.choose(line, step, spell, from, to)
	local picks, rec = picksOf(line)
	if not rec then return end
	if not picks then
		rec.picks = rec.picks or {}
		picks = {}
		rec.picks[line] = picks
	end
	for skill = from or step.from, (to or step.to) - 1 do picks[skill] = spell end
	S.forgetRoutes()
end

local function planFor(line, from, to, cheapest) -- `cheapest`: whatever the route is set to
	local db = ns.Core and ns.Core.db()
	local cheap = cheapest or not db or db.routeBy ~= "units"
	local mine, picks = S.profs[line] ~= nil, (picksOf(line))
	return Planner.plan(line, from, to, ns.Recipes, {
		known = function(spell) return C.recipeKnown(spell) or not mine and starter(spell) end,
		learnable = db and db.trainer and routeLearnable or nil,
		noGreen = true, left = shareLeft, skip = function(spell) return S.timed[spell] ~= nil end, -- nobody skills up on one Mooncloth every four days
		picked = picks and function(skill) return picks[skill] end or nil,
		cost = function(spell)
			if cheap then
				return routeCost(spell, line)
			end
			raws[line] = raws[line] or {}
			raws[line][spell] = raws[line][spell] or S.units(spell, line, ns.Recipes[spell][V.F.LEARN]) * (reused(spell) and REUSED or 1)
			return raws[line][spell]
		end, change = not cheap and CHANGE or nil, price = cheap and routePrice or nil,
	})
end

-- step.save = { item, count, from, spell }: how many of what a step makes the later ones take, the first of them and its skill.
local function saveFor(steps, line)
	local state, from = {}, {} -- from[item] = the steps that made it, each with what is left of that
	local opts = { state = state, yield = C.yield, have = function() return 0 end,
		make = function(item, spell) return S.maker(item, line, ns.Recipes[spell][V.F.LEARN]) end }
	for _, step in ipairs(steps) do
		step.save = nil
		local before, product = {}, ns.Recipes[step.spell][V.F.MADE]
		for item, n in pairs(state.made or {}) do before[item] = n end
		Planner.shopping({ step }, ns.Recipes, opts)
		for item, n in pairs(before) do
			local used = n - (state.made[item] or 0)
			for _, m in ipairs(item ~= product and from[item] or {}) do
				local part = math.min(used, m.left)
				if part > 0 then
					used, m.left = used - part, m.left - part
					local save = m.step.save or { item = item, count = 0, from = step.from, spell = step.spell }
					m.step.save, save.count = save, save.count + part
				end
			end
		end
		if product > 0 then
			from[product] = from[product] or {}
			table.insert(from[product], { step = step, left = step.crafts * C.yield(step.spell) })
		end
	end
	for _, step in ipairs(steps) do if step.save then step.save.count = math.ceil(step.save.count - 1e-9) end end
end

-- Adds to a stretch what it comes to: cost = of its materials, learning = of the recipes to learn for it, back = what
-- vendors give for what it makes, sold = your auction house for materials it makes, unknown = how many steps have a material without a price. A step gets cost, and price =
-- of its recipe.
local function addUp(part, line)
	part.cost, part.learning, part.back, part.sold, part.unknown = 0, 0, 0, 0, 0
	for _, step in ipairs(part.steps) do
		local cost = S.cost(step.spell, line)
		step.cost = cost and cost * step.crafts
		step.price = step.how and learnPrice(step.spell, step.how) or nil
		part.cost, part.unknown = part.cost + (step.cost or 0), part.unknown + (cost and 0 or 1)
		part.learning = part.learning + (step.price or 0)
		local brings, sold = S.brings(step.spell)
		brings = (brings or 0) * step.crafts
		if sold then part.sold = part.sold + brings else part.back = part.back + brings end
	end
	return part
end

-- From your skill in the profession to 300, or from 1 when you do not have it: { prof = nil then, from, target, reached,
-- done = nothing left, steps, stages = { { from, to, reached, train = the next rank is needed first, steps }, ... }, one for
-- each rank }; it and each stage with the sums of addUp(). `ready`: only when it is made already.
function S.guide(line, ready)
	if guides[line] or ready then return guides[line] end
	if not S.hasRoute(line) then return nil end
	local p = S.profs[line]
	local rank, max = p and p.rank or 1, p and p.max or 75
	local guide = { prof = p, from = rank, target = V.CAP, reached = rank, done = rank >= V.CAP or nil, steps = {}, stages = {} }
	if not guide.done then
		local plan = planFor(line, rank, V.CAP)
		local ends, at = {}, rank >= max and max + 75 or max
		repeat
			ends[#ends + 1] = math.min(at, V.CAP)
			at = at + 75
		until ends[#ends] == V.CAP
		guide.reached = plan.reached
		for i, steps in ipairs(Planner.split(plan.steps, ns.Recipes, ends)) do
			local from = ends[i - 1] or rank
			guide.stages[i] = addUp({ from = from, to = ends[i], reached = math.min(math.max(plan.reached, from), ends[i]),
				train = i > 1 or rank >= max, steps = steps }, line)
			for _, step in ipairs(steps) do guide.steps[#guide.steps + 1] = step end
		end
	end
	guides[line] = addUp(guide, line)
	saveFor(guide.steps, line)
	return guide
end

-- The route of one of your professions, to its next skill cap: { prof, from, target, reached, train, done, steps } and the
-- sums of addUp(): the first stage of the guide.
function S.route(line)
	local p = S.profs[line]
	if not p or not ns.Recipes or C.isRetail then return nil end
	local route = routes[line]
	if route then return route end
	if p.rank >= V.CAP then
		route = { prof = p, from = p.rank, target = V.CAP, reached = p.rank, done = true, steps = {} }
	elseif not S.hasRoute(line) then
		local train = p.rank >= p.max
		local target = train and math.min(V.CAP, p.max + 75) or p.max
		local plan = planFor(line, p.rank, target)
		route = addUp({ prof = p, from = p.rank, target = target, reached = plan.reached, train = train, steps = plan.steps }, line)
	else
		local stage = S.guide(line).stages[1]
		route = { prof = p, target = stage.to }
		for k, v in pairs(stage) do route[k] = v end
	end
	routes[line] = route
	return route
end

-- How much more a route or guide of the fewest materials costs than the cheapest one for the same points: materials and
-- recipes, before anything is sold. nil: next to nothing, not that kind of route, or a price that only it lacks.
local MORE, LITTLE_MORE = 1.1, 1000
function S.dearer(line, guide)
	if not S.byUnits() or #guide.steps == 0 then return nil end
	if guide.dearer == nil then
		local plan = planFor(line, guide.from, guide.target, true)
		local steps, ends = plan.steps, {} -- cut at the ranks as the guide is, so that it is the sum that page would show
		for i, stage in ipairs(guide.stages or {}) do ends[i] = stage.to end
		if #ends > 1 then
			steps = {}
			for _, part in ipairs(Planner.split(plan.steps, ns.Recipes, ends)) do
				for _, step in ipairs(part) do steps[#steps + 1] = step end
			end
		end
		local best = addUp({ steps = steps }, line)
		local mine, least = guide.cost + guide.learning, best.cost + best.learning
		guide.dearer = plan.reached == guide.reached and best.unknown <= guide.unknown and mine >= least * MORE and mine - least >= LITTLE_MORE and mine - least or false
	end
	return guide.dearer or nil
end

-- What to get, with what you hold taken off: Planner.shopping() for the route; with `to` for the guide's stage that ends
-- there, after what the ones before it use up; "all": for the whole guide. A row to buy also has price = of one, how =
-- where (S.price), cost; cost = of all of them, unknown = how many have no price. The dearest first.
local function shopFor(line, steps, state)
	local shop = Planner.shopping(steps, ns.Recipes, { state = state, yield = C.yield, have = function(item) return (S.held(item)) end,
		make = function(item, spell) return S.maker(item, line, ns.Recipes[spell][V.F.LEARN]) end })
	shop.cost, shop.unknown = 0, 0
	for _, row in ipairs(shop.buy) do
		row.price, row.how = S.price(row.item)
		row.cost = row.price and row.price * row.count
		shop.cost, shop.unknown = shop.cost + (row.cost or 0), shop.unknown + (row.price and 0 or 1)
	end
	table.sort(shop.buy, function(a, b)
		if a.cost ~= b.cost then return (a.cost or math.huge) > (b.cost or math.huge) end
		return a.item < b.item
	end)
	return shop
end
function S.shopping(line, to)
	local route = not to and S.route(line)
	local guide = to and S.guide(line)
	if not (route or guide) or (route or guide).done then return nil end
	local kept = shops[line]
	if not kept then kept = {}; shops[line] = kept end
	local key = to or "route"
	if not kept[key] then
		if route then
			kept.route = shopFor(line, route.steps)
		elseif to == "all" then
			kept.all = shopFor(line, guide.steps)
		else
			local state = {}
			for _, stage in ipairs(guide.stages) do kept[stage.to] = shopFor(line, stage.steps, state) end
		end
	end
	return kept[key]
end

-- The steps a list of S.shopping is for.
function S.stepsTo(line, to)
	if not to then return S.route(line).steps end
	for _, stage in ipairs(S.guide(line).stages) do if stage.to == to then return stage.steps end end
	return S.guide(line).steps
end

-- What to keep for later ranks of a profession: { [item] = { item, need = how many the steps after the current rank take, from =
-- the skill of the first of them, made = the route makes it before } }, without what vendors always have. `ready`: only when
-- it is counted already.
function S.keep(line, ready)
	local kept = keeps[line]
	if kept or ready then return kept end
	kept = {}
	keeps[line] = kept
	local guide = S.hasRoute(line) and S.guide(line)
	if not guide or guide.done then return kept end
	local ends, state, made = guide.stages[1].to, {}, {}
	local function own(item) -- something the profession itself makes: also counted for the rank the player is in
		for _, spell in ipairs(makers[item] or {}) do if ns.Recipes[spell][V.F.SKILL] == line then return true end end
	end
	local opts = { state = state, yield = C.yield, have = function() return 0 end,
		make = function(item, spell) return S.maker(item, line, ns.Recipes[spell][V.F.LEARN]) end }
	local function later(item, n, step, before, near)
		if ns.VendorPrices[item] then return end
		local row = kept[item]
		if not row then
			row = { item = item, need = 0, from = step.from, made = before, near = near }
			kept[item] = row
		end
		row.need = row.need + n
	end
	for _, step in ipairs(guide.steps) do
		local before = {}
		for item, n in pairs(state.made or {}) do before[item] = n end
		local shop = Planner.shopping({ step }, ns.Recipes, opts)
		local near = step.from < ends
		for item, n in pairs(shop.needs) do if not near or own(item) then later(item, n, step, nil, near) end end
		do
			for _, row in ipairs(step.reagents) do -- what an earlier step has made
				local n = math.min(before[row.item] or 0, row.need)
				if n > 0 and made[row.item] then later(row.item, math.ceil(n), step, true, near) end
			end
		end
		made[ns.Recipes[step.spell][V.F.MADE]] = true
	end
	return kept
end
-- Of what you hold, or make on the way: { { item, need, from, made, have = what is left of it after the current rank }, ... }.
function S.toKeep(line)
	local out, route = {}, S.route(line)
	local now = route and not route.done and S.shopping(line).needs or {}
	local making = {}
	for _, step in ipairs(route and route.steps or {}) do making[ns.Recipes[step.spell][V.F.MADE]] = true end
	for item, row in pairs(S.keep(line)) do
		local have = math.max(0, S.held(item) - (row.near and 0 or now[item] or 0))
		if have > 0 or row.made and making[item] then
			out[#out + 1] = { item = item, need = row.need, from = row.from, made = row.made, have = have }
		end
	end
	table.sort(out, function(a, b)
		if a.from ~= b.from then return a.from < b.from end
		return a.item < b.item
	end)
	return out
end
-- The same for one item, for all your professions: { { line, need, from }, ... }. `ready`: only what is
-- counted already.
function S.keepFor(item, ready)
	local out, counted = {}, ready or false
	for line in pairs(S.profs) do
		local kept = S.keep(line, true)
		if not kept and not counted then kept, counted = S.keep(line), true end -- one for each look, so nothing stutters
		local row = kept and kept[S.lowest(item)]
		if row then out[#out + 1] = { line = line, need = row.need, from = row.from } end
	end
	table.sort(out, function(a, b) return a.from < b.from end)
	return out
end

-- What the routes of your professions take of the item: { { line, target, need }, ... }.
function S.routeNeeds(item)
	local out = {}
	for line in pairs(S.profs) do
		local route = not ns.GATHERING[line] and not ns.NO_ROUTE[line] and S.route(line)
		local need = route and not route.done and S.shopping(line).needs[item]
		if need then out[#out + 1] = { line = line, target = route.target, need = need } end
	end
	table.sort(out, function(a, b) return a.line < b.line end)
	return out
end

-- The profession whose materials stay on the screen (Tracker.lua), one for each character.
function S.track(line)
	local db = ns.Core and ns.Core.db()
	local rec = db and S.me and db.chars[S.me]
	if rec then rec.track = line or nil end
end
function S.tracked()
	local db = ns.Core and ns.Core.db()
	local rec = db and S.me and db.chars[S.me]
	return rec and rec.track or nil
end

-- What is on the screen of its route: { line, from, to, train = the next rank is needed first, step = what to craft now, rows = { { item, have, need, vendor },
-- ... }, missing = how many of them are }: what is missing first, and of that what vendors do not sell. What you make
-- yourself on the way stands there as what it is made of. nil: nothing is tracked, or there is nothing left to do.
function S.tracking()
	local line = S.tracked()
	local route = line and S.route(line)
	if not route or route.done then return nil end
	local shop = S.shopping(line)
	local made, out = {}, { line = line, from = route.from, to = route.target, train = route.train, step = route.steps[1], rows = {}, missing = 0 }
	for _, m in ipairs(shop.make) do made[m.item] = true end
	for item, need in pairs(shop.needs) do
		if not made[item] then
			local have = S.held(item)
			out.rows[#out.rows + 1] = { item = item, have = have, need = need, vendor = ns.VendorPrices[item] ~= nil }
			if have < need then out.missing = out.missing + 1 end
		end
	end
	table.sort(out.rows, function(a, b)
		local x, y = a.have >= a.need, b.have >= b.need
		if x ~= y then return y end
		if a.vendor ~= b.vendor then return b.vendor end
		return a.item < b.item
	end)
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

-- The made item's picture, as the profession window shows it; the spell's for an enchant; a thing's own.
function S.recipeIcon(spell)
	if S.timed[spell] and S.timed[spell].item then return C.itemIcon(S.timed[spell].item) end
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

-- Retail: the game says it. The numbers it gives the kinds of sources (BATTLE_PET_SOURCE_n); the others count as "other",
-- and so does a recipe it says nothing of.
local KIND_OF = { "drop", "quest", "vendor", "trainer" }
local function toldKind(spell, number)
	if number and number > 0 then return KIND_OF[number] or "other" end
	return ns.Recipes[spell][V.F.TRAINER] > 0 and "trainer" or "other"
end
local function told(spell)
	local number, said = C.recipeSource(spell)
	local kind, lines = toldKind(spell, number), {}
	for line in (said or ""):gsub("|n", "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gmatch("[^\n]+") do
		line = line:match("^%s*(.-)%s*$")
		if line ~= "" then lines[#lines + 1] = line end
	end
	if not lines[1] then
		lines[1] = ns.T(ns.Recipes[spell][V.F.TRAINER] < 0 and ns.L("Artık oyunda öğrenilemiyor", "No longer learned in the game")
			or kind == "trainer" and ns.L("Meslek eğitmenleri öğretir", "Taught by profession trainers")
			or ns.L("Kaynağı bilinmiyor", "Source not known"))
	end
	local details = {}
	for i = 2, #lines do details[i - 1] = { lines[i] } end
	return { { kind = kind, text = table.concat(lines, ", "), title = lines[1], ok = true, details = details, at = 0 } }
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

-- The quests that teach a recipe itself, and whether it comes with the profession for your side: each side has its own
-- camp item in Tailoring, and the quests of the new island are for both.
local function taughtBy(spell)
	local quests, mine, theirs = ns.SpellQuests and ns.SpellQuests[spell] or {}, false, {}
	for _, q in ipairs(quests) do
		local side = ns.Quests[q][2]
		if side ~= "" then
			if open(side) then mine = true else theirs[#theirs + 1] = q end
		end
	end
	local starts = ns.Recipes[spell][V.F.TRAINER] == STARTER
	if starts and not mine and theirs[1] then return theirs, false end
	return quests, starts
end

-- { [kind] = true, ... }: how this character can learn the recipe; with a zone (as C.zone() names it) only what is known
-- to be there. Drops include chests and containers; other = no source is known, or only the other side has it. On Retail
-- no zone is known, and other is also everything else the game names: achievements, events, discoveries.
function S.sourceKinds(spell, zone)
	if C.isRetail then return zone and {} or { [toldKind(spell, (C.recipeSource(spell)))] = true } end
	local r, kinds = ns.Recipes[spell], {}
	local few = ns.RecipeTrainers and ns.RecipeTrainers[spell]
	local quests, starts = taughtBy(spell)
	if r[V.F.TRAINER] == STARTER then
		kinds.trainer = starts and not zone or nil
	elseif r[V.F.TRAINER] > 0 and (few and anyOpen(few, 1, ns.Npcs, zone) or not few and not zone) then
		kinds.trainer = true
	end
	if anyOpen(quests, 1, ns.Quests, zone) then kinds.quest = true end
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

-- Of these NPCs the one to go to: { npc, place }. On the map you are on first, so in a city its own; then the nearest on your
-- continent; else the first with a known place. nil: none of your side has one.
local function sorted(npcs)
	local map, px, py = C.playerSpot()
	local continent, wx, wy = C.worldSpot(map, px or 0.5, py or 0.5)
	local out = {}
	for i, npc in ipairs(npcs) do
		local p = open(ns.Npcs[npc] and ns.Npcs[npc][2] or "") and S.place(npc)
		if p then
			local far, class = 0, 3
			if p.map == map then
				class = 1
				far = px and (p.x - px) ^ 2 + (p.y - py) ^ 2 or 0
			elseif continent then
				local c, x, y = C.worldSpot(p.map, p.x, p.y)
				if c == continent then class, far = 2, (x - wx) ^ 2 + (y - wy) ^ 2 end
			end
			out[#out + 1] = { npc = npc, place = p, class = class, far = far, at = i }
		end
	end
	table.sort(out, function(a, b)
		if a.class ~= b.class then return a.class < b.class end
		if a.far ~= b.far then return a.far < b.far end
		return a.at < b.at
	end)
	return out
end

local function trainersOf(spell)
	local group = ns.TrainersOf and ns.TrainersOf[spell]
	return ns.RecipeTrainers and ns.RecipeTrainers[spell] or group and ns.Trainers[group] or {}
end
-- The recipe's trainers of your side, as sorted() has them.
function S.trainers(spell) return sorted(trainersOf(spell)) end

-- Where to go for a recipe you miss: { npc, place, kind = "trainer", "vendor", "quest" (who gives it) or "drop" }, the sure
-- ways first. Of the creatures the one that drops it most often. nil: nobody to go to is known.
function S.whereTo(spell)
	local r = ns.Recipes[spell]
	if C.isRetail or not r then return nil end
	local function found(kind, npcs)
		local first = sorted(npcs)[1]
		if first then first.kind = kind end
		return first
	end
	if r[V.F.TRAINER] > 0 and r[V.F.TRAINER] ~= STARTER then
		local go = found("trainer", trainersOf(spell))
		if go then return go end
	end
	local sellers, givers, mobs = {}, {}, {}
	local function quest(q)
		local row = ns.Quests[q]
		if row and open(row[2]) and row[4] then givers[#givers + 1] = row[4] end
	end
	for _, q in ipairs((taughtBy(spell))) do quest(q) end
	for _, item in ipairs(r[V.F.ITEMS]) do
		local rows = ns.RecipeVendors and ns.RecipeVendors[item] or {}
		for i = 1, #rows, 2 do sellers[#sellers + 1] = rows[i] end
		for _, q in ipairs(ns.RecipeQuests and ns.RecipeQuests[item] or {}) do quest(q) end
		rows = ns.RecipeDrops and ns.RecipeDrops[item] or {}
		for i = 1, #rows, 2 do mobs[#mobs + 1] = rows[i] end
	end
	local go = found("vendor", sellers) or found("quest", givers)
	for i = 1, go and 0 or #mobs do
		local p = S.place(mobs[i])
		if p then return { npc = mobs[i], place = p, kind = "drop" } end
	end
	return go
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
-- it }, ... } }, ... } in the order of S.KINDS, ones for the other side last. On Retail it is one, in the game's words:
-- text has all of its lines, title the first and details the others.
function S.sources(spell)
	if C.isRetail then return told(spell) end
	local L, T = ns.L, ns.T
	local r, out = ns.Recipes[spell], {}
	local items = r[V.F.ITEMS]
	local function add(kind, text, ok, details)
		out[#out + 1] = { kind = kind, text = text, ok = ok and true or false, details = details or {}, at = #out }
	end
	local function plus(details) return #details > 1 and (" +" .. (#details - 1)) or "" end

	local quests, starts = taughtBy(spell)
	if starts then
		add("trainer", T(campItem(r) and L("Meslekle birlikte öğrenilir (kamp eşyası)", "Learned together with the profession (camp item)")
			or L("Meslekle birlikte öğrenilir", "Learned together with the profession")), true)
	elseif r[V.F.TRAINER] > 0 and r[V.F.TRAINER] ~= STARTER then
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

	local vendors, limited, mobs, chance, world, boxes = {}, {}, {}, {}, nil, {}
	quests = { unpack(quests) }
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
-- or drops it, and where. Kept until S.forgetTexts(): names can arrive late. Retail has many more of them and forgets only
-- the texts that lacked one, unless `all`.
local texts, late = {}, {}
function S.forgetTexts(all)
	if all or not C.isRetail then texts, late = {}, {} return end
	for spell in pairs(late) do texts[spell] = nil end
	late = {}
end

-- Only the names of the recipe and of its materials, as far as the client has them: to look through thousands.
function S.namesText(spell)
	local re = ns.Recipes[spell][V.F.REAGENTS]
	local parts = { S.recipeName(spell) }
	for i = 1, #re, 2 do parts[#parts + 1] = C.itemName(re[i], true) end
	return ns.Parser.fold(table.concat(parts, "\n"))
end

function S.searchText(spell)
	if texts[spell] then return texts[spell] end
	local r = ns.Recipes[spell]
	local made, re = r[V.F.MADE], r[V.F.REAGENTS]
	local parts = { S.recipeName(spell), made > 0 and S.itemName(made) or nil }
	parts[#parts + 1] = made > 0 and C.itemKind(made) or nil
	for i = 1, #re, 2 do
		parts[#parts + 1] = S.itemName(re[i])
		if not C.itemName(re[i], true) then late[spell] = true end
	end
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
	if S.locked(spell) or campItem(ns.Recipes[spell]) then return nil end
	local kinds = S.sourceKinds(spell)
	return kinds.trainer and "trainer" or kinds.vendor and "vendor" or nil
end

-- How the next rank of the profession is learned when not every trainer teaches it: a text and its kind -
-- "Annora (Uldaman)", "trainer"; "Expert Cookbook - Wulan (Desolace)", "book"; "To Gadgetzan You Go! - Zamja
-- (Orgrimmar)", "quest" (the first quest of the chain). nil when any trainer teaches it, or only the other side does.
-- `max`: the skill that ends the rank before it; without it your own.
local FEW = 6
function S.nextRank(line, max)
	local p = S.profs[line]
	max = max or p and p.max
	if not max then return nil end
	local step = math.floor(max / 75) + 1
	local function of(t) return t and t[line] and t[line][step] end
	local who, book = of(ns.RankTrainers), of(ns.RankBooks)
	if who then
		if #who > FEW then return nil end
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

-- How rank `step` (1 Apprentice .. 4 Artisan) of the profession is learned, for your side: { kind = "trainer", "book" or
-- "quest", skill, level = what it asks for (nil: not known), fee = copper (nil), who = the trainers or the book's sellers as
-- sorted() has them, the nearest first, book = { item, name }, quests = { { title, giver = as sorted(), items = what it
-- asks for, lead = it only sends you to the other one }, ... } }; the quest that gives the rank first. nil: not known.
function S.rankWay(line, step)
	local function of(t) return t and t[line] and t[line][step] end
	local ask, way = of(ns.RankAsks) or {}, nil
	local who, book, chain = of(ns.RankTrainers), of(ns.RankBooks), of(ns.RankQuests)
	if who then
		way = { kind = "trainer", who = sorted(who) }
	elseif book then
		local sellers = {}
		for i = 3, #book do sellers[#sellers + 1] = book[i] end
		way = { kind = "book", who = sorted(sellers), book = { book[1], C.itemName(book[1]) or book[2] } }
	elseif chain then
		way = { kind = "quest", who = {}, quests = {} }
		for i = #chain, 1, -1 do
			local q = chain[i]
			local row = ns.Quests[q]
			if row and open(row[2]) then
				way.quests[#way.quests + 1] = { title = C.questTitle(q) or row[1], giver = row[4] and sorted({ row[4] })[1],
					items = ns.RankItems and ns.RankItems[q] or {}, lead = #way.quests > 0 }
			end
		end
	end
	if not way then return nil end
	local function some(n) return n and n > 0 and n or nil end
	way.skill, way.level, way.fee = some(ask[1]), some(ask[2]), some(ask[3])
	return way
end

-- The recipes a quest teaches or rewards that are learned from skill `from` up to `to` and that you miss, the lowest skill
-- first: { { spell, learnAt, title, giver = as sorted() or nil }, ... }; only quests of your side.
function S.questRecipes(line, from, to)
	local out = {}
	for spell, r in pairs(ns.Recipes) do
		local at = r[V.F.LEARN]
		if r[V.F.SKILL] == line and at >= from and at < to and not C.recipeKnown(spell) and not campItem(r) and S.sourceKinds(spell).quest then
			local quests = { unpack((taughtBy(spell))) }
			for _, item in ipairs(r[V.F.ITEMS]) do
				for _, q in ipairs(ns.RecipeQuests and ns.RecipeQuests[item] or {}) do quests[#quests + 1] = q end
			end
			local best
			for _, q in ipairs(quests) do
				local row = ns.Quests[q]
				if row and open(row[2]) then
					local giver = row[4] and sorted({ row[4] })[1]
					if not best or giver and not best.giver then
						best = { spell = spell, learnAt = at, title = C.questTitle(q) or row[1], giver = giver }
					end
				end
			end
			out[#out + 1] = best
		end
	end
	table.sort(out, function(a, b)
		if a.learnAt ~= b.learnAt then return a.learnAt < b.learnAt end
		return a.spell < b.spell
	end)
	return out
end
