local ADDON, ns = ...

-- Pure route planner (no WoW API): which recipes to craft, in order, from one skill value to a target.
-- Without prices the cost of a craft is the number of reagent units it uses; the planner minimizes
-- reagent units per expected skill point. Unit tested in tools/test/unit_test.lua.
local P = {}
ns.Planner = P

local V = ns.Verdict
local F = V.F

local bySkill -- [skillLine] = { spell, ... }, built once
local function recipesOf(recipes, skillLine)
	if not bySkill then
		bySkill = {}
		for spell, r in pairs(recipes) do
			local line = r[F.SKILL]
			local list = bySkill[line]
			if not list then list = {}; bySkill[line] = list end
			list[#list + 1] = spell
		end
		for _, list in pairs(bySkill) do table.sort(list) end
	end
	return bySkill[skillLine] or {}
end
P.recipesOf = recipesOf
function P.reset() bySkill = nil end

local function units(r)
	local re, n = r[F.REAGENTS], 0
	for i = 2, #re, 2 do n = n + re[i] end
	return n
end

-- plan(skillLine, skill, target, recipes, opts) -> { steps = { { spell, from, to, crafts, learn, reagents =
-- { { item, need }, ... } }, ... }, reached = skill reached, missing = { spell, ... } }
-- opts.known(spell) -> bool; opts.learnable(spell) -> how a recipe you miss can be learned ("trainer", "vendor") or
-- nil; opts.trainer = true: the same for every recipe a trainer teaches. Such steps are marked learn, with how.
-- `missing` lists up to three unlearned recipes that would give points where the route stops.
function P.plan(skillLine, skill, target, recipes, opts)
	local list = recipesOf(recipes, skillLine)
	local known, how = {}, {}
	for i = 1, #list do
		local spell = list[i]
		known[spell] = opts.known(spell) and true or false
		if not known[spell] then
			how[spell] = opts.learnable and opts.learnable(spell) or opts.trainer and recipes[spell][F.TRAINER] > 0 and "trainer" or nil
		end
	end

	local steps, cur = {}, nil
	local s = skill
	while s < target do
		local bestSpell, bestScore, bestKnown, bestGrey
		for i = 1, #list do
			local spell = list[i]
			local r = recipes[spell]
			if known[spell] or how[spell] then
				local p = V.chance(r, s)
				if p > 0 then
					local score = units(r) / p
					local k, g = known[spell], r[F.GREY]
					local take = not bestSpell or score < bestScore
					if not take and score == bestScore then
						if k ~= bestKnown then take = k elseif g ~= bestGrey then take = g > bestGrey end
					end
					if take then bestSpell, bestScore, bestKnown, bestGrey = spell, score, k, g end
				end
			end
		end
		if not bestSpell then break end
		local p = V.chance(recipes[bestSpell], s)
		if not cur or cur.spell ~= bestSpell then
			cur = { spell = bestSpell, from = s, to = s, expected = 0, learn = not known[bestSpell], how = how[bestSpell] }
			steps[#steps + 1] = cur
		end
		cur.expected = cur.expected + 1 / p
		s = s + 1
		cur.to = s
	end

	for i = 1, #steps do
		local step = steps[i]
		step.crafts = math.ceil(step.expected - 1e-9)
		local re, out = recipes[step.spell][F.REAGENTS], {}
		for j = 1, #re, 2 do out[#out + 1] = { item = re[j], need = re[j + 1] * step.crafts } end
		step.reagents = out
	end

	local missing = {}
	if s < target then
		local cand = {}
		for i = 1, #list do
			local spell = list[i]
			local r = recipes[spell]
			if not known[spell] then
				local p = V.chance(r, s)
				if p > 0 then cand[#cand + 1] = { spell = spell, score = units(r) / p } end
			end
		end
		table.sort(cand, function(a, b)
			if a.score ~= b.score then return a.score < b.score end
			return a.spell < b.spell
		end)
		for i = 1, math.min(3, #cand) do missing[i] = cand[i].spell end
	end
	return { steps = steps, reached = s, missing = missing }
end
