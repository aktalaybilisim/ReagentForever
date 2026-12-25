-- Unit tests of the pure parts (no game calls): load only those files and check cases. check.js runs this after the
-- syntax check; %DIR% is the addon folder. Keep text rules (chat parsing, formatting) in a pure file so they are
-- testable here.
local dir = "%DIR%"
local ns = {}

-- Standard WoW Lua 5.1 helpers (fengari runs Lua 5.3)
tinsert, tremove = table.insert, table.remove
unpack = unpack or table.unpack
format = string.format
strmatch, strfind, strsub, strlower, strupper = string.match, string.find, string.sub, string.lower, string.upper
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
function strsplit(sep, s, max)
	local out, n, i = {}, 0, 1
	while true do
		if max and n >= max - 1 then out[#out + 1] = s:sub(i); break end
		local a, b = s:find(sep, i, true)
		if not a then out[#out + 1] = s:sub(i); break end
		out[#out + 1] = s:sub(i, a - 1)
		n, i = n + 1, b + 1
	end
	return unpack(out)
end
function strjoin(sep, ...) return table.concat({ ... }, sep) end

assert(loadfile(dir .. "/Data.lua"))("ReagentForever", ns)
assert(loadfile(dir .. "/Parser.lua"))("ReagentForever", ns)
assert(loadfile(dir .. "/Verdict.lua"))("ReagentForever", ns)
assert(loadfile(dir .. "/Planner.lua"))("ReagentForever", ns)

local bad = 0
local function case(got, want, what)
	local ok = got == want
	if not ok then bad = bad + 1 end
	print(string.format("%s %-58s -> %s%s", ok and "ok  " or "FAIL", what, tostring(got),
		ok and "" or ("   (expected " .. tostring(want) .. ")")))
end

local V, P, Parser = ns.Verdict, ns.Planner, ns.Parser

-- { skillLine, learnAt, yellow, green, grey, made, reagents, trainer, recipe items }
local R = {
	[1] = { 171, 1, 25, 37, 50, 100, { 10, 1, 11, 1 }, 1, {} },     -- cheap starter, trainer
	[2] = { 171, 30, 50, 60, 70, 101, { 10, 2 }, 1, {} },           -- next trainer recipe
	[3] = { 171, 40, 60, 70, 80, 102, { 12, 1 }, 0, { 900 } },      -- needs a recipe item
	[4] = { 165, 1, 20, 30, 40, 103, { 10, 3 }, 1, {} },            -- another profession
	[5] = { 185, 280, 300, 320, 340, 104, { 13, 1 }, 1, {} },       -- still orange at the highest skill
	[6] = { 185, 1, 20, 30, 40, 105, { 14, 1 }, 1, {} },            -- long grey by then
}
local uses = V.buildUses(R)

case(Parser.itemID("|cffffffff|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r"), 2589, "item id from a link")
case(Parser.itemID("2589"), 2589, "item id from a number string")
case(Parser.itemID("hello"), nil, "no item id in plain text")

local function stages(...)
	local out = {}
	for _, s in ipairs(V.stages({ 197, ... })) do out[#out + 1] = s[1] .. " " .. s[2] .. "-" .. s[3] end
	return table.concat(out, ", ")
end
case(stages(190, 205, 220, 235), "orange 190-205, yellow 205-220, green 220-235", "the colours of a recipe")
case(stages(40, 40, 47, 55), "yellow 40-47, green 47-55", "learned when it is yellow already")
case(stages(140, 135, 150, 165), "yellow 140-150, green 150-165", "and when its item asks for more than that")
case(stages(205, 225, 225, 225), "orange 205-225", "grey right after orange")
case(stages(300, 200, 210, 220), "", "grey from the start")
do
	local s = V.stages({ 197, 190, 205, 220, 240 })
	case(V.along(s, 189), nil, "too low a skill is not on the bar")
	case(V.along(s, 190), 0, "its start")
	case(V.along(s, 205), 1 / 3, "every colour is as wide as the others")
	case(V.along(s, 230), 2.5 / 3, "halfway through green")
	case(V.along(s, 300), 1, "grey: its end")
	case(V.along({}, 300), nil, "no bar, no mark")
end

case(Parser.fold("|cffffd100Sat\196\177c\196\177:|r \195\135ELIK"), "satici: celik", "search text: plain small letters, no colours")
case(#Parser.words("  Linen   cloth "), 2, "the words of a search")
case(Parser.hasAll("bolt of linen cloth", Parser.words("CLOTH bolt")), true, "all the words, in any order")
case(Parser.hasAll("bolt of linen cloth", Parser.words("linen wool")), false, "one of them is missing")
case(Parser.hasAll("50% (x)", Parser.words("% (x")), true, "signs are only signs")
case(Parser.hasAll("anything", Parser.words("")), true, "no search: everything")

case(V.color(R[1], 10), "orange", "colour below yellow")
case(V.color(R[1], 25), "yellow", "colour at yellow")
case(V.color(R[1], 37), "green", "colour at green")
case(V.color(R[1], 50), "grey", "colour at grey")
case(V.color(R[2], 10), nil, "no colour below the learn skill")
case(V.chance(R[1], 10), 1, "chance while orange")
case(V.chance(R[1], 39), (50 - 39) / (50 - 25), "chance (50-39)/(50-25) = 44%")
case(V.chance(R[1], 50), 0, "chance when grey")
case(V.chance(R[2], 10), 0, "chance below the learn skill")
case(#uses[10], 3, "reverse index: item 10 is used by three recipes")
case(uses[99], nil, "reverse index: unknown item")

local function player(profs, known)
	return { profs = profs, known = function(spell) return known[spell] == true end }
end
case(V.judge(99, player({}, {}), R, uses), nil, "not a material: no verdict")
case(V.judge(10, player({}, {}), R, uses).state, V.OTHER, "no professions: OTHER")
case(#V.judge(10, player({}, {}), R, uses).otherProfs, 2, "OTHER lists both professions once")
case(V.judge(11, player({ [171] = 10 }, { [1] = true }), R, uses).state, V.NOW, "known recipe, not grey: NOW")
case(V.judge(11, player({ [171] = 10 }, {}), R, uses).state, V.MISSING, "skill enough, recipe unknown: MISSING")
case(V.judge(12, player({ [171] = 10 }, {}), R, uses).state, V.SOON, "skill too low: SOON")
case(V.judge(12, player({ [171] = 10 }, {}), R, uses).entries[1].learnAt, 40, "SOON says the skill needed")
case(V.judge(11, player({ [171] = 60 }, { [1] = true }), R, uses).state, V.MAKE, "known and grey: you can still MAKE it")
case(V.judge(11, player({ [171] = 60 }, {}), R, uses).state, V.LEARN, "not known and grey: LEARN")
local v = V.judge(10, player({ [171] = 45 }, { [1] = true, [2] = true }), R, uses)
case(v.state, V.NOW, "mixed recipes: best state wins")
case(v.entries[1].spell, 2, "best entry first (orange recipe before the green one)")
case(v.entries[1].count, 2, "entry carries how many the recipe uses")
case(#v.otherProfs, 1, "the other profession is still listed")

-- The skill cap: no craft gives a point at 300, nor at a lower maximum until the next rank is trained.
local function capped(profs, caps, known)
	local p = player(profs, known)
	p.caps = caps
	return p
end
case(V.judge(11, capped({ [171] = 10 }, { [171] = 75 }, { [1] = true }), R, uses).state, V.NOW, "below the maximum: NOW")
case(V.judge(10, capped({ [171] = 45 }, { [171] = 45 }, { [1] = true }), R, uses).state, V.TRAIN,
	"known recipe at a lower maximum: TRAIN, before the missing one")
case(V.judge(11, capped({ [171] = 45 }, { [171] = 45 }, {}), R, uses).state, V.MISSING, "unknown recipe there: still MISSING")
case(V.judge(11, capped({ [171] = 75 }, { [171] = 75 }, { [1] = true }), R, uses).state, V.MAKE, "grey there: MAKE")
case(V.judge(13, capped({ [185] = 299 }, { [185] = 300 }, { [5] = true }), R, uses).state, V.NOW, "299/300: NOW")
case(V.judge(13, capped({ [185] = 300 }, { [185] = 300 }, { [5] = true }), R, uses).state, V.MAKE, "300/300, known: MAKE")
case(V.judge(13, capped({ [185] = 300 }, { [185] = 300 }, {}), R, uses).state, V.LEARN, "300/300, not known: LEARN")
case(V.judge(14, capped({ [185] = 300 }, { [185] = 300 }, { [6] = true }), R, uses).state, V.MAKE, "300/300, known and grey: MAKE")
case(V.judge(13, capped({ [185] = 300 }, { [185] = 300 }, { [5] = true }), R, uses).entries[1].chance, 0, "at 300 no chance of a point, though it is orange")

case(V.gives({ 197, 250, 210, 212, 215, 1, {}, 0, {} }, 232), false, "grey from the skill it is learned at: never gives points")
case(V.gives({ 197, 250, 260, 270, 280, 1, {}, 0, {} }, 232), true, "gives points once it can be learned")

-- What you can make comes first among the ones that give no points, and is counted.
local p60 = player({ [171] = 75 }, { [1] = true, [2] = true })
v = V.judge(10, p60, R, uses)
case(v.state == V.MAKE and v.known == 2 and v.ready == 0, true, "two known, materials for none")
case(v.entries[1].spell, 2, "the one learned later first")
p60.crafts = function(spell) return spell == 1 and 4 or 0 end
v = V.judge(10, p60, R, uses)
case(v.ready == 1 and v.entries[1].spell == 1 and v.entries[1].crafts == 4, true, "the one with materials at hand before it")

P.reset()
local plan = P.plan(171, 1, 60, R, { known = function(s) return s == 1 end, trainer = false })
case(plan.reached, 50, "known recipes only: the route stops when they turn grey")
case(#plan.steps, 1, "one step")
case(plan.steps[1].crafts > 49, true, "craft count includes failed skill-ups (" .. plan.steps[1].crafts .. ")")
case(plan.missing[1], 3, "cheapest unlearned recipe suggested where the route stops")
plan = P.plan(171, 1, 60, R, { known = function(s) return s == 1 end, trainer = true })
case(plan.reached, 60, "with trainer recipes the route reaches the target")
case(plan.steps[#plan.steps].spell, 2, "it switches to the trainer recipe")
case(plan.steps[#plan.steps].learn, true, "and marks it as to be learned")
case(plan.steps[1].reagents[1].need, plan.steps[1].crafts, "reagent need = count x crafts")
plan = P.plan(171, 80, 90, R, { known = function() return true end, trainer = true })
case(#plan.steps, 0, "nothing gives points: no steps")
case(plan.reached, 80, "and the skill stays")
plan = P.plan(171, 48, 60, R, { known = function(s) return s == 1 end, trainer = false })
case(plan.reached .. " " .. #plan.steps, "50 1", "a recipe is used for its last two points as well")
plan = P.plan(171, 1, 80, R, { known = function(s) return s == 1 end, learnable = function(s) return s == 3 and "vendor" or s == 2 and "trainer" or nil end })
case(plan.reached, 80, "with a recipe a vendor sells the route goes on")
case(plan.steps[#plan.steps].spell == 3 and plan.steps[#plan.steps].how, "vendor", "and says how to learn it")

-- The cheapest route, by what a craft costs
do
	P.reset()
	local rows = {
		[1] = { 9, 1, 10, 20, 30, 50, { 5, 1 }, 1, {}, 0 },  -- one of 5
		[2] = { 9, 1, 10, 20, 30, 51, { 6, 3 }, 1, {}, 0 },  -- three of 6
		[3] = { 9, 1, 10, 20, 30, 52, { 7, 1 }, 0, {}, 0 },  -- one of 7, whose price nobody knows
	}
	local prices, learnt, asked = { [5] = 100, [6] = 10 }, { [1] = true, [2] = true, [3] = true }, 0
	local opts = { known = function(s) return learnt[s] end, learnable = function() return "vendor" end, price = function() return asked end,
		cost = function(s) local re = rows[s][7]; return prices[re[1]] and prices[re[1]] * re[2] end }
	local function go(from, to) return P.plan(9, from, to, rows, opts) end
	case(go(1, 10).steps[1].spell, 2, "with prices: three cheap ones before a dear one")
	case(P.plan(9, 1, 10, rows, { known = opts.known }).steps[1].spell ~= 2, true, "without: the fewest materials")
	opts.skip = function(s) return s == 2 end
	case(go(1, 10).steps[1].spell, 1, "one whose price is not known comes last")
	opts.skip = function(s) return s ~= 3 end
	case(go(1, 10).steps[1].spell .. " " .. go(1, 10).reached, "3 10", "but is used when there is no other")
	opts.skip, learnt[2] = nil, nil
	case(go(1, 10).steps[1].spell .. " " .. tostring(go(1, 10).steps[1].learn), "2 true", "a cheaper one is worth learning")
	asked = 10000
	case(go(1, 10).steps[1].spell, 1, "not when it costs more than it saves")
	asked, learnt[2] = 0, true

	-- 1 is a little cheaper up to 14, 2 from there on: 2 turns yellow later
	rows[2] = { 9, 1, 20, 25, 30, 51, { 6, 3 }, 1, {}, 0 }
	prices[5], prices[6] = 29, 10
	local plan = go(8, 20)
	case(#plan.steps .. " " .. plan.steps[1].spell, "1 2", "no change of recipe that saves next to nothing")
	prices[5] = 5
	plan = go(8, 30)
	case(plan.steps[1].spell .. " " .. plan.steps[1].to .. " " .. plan.steps[#plan.steps].to, "1 30 30", "none at all when one stays the cheapest")
	local function chosen(from, to, spell)
		local out = {}
		for _, s in ipairs(P.plan(9, 1, 30, rows, { known = function() return true end, cost = function(s) return s * 10 end,
			picked = function(s) return s >= from and s <= to and spell or nil end }).steps) do out[#out + 1] = s.spell .. ":" .. s.from .. "-" .. s.to end
		return table.concat(out, " ")
	end
	local before = chosen(1, 0, 1)
	case(chosen(12, 14, 2):find("2:12-15", 1, true) ~= nil, true, "the player's recipe for three points stays: " .. before .. " > " .. chosen(12, 14, 2))
	case(chosen(12, 14, 999), before, "one that gives nothing there is left out")
	do -- used up to the end of its yellow part, in the green one only when there is nothing else
		P.reset()
		local two = { [1] = { 9, 1, 10, 20, 40, 51, { 5, 1 }, 1, {}, 0 }, [2] = { 9, 1, 12, 30, 40, 52, { 6, 1 }, 1, {}, 0 } }
		local function ways(noGreen)
			local out = {}
			for _, s in ipairs(P.plan(9, 1, 38, two, { known = function() return true end, cost = function(s) return s == 1 and 1 or 50 end, noGreen = noGreen }).steps) do
				out[#out + 1] = s.spell .. ":" .. s.from .. "-" .. s.to
			end
			return table.concat(out, " ")
		end
		case(ways(false), "1:1-38", "the cheap recipe all the way")
		case(ways(true), "1:1-20 2:20-30 1:30-38", "not in its green part, while another one is yellow")
		P.reset()
	end
	rows[2] = { 9, 12, 40, 45, 50, 51, { 6, 3 }, 1, {}, 0 }
	prices[5] = 25
	plan = go(1, 30)
	case(#plan.steps .. " " .. plan.steps[1].spell .. " " .. plan.steps[2].spell .. " " .. plan.steps[2].to, "2 1 2 30", "but one that is worth it, before the first one is grey")
	case(plan.steps[1].to == plan.steps[2].from and plan.steps[1].to < 25, true, "at " .. plan.steps[1].to .. ", and a step starts where the one before it ends")
	P.reset()
end

-- What to get for a route
do
	local rows = {
		[1] = { 9, 1, 10, 20, 30, 50, { 5, 2 }, 1, {}, 0 },          -- a bolt (50) from two cloth (5)
		[2] = { 9, 1, 10, 20, 30, 60, { 50, 3, 6, 1 }, 1, {}, 0 },   -- a shirt from three bolts and a thread (6)
	}
	local have, make, yield = {}, { [50] = 1 }, 1
	local function shop(steps)
		local s = P.shopping(steps, rows, { have = function(i) return have[i] or 0 end, make = function(i) return make[i] end,
			yield = function(s) return s == 1 and yield or 1 end })
		local out = {}
		for _, b in ipairs(s.buy) do out[#out + 1] = b.item .. "x" .. b.count end
		for _, m in ipairs(s.make) do out[#out + 1] = "make " .. m.item .. "x" .. m.count .. " in " .. m.crafts end
		return table.concat(out, ", "), s.needs
	end
	local shirts = { { spell = 2, crafts = 4 } }
	local text, needs = shop(shirts)
	case(text, "5x24, 6x4, make 50x12 in 12", "a material you can make: its own materials, and how many to make")
	case(needs[5] .. " " .. needs[50] .. " " .. needs[6], "24 12 4", "all of them count as needed")
	case(shop({ { spell = 1, crafts = 10 }, shirts[1] }), "5x24, 6x4, make 50x2 in 2", "what an earlier step makes is used")
	have = { [50] = 5, [5] = 4, [6] = 9 }
	text, needs = shop(shirts)
	case(text .. "; " .. needs[5] .. " " .. needs[50], "5x10, make 50x7 in 7; 14 12", "what you hold is taken off, not from what is needed")
	have, yield = {}, 5
	case((shop(shirts)), "5x6, 6x4, make 50x12 in 3", "a craft that makes five")
	have, make = { [50] = 12, [6] = 4 }, {}
	case((shop(shirts)), "", "nothing to get when you hold it all")
	have = {}
	case((shop(shirts)), "50x12, 6x4", "one you cannot make is bought")
	make = { [50] = 1, [5] = 3 }
	rows[3] = { 9, 1, 10, 20, 30, 5, { 50, 1 }, 1, {}, 0 } -- cloth from a bolt: round and round
	case(type((shop(shirts))), "string", "two that are made of each other: it ends")
end

-- The cheapest route really is: against every other way through a few skills
do
	local function chance(r, s) return V.chance(r, s) end
	local seed = 7
	local function dice(n) seed = (seed * 1103515 + 12345) % 2147483 return seed % n + 1 end
	local wrong, tried = 0, 0
	for round = 1, 40 do
		P.reset()
		local rows, cost, learnt = {}, {}, {}
		for spell = 1, 4 do
			local learn = dice(5)
			local yellow = learn + dice(4)
			local green = yellow + dice(3)
			rows[spell] = { 9, learn, yellow, green, green + dice(4), 50 + spell, { spell, 1 }, 1, {}, 0 }
			cost[spell], learnt[spell] = dice(9) * 10, dice(3) > 1
		end
		rows[1][2], rows[1][5], learnt[1] = 1, 40, true -- one that always works
		local from, to, fee = 1, 7, dice(40)
		local plan = P.plan(9, from, to, rows, { known = function(s) return learnt[s] end, learnable = function() return "vendor" end,
			price = function() return fee end, cost = function(s) return cost[s] end })
		-- what a way costs: its points, and one point more for every change, two and the fee when it has to be learned
		local low = {}
		for s = from, to - 1 do
			for spell, r in pairs(rows) do
				local p = r[2] <= s and s < r[5] and chance(r, s) or 0
				if p > 0 and (not low[s] or cost[spell] / p < low[s]) then low[s] = cost[spell] / p end
			end
		end
		local function step(spell, s, last)
			local start = low[s] + (learnt[spell] and 0 or low[s] + fee)
			return cost[spell] / chance(rows[spell], s) + (spell == last and 0 or start)
		end
		local best
		local function walk(s, last, sum)
			if s == to then best = math.min(best or sum, sum) return end
			for spell, r in pairs(rows) do
				if r[2] <= s and s < r[5] then walk(s + 1, spell, sum + step(spell, s, last)) end
			end
		end
		walk(from, nil, 0)
		local sum, last = 0, nil
		for _, st in ipairs(plan.steps) do
			for s = st.from, st.to - 1 do sum, last = sum + step(st.spell, s, last), st.spell end
		end
		tried = tried + 1
		if plan.reached ~= to or math.abs(sum - best) > 1e-6 then wrong = wrong + 1 end
	end
	case(tried .. " " .. wrong, "40 0", "no way through is cheaper than the route, whatever the recipes")
	P.reset()
end

-- A plan in stretches, one for each skill cap
do
	local rows = { [1] = { 9, 1, 100, 110, 120, 50, { 5, 2 }, 1, {}, 0 }, [2] = { 9, 70, 200, 210, 220, 60, { 50, 1 }, 1, {}, 0 } }
	local steps = { { spell = 1, from = 60, to = 80, crafts = 20 }, { spell = 2, from = 80, to = 160, crafts = 80, learn = true, how = "vendor" } }
	local parts = P.split(steps, rows, { 75, 150, 225 })
	local out = {}
	for i, part in ipairs(parts) do
		for _, st in ipairs(part) do out[#out + 1] = i .. ":" .. st.spell .. " " .. st.from .. "-" .. st.to .. " x" .. st.crafts .. (st.learn and " " .. st.how or "") end
	end
	case(table.concat(out, ", "), "1:1 60-75 x15, 2:1 75-80 x5, 2:2 80-150 x70 vendor, 3:2 150-160 x10", "cut at the caps, and learned once")
	case(parts[1][1].reagents[1].need, 30, "each with its own materials")
	parts = P.split(steps, rows, { 150, 300 })
	case(#parts[1] .. " " .. #parts[2] .. " " .. parts[2][1].from, "2 1 150", "a cap in the middle of a step only")
	case(#P.split({}, rows, { 75 })[1], 0, "no steps: an empty stretch")

	-- bought stretch by stretch: what the first one takes out of the bags or makes is not there twice
	local state, buy = {}, {}
	for i, part in ipairs(P.split(steps, rows, { 75, 150, 225 })) do
		local s = P.shopping(part, rows, { state = state, have = function(item) return item == 5 and 34 or 0 end, make = function() end, yield = function() return 1 end })
		local row = {}
		for _, b in ipairs(s.buy) do row[#row + 1] = b.item .. "x" .. b.count end
		buy[i] = table.concat(row, " ")
	end
	case(table.concat(buy, " / "), " / 5x6 50x50 / 50x10", "what the bags hold and the steps make goes on into the next stretch")
	local seen = {}
	P.shopping({ { spell = 2, crafts = 1 } }, rows, { have = function() return 0 end, yield = function() return 1 end,
		make = function(item, spell) seen[#seen + 1] = item .. " for " .. spell end })
	case(table.concat(seen, ", "), "50 for 2", "it is asked how to make a material with the recipe it is for")
end

-- Money, as the game's coins
do
	local function coins(copper) return table.concat({ Parser.coins(copper) }, " ") end
	case(coins(18800), "1 88 0", "1 gold 88 silver")
	case(coins(12345), "1 23 0", "with gold: copper does not matter")
	case(coins(19999), "2 0 0", "rounded up to the next gold")
	case(coins(2155), "0 21 55", "silver and copper")
	case(coins(1234567), "123 0 0", "from a hundred gold on only gold")
	case(coins(3.6) .. ", " .. coins(0), "0 0 4, 0 0 0", "parts of a copper are rounded")
	case(coins(-250), "0 2 50", "the sign is not its matter")
end
do
	local R2 = { [1] = { 202, 1, 25, 37, 50, 100, { 10, 1 }, 1, {}, 0 }, [2] = { 202, 1, 25, 37, 50, 101, { 10, 1 }, 1, {}, 20222 } }
	local player = { profs = { [202] = 10 }, known = function() return false end, knows = function() return false end }
	local judged = V.judge(10, player, R2, V.buildUses(R2))
	local second = judged.entries[1].spell == 2 and judged.entries[1] or judged.entries[2]
	case(#judged.entries == 2 and judged.state == V.MISSING and second.state == V.LEARN and not second.points, true,
		"a recipe only a specialisation learns: listed, but gives you nothing")
	R2[1] = nil
	judged = V.judge(10, player, R2, V.buildUses(R2))
	case(judged.state, V.LEARN, "when it is the only one: only for a recipe you cannot learn, never no state")
	player.knows = function(s) return s == 20222 end
	case(V.judge(10, player, R2, V.buildUses(R2)).state, V.MISSING, "with the specialisation it counts")
	local R3 = { [1] = { 165, 1, 0, 0, 0, 100, { 10, 1 }, 0, {}, 0 } }
	case(V.gives(R3[1], 100), false, "skill colours not known: no points, ever")
end

-- Retail: a branch has a highest skill of its own, and some recipes do not count.
do
	local R4 = { [1] = { 2539, 1, 60, 65, 110, 100, { 10, 1 }, 1, {} }, [2] = { 2540, 1, 60, 65, 110, 101, { 10, 1 }, -1, {} } }
	case(V.gives(R4[1], 100), true, "skill 100, grey at 110: points")
	case(V.gives(R4[1], 100, 100), false, "none when 100 is the highest there")
	case(V.recipeState(R4[1], 100, true, nil, 100), V.MAKE, "and it is not a skill to train")
	local player = { profs = { [2539] = 50 }, tops = { [2539] = 100 }, known = function() return false end,
		skip = function(s) return s == 2 end }
	local judged = V.judge(10, player, R4, V.buildUses(R4))
	case(#judged.entries == 1 and #judged.otherProfs == 0 and judged.state, V.MISSING, "a recipe that does not count is not listed, nor its profession")
	R4[1] = nil
	case(V.judge(10, player, R4, V.buildUses(R4)), nil, "when none counts: no verdict")
end

-- The shipped data: every row is well formed.
local ns2 = {}
WOW_PROJECT_ID = 18
assert(loadfile(dir .. "/Data/Forever.lua"))("ReagentForever", ns2)
local n, broken = 0, 0
for _, r in pairs(ns2.Recipes) do
	n = n + 1
	if #r ~= 10 or #r[7] == 0 or #r[7] % 2 ~= 0 or r[3] > r[4] or r[4] > r[5] or not ns.PROFS[r[1]] then broken = broken + 1 end
end
case(n > 2000, true, "shipped data has " .. n .. " recipes")
case(broken, 0, "every shipped recipe row is well formed")
do -- prices
	local broken, reagents, priced = 0, {}, 0
	for _, r in pairs(ns2.Recipes) do for i = 1, #r[7], 2 do reagents[r[7][i]] = true end end
	for item, price in pairs(ns2.VendorPrices) do
		if price <= 0 or not ns2.VendorGoods[item] or not reagents[item] then broken = broken + 1 end
	end
	for _, t in ipairs({ ns2.SellPrices, ns2.MarketPrices }) do for _, price in pairs(t) do if price <= 0 then broken = broken + 1 end end end
	for item in pairs(ns2.RecipePrices) do if not ns2.RecipeVendors[item] then broken = broken + 1 end end
	case(broken, 0, "every price is one, of something the recipes know")
	local n = 0
	for item in pairs(reagents) do
		n = n + 1
		if ns2.VendorPrices[item] or ns2.MarketPrices[item] then priced = priced + 1 end
	end
	case(priced / n > 0.9, true, "nine of ten materials have one (" .. priced .. " of " .. n .. ")")
	case(ns2.VendorPrices[2320] .. " " .. ns2.VendorPrices[3371] .. " " .. ns2.VendorPrices[2880], "10 3.8 100", "Coarse Thread, Empty Vial (sold by five), Weak Flux")
	case(ns2.VendorPrices[4361], nil, "a Copper Tube, of which vendors only have a few: no price to count on")
	case(ns2.DATA.market:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil, true, "the market prices have their date")
end
-- Cooldowns: what the data has, how a time is written, and that a route can leave recipes out
do
	local n, broken = 0, 0
	for spell, cd in pairs(ns2.Cooldowns) do
		n = n + 1
		if not ns2.Recipes[spell] or cd[1] < 60 or cd[1] > 7 * 86400 or (cd[2] ~= 0 and cd[2] ~= 1) then broken = broken + 1 end
	end
	case(n .. " " .. broken, "15 0", "Forever has fifteen recipes with a cooldown, each in the recipe data")
	case(ns2.Cooldowns[18560][1], 95 * 3600, "Mooncloth: 95 hours, its own")
	case(ns2.Cooldowns[17187][2] + ns2.Cooldowns[1317279][2] + ns2.Cooldowns[17559][2], 3, "the transmutes share theirs")
	case(ns2.Cooldowns[11479][2], 0, "Iron to Gold does not")
	local t = ns2.TimedItems[15846]
	case(table.concat({ t[1], t[2], t[3], t[4][1], t[4][2], t[5], t[6] }, " "), "255600 19566 15409 8150 1 165 250", "the Salt Shaker: Deeprock Salt to refined, Leatherworking 250")
	for _, c in ipairs({ { 342000, "3 d 23 h" }, { 2 * 86400, "2 d" }, { 86400 + 59, "1 d" }, { 11520, "3 h 12 min" }, { 3600, "1 h" }, { 3541, "1 h" },
		{ 61, "2 min" }, { 5, "1 min" }, { 0, "1 min" } }) do
		case(Parser.span(c[1]), c[2], "a time that is left: " .. c[1] .. " s")
	end
	ns.lang = "tr"
	case(Parser.span(183600), "2 gün 3 saat", "the same in Turkish")
	case(Parser.span(11520), "3 saat 12 dk", "and with minutes")
	ns.lang = "en"
	P.reset()
	local two = { [1] = { 9, 1, 50, 60, 70, 0, { 5, 1 }, 1, {} }, [2] = { 9, 1, 50, 60, 70, 0, { 5, 3 }, 1, {} } }
	local all = { known = function() return true end }
	case(P.plan(9, 1, 5, two, all).steps[1].spell, 1, "a route takes the cheaper recipe")
	all.skip = function(spell) return spell == 1 end
	case(P.plan(9, 1, 5, two, all).steps[1].spell, 2, "but not one it has to leave out")
	P.reset()
end

WOW_PROJECT_ID = 1
local ns4 = {}
assert(loadfile(dir .. "/Data/Retail.lua"))("ReagentForever", ns4)
n, broken = 0, 0
for spell, r in pairs(ns4.Recipes) do
	n = n + 1
	local b = ns4.Branches[r[1]]
	if #r ~= 9 or #r[7] == 0 or #r[7] % 2 ~= 0 or r[2] < 1 or r[3] > r[4] or r[4] > r[5] or not b or not ns.PROFS[b[1]]
		or r[8] < -1 or r[8] > 1 then broken = broken + 1 end
	b.seen = (b.seen or 0) + 1
end
case(n > 9000, true, "shipped Retail data has " .. n .. " recipes")
case(broken, 0, "every one of its rows is well formed")
local branches, wrong = 0, 0
for _, b in pairs(ns4.Branches) do
	branches = branches + 1
	if (b.seen or 0) ~= b[4] then wrong = wrong + 1 end
end
case(branches == 13 * 12 and wrong, 0, "twelve branches of thirteen professions, each with the number of its recipes")
wrong = 0
local taken, uses4 = {}, V.buildUses(ns4.Recipes)
for first, better in pairs(ns4.Qualities) do
	if not uses4[first] then wrong = wrong + 1 end
	for _, item in ipairs(better) do
		if taken[item] or uses4[item] or ns4.Qualities[item] then wrong = wrong + 1 end
		taken[item] = true
	end
end
case(wrong, 0, "recipes name a reagent by its lowest quality, and no quality belongs to two")
wrong = 0
for spell, before in pairs(ns4.RankBefore) do
	local steps, at = 0, before
	while at and steps < 10 do steps, at = steps + 1, ns4.RankBefore[at] end
	if steps > 4 or not ns4.Recipes[before] or ns4.Recipes[before][1] ~= ns4.Recipes[spell][1] then wrong = wrong + 1 end
end
case(wrong, 0, "a rank follows one of the same branch, and no chain goes in a circle")

local function loads(file, project)
	WOW_PROJECT_ID = project
	local other = {}
	assert(loadfile(dir .. "/Data/" .. file))("ReagentForever", other)
	return other.Recipes
end
case(loads("Forever.lua", 2) or loads("Forever.lua", 1), nil, "Forever data does not load on another client")
case(loads("Retail.lua", 2) or loads("Retail.lua", 18), nil, "nor Retail's")
WOW_PROJECT_ID = nil


print(bad == 0 and "ALL UNIT CASES PASS" or (bad .. " UNIT CASE(S) FAILED"))
if bad > 0 then error("unit cases failed") end
