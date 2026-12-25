local ADDON, ns = ...

-- Pure rules (no WoW API): what a material is good for to a character, from the recipe data, the character's
-- profession skills and the recipes it knows. Unit tested in tools/test/unit_test.lua.
local V = {}
ns.Verdict = V

-- States, best first. An item's state is the best state among the recipes that use it.
V.NOW = 7       -- a known recipe of yours still gives skill points
V.TRAIN = 6     -- a known recipe would, but the skill is at its maximum until the next rank is trained
V.MAKE = 5      -- you can make something with it, without skill points: the recipe is grey, or the skill is at 300
V.MISSING = 4   -- your skill is enough, but you have not learned the recipe, which would give points
V.SOON = 3      -- your profession, skill not high enough yet
V.LEARN = 2     -- only for recipes you have not learned and that would give no points
V.OTHER = 1     -- only professions you do not have
V.NONE = 0      -- not a crafting material

V.CAP = 300     -- the highest skill a profession can have; on Retail every branch has its own (the `top` below)

-- Recipe row: { skillLine, learnAt, yellow, green, grey, madeItem, reagents, trainer, recipeItems, specialisation }.
-- On Retail the skill line is a branch's (Outland Tailoring), and there is no specialisation.
local SKILL, LEARN, YELLOW, GREEN, GREY, MADE, REAGENTS, TRAINER, ITEMS, SPEC = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
V.F = { SKILL = SKILL, LEARN = LEARN, YELLOW = YELLOW, GREEN = GREEN, GREY = GREY, MADE = MADE,
	REAGENTS = REAGENTS, TRAINER = TRAINER, ITEMS = ITEMS, SPEC = SPEC }

-- "orange" / "yellow" / "green" / "grey" at this skill, or nil below the skill the recipe needs.
function V.color(r, skill)
	if skill < r[LEARN] then return nil end
	if r[GREY] > 0 and skill >= r[GREY] then return "grey" end
	if skill < r[YELLOW] then return "orange" end
	if skill < r[GREEN] then return "yellow" end
	return "green"
end

-- Estimated chance of a skill point per craft: 1 while orange, 0 when grey, linear in between
-- ((grey - skill) / (grey - yellow)), the community formula. Always shown as an estimate.
function V.chance(r, skill)
	if skill < r[LEARN] then return 0 end
	local grey, yellow = r[GREY], r[YELLOW]
	if grey > 0 and skill >= grey then return 0 end
	if skill < yellow or grey <= yellow then return 1 end
	return (grey - skill) / (grey - yellow)
end

