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
plan = P.plan(171, 1, 80, R, { known = function(s) return s == 1 end, learnable = function(s) return s == 3 and "vendor" or s == 2 and "trainer" or nil end })
case(plan.reached, 80, "with a recipe a vendor sells the route goes on")
case(plan.steps[#plan.steps].spell == 3 and plan.steps[#plan.steps].how, "vendor", "and says how to learn it")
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
WOW_PROJECT_ID = 2
local ns3 = {}
assert(loadfile(dir .. "/Data/Forever.lua"))("ReagentForever", ns3)
case(ns3.Recipes, nil, "Forever data does not load on another client")
WOW_PROJECT_ID = nil


print(bad == 0 and "ALL UNIT CASES PASS" or (bad .. " UNIT CASE(S) FAILED"))
if bad > 0 then error("unit cases failed") end
