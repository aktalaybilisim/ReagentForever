local ADDON, ns = ...

-- Pure route planner (no WoW API): which recipes to craft, in order, from one skill value to a target, and what to get
-- for them. What a craft costs is the caller's to say (copper); without it the cost is the number of reagent units, and
-- the route takes the fewest materials. Unit tested in tools/test/unit_test.lua.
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

-- How many crafts a step takes, and what for.
local function finish(step, recipes)
	step.crafts = math.ceil(step.expected - 1e-9)
	local re = recipes[step.spell][F.REAGENTS]
	step.reagents = {}
	for i = 1, #re, 2 do step.reagents[#step.reagents + 1] = { item = re[i], need = re[i + 1] * step.crafts } end
	return step
end

local SHORT, LITTLE = 5, 0.2
local UNKNOWN = 1e7 -- the cost of a material nobody knows the price of: such a recipe is used when no other gives points

-- plan(skillLine, skill, target, recipes, opts) -> { steps = { { spell, from, to, crafts, learn, how, reagents =
-- { { item, need }, ... } }, ... }, reached = skill reached, missing = { spell, ... } }
-- opts.known(spell) -> bool; opts.learnable(spell) -> how a recipe you miss can be learned ("trainer", "vendor", "auction") or
-- nil; opts.trainer = true: the same for every recipe a trainer teaches. The first step with such a recipe is marked
-- learn, with how.
-- opts.cost(spell) -> what a craft costs, nil = not known; opts.price(spell, how) -> what learning it costs.
-- opts.skip(spell) -> true: not for a route. opts.change: how many points' worth a change of recipe counts as (1).
-- opts.picked(skill) -> the recipe the player wants for that point; it is taken if it can be made and gives points there.
-- opts.left(spell) -> function(n): the part of its cost that counts for a craft n points after the start, because you hold
-- materials for the first ones; nil: all of it.
-- opts.noGreen: a recipe is used up to the end of its yellow part; where it is green only when no other one with a known
-- price gives points.
-- A stretch of fewer than SHORT points goes to the recipe before or after it, when that costs next to nothing.
-- `missing` lists up to three unlearned recipes that would give points where the route stops.
--
-- The cheapest way is looked for from the end: at every skill, for every recipe that gives points there, what the rest
-- costs when that one is made now. Changing to another recipe counts as much as one more point does, and learning one
-- as another, so that a route does not jump between recipes for next to nothing.
function P.plan(skillLine, skill, target, recipes, opts)
	local list, known, how, each, left = {}, {}, {}, {}, {}
	for _, spell in ipairs(recipesOf(recipes, skillLine)) do
		local r = recipes[spell] -- one without colours (grey at 0) gives no points
		if r[F.GREY] > skill and r[F.LEARN] < target and not (opts.skip and opts.skip(spell)) then list[#list + 1] = spell end
	end
	local usable = {}
	for i = 1, #list do
		local spell = list[i]
		local r = recipes[spell]
		known[spell] = opts.known(spell) and true or false
		if not known[spell] then
			how[spell] = opts.learnable and opts.learnable(spell) or opts.trainer and r[F.TRAINER] > 0 and "trainer" or nil
		end
		each[spell] = opts.cost and (opts.cost(spell) or UNKNOWN * units(r)) or units(r)
		if known[spell] or how[spell] then
			usable[#usable + 1] = spell
			left[spell] = opts.left and opts.left(spell) or nil
		end
	end

	local function pointCost(spell, s)
		return each[spell] * (left[spell] and left[spell](s - skill) or 1) / V.chance(recipes[spell], s)
	end
	-- what one point costs with every recipe that gives any, at each skill up to the first one where none does
	local points, reached = {}, skill
	for i = 1, #usable do
		local spell = usable[i]
		local r = recipes[spell]
		for s = math.max(skill, r[F.LEARN]), math.min(target, r[F.GREY]) - 1 do
			local cost, at = pointCost(spell, s), points[s]
			if not at then at = {}; points[s] = at end
			at[#at + 1] = { spell, cost }
			if not at.low or cost < at.low then at.low = cost end
		end
	end
	while reached < target and points[reached] do reached = reached + 1 end
	local all, green = {}, {} -- before that rule; the skills where only green ones are left
	for s = skill, opts.noGreen and reached - 1 or skill - 1 do
		local good = { low = points[s].low } -- what a change counts as stays the same
		for _, e in ipairs(points[s]) do
			if s < recipes[e[1]][F.GREEN] and (not opts.cost or opts.cost(e[1])) then
				good[#good + 1] = e
			end
		end
		all[s] = points[s]
		if good[1] then points[s] = good else green[s] = true end
	end
	local fixed = {}
	for s = skill, opts.picked and reached - 1 or skill - 1 do
		local pick = opts.picked(s)
		for _, e in ipairs(pick and (all[s] or points[s]) or {}) do
			if e[1] == pick then points[s], fixed[s] = { e, low = e[2] }, true break end
		end
	end

	local function better(spell, cost, than, thanCost)
		if not than or cost < thanCost then return true end
		if cost > thanCost then return false end
		if known[spell] ~= known[than] then return known[spell] end
		return recipes[spell][F.GREY] > recipes[than][F.GREY]
	end
	local change = opts.change or 1
	local after = {} -- [skill][spell] = the recipe to go on with after the point it gives there
	local tail, start, startCost = {}, nil, 0 -- what is left to pay from the next skill on: with that recipe; the best one to change to
	for s = reached - 1, skill, -1 do
		local at, now, go = points[s], {}, {}
		local best, bestCost
		for i = 1, #at do
			local spell, cost = at[i][1], at[i][2]
			local stay = tail[spell]
			if stay and stay <= startCost then
				cost, go[spell] = cost + stay, spell
			else
				cost, go[spell] = cost + startCost, start
			end
			now[spell] = cost
			cost = cost + at.low * change
			if how[spell] then cost = cost + at.low * change + (opts.price and opts.price(spell, how[spell]) or 0) end
			if better(spell, cost, best, bestCost) then best, bestCost = spell, cost end
		end
		after[s], tail, start, startCost = go, now, best, bestCost
	end

	local way, spell = {}, start
	for s = skill, reached - 1 do
		way[s] = spell
		spell = after[s][spell]
	end
	local function costs(which, from, to)
		local sum = 0
		for s = from, to do sum = sum + pointCost(which, s) end
		return sum
	end
	local function gives(which, from, to) -- points at every one of these skills
		return which and V.chance(recipes[which], from) > 0 and V.chance(recipes[which], to) > 0
			and (not opts.noGreen or to < recipes[which][F.GREEN] or green[to])
	end
	local s, first = skill, skill -- the stretch that is looked at, and the one before it
	while s < reached do
		local last = s
		local own = fixed[s]
		while way[last + 1] == way[s] do
			last = last + 1
			own = own or fixed[last]
		end
		local a, c, into = way[s - 1], way[last + 1], nil
		if last - s + 1 < SHORT and (a or c) and not own then
			local to = last + 1
			while c and way[to + 1] == c do to = to + 1 end
			local now, least = costs(way[s], s, last), nil
			for _, other in ipairs({ a or c, c }) do
				if gives(other, s, last) then
					local part = (other == a and costs(a, first, s - 1) or 0) + (other == c and costs(c, last + 1, to) or 0)
					local more = costs(other, s, last) - now
					if more <= LITTLE * part and (not least or more < least) then least, into = more, other end
				end
			end
		end
		if into then
			for i = s, last do way[i] = into end
			if into == a then s = first end -- all of it once more: it may go on after this
			while s > skill and way[s - 1] == way[s] do s = s - 1 end
			first = s
			while first > skill and way[first - 1] == way[math.max(s - 1, skill)] do first = first - 1 end
		else
			first, s = s, last + 1
		end
	end

	local steps, cur, learned = {}, nil, {}
	for s = skill, reached - 1 do
		spell = way[s]
		if not cur or cur.spell ~= spell then
			local learn = not known[spell] and not learned[spell]
			learned[spell] = true
			cur = { spell = spell, from = s, expected = 0, learn = learn, how = learn and how[spell] or nil }
			steps[#steps + 1] = cur
		end
		cur.expected = cur.expected + 1 / V.chance(recipes[spell], s)
		cur.to = s + 1
	end
	for i = 1, #steps do finish(steps[i], recipes) end

	local missing = {}
	if reached < target then
		local cand = {}
		for i = 1, #list do
			local p = not known[list[i]] and V.chance(recipes[list[i]], reached) or 0
			if p > 0 then cand[#cand + 1] = { spell = list[i], score = each[list[i]] / p } end
		end
		table.sort(cand, function(a, b)
			if a.score ~= b.score then return a.score < b.score end
			return a.spell < b.spell
		end)
		for i = 1, math.min(3, #cand) do missing[i] = cand[i].spell end
	end
	return { steps = steps, reached = reached, missing = missing }
end

-- split(steps, recipes, ends) -> { steps, ... }: the steps of a plan in stretches that end at these skills, one that goes
-- on over an end in two parts.
function P.split(steps, recipes, ends)
	local out, at = {}, 1
	for i = 1, #ends do out[i] = {} end
	for _, step in ipairs(steps) do
		local from = step.from
		while from < step.to do
			while ends[at + 1] and from >= ends[at] do at = at + 1 end
			local to = ends[at + 1] and math.min(step.to, ends[at]) or step.to
			local first = from == step.from
			local part = { spell = step.spell, from = from, to = to, expected = 0, learn = first and step.learn, how = first and step.how or nil }
			for s = from, to - 1 do part.expected = part.expected + 1 / V.chance(recipes[step.spell], s) end
			table.insert(out[at], finish(part, recipes))
			from = to
		end
	end
	return out
end

-- shopping(steps, recipes, opts) -> what to get for the steps of a plan, in their order: { buy = { { item, count }, ... },
-- make = { { spell, item, crafts, count }, ... } = materials to make yourself, in an order that works, needs = { [item] =
-- how many are taken of it, without the ones made on the way } }
-- opts.have(item) -> how many you hold; opts.make(item, spell) -> the recipe to make it with for a step that crafts that
-- spell, nil = get it; opts.yield(spell) -> how many one craft makes. What a step makes is there for the steps after it.
-- opts.state = {}: the same table for one stretch after another: what the first ones used up is gone for the next.
local DEEPEST = 6
function P.shopping(steps, recipes, opts)
	local out = { buy = {}, make = {}, needs = {} }
	local state, bought, crafted = opts.state or {}, {}, {}
	state.left, state.made = state.left or {}, state.made or {}
	local left, made = state.left, state.made
	local take, now
	local function craft(spell, crafts, depth)
		local r = recipes[spell]
		local re, item = r[F.REAGENTS], r[F.MADE]
		for i = 1, #re, 2 do take(re[i], re[i + 1] * crafts, depth) end
		if item > 0 then made[item] = (made[item] or 0) + crafts * opts.yield(spell) end
	end
	function take(item, n, depth)
		local own = math.min(made[item] or 0, n)
		if own > 0 then made[item], n = made[item] - own, n - own end
		if n <= 0 then return end
		out.needs[item] = (out.needs[item] or 0) + n
		left[item] = left[item] or opts.have(item)
		own = math.min(left[item], n)
		left[item], n = left[item] - own, n - own
		if n <= 0 then return end
		local spell = depth < DEEPEST and opts.make(item, now) or nil
		if not spell then
			local row = bought[item]
			if not row then
				row = { item = item, count = 0 }
				bought[item], out.buy[#out.buy + 1] = row, row
			end
			row.count = row.count + n
			return
		end
		local crafts = math.ceil(n / opts.yield(spell) - 1e-9)
		craft(spell, crafts, depth + 1) -- its own materials first: the ones to make come before it
		made[item] = made[item] - n
		local row = crafted[spell]
		if not row then
			row = { spell = spell, item = item, crafts = 0, count = 0 }
			crafted[spell], out.make[#out.make + 1] = row, row
		end
		row.crafts, row.count = row.crafts + crafts, row.count + n
	end
	for _, step in ipairs(steps) do
		now = step.spell
		craft(step.spell, step.crafts, 0)
	end
	for _, rows in ipairs({ out.buy, out.make }) do
		for _, row in ipairs(rows) do row.count = math.ceil(row.count - 1e-9) end
	end
	for item, n in pairs(out.needs) do out.needs[item] = math.ceil(n - 1e-9) end
	return out
end