-- The colours a recipe goes through from the skill it is learned at until it is grey: { { color, from, to }, ... }.
-- Empty when it is grey from the start, or when its skills are not known.
function V.stages(r)
	local out, at = {}, r[LEARN]
	for _, s in ipairs({ { "orange", r[YELLOW] }, { "yellow", r[GREEN] }, { "green", r[GREY] } }) do
		if s[2] > at then
			out[#out + 1] = { s[1], at, s[2] }
			at = s[2]
		end
	end
	return out
end

-- Where a skill is on a bar that gives every stage the same width, from 0 to 1; nil below the first stage.
function V.along(stages, skill)
	if not stages[1] or skill < stages[1][2] then return nil end
	for i, s in ipairs(stages) do
		if skill < s[3] then return (i - 1 + (skill - s[2]) / (s[3] - s[2])) / #stages end
	end
	return 1
end

-- How many of `item` one craft of the recipe uses (0 if none).
function V.reagentCount(r, item)
	local re = r[REAGENTS]
	for i = 1, #re, 2 do
		if re[i] == item then return re[i + 1] end
	end
	return 0
end

-- Reverse index: [item] = { spell, ... } for every recipe that uses the item.
function V.buildUses(recipes)
	local uses = {}
	for spell, r in pairs(recipes) do
		local re = r[REAGENTS]
		for i = 1, #re, 2 do
			local item = re[i]
			local list = uses[item]
			if not list then list = {}; uses[item] = list end
			list[#list + 1] = spell
		end
	end
	for _, list in pairs(uses) do table.sort(list) end
	return uses
end

-- Can the recipe still bring skill points at this skill, now or once it can be learned? Some never do: they are grey
-- from the skill they are learned at. `top` = the highest skill there, nil = V.CAP.
function V.gives(r, rank, top)
	return rank < (top or V.CAP) and r[GREY] > 0 and math.max(rank, r[LEARN]) < r[GREY] -- 0: its colours are not known
end

-- State of one recipe for a character. `rank` is the character's skill in the recipe's profession (nil = none),
-- `max` the skill it can reach before training the next rank (nil = unknown, taken as not reached).
function V.recipeState(r, rank, known, max, top)
	if not rank then return V.OTHER end
	local points = V.gives(r, rank, top)
	if known then
		if not points then return V.MAKE end
		return max and rank >= max and V.TRAIN or V.NOW
	end
	if rank < r[LEARN] then return V.SOON end
	return points and V.MISSING or V.LEARN
end

local function better(a, b)
	if a.state ~= b.state then return a.state > b.state end
	if a.state == V.SOON and a.learnAt ~= b.learnAt then return a.learnAt < b.learnAt end
	if a.chance ~= b.chance then return a.chance > b.chance end
	if (a.crafts > 0) ~= (b.crafts > 0) then return a.crafts > 0 end
	if a.learnAt ~= b.learnAt then return a.learnAt > b.learnAt end
	return a.spell < b.spell
end

-- judge(item, player, recipes, uses) -> { state, entries = { { spell, skillLine, state, color, chance, learnAt,
-- count, crafts, points = it can still bring some }, ... } best first, known = how many of them you know, ready = how
-- many of those you hold the materials for, points = one of them can still bring some, otherProfs = { skillLine, ... } },
-- or nil when no recipe uses the item.
-- player = { profs = { [skillLine] = rank }, caps = { [skillLine] = max }, known = function(spell) -> bool; optional:
-- tops = { [skillLine] = the highest skill there }, crafts = function(spell) -> how many the materials at hand are enough
-- for (asked for known recipes), skip = function(spell, known) -> true for a recipe that does not count }
function V.judge(item, player, recipes, uses)
	local list = uses[item]
	if not list then return nil end
	local entries, other, seenOther = {}, {}, {}
	local best, knows, ready, gives = V.NONE, 0, 0, false
	for i = 1, #list do
		local spell = list[i]
		local r = recipes[spell]
		local line = r[SKILL]
		local rank = player.profs[line]
		local known = rank and player.known(spell) or false
		local top = player.tops and player.tops[line]
		local state = V.recipeState(r, rank, known, player.caps and player.caps[line], top)
		local spec = r[SPEC] or 0
		local locked = rank and not known and spec > 0 and player.knows and not player.knows(spec)
		if locked then state = V.LEARN end -- only a specialisation you do not have learns it: no use to you
		if player.skip and player.skip(spell, known) then
			state = V.NONE
		elseif state == V.OTHER then
			if not seenOther[line] then seenOther[line] = true; other[#other + 1] = line end
		else
			local crafts = known and player.crafts and player.crafts(spell) or 0
			if known then knows = knows + 1 end
			if crafts > 0 then ready = ready + 1 end
			local points = not locked and V.gives(r, rank, top)
			gives = gives or points
			entries[#entries + 1] = {
				spell = spell, skillLine = line, state = state, learnAt = r[LEARN], crafts = crafts, color = V.color(r, rank),
				points = points, chance = points and V.chance(r, rank) or 0, count = V.reagentCount(r, item),
			}
		end
		if state > best then best = state end
	end
	if best == V.NONE then return nil end
	table.sort(entries, better)
	table.sort(other)
	return { state = best, entries = entries, known = knows, ready = ready, points = gives, otherProfs = other }
end
