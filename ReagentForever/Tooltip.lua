local ADDON, ns = ...
local L, T = ns.L, ns.T
local C, S, V = ns.Compat, ns.State, ns.Verdict

-- Turns a verdict into words: one headline, then one line per recipe. Used by the item tooltip, the loot
-- message and /rf check, so the three always agree.
local D = {}
ns.Describe = D

local MAX_LINES = 3
local MAX_ALL = 12 -- with Shift: some materials have more than a hundred recipes, which no screen holds

local STATE_COLOR = {
	[V.NOW] = { 0.25, 1.00, 0.25 },
	[V.TRAIN] = { 1.00, 0.82, 0.00 },
	[V.MAKE] = { 0.25, 1.00, 0.25 },
	[V.MISSING] = { 1.00, 0.82, 0.00 },
	[V.SOON] = { 1.00, 0.82, 0.00 },
	[V.LEARN] = { 0.60, 0.60, 0.60 },
	[V.OTHER] = { 0.60, 0.60, 0.60 },
}
D.STATE_COLOR = STATE_COLOR

-- The game's ready check marks: yes, not yet, no.
local YES, LATER, NO = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-Waiting",
	"Interface\\RaidFrame\\ReadyCheck-NotReady"
D.BADGE = {
	[V.NOW] = YES, [V.MAKE] = YES, [V.TRAIN] = LATER, [V.MISSING] = LATER, [V.SOON] = LATER,
	[V.LEARN] = LATER, [V.OTHER] = NO,
}

-- A picture inside a line of text; an icon's own frame is cut off.
function D.mark(file) return "|T" .. file .. ":14:14|t " end
function D.icon(file) return "|T" .. file .. ":14:14:0:0:64:64:5:59:5:59|t " end

local function profOf(entry)
	local p = S.profs[entry.skillLine]
	return ns.profName(entry.skillLine, p and p.name), p and p.rank or 0
end

-- The professions by name; of Retail's branches only the profession they belong to, once.
local function profList(lines)
	local names, seen = {}, {}
	for _, line in ipairs(lines) do
		local branch = ns.Branches and ns.Branches[line]
		local prof = branch and branch[1] or line
		if not seen[prof] then seen[prof], names[#names + 1] = true, ns.profName(prof) end
	end
	return table.concat(names, ", ")
end

-- Retail: a branch of one of your professions you have not learned yet.
local function unlearned(line)
	local p = S.profs[line]
	return p ~= nil and p.learned == false
end
D.NOT_LEARNED = { "öğrenilmedi", "not learned yet" }

-- Retail: your professions (with `item` the ones that use it) whose skills are not known yet, and what helps; nil when
-- there are none. Once is enough: State.lua remembers what the window showed.
function D.untold(item)
	local names = {}
	for _, name in pairs(S.unread) do names[#names + 1] = name end
	table.sort(names)
	if item then names = S.untold(item) or {} end
	if not names[1] then return nil end
	return T(L("Oyun şu mesleklerdeki becerini henüz söylemedi: ", "The game has not told your skill yet in: ")) ..
		table.concat(names, ", ") .. (names[2] and T(L(". Her birinin penceresini bir kez aç.", ". Open the window of each one once."))
			or T(L(". Meslek penceresini bir kez aç.", ". Open the profession window once.")))
end

function D.headline(verdict)
	local state, first = verdict.state, verdict.entries[1]
	if state == V.NOW then
		return T(L("Tut - beceri puanı kazandırır", "Keep - gives skill points"))
	elseif state == V.MAKE then
		local n = verdict.ready
		if n > 0 then
			return T(L("İşe yarar - elindekiyle " .. n .. " şey yapabilirsin",
				"Useful - you can make " .. n .. (n == 1 and " thing" or " things") .. " with what you hold"))
		end
		n = verdict.known
		return T(L("İşe yarar - bildiğin " .. n .. " tarifte kullanılıyor",
			"Useful - " .. n .. (n == 1 and " recipe you know uses it" or " recipes you know use it")))
	elseif state == V.TRAIN then
		local name, rank = profOf(first)
		return T(L("Tut - önce sonraki kademeyi öğren", "Keep - train the next rank first")) ..
			" (" .. name .. " " .. rank .. "/" .. S.profs[first.skillLine].max .. ")"
	elseif state == V.MISSING then
		return T(L("Tut - önce tarifi öğrenmelisin", "Keep - learn the recipe first"))
	elseif state == V.SOON and unlearned(first.skillLine) then
		local name = profOf(first)
		return T(L("Tut - önce şunu öğren: " .. name, "Keep - learn " .. name .. " first"))
	elseif state == V.SOON then
		local name, rank = profOf(first)
		return T(L("Tut - ", "Keep - ")) .. name .. " " .. first.learnAt ..
			T(L(" olunca işe yarar (şu an ", " makes it useful (now ")) .. rank .. ")"
	elseif state == V.LEARN then
		return T(L("Yalnız bilmediğin tariflerde kullanılıyor (", "Only for recipes you have not learned (")) .. #verdict.entries .. ")"
	elseif state == V.NONE then
		return ""
	end
	return T(L("Mesleklerinde kullanılmıyor: ", "Not used by your professions: ")) .. profList(verdict.otherProfs)
end

local COLOR_WORD = {
	orange = { "turuncu", "orange" }, yellow = { "sarı", "yellow" },
	green = { "yeşil", "green" }, grey = { "gri", "grey" },
}

-- "Tailoring: Bolt of Silk Cloth"
function D.recipe(entry)
	local p = S.profs[entry.skillLine]
	return (p and p.parentName or (profOf(entry))) .. ": " .. S.recipeName(entry.spell)
end

-- What the recipe brings you, and how many you can make with the materials you hold.
local function right(entry)
	local make = entry.crafts > 0 and ("|cff40ff40" .. T(L(entry.crafts .. " yapabilirsin", "can make " .. entry.crafts)) .. "|r")
	if entry.state == V.NOW then
		local w = COLOR_WORD[entry.color or "grey"]
		return ns.hex(entry.color) .. T(L(w[1], w[2])) .. " ~" .. math.floor(entry.chance * 100 + 0.5) .. "%|r" ..
			(make and (", " .. make) or "")
	elseif entry.state == V.TRAIN then
		return T(L("sonraki kademe gerek", "next rank needed")) .. (make and (", " .. make) or "")
	elseif entry.state == V.MAKE then
		return make or (ns.hex("grey") .. T(L("başka malzeme eksik", "other materials missing")) .. "|r")
	elseif entry.state == V.SOON then
		return T(L("beceri ", "skill ")) .. entry.learnAt
	end
	local s = T(L("tarif eksik", "recipe missing"))
	return entry.state == V.MISSING and s or (ns.hex("grey") .. s .. "|r")
end

D.right = right

-- A recipe's name in the colour the profession window gives it while it brings points, else white.
local function coloredName(entry)
	local name = S.recipeName(entry.spell)
	if entry.state == V.NOW or entry.state == V.TRAIN then return ns.hex(entry.color) .. name .. "|r" end
	if entry.state == V.LEARN then return ns.hex("grey") .. name .. "|r" end
	return "|cffffffff" .. name .. "|r"
end

local function classColored(name, class)
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	return c and c.colorStr and ("|c" .. c.colorStr .. name .. "|r") or name
end
D.classColored = classColored

-- When a recipe with a cooldown can be made again, as S.readyAt has it.
function D.ready(at)
	if not at then return ns.hex("grey") .. T(L("meslek penceresini bir kez aç", "open the profession window once")) .. "|r" end
	if at == 0 then return "|cff40ff40" .. T(L("hazır", "ready")) .. "|r" end
	local span = ns.Parser.span(at - C.serverTime())
	return "|cffffd100" .. T(L(span .. " kaldı", span .. " left")) .. "|r"
end

local COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t "

-- An amount with the game's coins, each number before its own: "1 88". money: the same as an estimate, "~1 88".
local COINS = { "Gold", "Silver", "Copper" }
local function coins(copper)
	local out = {}
	for i, n in ipairs({ ns.Parser.coins(copper) }) do
		if n > 0 or i == 3 and not out[1] then out[#out + 1] = n .. "|TInterface\\MoneyFrame\\UI-" .. COINS[i] .. "Icon:12:12:1:0|t" end
	end
	return table.concat(out, " ")
end
function D.money(copper) return "~" .. coins(copper) end

-- Where a price is from, as S.price and S.sale have it.
local WHERE = {
	vendor = { "satıcı", "vendor" }, auction = { "açık artırma", "auction house" },
	estimate = { "tahmini pazar", "market estimate" }, craft = { "kendin yaparsan", "made by you" },
}
function D.where(how) return T(L(WHERE[how][1], WHERE[how][2])) end

-- What a recipe is to someone who levels the profession: { { what, its value }, ... }: the skill it needs, what a craft
-- costs, the chance of a point, what a point costs, and what the product brings at most. Without prices (Retail with no
-- addon that has them) only the first and the third.
function D.facts(spell)
	local e, r, out = S.recipe(spell), ns.Recipes[spell], {}
	local function add(tr, en, value) out[#out + 1] = { T(L(tr, en)), value } end
	local p = S.profs[e.line]
	local rank = p and p.rank or 0
	add("Gereken beceri", "Skill needed", (rank >= e.learnAt and "|cff40ff40" or "|cffff6060") .. ns.profName(e.line, p and p.name) .. " " .. e.learnAt .. "|r" ..
		(rank < e.learnAt and T(L(", sende ", ", you have ")) .. rank or ""))
	local price = not e.known and S.recipePrice(spell)
	if price then add("Tarifin satıcıdaki fiyatı", "Its vendor asks for the recipe", D.money(price)) end

	local cost, unknown = S.cost(spell)
	if S.priced() then
		add("Üretim tutarı (tahmini)", "Craft cost (est.)", cost and D.money(cost)
			or "|cff9d9d9d" .. T(L("bilinmiyor, fiyatı olmayan: ", "not known, no price for: ")) .. S.itemName(unknown) .. "|r")
	end
	local chance = e.points and V.chance(r, math.max(rank, e.learnAt)) or 0 -- from the skill it needs on, when yours is lower
	if chance > 0 then
		add("Puan ihtimali (tahmini)", "Skill-up chance (est.)", ns.hex(V.color(r, math.max(rank, e.learnAt))) .. "~" .. math.floor(chance * 100 + 0.5) .. "%|r")
		if cost and S.priced() then add("Bir puanın tutarı (tahmini)", "Cost of a skill point (est.)", D.money(cost / chance)) end
	else
		add("Puan ihtimali (tahmini)", "Skill-up chance (est.)", "|cff9d9d9d" .. T(L("puan vermez", "no points")) .. "|r")
	end
	local sale, how = S.sale(spell)
	if cost and sale and S.priced() then
		local profit = sale - cost
		add("En iyi kâr (tahmini)", "Best profit (est.)", (profit >= 0 and "|cff40ff40+" or "|cffff6060-") .. coins(profit) .. "|r  |cff9d9d9d" .. D.where(how) .. "|r")
	end
	return out
end

-- The first `n` recipes of the verdict. When they are all ones that bring no points, the last place goes to the best one
-- that would.
local function pick(entries, n)
	local out = {}
	for i = 1, n do out[i] = entries[i] end
	if n > 1 and out[1].state == V.MAKE and out[n].state == V.MAKE then
		for i = n + 1, #entries do
			if entries[i].points then out[n] = entries[i]; break end
		end
	end
	return out
end

-- lines(verdict, item, all) -> { { left, right }, ... }: under each of your professions its recipes (three in all,
-- with `all` up to MAX_ALL, the best first) and where a missing one comes from, when the ones with a cooldown can be made
-- (by your other characters when you know none, or with `all`), what your routes take of it, how many you hold, whether
-- vendors sell it, and your other characters it is useful for when it brings you no points (or with `all`).
function D.lines(verdict, item, all)
	local out = {}
	local function add(left, right) out[#out + 1] = { left = left, right = right } end
	local entries = verdict.entries
	local shown = math.min(all and MAX_ALL or MAX_LINES, #entries)
	local order, groups = {}, {}
	for _, e in ipairs(pick(entries, shown)) do
		if not groups[e.skillLine] then
			groups[e.skillLine] = {}
			order[#order + 1] = e.skillLine
		end
		table.insert(groups[e.skillLine], e)
	end
	for _, line in ipairs(order) do
		local p = S.profs[line]
		add(D.icon(p.icon or C.NO_ICON) .. "|cffffd100" .. ns.profName(line, p.name) .. "|r", unlearned(line)
			and ns.hex("grey") .. T(L(D.NOT_LEARNED[1], D.NOT_LEARNED[2])) .. "|r" or "|cffffd100" .. p.rank .. "/" .. p.max .. "|r")
		for _, e in ipairs(groups[line]) do
			add("   " .. D.icon(S.recipeIcon(e.spell)) .. coloredName(e) .. (e.count > 1 and (" x" .. e.count) or ""), right(e))
			if (e.state == V.MISSING or e.state == V.LEARN) and (all or e == entries[1]) then add("      |cff9d9d9d" .. S.sourceText(e.spell) .. "|r") end
		end
	end

	local timed, wait = S.timedWith(item), ns.hex("grey") .. T(L(" (bekleme süresi)", " (cooldown)")) .. "|r"
	for _, spell in ipairs(timed) do
		add(D.icon(S.recipeIcon(spell)) .. S.recipeName(spell) .. wait, D.ready(S.readyAt(spell)))
	end
	for i, row in ipairs((all or #timed == 0) and S.altCooldowns(item) or {}) do
		if i > (all and 10 or MAX_LINES) then break end
		add(classColored(row.name, row.class) .. ": " .. S.recipeName(row.spell) .. wait, D.ready(row.at))
	end

	local have, bags = S.held(item)
	local needs = S.routeNeeds(item)
	for _, n in ipairs(needs) do
		local p = S.profs[n.line]
		add(T(L("Rotan için: ", "For your route: ")) .. ns.profName(n.line, p.name) .. " " .. n.target,
			(have >= n.need and "|cff40ff40" or "|cffff6060") .. have .. "/" .. n.need .. "|r")
	end
	for _, k in ipairs(S.keepFor(item)) do
		local p = S.profs[k.line]
		add("|cffffd100" .. T(L("Satma: ", "Keep: ")) .. "|r" .. ns.profName(k.line, p.name) .. " " .. k.from .. "+", "x" .. k.need)
	end
	if #needs == 0 and #entries > 0 and not C.countsShown() then
		add(T(L("Sende", "You have")), bags .. (have > bags and (T(L(", bankada ", ", in the bank ")) .. (have - bags)) or ""))
	end
	if #entries > 0 and ns.VendorGoods and ns.VendorGoods[item] then
		add(COIN .. T(L("Satıcılar satar, biriktirmen gerekmez", "Vendors sell it: no need to save it up")))
	end

	if all and #entries > 0 and #verdict.otherProfs > 0 then
		add(T(L("Diğer meslekler: ", "Other professions: ")) .. profList(verdict.otherProfs))
	end
	if all or not verdict.points then
		local alts, left = S.altsFor(item), all and 10 or MAX_LINES
		for _, a in ipairs(alts) do
			if left > 0 and (all or a.useful) then
				left = left - 1
				local when = a.useful and (a.from > a.rank and T(L(", " .. a.from .. " olunca işine yarar", ", useful at " .. a.from))
					or T(L(", işine yarar", ", can use it"))) or ""
				add(classColored(a.name, a.class), (a.useful and "|cff40ff40" or ns.hex("grey")) .. ns.profName(a.line) .. " " ..
					a.rank .. when .. "|r")
			end
		end
	end
	if shown < #entries then
		local more = #entries - shown
		add("|cff9d9d9d" .. T(all and L("ve " .. more .. " tarif daha", "and " .. more .. " more recipes")
			or L("Shift: " .. more .. " tarif daha", "Shift: " .. more .. " more recipes")) .. "|r")
	end
	return out
end

-- ---------------------------------------------------------------------------------------------

local Tip = {}
ns.Tooltip = Tip

local last -- the material the game's main tooltip showed last

local function fill(tooltip, item)
	if tooltip == GameTooltip then last = nil end
	local db = ns.Core.db()
	if not (db and db.enabled and db.tooltip) then return end
	if InCombatLockdown and InCombatLockdown() then return end
	local verdict = S.judge(item)
	if not verdict then
		local s = D.untold(item)
		if s then
			tooltip:AddLine(" ")
			tooltip:AddLine("|cff69ccf0Reagent Forever|r")
			tooltip:AddLine(s, 1, 0.82, 0, true)
		end
		return
	end
	local c = STATE_COLOR[verdict.state] or STATE_COLOR[V.OTHER]
	if tooltip == GameTooltip then last = item end
	tooltip:AddLine(" ") -- the Forever addons' own block, as Bag Forever's counts
	tooltip:AddLine("|cff69ccf0Reagent Forever|r")
	tooltip:AddLine(D.mark(D.BADGE[verdict.state] or NO) .. D.headline(verdict), c[1], c[2], c[3], true)
	local shift = C.shiftDown()
	local lines = D.lines(verdict, item, shift)
	for i = 1, #lines do
		local line = lines[i]
		if line.right then
			tooltip:AddDoubleLine(line.left, line.right, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9)
		else
			tooltip:AddLine(line.left, 0.7, 0.7, 0.7, true)
		end
	end
	if shift and db.click and #verdict.entries > 0 then
		tooltip:AddLine(T(C.isRetail and L("Ctrl + tık: tarifleri", "Ctrl + click: its recipes")
			or L("Ctrl + tık: tarifleri, Ctrl + sağ tık: rotası", "Ctrl + click: its recipes, Ctrl + right click: its route")),
			0.62, 0.62, 0.62, true)
	end
end

-- Shift over a material shows all of its recipes at once, and letting go the short list again.
function Tip.shift(key)
	if not last or (key ~= "LSHIFT" and key ~= "RSHIFT") or (InCombatLockdown and InCombatLockdown()) then return end
	local owner = GameTooltip.GetOwner and GameTooltip:GetOwner()
	if type(owner) == "table" and owner.reagentTip and GameTooltip:IsShown() then
		owner.reagentTip(owner) -- a row of our own window, which says more under the item
	else
		C.refillTooltip(GameTooltip, last)
	end
end

function Tip.install()
	return C.hookItemTooltip(fill)
end
