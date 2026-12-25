local ADDON, ns = ...

-- The window (/rf), the Forever addons' own: the game's portrait frame with the logo and the version in its title, and
-- the game's tabs. Materials: what is in your bags and your bank and what it is good for. Route: what to craft in each of
-- your professions up to 300, with the cheapest recipes or the fewest materials, shopping lists for it, and what every
-- profession costs. Recipes: all of them, what you can make now first, with where a missing one comes from, and filters.
-- Cooldowns: the recipes that have one, of all your characters. Settings. A click on a material shows everything that is
-- made of it, or searches for it while the auction house is open; on a recipe you know, opens it in the game's profession
-- window; on a missing one, or a right click on any, what it costs and brings, where it is learned and
-- what it takes; and there on a vendor, a trainer, a
-- quest or a creature, puts a pin on the map. Every picture is the game's own. No secure frames, so nothing here is
-- restricted in combat. Esc closes it. On Retail there are no routes, no cooldowns and no places on the map; a profession
-- shows one of its branches (Outland Tailoring), chosen from a menu on the Recipes page.
local UI = {}
ns.UI = UI

local L, T = ns.L, ns.T
local C, S, V, D = ns.Compat, ns.State, ns.Verdict, ns.Describe
local F = V.F

local LOGO = "Interface\\AddOns\\ReagentForever\\Media\\Logo"
local W, H = 610, 560
local PAGE_W, PAGE_H = W - 2 * 12 - 2 * 10, H - 86 - 14 - 2 * 10
local LIST_W = PAGE_W - 24 -- the scroll bar's place on the right
local GOLD, WHITE, GREY = { 1, 0.82, 0 }, { 1, 1, 1 }, { 0.62, 0.62, 0.62 }
local BAR = "Interface\\TargetingFrame\\UI-StatusBar"
local ROW_LIGHT, ICON_LIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight", "Interface\\Buttons\\ButtonHilight-Square"
local BOX = { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } }

local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local win
local selected      -- skill line of the profession on the Route and the Recipes page; on Retail of its branch
local branchOf = {} -- Retail: [profession] = the branch of it that was chosen
local controls = {} -- the controls of the Settings page, each with a refresh of its own
local words = {}    -- what the Recipes page searches for, folded
local trail = {}    -- what is open over the page, the one in sight last: { item = id }, { spell = id }, { shop = skill line, to = as
                    -- S.shopping has it }, { guide = skill line } or { compare = true }

local function db() return ns.Core.db() end

-- ---------------------------------------------------------------------------------------------
-- What the pages show, without any frame (the test harness checks these too)

-- The materials in your bags and your bank: { { item, count = in the bags, bank, verdict, name }, ... }, best first.
local NO_VERDICT = { state = V.NONE, entries = {}, otherProfs = {} }
function UI.materials()
	local out = {}
	if not S.ready() then return out end
	local bags = S.bags()
	for item in pairs(S.uses) do
		local n = bags[item] or 0
		local all, carried = S.held(item)
		local bank = math.max(all - carried, 0)
		local holds = n > 0 or bank > 0
		local verdict = holds and S.judge(item)
		local untold = holds and not verdict and S.untold(item) or nil
		if verdict or untold then
			out[#out + 1] = { item = item, count = n, bank = bank, verdict = verdict or NO_VERDICT, untold = untold, name = S.itemName(item) }
		end
	end
	table.sort(out, function(a, b)
		if a.verdict.state ~= b.verdict.state then return a.verdict.state > b.verdict.state end
		if (a.count > 0) ~= (b.count > 0) then return a.count > 0 end
		if a.name ~= b.name then return a.name < b.name end
		return a.item < b.item
	end)
	return out
end

-- Retail: the branch a profession shows, the chosen one or else the newest you have learned; only one with recipes.
local function shownBranch(prof)
	if S.profs[branchOf[prof] or 0] then return branchOf[prof] end
	for _, line in ipairs(C.branchesOf(prof)) do
		if S.profs[line] and S.profs[line].learned and ns.Branches[line][4] > 0 then return line end
	end
end

-- The character's crafting professions, sorted by name; with `route` only those a route can be made for. On Retail each
-- with the branch it shows; with `every` all of their branches instead, the newest first.
function UI.professions(route, every)
	local has, out = {}, {}
	for _, r in pairs(ns.Recipes or {}) do has[r[F.SKILL]] = true end
	for line, p in pairs(S.profs) do
		if has[line] and not ns.GATHERING[p.parent or line] and not (route and ns.NO_ROUTE[line])
			and (every or not p.parent or line == shownBranch(p.parent)) then
			local name = not every and p.parent and ns.profName(p.parent, p.parentName) or ns.profName(line, p.name)
			out[#out + 1] = { line = line, name = name, rank = p.rank, max = p.max, icon = p.icon, learned = p.learned,
				sort = p.parent and every and string.format("%s %02d", p.parentName or p.parent, ns.Branches[line][2]) or name }
		end
	end
	table.sort(out, function(a, b) return a.sort < b.sort end)
	return out
end

-- Shows that profession, or that branch of one.
local function turnTo(line)
	selected = line
	local p = S.profs[line]
	if p and p.parent then branchOf[p.parent] = line end
end

-- Recipes (S.recipe) by what you can do with them: { ready = you can make it now, lacking = you know it, materials are
-- missing, now = not learned, your skill is enough, later = it is not yet }, each with the best first: the one with the
-- cheapest point when they have it (perPoint), else the one with the best chance of one.
function UI.split(entries)
	local out = { ready = {}, lacking = {}, now = {}, later = {} }
	for _, e in ipairs(entries) do
		table.insert(e.known and (e.crafts > 0 and out.ready or out.lacking) or e.state == V.SOON and out.later or out.now, e)
	end
	local function best(a, b)
		if a.perPoint ~= b.perPoint then return (a.perPoint or math.huge) < (b.perPoint or math.huge) end
		if a.chance ~= b.chance then return a.chance > b.chance end
		if a.order ~= b.order then return (a.order or 0) < (b.order or 0) end
		if a.learnAt ~= b.learnAt then return a.learnAt > b.learnAt end
		return a.spell < b.spell
	end
	table.sort(out.ready, best)
	table.sort(out.lacking, best)
	table.sort(out.now, best)
	table.sort(out.later, function(a, b)
		if a.learnAt ~= b.learnAt then return a.learnAt < b.learnAt end
		return best(a, b)
	end)
	return out
end

-- Every recipe of a profession.
local function allOf(line)
	local out = {}
	for _, spell in ipairs(ns.Planner.recipesOf(ns.Recipes, line)) do
		if not S.skip(spell, C.recipeKnown(spell)) then out[#out + 1] = S.recipe(spell) end
	end
	return out
end

-- The recipes of a profession as the search and the buttons of the Recipes page want them, split as above; counts = {
-- [button] = how many a click on it would list, next to what else is chosen }; shown = how many are listed.
-- Sources and your zone are about recipes you miss: choosing one lists only those (see choose). Recipes without a known
-- source are listed when they are asked for: by their button or by a search.
function UI.recipes(line)
	local show, all, listed, zone = db().show, allOf(line), {}, C.zone()
	local counts = { all = 0, known = 0, missing = 0, points = 0, mats = 0, here = 0 }
	local from, points = false, false
	for _, kind in ipairs(S.KINDS) do
		counts[kind] = 0
		from = from or show[kind]
	end
	for _, e in ipairs(all) do points = points or show.points and e.points end -- at 300 none gives any: nothing to choose
	local function fits(d)
		local n = d.npc and ns.Npcs[d.npc]
		if show.here then return n ~= nil and n[3] == zone end
		local said = ns.Parser.fold(d[1] .. " " .. (n and n[1] or ""))
		for _, word in ipairs(words) do if said:find(word, 1, true) then return true end end
		return false
	end

	for _, e in ipairs(all) do
		if ns.Parser.hasAll(#words > 0 and S.searchText(e.spell) or "", words) then
			local p, m = e.points or not points, e.crafts > 0 or not show.mats
			local kinds = not e.known and S.sourceKinds(e.spell) or {}
			local near = not e.known and zone and S.sourceKinds(e.spell, zone) or {}
			local hidden = kinds.other and #words == 0 and not C.isRetail -- there it is a source like the others
			local from_here = show.here and near or kinds
			local chosen = not from
			for i, kind in ipairs(S.KINDS) do
				if from_here[kind] and (not from or show[kind]) then chosen, e.order = true, e.order or i end
				if from_here[kind] and p and m then counts[kind] = counts[kind] + 1 end
			end
			local missing = not e.known and chosen and (not show.here or next(near) ~= nil) and (not hidden or show.other)
			if p and m then
				if not hidden then counts.all = counts.all + 1 end
				if e.known then counts.known = counts.known + 1 end
				if missing then counts.missing = counts.missing + 1 end
				for kind in pairs(near) do
					if not from or show[kind] then counts.here = counts.here + 1 break end
				end
			end
			local view = show.view
			if view == "known" and e.known or view == "missing" and missing or view ~= "known" and view ~= "missing" and not hidden then
				if m and e.points then counts.points = counts.points + 1 end
				if p and e.crafts > 0 then counts.mats = counts.mats + 1 end
				if p and m then
					e.from, e.fits = from and show or nil, (show.here or #words > 0) and fits or nil
					if show.points and points and e.chance > 0 and S.priced() then
						e.perPoint = S.pointCost(e.spell, e.chance)
					end
					listed[#listed + 1] = e
				end
			end
		end
	end
	local out = UI.split(listed)
	out.counts, out.shown = counts, #listed
	return out
end

-- A click on a button of the Recipes page. A source: only that one, again: none; with `add` beside the others.
local WHERE = { here = true } -- the buttons about recipes you miss
for _, kind in ipairs(S.KINDS) do WHERE[kind] = true end
local before -- the view that choosing the first of those left
function UI.choose(key, add)
	local show = db().show
	if WHERE[key] then
		local on = not show[key]
		if key ~= "here" and not add then
			for _, kind in ipairs(S.KINDS) do
				if kind ~= key and show[kind] then show[kind], on = false, true end
			end
		end
		show[key] = on
		local any = false
		for k in pairs(WHERE) do any = any or show[k] end
		if any and show.view ~= "missing" then
			before, show.view = show.view, "missing"
		elseif not any and before then
			show.view, before = before, nil
		end
	elseif key == "points" or key == "mats" then
		show[key] = not show[key]
	else
		show.view, before = key, nil
		if key ~= "missing" then for k in pairs(WHERE) do show[k] = false end end
	end
end

-- Is anything chosen? clear: not any more.
function UI.chosen(clear)
	local show, any = db().show, #words > 0
	for key, v in pairs(ns.DEFAULTS.show) do
		any = any or show[key] ~= v
		if clear then show[key] = v end
	end
	if clear then before, words = nil, {} end
	return any
end

-- The recipes of your professions that use the material.
function UI.usesOf(item)
	local out = {}
	for _, spell in ipairs(S.uses[item] or {}) do
		if S.ranks[ns.Recipes[spell][F.SKILL]] and not S.skip(spell, C.recipeKnown(spell)) then out[#out + 1] = S.recipe(spell) end
	end
	return out
end

-- ---------------------------------------------------------------------------------------------
-- Parts

local function text(parent, object, color, justify, width)
	local f = parent:CreateFontString(nil, "OVERLAY")
	f:SetFontObject(object)
	if color then f:SetTextColor(color[1], color[2], color[3]) end
	f:SetJustifyH(justify or "LEFT")
	if width then f:SetWidth(width) end
	return f
end

local function oneLine(f)
	if f.SetWordWrap then f:SetWordWrap(false) end
	return f
end

local function light(b, file)
	local t = b:CreateTexture(nil, "HIGHLIGHT")
	t:SetTexture(file)
	t:SetBlendMode("ADD")
	t:SetAllPoints(b)
	return t
end

local function picture(parent, size)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetSize(size, size)
	t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	return t
end

local function button(parent, x, y, w, label, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	b:SetText(T(label or ""))
	b:SetScript("OnClick", onClick)
	return b
end

local function hideTip() GameTooltip:Hide() end

local function tooltip(f, title, ...)
	local lines = { ... }
	f:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(T(title), 1, 0.82, 0)
		for _, s in ipairs(lines) do GameTooltip:AddLine(T(s), 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", hideTip)
end

-- The game's tooltip of the item (with our lines in it) or of the spell, and what else to say under it: a string is
-- what a click does, a table is { left, right }.
local function gameTip(owner, item, spell, ...)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	owner.reagentTip = owner:GetScript("OnEnter") -- for Shift (Tooltip.lua)
	if item and item > 0 and GameTooltip.SetItemByID then
		GameTooltip:SetItemByID(item)
	elseif spell and GameTooltip.SetSpellByID then
		GameTooltip:SetSpellByID(spell)
	end
	for _, s in ipairs({ ... }) do
		if type(s) == "string" then
			GameTooltip:AddLine(T(s), 0.25, 1, 0.25, true)
		elseif s[2] then
			GameTooltip:AddDoubleLine(s[1], s[2], 1, 1, 1, 1, 1, 1)
		else
			GameTooltip:AddLine(s[1], 1, 1, 1, true)
		end
	end
	GameTooltip:Show()
end

local function openRecipe(spell)
	if not spell then return end
	if InCombatLockdown and InCombatLockdown() then
		ns.Print(L("Savaşta meslek penceresi açılmaz.", "The profession window does not open in combat."))
	else
		local r = ns.Recipes[spell]
		C.openRecipe(spell, r and r[F.SKILL])
	end
end

local CLICK = { "Tıkla: meslek penceresinde aç", "Click: open it in the profession window" }
local CLICK_MISSING = { "Tıkla: nereden öğrenilir, neler ister", "Click: where to learn it and what it takes" }
local CLICK_FACTS = { "Sağ tık: tutarı, kaynağı, malzemeleri", "Right click: its cost, source and materials" }
local CLICK_ITEM = { "Tıkla: bununla neler yapılır", "Click: what is made of it" }
local CLICK_SEARCH = { "Tıkla: açık artırmada ara, sağ tık: bununla neler yapılır", "Click: search the auction house for it, right click: what is made of it" }
local CLICK_LINK = { "Shift + tık: bağlantısını sohbete ya da arama kutusuna koy", "Shift + click: link it in chat or in a search box" }

-- Links the item where a line is written, or searches the auction house for it.
local function linkOrSearch(item)
	local name, itemLink = C.itemName(item), C.itemLink(item)
	if not (name and itemLink) then
		ns.Print(L("Oyun bu eşyayı henüz yüklemedi. Birazdan yeniden dene.", "The game has not loaded this item yet. Try again in a moment."))
	elseif not (C.linkTo(itemLink) or C.searchFor({ { name } })) then
		ns.Print(C.auctionOpen() and L("Önce açık artırmanın Satın Al sekmesini aç.", "Open the auction house's Buy tab first.")
			or L("Önce sohbette bir satır yazmaya başla ya da açık artırmayı aç.", "Start a line in chat or open the auction house first."))
	end
end
-- A click on a material. Shift links it like the items in your bags. One that you need (`wanted`) is searched for with a
-- plain click while the auction house is open. Everything else opens its page.
local function clickMaterial(item, mouse, wanted)
	if C.linkClick() or wanted and mouse ~= "RightButton" and C.auctionOpen() then return linkOrSearch(item) end
	if not UI.isShown() then UI.show() end
	UI.open({ item = item })
end
UI.clickMaterial = clickMaterial
-- The item that teaches a recipe you miss, if others can sell it to you: the cheapest one of your auction house first.
local function planOf(spell)
	local _, item = S.recipeAtAuction(spell)
	if item or C.isRetail then return item end
	for _, id in ipairs(ns.Recipes[spell][F.ITEMS]) do if C.tradeable(id) then return id end end
end
local function linkRecipe(spell, missing) -- its plan, or what it makes
	local made = ns.Recipes[spell][F.MADE]
	local item = missing and planOf(spell) or made > 0 and made
	if item then linkOrSearch(item) end
end
local function materialTip(owner, item, wanted, ...)
	local click = wanted and C.auctionOpen() and CLICK_SEARCH or CLICK_ITEM
	local lines = { ... }
	lines[#lines + 1] = L(click[1], click[2])
	lines[#lines + 1] = L(CLICK_LINK[1], CLICK_LINK[2])
	gameTip(owner, item, nil, unpack(lines))
end
UI.materialTip = materialTip

-- How a source of recipes is called and which of the game's pictures stands for it.
local KIND = {
	trainer = { "Eğitmen", "Trainer", "Interface\\Icons\\INV_Misc_Book_09" },
	vendor = { "Satıcı", "Vendor", "Interface\\MoneyFrame\\UI-GoldIcon" },
	quest = { "Görev", "Quest", "Interface\\GossipFrame\\AvailableQuestIcon" },
	drop = { "Düşen", "Drop", "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
	other = { "Diğer", "Other", C.NO_ICON },
}
local function kindMark(kind) return "|T" .. KIND[kind][3] .. ":13:13|t " end

-- The game's tooltip for a recipe, with what it costs and brings, and every place a missing one comes from.
local function recipeTip(owner, spell, missing, use, about) -- about: a line before the others
	local lines = { { " " }, about and { about } or nil }
	for _, fact in ipairs(D.facts(spell)) do lines[#lines + 1] = { "|cffffd100" .. fact[1] .. "|r", fact[2] } end
	if missing then
		lines[#lines + 1] = { " " }
		for _, s in ipairs(S.sources(spell)) do
			lines[#lines + 1] = { kindMark(s.kind) .. "|cffffd100" .. (s.title or s.text) .. "|r" }
			for _, d in ipairs((s.title or #s.details > 1) and s.details or {}) do lines[#lines + 1] = { "    " .. d[1], d[2] or " " } end
		end
	end
	local click = missing and CLICK_MISSING or CLICK
	lines[#lines + 1] = use or L(click[1], click[2])
	if use or not missing then lines[#lines + 1] = L(CLICK_FACTS[1], CLICK_FACTS[2]) end
	if missing and planOf(spell) then
		lines[#lines + 1] = L("Shift + tık: tarifin bağlantısını sohbete ya da arama kutusuna koy", "Shift + click: link the recipe in chat or in a search box")
	end
	gameTip(owner, ns.Recipes[spell][F.MADE], spell, unpack(lines))
end

UI.openRecipe, UI.recipeTip = openRecipe, recipeTip

-- A scrolling list, `top` below the page's top. start() begins a new fill, add(kind, fill, arg) puts a row of that kind
-- under the others, finish() shows them. Only the rows in sight exist: `makers[kind](child)` makes one when there is
-- none left to use again, and fill(row, arg) writes it. A kind's height is HEIGHT[kind].
local HEIGHT = { heading = 24, note = 34, line = 17, place = 20, material = 38, recipe = 66, cooldown = 66, fact = 19, bar = 42,
	action = 32, profession = 38, other = 18, head = 16, choice = 18, section = 30, step = 24, opened = 56, hint = 20 }
local lists = 0
local function scrollList(parent, top, makers)
	lists = lists + 1
	local scroll = CreateFrame("ScrollFrame", "ReagentForeverScroll" .. lists, parent, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -top)
	scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -24, 0)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(LIST_W, 10)
	scroll:SetScrollChild(child)
	local list = { scroll = scroll, entries = {}, rows = {} } -- entries: all of them; rows: the ones in sight
	local pools, y, from, to = {}, 0, nil, nil
	for kind in pairs(makers) do pools[kind] = {} end

	local function paint(again)
		local at = scroll:GetVerticalScroll() or 0
		local first, last
		for i, e in ipairs(list.entries) do
			if e.y + HEIGHT[e.kind] > at and e.y < at + PAGE_H - top then first, last = first or i, i end
		end
		if not again and first == from and last == to then return end
		from, to = first, last
		list.rows = {}
		local used = {}
		for i = first or 1, last or 0 do
			local e = list.entries[i]
			used[e.kind] = (used[e.kind] or 0) + 1
			local row = pools[e.kind][used[e.kind]]
			if not row then
				row = makers[e.kind](child)
				row.kind = e.kind
				pools[e.kind][used[e.kind]] = row
			end
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -e.y)
			row.plan = nil
			e.fill(row, e.arg)
			row:Show()
			list.rows[#list.rows + 1] = row
		end
		for kind, pool in pairs(pools) do
			for i = (used[kind] or 0) + 1, #pool do pool[i]:Hide() end
		end
	end
	scroll:HookScript("OnVerticalScroll", function()
		hideTip()
		paint()
	end)

	function list.start() list.entries, y = {}, 0 end
	function list.add(kind, fill, arg)
		assert(makers[kind], kind) -- also for a row that is not in sight
		list.entries[#list.entries + 1] = { kind = kind, fill = fill, arg = arg, y = y }
		y = y + HEIGHT[kind]
	end
	local function write(row, s) row.text:SetText(s) end
	function list.text(kind, s) list.add(kind, write, s) end
	function list.finish()
		child:SetHeight(math.max(y, 1))
		paint(true)
	end
	function list.toTop() scroll:SetVerticalScroll(0) end
	return list
end

local function headingRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.heading)
	r.text = text(r, GameFontNormal, GOLD)
	r.text:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 4, 5)
	return r
end

-- A part of a page: its name over a line of the game's own.
local function sectionRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.section)
	r.text = oneLine(text(r, GameFontNormalLarge, GOLD, "LEFT", LIST_W - 8))
	r.text:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 4, 7)
	r.rule = r:CreateTexture(nil, "ARTWORK")
	r.rule:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
	r.rule:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 2, 0)
	r.rule:SetSize(LIST_W - 8, 6)
	return r
end

-- Retail: the game has not told the skills of these professions yet.
local function unreadNote(list, item)
	local s = D.untold(item)
	if s then list.text("note", "|cffffd100" .. s .. "|r") end
	return s ~= nil
end

local function noteRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.note)
	r.text = text(r, GameFontHighlightSmall, GREY, "LEFT", LIST_W - 8)
	r.text:SetPoint("LEFT", r, "LEFT", 4, 0)
	return r
end

-- A line of small text with something at its right edge.
local function lineRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.line)
	r.text = oneLine(text(r, GameFontHighlightSmall, nil, "LEFT", LIST_W - 130))
	r.text:SetPoint("LEFT", r, "LEFT", 6, 0)
	r.right = oneLine(text(r, GameFontHighlightSmall, nil, "RIGHT", 116))
	r.right:SetPoint("RIGHT", r, "RIGHT", -4, 0)
	return r
end
local function fillLine(r, d)
	r.text:SetText(d[1])
	r.right:SetText(d[2] or "")
end

-- A heading with buttons at its right edge: fill it with { text, { { label, width, onClick, enabled, tip, ... }, ... } }.
local function actionRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.action)
	r.text = oneLine(text(r, GameFontNormal))
	r.text:SetPoint("LEFT", r, "LEFT", 4, 0)
	r.buttons = {}
	return r
end
local function fillAction(r, d)
	r.text:SetText(d[1])
	local x = LIST_W
	for i = math.max(#d[2], #r.buttons), 1, -1 do
		local a, b = d[2][i], r.buttons[i]
		if a then
			if not b then
				b = button(r, 0, 0, 10, nil, function(self) self.action[3]() end)
				if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end -- the tip says why it is
				b:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:AddLine(T(self.action[1]), 1, 0.82, 0)
					for j = 5, #self.action do GameTooltip:AddLine(T(self.action[j]), 1, 1, 1, true) end
					GameTooltip:Show()
				end)
				b:SetScript("OnLeave", hideTip)
				r.buttons[i] = b
			end
			x = x - a[2]
			b.action = a
			b:ClearAllPoints()
			b:SetPoint("LEFT", r, "LEFT", x, 0)
			b:SetSize(a[2], 22)
			b:SetText(T(a[1]))
			b:SetEnabled(a[4] and true or false)
			b:Show()
			x = x - 4
		elseif b then
			b:Hide()
		end
	end
	r.text:SetWidth(x - 8)
end

-- What something is, and its value next to it (D.facts).
local FACT_W = 236
local function factRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.fact)
	r.text = oneLine(text(r, GameFontHighlight, GREY, "LEFT", FACT_W))
	r.text:SetPoint("LEFT", r, "LEFT", 6, 0)
	r.right = oneLine(text(r, GameFontHighlight, nil, "LEFT", LIST_W - FACT_W - 16))
	r.right:SetPoint("LEFT", r, "LEFT", FACT_W + 12, 0)
	return r
end

-- The map lies under the window. While the two cover each other the window is away; it comes back as it was when the
-- map closes, a frame later, or the Esc that closed the map would close it too.
local away, hooked -- away: the trail to come back to
local function apart(a, b)
	local ka, kb = a:GetEffectiveScale() or 1, b:GetEffectiveScale() or 1
	local al, ar, at, ab, bl, br, bt, bb = a:GetLeft(), a:GetRight(), a:GetTop(), a:GetBottom(), b:GetLeft(), b:GetRight(), b:GetTop(), b:GetBottom()
	if not (al and ar and at and ab and bl and br and bt and bb) then return false end
	return ar * ka <= bl * kb or br * kb <= al * ka or at * ka <= bb * kb or bt * kb <= ab * ka
end
local function stepAside()
	local map = WorldMapFrame
	if not (map and map:IsShown() and win:IsShown()) or apart(win, map) then return end
	if not hooked then
		hooked = true
		map:HookScript("OnHide", function()
			C_Timer.After(0, function()
				local back = away
				if not back or map:IsShown() then return end
				away = nil
				win:Show()
				trail = back -- the page starts anew when it is shown
				UI.refresh()
			end)
		end)
	end
	away = trail
	win:Hide()
end

-- A line for someone the map can show: a click puts the pin there.
local ABOUT = { -- what the spot is, when it is not simply where they stand
	drop = { "En çok bulunduğu yer", "Where most of them are" },
	quest = { "Görevi veren", "Gives the quest" },
}
local function showPlace(p)
	local pinned, opened = C.showOnMap(p.map, p.x, p.y)
	local where = p.name .. ": " .. (p.dungeon and p.dungeon .. L(" girişi, ", " entrance, ") or "") .. p.text
	if pinned then
		ns.Print(L("Haritada işaretlendi - ", "Marked on the map - ") .. where)
	else
		ns.Print(L("Bu haritaya işaret konamıyor - ", "No pin can be put on this map - ") .. where)
	end
	if opened then
		C_Timer.After(0, stepAside)
	else
		ns.Print(L("Savaşta harita açılmaz.", "The map does not open in combat."))
	end
end
-- On the page of a recipe you miss, a click on it says who has it: its trainer, vendor, quest giver or the creature that drops
-- it. The map opens only from the box's button.
local HOW = {
	trainer = { "Eğitmenden öğren", "Learn it from a trainer" },
	vendor = { "Satıcıdan al", "Buy it from a vendor" },
	quest = { "Görevle öğrenilir", "Learned by a quest" },
	drop = { "Canavardan düşer", "A creature drops it" },
}
local function askGuide(spell)
	local go = S.whereTo(spell)
	local plan = planOf(spell)
	local search = plan and C.auctionOpen()
	if not (go or search) then return ns.Print(S.recipeName(spell) .. ": " .. (S.sourceText(spell))) end
	local r = ns.Recipes[spell]
	local p = S.profs[r[F.SKILL]]
	local low = (not p or p.rank < r[F.LEARN]) and "\n|cffff6060" .. T(L(r[F.LEARN] .. " beceri ister", "Needs skill " .. r[F.LEARN])) .. "|r" or ""
	StaticPopupDialogs.REAGENTFOREVER_GUIDE = StaticPopupDialogs.REAGENTFOREVER_GUIDE or {
		text = "%s",
		button2 = T(L("Kapat", "Close")),
		timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
	}
	local dialog, map = StaticPopupDialogs.REAGENTFOREVER_GUIDE, T(L("Haritada göster", "Show on the map"))
	local function toMap(_, place) showPlace(place) end
	if search then -- at the auction house that comes first
		dialog.button1, dialog.OnAccept = T(L("Açık artırmada ara", "Search the auctions")), function() linkOrSearch(plan) end
		dialog.button3, dialog.OnAlt = go and map or nil, go and toMap or nil
	else
		dialog.button1, dialog.OnAccept, dialog.button3, dialog.OnAlt = map, toMap, nil, nil
	end
	local sold = plan and "\n|cff40ff40" .. T(L("Açık artırmada satılabilir: ", "Can be sold at the auction house: ")) .. (C.itemName(plan) or "") .. "|r" or ""
	StaticPopup_Show("REAGENTFOREVER_GUIDE", "|cffffd100" .. S.recipeName(spell) .. "|r\n" .. T(L("Bu tarifi bilmiyorsun.", "You do not know this recipe.")) .. " "
		.. (go and T(L(HOW[go.kind][1], HOW[go.kind][2])) .. ":\n" .. go.place.name .. " - " .. (go.place.dungeon and go.place.dungeon .. ", " or "") .. go.place.text
			or (S.sourceText(spell))) .. sold .. low, nil, go and go.place)
end
local function placeRow(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LIST_W, HEIGHT.place)
	light(r, ROW_LIGHT):SetAlpha(0.6)
	r.pin = r:CreateTexture(nil, "ARTWORK")
	r.pin:SetSize(18, 18)
	r.pin:SetPoint("RIGHT", r, "RIGHT", -4, 0)
	r.pin:SetAtlas("Waypoint-MapPin-Untracked")
	r.text = oneLine(text(r, GameFontHighlightSmall, nil, "LEFT", LIST_W - 154))
	r.text:SetPoint("LEFT", r, "LEFT", 6, 0)
	r.right = oneLine(text(r, GameFontHighlightSmall, nil, "RIGHT", 116))
	r.right:SetPoint("RIGHT", r.pin, "LEFT", -4, 0)
	r:SetScript("OnEnter", function(self)
		local p, about = self.place, ABOUT[self.source]
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(p.name, 1, 0.82, 0)
		if p.high > 0 then
			GameTooltip:AddLine(T(L("Seviye ", "Level ")) .. (p.low > 0 and p.low < p.high and p.low .. "-" or "") .. p.high, 1, 1, 1)
		end
		if p.dungeon then
			GameTooltip:AddLine(T(p.dungeon .. L(", girişi: ", ", entrance: ")) .. p.text, 1, 1, 1, true)
		else
			GameTooltip:AddLine((about and T(L(about[1], about[2])) .. ": " or "") .. p.text, 1, 1, 1, true)
		end
		GameTooltip:AddLine(T(L("Tıkla: haritada işaretle", "Click: mark it on the map")), 0.25, 1, 0.25)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self) showPlace(self.place) end)
	return r
end
local function fillPlace(r, d) -- d.indent: how far in it stands
	r.place, r.source = d.place, d.source
	local x = d.indent or 6
	r.text:ClearAllPoints()
	r.text:SetPoint("LEFT", r, "LEFT", x, 0)
	r.text:SetWidth(LIST_W - (d[2] and 154 or 34) - x)
	fillLine(r, d)
end

local function nameColor(f, item)
	local q = item and C.itemQuality(item)
	local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	if c then f:SetTextColor(c.r, c.g, c.b) else f:SetTextColor(1, 1, 1) end
end

-- ---------------------------------------------------------------------------------------------
-- Materials

-- On the right of a material's row what `n` of it cost, and what one costs where.
local function fillPrice(r, n, price, how)
	r.recipe:SetText(price and "|cffffffff" .. D.money(price * n) .. "|r" or T(L("fiyatı bilinmiyor", "price not known")))
	r.chance:SetText(price and "|cff9d9d9d" .. T(L("tanesi ", "each ")) .. D.money(price) .. ", " .. D.where(how) .. "|r" or "")
end

local function materialRow(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LIST_W, 36)
	light(r, ROW_LIGHT):SetAlpha(0.6)
	r.icon = picture(r, 30)
	r.icon:SetPoint("LEFT", r, "LEFT", 4, 0)
	r.badge = r:CreateTexture(nil, "OVERLAY")
	r.badge:SetSize(16, 16)
	r.badge:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 5, -4)
	r.name = oneLine(text(r, GameFontHighlight, nil, "LEFT", 300))
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 9, 0)
	r.verdict = oneLine(text(r, GameFontHighlightSmall, nil, "LEFT", 300))
	r.verdict:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 9, 1)
	r.recipe = oneLine(text(r, GameFontHighlightSmall, GREY, "RIGHT", 190))
	r.recipe:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -5)
	r.chance = oneLine(text(r, GameFontHighlightSmall, nil, "RIGHT", 190))
	r.chance:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 4)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnEnter", function(self)
		if not self.plan then return materialTip(self, self.item, self.wanted) end
		gameTip(self, self.item, nil, C.auctionOpen() and L("Tıkla: açık artırmada ara", "Click: search the auction house for it")
			or L("Tıkla: nereden bulunur", "Click: where to get it"), L(CLICK_LINK[1], CLICK_LINK[2]))
	end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self, mouse)
		if self.plan and not C.linkClick() and not (self.wanted and C.auctionOpen()) then return askGuide(self.plan) end
		clickMaterial(self.item, mouse, self.wanted)
	end)
	return r
end
-- On the page of a recipe you miss: the plan itself, to link it or to look for it at the auction house.
local function fillPlan(r, d)
	r.item, r.plan, r.wanted = d.item, d.spell, d.sold
	r.icon:SetTexture(C.itemIcon(d.item))
	r.badge:SetTexture(nil)
	r.name:SetText(S.itemName(d.item))
	nameColor(r.name, d.item)
	local held, price = S.held(d.item) > 0, C.marketPrice(d.item)
	r.verdict:SetText(held and T(L("Sende var: öğren", "You have it: learn it")) or not d.sold and T(L("Satılamaz, kendin bulman gerek", "Cannot be sold, you have to find it"))
		or C.auctionOpen() and T(L("Tıkla: açık artırmada ara", "Click: search the auction house for it")) or T(L("Açık artırmada satılabilir", "Can be sold at the auction house")))
	r.verdict:SetTextColor(GREY[1], GREY[2], GREY[3])
	r.verdict:SetWidth(300)
	r.recipe:SetText(price and "|cffffffff" .. D.money(price) .. "|r" or d.sold and T(L("taramanda yok", "not in your scan")) or "")
	r.chance:SetText("")
end

-- One of UI.materials(); with `need` how many of it a recipe takes: then what they cost stands on the right.
local function fillMaterial(r, m)
	local v, best = m.verdict, m.verdict.entries[1]
	r.item, r.wanted = m.item, m.need ~= nil
	r.icon:SetTexture(C.itemIcon(m.item))
	r.badge:SetTexture(D.BADGE[v.state])
	local inBank = T(L(" bankada", " in the bank"))
	local count
	if m.need then
		local all = m.count + m.bank
		count = (all >= m.need and "|cff40ff40" or "|cffff6060") .. all .. "/" .. m.need .. "|r"
	elseif m.count > 0 or m.bank == 0 then
		count = "|cffffffffx" .. m.count .. "|r" .. (m.bank > 0 and ("  |cff9d9d9d+" .. m.bank .. inBank .. "|r") or "")
	else
		count = "|cff9d9d9dx" .. m.bank .. inBank .. "|r"
	end
	r.name:SetText(m.name .. " " .. count)
	nameColor(r.name, m.item)
	local c = D.STATE_COLOR[v.state] or D.STATE_COLOR[V.OTHER]
	if m.untold then c = GOLD end
	r.verdict:SetText(m.untold and T(L("Becerin henüz bilinmiyor: ", "Your skill is not known yet: ")) .. table.concat(m.untold, ", ") or D.headline(v))
	r.verdict:SetTextColor(c[1], c[2], c[3])
	r.verdict:SetWidth(best and 300 or LIST_W - 50)
	r.recipe:SetText(best and D.recipe(best) or "")
	r.chance:SetText(best and D.right(best) or "")
	if m.need and S.priced() then fillPrice(r, m.need, S.price(m.item)) end
end

-- One of S.shopping().buy, in a material's row.
local function fillBuy(r, b)
	local have = S.held(b.item)
	r.item, r.wanted = b.item, true
	r.icon:SetTexture(C.itemIcon(b.item))
	r.badge:SetTexture(nil)
	r.name:SetText(S.itemName(b.item) .. " |cffffffffx" .. b.count .. "|r")
	nameColor(r.name, b.item)
	r.verdict:SetText(have > 0 and T(L("Sende ", "You have ")) .. have or "")
	r.verdict:SetTextColor(GREY[1], GREY[2], GREY[3])
	r.verdict:SetWidth(300)
	fillPrice(r, b.count, b.price, b.how)
end

-- One of S.shopping().make: a material you make yourself on the way.
local function fillMake(r, m)
	local cost = S.cost(m.spell, ns.Recipes[m.spell][F.SKILL])
	r.item, r.wanted = m.item, true
	r.icon:SetTexture(C.itemIcon(m.item))
	r.badge:SetTexture(nil)
	r.name:SetText(S.itemName(m.item) .. " |cffffffffx" .. m.count .. "|r")
	nameColor(r.name, m.item)
	r.verdict:SetText(D.recipe({ skillLine = ns.Recipes[m.spell][F.SKILL], spell = m.spell }))
	r.verdict:SetTextColor(GREY[1], GREY[2], GREY[3])
	r.verdict:SetWidth(300)
	r.recipe:SetText("")
	r.chance:SetText(cost and "|cffffffff" .. D.money(cost * m.crafts) .. "|r" or "")
end

-- What the materials are good for, as the headings of the page.
local USE = {
	{ { V.NONE }, "Mesleklerinde kullanılıyor, becerin henüz bilinmiyor", "Used by your professions, your skill is not known yet" }, -- Retail
	{ { V.NOW, V.TRAIN }, "Beceri puanı kazandırır", "Gives skill points" },
	{ { V.MAKE }, "Bildiğin tariflerde kullanılıyor", "Used by recipes you know" },
	{ { V.MISSING, V.SOON }, "Daha sonra: önce tarif ya da beceri gerek", "Later: a recipe or more skill first" },
	{ { V.LEARN }, "Tarifini öğrenirsen kullanırsın, puan vermez", "Usable once you learn a recipe, no points" },
	{ { V.OTHER }, "Yalnız başka mesleklerde", "Only for other professions" },
}

local function buildMaterials(page)
	page.list = scrollList(page.body, 0, { heading = headingRow, material = materialRow, note = noteRow })
	function page.refresh()
		local all, list = UI.materials(), page.list
		list.start()
		unreadNote(list)
		for _, use in ipairs(USE) do
			local of = {}
			for _, m in ipairs(all) do
				if m.verdict.state == use[1][1] or m.verdict.state == use[1][2] then of[#of + 1] = m end
			end
			if #of > 0 then list.text("heading", T(L(use[2], use[3])) .. " (" .. #of .. ")") end
			for _, m in ipairs(of) do list.add("material", fillMaterial, m) end
		end
		if #all == 0 then
			list.text("note", T(L("Çantanda ve bankanda üretim malzemesi yok. Topladıkların burada, neye yaradıklarıyla çıkar.",
				"No crafting materials in your bags or your bank. What you gather shows here, with what it is good for.")))
		end
		if not C.isRetail and not select(2, C.savedBank()) then
			list.text("note", T(L("Bankandakiler eksikse: " .. C.BAG_ADDON .. " (önerilen), Bagnon ya da Baganator kuruluysa oradan okunur.",
				"If your bank is missing here: it is read from " .. C.BAG_ADDON .. " (recommended), Bagnon or Baganator when one is installed.")))
		end
		list.finish()
	end
end

-- ---------------------------------------------------------------------------------------------
-- The professions and their recipes, on the Route and the Recipes page

local TILE_H, TILES = 46, 4

-- One of your professions: its icon, its name and its skill in a bar; a gold edge around the chosen one.
local function professionTile(parent)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	if b.SetBackdrop then b:SetBackdrop(BOX) end
	light(b, ICON_LIGHT):SetAlpha(0.4)
	b.icon = picture(b, 30)
	b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
	b.name = oneLine(text(b, GameFontHighlightSmall, nil, "LEFT"))
	b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, -1)
	b.bar = CreateFrame("StatusBar", nil, b)
	b.bar:SetStatusBarTexture(BAR)
	b.bar:SetStatusBarColor(0.25, 0.35, 0.85)
	b.bar:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, 1)
	b.bar:SetPoint("RIGHT", b, "RIGHT", -9, 0)
	b.bar:SetHeight(12)
	b.skill = text(b.bar, GameFontHighlightSmall, nil, "CENTER")
	b.skill:SetPoint("CENTER", b.bar, "CENTER", 0, 0)
	b:SetScript("OnClick", function(self)
		if selected ~= self.line then self.page.list.toTop() end
		turnTo(self.line)
		UI.refresh()
	end)
	return b
end

-- Gold when it is chosen, else dark.
local function paintChosen(b, on)
	if not b.SetBackdropBorderColor then return end
	if on then
		b:SetBackdropBorderColor(1, 0.82, 0, 1)
		b:SetBackdropColor(0.43, 0.34, 0.18, 1)
	else
		b:SetBackdropBorderColor(0.55, 0.45, 0.3, 1)
		b:SetBackdropColor(0.18, 0.145, 0.1, 1)
	end
end

local function fillTile(b, p, width)
	b.line = p.line
	b:SetSize(width, TILE_H)
	b.icon:SetTexture(p.icon or C.NO_ICON)
	b.name:SetWidth(width - 54)
	b.name:SetText(p.name)
	b.bar:SetMinMaxValues(0, math.max(p.max, 1))
	b.bar:SetValue(p.rank)
	b.skill:SetText(p.learned == false and T(L(D.NOT_LEARNED[1], D.NOT_LEARNED[2])) or p.rank .. "/" .. p.max)
	local on = p.line == selected
	paintChosen(b, on)
	local c = on and GOLD or WHITE
	b.name:SetTextColor(c[1], c[2], c[3])
end

-- The character's professions side by side on top of the page; returns the chosen one's skill line, or nil.
local function fillTiles(page)
	page.tiles = page.tiles or {}
	local profs, found = UI.professions(page.route), false
	for _, p in ipairs(profs) do if p.line == selected then found = true end end
	if not found then selected = profs[1] and profs[1].line or nil end
	local n = math.max(#profs, TILES)
	local width = (PAGE_W - (n - 1) * 4) / n
	for i = 1, math.max(#profs, #page.tiles) do
		local p, b = profs[i], page.tiles[i]
		if p then
			if not b then
				b = professionTile(page.body)
				b.page = page
				page.tiles[i] = b
			end
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * (width + 4), 0)
			fillTile(b, p, width)
			b:Show()
		elseif b then
			b:Hide()
		end
	end
	return selected
end

-- A button under the tiles, in one of the rows there, that is chosen or not.
local CHIP = { bgFile = BOX.bgFile, edgeFile = BOX.edgeFile, tile = true, tileSize = 16, edgeSize = 10,
	insets = { left = 2, right = 2, top = 2, bottom = 2 } }
local CHIP_H = 22
local function plainChip(page, x, row, w, onClick)
	local b = CreateFrame("Button", nil, page.body, "BackdropTemplate")
	if b.SetBackdrop then b:SetBackdrop(CHIP) end
	b:SetSize(w, CHIP_H)
	b:SetPoint("TOPLEFT", page, "TOPLEFT", x, -(TILE_H + 6) - row * (CHIP_H + 3))
	light(b, ICON_LIGHT):SetAlpha(0.3)
	b.label = oneLine(text(b, GameFontHighlightSmall, nil, "CENTER", w - 8))
	b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
	b:SetScript("OnClick", onClick)
	return b
end
local function lightChip(b, on)
	paintChosen(b, on)
	local c = on and GOLD or WHITE
	b.label:SetTextColor(c[1], c[2], c[3])
end

-- A reagent of a recipe: its icon, what you hold of what it takes, and a coin on what a vendor sells. It is clicked like
-- the row of a material you need.
local function reagentCell(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(28, 28)
	b.icon = picture(b, 28)
	b.icon:SetAllPoints(b)
	light(b, ICON_LIGHT)
	b.coin = b:CreateTexture(nil, "OVERLAY")
	b.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
	b.coin:SetSize(12, 12)
	b.coin:SetPoint("TOPRIGHT", b, "TOPRIGHT", 3, 3)
	b.count = text(b, GameFontHighlightSmall, nil, "CENTER")
	b.count:SetPoint("TOP", b, "BOTTOM", 0, -2)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnEnter", function(self)
		materialTip(self, self.item, true, self.vendor and { "|cffffd100" .. T(L("Satıcılar satar", "Vendors sell it")) .. "|r" } or nil)
	end)
	b:SetScript("OnLeave", hideTip)
	b:SetScript("OnClick", function(self, mouse) clickMaterial(self.item, mouse, true) end)
	return b
end

local STRIP_W, STRIP_H = 132, 9

-- The skills of a recipe as the profession window shows them: a bar in its colours, orange, yellow, green, with the
-- skill each one starts at under it, the grey one at its end, and a white mark where your skill is.
local function skillStrip(parent, width, height)
	local f = CreateFrame("Frame", nil, parent)
	f.w, f.h = width or STRIP_W, height or STRIP_H
	f:SetSize(f.w, f.h + 13)
	f.back = f:CreateTexture(nil, "BACKGROUND")
	f.back:SetTexture(BAR)
	f.back:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1)
	f.back:SetSize(f.w + 2, f.h + 2)
	f.parts, f.numbers, f.marks = {}, {}, {}
	for i = 1, 4 do
		f.numbers[i] = text(f, GameFontHighlightSmall, nil, "CENTER")
		if i < 4 then
			f.parts[i] = f:CreateTexture(nil, "ARTWORK")
			f.parts[i]:SetTexture(BAR)
		end
	end
	for i = 1, 2 do
		f.marks[i] = f:CreateTexture(nil, "OVERLAY")
		f.marks[i]:SetTexture(BAR)
		f.marks[i]:SetVertexColor(1, 1, 1)
		f.marks[i]:SetSize(2, f.h + 4)
	end
	return f
end

-- `from`, and on a route `to`: the skills to mark.
local function fillStrip(f, spell, from, to)
	local r = ns.Recipes[spell]
	local stages = V.stages(r)
	local n = #stages
	local width = f.w / math.max(n, 1)
	local shade = n > 0 and 0 or 0.35 -- a recipe that is grey from the start is a grey bar
	f.back:SetVertexColor(shade, shade, shade)
	for i = 1, 4 do
		local s, part, number = stages[i], f.parts[i], f.numbers[i]
		if part then
			part:SetShown(s ~= nil)
			if s then
				local c = ns.COLORS[s[1]]
				part:SetVertexColor(c[1], c[2], c[3])
				part:ClearAllPoints()
				part:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * width, 0)
				part:SetSize(width - (i < n and 1 or 0), f.h)
			end
		end
		local value = s and s[2] or (i == n + 1 and (n > 0 and stages[n][3] or r[F.LEARN])) or nil
		number:SetShown(value ~= nil)
		if value then
			number:SetText(ns.hex(s and s[1] or "grey") .. value .. "|r")
			number:ClearAllPoints()
			if i == 1 then
				number:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -f.h - 2)
			elseif i == n + 1 then
				number:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -f.h - 2)
			else
				number:SetPoint("TOP", f, "TOPLEFT", (i - 1) * width, -f.h - 2)
			end
		end
	end
	for i, skill in ipairs({ from or false, to or false }) do
		local at = skill and V.along(stages, skill)
		f.marks[i]:SetShown(at and true or false)
		if at then
			f.marks[i]:ClearAllPoints()
			f.marks[i]:SetPoint("TOP", f, "TOPLEFT", math.min(math.max(at * f.w, 1), f.w - 1), 2)
		end
	end
end

-- The same as wide as the list, with your skill marked.
local function barRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.bar)
	r.strip = skillStrip(r, LIST_W - 12, 16)
	r.strip:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -7)
	return r
end
local function fillBar(r, spell) fillStrip(r.strip, spell, S.ranks[ns.Recipes[spell][F.SKILL]]) end

-- A recipe: icon, name, its skills with two short texts next to them, a line of text, and its reagents at the right edge.
local function recipeRow(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LIST_W, HEIGHT.recipe - 2)
	light(r, ROW_LIGHT):SetAlpha(0.6)
	r.icon = picture(r, 38)
	r.icon:SetPoint("LEFT", r, "LEFT", 4, 0)
	r.name = oneLine(text(r, GameFontHighlight))
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 51, -5)
	r.strip = skillStrip(r)
	r.strip:SetPoint("TOPLEFT", r, "TOPLEFT", 51, -22)
	r.skill = oneLine(text(r, GameFontHighlightSmall))
	r.skill:SetPoint("TOPLEFT", r, "TOPLEFT", 51 + STRIP_W + 8, -21)
	r.under = oneLine(text(r, GameFontHighlightSmall, GREY)) -- under r.skill
	r.under:SetPoint("TOPLEFT", r, "TOPLEFT", 51 + STRIP_W + 8, -33)
	r.learn = oneLine(text(r, GameFontHighlightSmall))
	r.learn:SetPoint("TOPLEFT", r, "TOPLEFT", 51, -47)
	r.cells = {}
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnEnter", function(self) recipeTip(self, self.spell, self.missing) end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self, mouse)
		if C.linkClick() then return linkRecipe(self.spell, self.missing) end
		if mouse ~= "RightButton" and not self.missing then return openRecipe(self.spell) end
		local at = trail[#trail]
		if at and at.spell == self.spell then -- its page is open already
			return self.missing and mouse ~= "RightButton" and askGuide(self.spell)
		end
		UI.open({ spell = self.spell })
	end)
	return r
end

local ROOMY = 4 -- with more reagents there is no room for an amount next to the skills
-- The recipe's picture and its reagents, `crafts` times; the text gets the room they leave.
local function fillRecipe(r, spell, missing, crafts)
	local re = S.reagents(spell)
	r.spell, r.missing = spell, missing
	r.icon:SetTexture(S.recipeIcon(spell))
	local n = #re / 2
	local width = math.min(52, (LIST_W - 256) / math.max(n, 1))
	local left = LIST_W - n * width
	for _, f in ipairs({ r.name, r.learn }) do f:SetWidth(left - 58) end
	for _, f in ipairs({ r.skill, r.under }) do f:SetWidth(left - 58 - STRIP_W - 8) end
	for i = 1, math.max(n, #r.cells) do
		local item, need, cell = re[2 * i - 1], (re[2 * i] or 0) * crafts, r.cells[i]
		if item then
			if not cell then
				cell = reagentCell(r)
				r.cells[i] = cell
			end
			cell:ClearAllPoints()
			cell:SetPoint("TOPLEFT", r, "TOPLEFT", left + (i - 1) * width + (width - 28) / 2, -10)
			cell.item = item
			cell.vendor = ns.VendorGoods and ns.VendorGoods[item] or nil
			cell.coin:SetShown(cell.vendor ~= nil)
			cell.icon:SetTexture(C.itemIcon(item))
			local have = S.held(item)
			cell.count:SetText((have >= need and "|cff40ff40" or "|cffff6060") .. have .. "/" .. need .. "|r")
			cell:Show()
		elseif cell then
			cell:Hide()
		end
	end
end

-- How many you can make, and from where: "Materials for 3 (7 with the bank)".
local function craftsText(e)
	if e.crafts == 0 then return "|cff9d9d9d" .. T(L("Malzemen eksik", "Materials missing")) .. "|r" end
	local s
	if e.inBags == e.crafts then
		s = L("Malzemen " .. e.crafts .. " kez yeter", "Materials for " .. e.crafts)
	elseif e.inBags > 0 then
		s = L("Malzemen " .. e.inBags .. " kez yeter (bankayla " .. e.crafts .. ")", "Materials for " .. e.inBags .. " (" .. e.crafts .. " with the bank)")
	else
		s = L("Bankandakiyle " .. e.crafts .. " kez yeter", "Materials for " .. e.crafts .. " with the bank")
	end
	return "|cff40ff40" .. T(s) .. "|r"
end

-- A recipe (S.recipe): what it makes, its skill, and how many you can make or where you learn it.
local function fillEntry(r, e)
	fillRecipe(r, e.spell, not e.known, 1)
	local points = e.chance > 0
	local kind = ns.Recipes[e.spell][F.MADE] > 0 and C.itemKind(ns.Recipes[e.spell][F.MADE])
	r.name:SetText((points and ns.hex(e.color) or "|cffffffff") .. S.recipeName(e.spell) .. "|r")
	fillStrip(r.strip, e.spell, S.ranks[e.line])
	r.skill:SetText(points and (ns.hex(e.color) .. "~" .. math.floor(e.chance * 100 + 0.5) .. "%|r")
		or not e.points and ("|cff9d9d9d" .. T(L("puan vermez", "no points")) .. "|r") or "")
	local cost = points and S.priced() and #S.reagents(e.spell) / 2 <= ROOMY and S.pointCost(e.spell, e.chance)
	r.under:SetText(cost and T(L("puan başı ", "per point ")) .. D.money(cost) or kind and T(kind) or "")
	if e.known then
		r.learn:SetText(craftsText(e) .. (S.timed[e.spell] and T(L(", bekleme süresi: ", ", cooldown: ")) .. D.ready(S.readyAt(e.spell)) or ""))
	else
		local s, source = S.sourceText(e.spell, e.from, e.fits)
		r.learn:SetText(kindMark(source.kind) .. s)
	end
end

local GROUPS = {
	{ "ready", "Şimdi yapabilirsin", "You can make now" },
	{ "lacking", "Biliyorsun, malzemen eksik", "You know, materials missing" },
	{ "now", "Öğrenebilirsin, becerin yetiyor", "You can learn now" },
	{ "later", "Daha sonra, becerin yetmiyor", "Later, your skill is too low" },
}
-- UI.split() as rows; returns how many recipes there are.
local function addGroups(list, split)
	local n = 0
	for _, g in ipairs(GROUPS) do
		local entries = split[g[1]]
		if #entries > 0 then list.text("heading", T(L(g[2], g[3])) .. " (" .. #entries .. ")") end
		for _, e in ipairs(entries) do list.add("recipe", fillEntry, e) end
		n = n + #entries
	end
	return n
end

-- How the next rank is learned: the one after yours when you stand at your skill cap, or with `max` the one after that
-- skill, which is still ahead.
local EARLY = { [75] = { 50, 10 }, [150] = { 125, 20 }, [225] = { 200, 35 } } -- [cap] = the skill and level the next rank asks for
local function rankNote(list, line, max)
	local how, kind = S.nextRank(line, max)
	local s = max and L(max .. " beceride ", "At " .. max .. " ") or L("Beceri sınırındasın: ", "You are at the skill cap: ")
	if how and kind == "book" then
		s = s .. L("sonraki kademeyi bir kitap öğretir: ", "a book teaches the next rank: ")
	elseif how and kind == "quest" then
		s = s .. L("sonraki kademe bir görevle gelir: ", "a quest gives the next rank: ")
	else
		s = s .. (max and L("sonraki kademeyi eğitmenden öğren", "learn the next rank at a trainer")
			or L("önce eğitmenden bir sonraki kademeyi öğren", "train the next rank at your trainer first"))
		if max and EARLY[max] and line ~= 185 and line ~= 129 then -- Cooking and First Aid have their own ways
			s = s .. L(" (" .. EARLY[max][1] .. " beceriden ve " .. EARLY[max][2] .. ". seviyeden itibaren olur)",
				" (possible from skill " .. EARLY[max][1] .. " and level " .. EARLY[max][2] .. ")")
		end
		s = s .. (how and ": " or ".")
	end
	list.text("note", "|cffffd100" .. T(s) .. (how or "") .. "|r")
end

local function doneHeading(list)
	list.text("heading", T(L("Bu meslekte en yüksek beceriye ulaştın.", "You reached the highest skill in this profession.")))
end

local function noProfession(list)
	if unreadNote(list) then return end
	list.text("note", T(L("Bu karakterde üretim mesleği bulunamadı.", "No crafting profession found on this character.")))
end

-- ---------------------------------------------------------------------------------------------
-- Route

local function fillStep(r, step)
	fillRecipe(r, step.spell, step.learn or not C.recipeKnown(step.spell), step.crafts)
	r.name:SetText(S.recipeName(step.spell))
	fillStrip(r.strip, step.spell, step.from, step.to)
	local cost = step.cost and D.money(step.cost) or "|cff9d9d9d" .. T(L("fiyatı bilinmiyor", "price not known")) .. "|r"
	local roomy = #step.reagents <= ROOMY
	r.skill:SetText("|cffffd100x" .. step.crafts .. "|r" .. (roomy and "  " .. cost or ""))
	r.under:SetText(step.from .. " - " .. step.to)
	local learn = ""
	if step.learn then
		local price = step.price and "  " .. D.money(step.price) or ""
		if step.how == "held" then
			learn = "|cff40ff40" .. T(L("Tarifi sende: önce onu öğren", "You have the recipe: learn it first")) .. "|r"
		elseif step.how == "auction" then
			learn = "|cffffd100" .. T(L("Tarifi açık artırmadan al:", "Buy the recipe at the auction house:")) .. "|r" .. price
		elseif step.how == "vendor" then
			local hard = S.hardToGet(step.spell)
			learn = "|cffffd100" .. T(L("Tarifi satıcıdan al:", "Buy the recipe from a vendor:")) .. "|r" .. price .. (hard and "  |cffff6060" .. hard .. "|r" or "")
		else
			learn = "|cffffd100" .. T(L("Tarifi eğitmenden öğren:", "Learn the recipe from a trainer:")) .. "|r" .. price
		end
	end
	r.learn:SetText(roomy and learn or cost .. "  " .. learn)
	return learn
end

-- Under a step whose recipe you miss: who has it and where, the nearest one first. A click marks it on the map.
local function addSource(list, step)
	local go = step.learn and (step.how == "vendor" or step.how == "trainer" or not step.how) and S.whereTo(step.spell)
	if not go then return end
	list.add("place", fillPlace, { kindMark(go.kind) .. "|cffffd100" .. go.place.name .. "|r  " .. (go.place.dungeon and go.place.dungeon .. ", " or "") .. go.place.text,
		place = go.place, source = go.kind, indent = 51 })
end

-- Where the prices on the page are from.
local function priceText()
	local addon = C.priceAddon()
	return T(addon and L("Fiyatlar satıcılardan ve " .. addon .. " taramandan; orada olmayanlar için WoW Forever pazarının ortalaması (",
		"Prices are from vendors and from your " .. addon .. " scan; for what is not there, a usual price on WoW Forever (")
		or L("Fiyatlar satıcılardan ve WoW Forever pazarının ortalamasından (", "Prices are from vendors and usual ones on WoW Forever (")) .. ns.DATA.market .. "). " ..
		T(addon and "" or L("Auctionator ya da TSM kuruluysa kendi pazarınınki kullanılır. ", "With Auctionator or TSM your own realm's are used. ")) ..
		T(L("Kademe eğitiminin ücreti dahil değil. Tutarlar tahmindir: fiyatlar değişir, puan gelmesi de şansa bağlıdır.",
			"What the training of a rank costs is not in them. The sums are estimates: prices change, and points take luck."))
end
local function priceNote(list) list.text("note", priceText()) end

local function pending(unknown) -- behind a sum that not all is in
	return unknown > 0 and "  |cff9d9d9d" .. T(L("+ fiyatı bilinmeyenler", "+ what has no known price")) .. "|r" or ""
end

-- What of the list vendors do not sell: { { name, count }, ... } for Auctionator. nil: some names are not loaded yet, and
-- the player is told.
local function toBuy(line, to)
	local rows, late = {}, 0
	for _, row in ipairs(S.shopping(line, to).buy) do
		local name = row.how ~= "vendor" and C.itemName(row.item)
		if name then rows[#rows + 1] = { name, row.count } elseif row.how ~= "vendor" then late = late + 1 end
	end
	if late == 0 then return rows end
	ns.Print(L("Oyun " .. late .. " malzemenin adını henüz yüklemedi. Birazdan yeniden dene.",
		"The game has not loaded the names of " .. late .. " materials yet. Try again in a moment."))
end
local function anyToBuy(line, to)
	local shop = S.shopping(line, to)
	for _, row in ipairs(shop and shop.buy or {}) do if row.how ~= "vendor" then return true end end
	return false
end
UI.anyToBuy = anyToBuy

-- Searches the open auction house for everything that is missing. Also for the list on the screen (Tracker.lua).
function UI.shopNow(line, to)
	local rows = anyToBuy(line, to) and toBuy(line, to)
	if rows and not C.searchFor(rows) then ns.Print(L("Auctionator aramayı başlatmadı.", "Auctionator did not start the search.")) end
end
-- That button, or nil without Auctionator.
local function shopButton(line, to)
	if not C.canSearch() then return nil end
	local open, any = C.auctionOpen(), anyToBuy(line, to)
	return { L("Alışveriş yap", "Shop now"), 100, function() UI.shopNow(line, to) end, open and any,
		L("Eksik malzemelerin hepsini Auctionator'da tek seferde arar, sayılarıyla. Satıcıların sattıkları içinde değil.",
			"Searches Auctionator for all the missing materials at once, with how many. What vendors sell is not among them."),
		not any and L("Açık artırmadan alınacak bir şey kalmadı.", "Nothing is left to buy at the auction house.")
			or not open and L("Açık artırma penceresi açıkken çalışır.", "Works while the auction house is open.")
			or L("Satın alırken her birine kendin basarsın: oyun bunu addon'lara bırakmıyor.",
				"You press buy for each one yourself: the game does not leave that to addons.") }
end

-- A stretch of a route or a guide as a heading: its skills, its cost, and what can be done with it. to: as S.shopping has it.
local function stretch(list, line, part, to)
	local actions = {}
	if ns.Tracker and S.profs[line] and part.from == S.profs[line].rank and to ~= "all" then
		local on = S.tracked() == line
		actions[1] = { on and L("Takibi bırak", "Stop tracking") or L("Takip et", "Track"), 96, function() ns.Tracker.toggle(line) end, true,
			L("Alınacak malzemeleri ve sıradaki tarifi ekranda tutar; aldıkça sayar. Yeri oyunun Düzen Modu'nda değişir.",
				"Keeps the materials to get and the next recipe on the screen and counts what you get. It is moved in the game's Edit Mode.") }
	end
	actions[#actions + 1] = { L("Alışveriş listesi", "Shopping list"), 116, function() UI.open({ shop = line, to = to }) end, #part.steps > 0,
		L("Elindekiler düşüldükten sonra ne alınacak, ne kendin yapılacak, neler öğrenilecek.",
			"What to buy, make and learn, after what you hold.") }
	actions[#actions + 1] = shopButton(line, to)
	list.add("action", fillAction, { "|cffffd100" .. part.from .. " > " .. (part.to or part.target) .. "|r  " .. D.money(part.cost), actions })
end

-- The rows of a route and how they are filled. A function of its own: Lua allows 200 locals in one.
local otherRow, tableHead, choiceRow, stepRow, openedRow, hintRow, fillGuide, RANKS, rankName, rankSkills = (function()
-- Under a step: what else could be made there. A click takes it.
local allOpen = {} -- [the step's profession and skill] = its other recipes are listed: true, or "all" when there are many
local FIRST = 8    -- so many of them at first
local function useOther(self, mouse)
	if C.linkClick() then return linkRecipe(self.spell, self.missing) end
	if mouse == "RightButton" or self.wish then return UI.open({ spell = self.spell }) end
	S.choose(self.line, self.step, self.spell, self.from, self.to)
	hideTip()
	UI.refresh()
end
local function otherTip(self)
	recipeTip(self, self.spell, self.missing, not self.wish and L("Tıkla: rotada bunu kullan", "Click: use this one in the route") or nil, self.about)
end
local function takeOther(r, d) -- the row stands for that recipe
	local o = d.other
	r.wish, r.item, r.toggle = d.wish, nil, nil
	r.line, r.step, r.spell, r.missing, r.from, r.to = d.line, d.step, o.spell, d.wish or o.how ~= nil, o.from, o.to
	r.about = T(L(o.crafts .. " kez yapılır", "Crafted " .. o.crafts .. " times")) .. ", " .. o.from .. " - " .. o.to
		.. ((o.hand or 0) > 0 and "  |cff40ff40" .. T(L("malzemen " .. o.hand .. " kez hazır", "you hold materials for " .. o.hand)) .. "|r" or "")
end
local function otherRow(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LIST_W, HEIGHT.other)
	light(r, ROW_LIGHT):SetAlpha(0.6)
	r.icon = picture(r, 14)
	r.icon:SetPoint("LEFT", r, "LEFT", 51, 0)
	r.text = oneLine(text(r, GameFontHighlightSmall, nil, "LEFT", LIST_W - 80))
	r.text:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnEnter", function(self)
		if self.item then return gameTip(self, self.item) end
		if not self.toggle then otherTip(self) end
	end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self, mouse)
		if self.toggle then
			allOpen[self.toggle] = self.more and "all" or not self.more and not allOpen[self.toggle] or nil
			return UI.refresh()
		end
		if self.item then return clickMaterial(self.item, mouse, self.wanted) end
		useOther(self, mouse)
	end)
	return r
end
-- One worth naming although the list is closed: what you know and hold the materials of, or a plan that would be cheaper.
local function fillOther(r, d)
	local o = d.other
	takeOther(r, d)
	local hand = (o.hand or 0) > 0 and "  |cff40ff40" .. T(L("malzemen " .. o.hand .. " kez hazır", "you hold materials for " .. o.hand)) .. "|r" or ""
	r.icon:SetTexture(S.recipeIcon(o.spell))
	r.text:SetText("|cffffd100" .. (d.wish and T(L("Tarifi bulursan: ", "If you find the recipe: ")) or T(L("Bunu da yapabilirsin: ", "You could also make: "))) .. "|r"
		.. S.recipeName(o.spell) .. " |cffffd100x" .. o.crafts .. "|r" .. hand
		.. (o.saves and "  |cff40ff40" .. T(L("kazancın ", "saves ")) .. "|r" .. D.money(o.saves) or ""))
end

-- The row that opens and closes the list of the other recipes for the points of a step; d.more: the one that shows the rest.
local function fillAll(r, d)
	r.item, r.wish, r.line, r.step, r.spell, r.toggle, r.more = nil, nil, nil, nil, nil, d.key, d.more
	r.icon:SetTexture(not d.more and allOpen[d.key] and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
	r.text:SetText("|cffffd100" .. (d.more and T(L("Kalan " .. d.more .. " tarifi de göster", "Show the other " .. d.more .. " too"))
		or T(d.quests and L("Bu kademede görevle gelen tarifler", "Recipes from quests in this rank") or L("Başka tarifler", "Other recipes")) .. " (" .. d.count .. ")") .. "|r")
end

-- That list is a table: the recipe, its skills, what a point costs, what the recipe costs, and where it is from.
local COLUMNS = { { "Tarif", "Recipe", 51, 186, "LEFT" }, { "Beceri", "Skill", 240, 54, "LEFT" }, { "1 puan", "A point", 296, 84, "RIGHT" },
	{ "Tarif fiyatı", "Recipe costs", 384, 80, "RIGHT" }, { "Nereden", "From", 474, LIST_W - 474, "LEFT" } }
local function columns(r, color)
	r.columns = {}
	for i, c in ipairs(COLUMNS) do
		local x = i == 1 and 19 or 0 -- the picture
		r.columns[i] = oneLine(text(r, GameFontHighlightSmall, color, c[5], c[4] - x))
		r.columns[i]:SetPoint("LEFT", r, "LEFT", c[3] + x, 0)
	end
end
local function tableHead(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(LIST_W, HEIGHT.head)
	columns(r, GREY)
	return r
end
local function fillHead(r)
	for i, c in ipairs(COLUMNS) do r.columns[i]:SetText(T(L(c[1], c[2]))) end
end
local function choiceRow(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LIST_W, HEIGHT.choice)
	light(r, ROW_LIGHT):SetAlpha(0.6)
	r.icon = picture(r, 15)
	r.icon:SetPoint("LEFT", r, "LEFT", 51, 0)
	columns(r)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnEnter", otherTip)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", useOther)
	return r
end
local function fillChoice(r, d)
	local o, none = d.other, "|cff9d9d9d-|r"
	takeOther(r, d)
	r.icon:SetTexture(S.recipeIcon(o.spell))
	local from
	if not r.missing then
		from = "|cff40ff40" .. T(L("Biliyorsun", "Known")) .. "|r"
	elseif o.how == "held" then
		from = "|cff40ff40" .. T(L("Çantanda", "In your bags")) .. "|r"
	elseif o.how == "auction" then
		from = kindMark("vendor") .. T(L("Pazar", "Auction"))
	else
		local kind = o.how
		if not kind then
			local _, source = S.sourceText(o.spell)
			kind = source.kind
		end
		from = kindMark(kind) .. T(L(KIND[kind][1], KIND[kind][2]))
	end
	local price = r.missing and o.how and o.how ~= "held" and S.learnPrice(o.spell, o.how)
	r.columns[1]:SetText(((o.hand or 0) > 0 and "|cff40ff40" or "|cffffffff") .. S.recipeName(o.spell) .. "|r")
	r.columns[2]:SetText(o.from .. "-" .. o.to)
	r.columns[3]:SetText(o.each and D.money(math.floor(o.each + 0.5)) or none)
	r.columns[4]:SetText(price and price > 0 and D.money(price) or none)
	r.columns[5]:SetText(from)
end

-- Under a step whose product a later one takes: how many to keep, and for what.
local function fillSave(r, step)
	local save = step.save
	r.item, r.wish, r.line, r.step, r.spell, r.toggle, r.wanted = save.item, nil, nil, nil, nil, nil, nil
	r.icon:SetTexture(C.itemIcon(save.item))
	r.text:SetText("|cffff8040" .. T(L("Sakla, satma: ", "Keep, do not sell: ")) .. "|r" .. S.itemName(save.item) .. " |cffffd100x" .. save.count .. "|r  |cff9d9d9d"
		.. T(L(save.from .. " becerisinde lazım: ", "for skill " .. save.from .. ": ")) .. S.recipeName(save.spell) .. "|r")
end

local function fillKeep(r, k)
	r.item, r.wanted = k.item, nil
	r.icon:SetTexture(C.itemIcon(k.item))
	r.badge:SetTexture(nil)
	r.name:SetText(S.itemName(k.item) .. " |cffffffffx" .. (k.have > 0 and math.min(k.have, k.need) or k.need) .. "|r")
	nameColor(r.name, k.item)
	r.verdict:SetText(T(L(k.from .. " becerisinden sonra " .. k.need .. " tane gerekiyor", "From skill " .. k.from .. " on it takes " .. k.need))
		.. (k.have == 0 and T(L(", bu kademede üreteceksin", ", you make it in this rank")) or ""))
	r.verdict:SetTextColor(GREY[1], GREY[2], GREY[3])
	r.verdict:SetWidth(300)
	r.recipe:SetText("")
	r.chance:SetText("")
end

-- The four ranks of a profession.
local RANKS = { { "Çırak", "Apprentice" }, { "Kalfa", "Journeyman" }, { "Uzman", "Expert" }, { "Usta", "Artisan" } }
local function rankName(step) return T(L(RANKS[step][1], RANKS[step][2])) end
local function rankSkills(step) return (step == 1 and 1 or step * 75 - 75) .. "-" .. step * 75 end

local NEAREST = 3 -- so many of the trainers of a rank
-- How a rank is learned: what it asks for, then who to go to, each with a pin for the map.
local function fillRank(list, line, step)
	local way, p = S.rankWay(line, step), S.profs[line]
	if not way then return list.text("note", T(L("Bu kademenin nereden öğrenildiği bilinmiyor.", "It is not known where this rank is learned."))) end
	local asks, level = {}, C.level()
	local function ask(tr, en, need, have) asks[#asks + 1] = ((have or 0) >= need and "|cff40ff40" or "|cffff6060") .. T(L(tr, en)) .. " " .. need .. "|r" end
	if way.level then ask("Seviye", "Level", way.level, level) end
	if way.skill then ask("Beceri", "Skill", way.skill, p and p.rank) end
	if #asks > 0 then list.add("fact", fillLine, { T(L("Senden istenen", "What it asks for")), table.concat(asks, "   ") }) end
	if way.fee then list.add("fact", fillLine, { T(L("Eğitim ücreti (tahmini)", "Training fee (est.)")), D.money(way.fee) }) end
	local function person(kind, go)
		list.add("place", fillPlace, { kindMark(kind) .. "|cffffd100" .. go.place.name .. "|r  " .. (go.place.dungeon and go.place.dungeon .. ", " or "") .. go.place.text,
			place = go.place, source = kind })
	end
	if way.book then
		local price = ns.RecipePrices and ns.RecipePrices[way.book[1]]
		list.add("fact", fillLine, { T(L("Eğitmen öğretmez, kitabı al", "No trainer teaches it, buy the book")), way.book[2] .. (price and price > 0 and "  " .. D.money(price) or "") })
	elseif way.quests then
		list.add("fact", fillLine, { T(L("Eğitmen öğretmez, görevi yap", "No trainer teaches it, do the quest")), way.quests[1] and "|cffffd100" .. way.quests[1].title .. "|r" or "" })
	elseif #way.who > 1 then
		list.add("line", fillLine, { "|cff9d9d9d" .. T(L("Hangisi olursa, en yakını önce:", "Any of them, the nearest first:")) .. "|r" })
	end
	for i = 1, math.min(#way.who, NEAREST) do person(way.book and "vendor" or "trainer", way.who[i]) end
	for _, q in ipairs(way.quests or {}) do
		if q.lead then
			list.add("line", fillLine, { "|cff9d9d9d" .. T(L("Oraya yollayan görev, şart değil: ", "The quest that sends you there, not needed: ")) .. q.title .. "|r" })
		end
		if q.giver then person("quest", q.giver) end
		if #q.items > 0 then
			list.add("line", fillLine, { "|cff9d9d9d" .. T(L("Görev bunları ister, kaç tane olduğunu görev yazar:", "It asks for these, the quest says how many:")) .. "|r" })
		end
		for _, item in ipairs(q.items) do
			list.add("other", function(r)
				r.item, r.wanted, r.wish, r.line, r.step, r.spell, r.toggle = item, true, nil, nil, nil, nil, nil
				r.icon:SetTexture(C.itemIcon(item))
				r.text:SetText(S.itemName(item) .. "  |cff9d9d9d" .. T(L("sende ", "you have ")) .. (S.held(item)) .. "|r")
			end)
		end
	end
	if #way.who == 0 and not (way.quests and way.quests[1] and way.quests[1].giver) then
		list.text("note", T(L("Senin tarafında bunu öğretenin yeri bilinmiyor.", "Where someone of your side teaches it is not known.")))
	end
end

-- The steps are a list of things to do: the one to do now is open, each of the others is one line until it is clicked.
local stepOpen = {} -- [the step's profession and skill] = it is open
local function keyOf(line, step) return line .. ":" .. step.from end
-- Cells of a line: where each starts, its width and side.
local CELLS = { number = { 20, 18, "RIGHT" }, name = { 66, 188, "LEFT" }, times = { 256, 38, "RIGHT" }, range = { 304, 66, "LEFT" }, cost = { 370, 78, "RIGHT" },
	from = { 458, LIST_W - 458, "LEFT" } }
local function cell(r, key, object, color)
	local c = CELLS[key]
	r[key] = oneLine(text(r, object or GameFontHighlightSmall, color, c[3], c[2]))
	r[key]:SetPoint("LEFT", r, "LEFT", c[1], 0)
end
local function stepRow(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LIST_W, HEIGHT.step)
	light(r, ROW_LIGHT):SetAlpha(0.6)
	r.sign = r:CreateTexture(nil, "ARTWORK")
	r.sign:SetSize(14, 14)
	r.sign:SetPoint("LEFT", r, "LEFT", 4, 0)
	r.icon = picture(r, 18)
	r.icon:SetPoint("LEFT", r, "LEFT", 43, 0)
	cell(r, "number", nil, GREY)
	cell(r, "name", GameFontHighlight)
	cell(r, "times", nil, GOLD)
	for _, key in ipairs({ "range", "cost", "from" }) do cell(r, key) end
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnEnter", function(self)
		if self.spell then
			return recipeTip(self, self.spell, self.missing, L("Tıkla: malzemelerini ve başka tarifleri aç ya da kapat", "Click: open or close its materials and other recipes"))
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.name:GetText(), 1, 0.82, 0)
		for _, s in ipairs(self.about or {}) do GameTooltip:AddLine(s, 1, 1, 1, true) end
		GameTooltip:AddLine(T(self.place and L("Tıkla: haritada işaretle", "Click: mark it on the map") or L("Tıkla: o kademenin sayfası", "Click: the page of that rank")), 0.25, 1, 0.25)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self, mouse)
		if not self.spell then
			hideTip()
			if self.place and mouse ~= "RightButton" then return showPlace(self.place) end
			return UI.showRank(self.line, self.rank)
		end
		if C.linkClick() then return linkRecipe(self.spell, self.missing) end
		if mouse == "RightButton" then return UI.open({ spell = self.spell }) end
		stepOpen[self.key] = not stepOpen[self.key] or nil
		hideTip()
		UI.refresh()
	end)
	return r
end
local function fromText(step) -- how you come by the recipe, in a word
	if not step.learn and C.recipeKnown(step.spell) then return "|cff40ff40" .. T(L("Biliyorsun", "Known")) .. "|r" end
	if step.how == "held" then return "|cff40ff40" .. T(L("Çantanda", "In your bags")) .. "|r" end
	if step.how == "auction" then return kindMark("vendor") .. T(L("Pazar", "Auction")) end
	local kind = step.how or "trainer"
	return kindMark(kind) .. T(L(KIND[kind][1], KIND[kind][2]))
end
local function fillLineStep(r, d)
	local step = d.step
	r.key, r.spell, r.missing, r.rank, r.place = keyOf(d.line, step), step.spell, step.learn or not C.recipeKnown(step.spell), nil, nil
	r.sign:SetTexture(stepOpen[r.key] and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
	r.icon:SetTexture(S.recipeIcon(step.spell))
	r.number:SetText(tostring(d.n))
	r.name:SetWidth(CELLS.name[2])
	r.name:SetText(S.recipeName(step.spell))
	r.times:SetText("x" .. step.crafts)
	r.range:SetText(step.from .. " > " .. step.to)
	r.cost:SetText(step.cost and D.money(step.cost) or "|cff9d9d9d?|r")
	r.from:SetText(fromText(step))
end
-- The next rank is a thing to do too: when it can be learned, and from whom.
local function fillLineRank(r, d)
	local way = d.way
	local quest = way.quests and way.quests[1]
	local go = way.who[1] or quest and quest.giver
	r.spell, r.key, r.line, r.rank, r.place = nil, nil, d.line, d.rank, go and go.place
	r.sign:SetTexture(nil)
	r.icon:SetTexture(KIND.trainer[3])
	r.number:SetText(tostring(d.n))
	r.name:SetWidth(CELLS.range[1] - CELLS.name[1] - 6) -- there is no number of crafts
	r.name:SetText("|cffffd100" .. T(L(RANKS[d.rank][1] .. " kademesi", RANKS[d.rank][2] .. " rank")) .. "|r" .. (go and ": " .. go.place.name or ""))
	r.times:SetText("")
	r.range:SetText(way.skill and way.skill .. "+" or "")
	r.cost:SetText(way.fee and D.money(way.fee) or "")
	r.from:SetText(kindMark(way.kind == "book" and "vendor" or way.kind) .. T(way.kind == "book" and L("Kitap", "Book") or L(KIND[way.kind][1], KIND[way.kind][2])))
	r.about = {}
	if way.skill then r.about[1] = T(L("Beceri ", "Skill ")) .. way.skill .. (way.level and T(L(", seviye ", ", level ")) .. way.level or "") end
	if way.book or quest then r.about[#r.about + 1] = way.book and way.book[2] or quest.title end
	if go then r.about[#r.about + 1] = go.place.name .. ", " .. go.place.text end
end
local function fillOpened(r, step)
	local learn = fillStep(r, step)
	r.name:SetText(learn ~= "" and learn or "|cff40ff40" .. T(L("Bu tarifi biliyorsun", "You know this recipe")) .. "|r")
	r.learn:SetText("")
end
local function openedRow(parent)
	local r = recipeRow(parent)
	r:SetHeight(HEIGHT.opened - 2)
	return r
end

-- What stands under an open step: who has its recipe, and what else could be made.
local function addAround(list, line, step)
	addSource(list, step)
	local key, every = keyOf(line, step), S.every(line, step)
	local open = allOpen[key]
	S.others(line, step)
	if not open then
		local function also(other, wish) if other then list.add("other", fillOther, { line = line, step = step, other = other, wish = wish }) end end
		for _, other in ipairs(step.others) do if (other.hand or 0) > 0 then also(other) end end
		for _, other in ipairs(step.mine) do also(other) end
		also(step.ready, true)
		also(step.wish, true)
	end
	if #every > 0 then list.add("other", fillAll, { key = key, count = #every }) end
	if not open or #every == 0 then return end
	list.add("head", fillHead)
	local n = open == "all" and #every or math.min(#every, FIRST)
	for i = 1, n do list.add("choice", fillChoice, { line = line, step = step, other = every[i], wish = every[i].plan }) end
	if n < #every then list.add("other", fillAll, { key = key, more = #every - n }) end
end
local function addStep(list, line, step, n)
	list.add("step", fillLineStep, { line = line, step = step, n = n })
	if stepOpen[keyOf(line, step)] then
		list.add("opened", fillOpened, step)
		addAround(list, line, step)
	end
	if step.save then list.add("other", fillSave, step) end
end
-- The step to do now: large, with what is missing and a button for the next thing to do about it.
local function addNow(list, line, step)
	list.add("recipe", fillStep, step)
	local lacks = {}
	for _, re in ipairs(step.reagents) do
		local more = re.need - S.held(re.item)
		if more > 0 then lacks[#lacks + 1] = more .. " " .. S.itemName(re.item) end
	end
	local act
	if not step.learn and C.recipeKnown(step.spell) then
		act = { L("Tarifi aç", "Open recipe"), 130, function() openRecipe(step.spell) end, true, L("Meslek penceresinde bu tarifi açar.", "Opens this recipe in the profession window.") }
	else
		local go = step.how ~= "held" and step.how ~= "auction" and S.whereTo(step.spell)
		act = go and { L("Haritada göster", "Show on the map"), 130, function() showPlace(go.place) end, true, L("Tarifi kimden alacağını işaretler.", "Marks who has the recipe.") }
			or { L("Tarifin sayfası", "Recipe's page"), 130, function() UI.open({ spell = step.spell }) end, true, L("Tutarı, kaynağı ve malzemeleri.", "Its cost, source and materials.") }
	end
	list.add("action", fillAction, { #lacks == 0 and "|cff40ff40" .. T(L("Malzemelerin hazır", "You have the materials")) .. "|r"
		or "|cffff6060" .. T(L("Eksik: ", "Missing: ")) .. "|r|cffffffff" .. table.concat(lacks, ", ") .. "|r", { act } })
	addAround(list, line, step)
	if step.save then list.add("other", fillSave, step) end
end

-- A line that says more when the mouse is on it.
local function hintRow(parent)
	local r = lineRow(parent)
	r:SetHeight(HEIGHT.hint)
	r:EnableMouse(true)
	r:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.about, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", hideTip)
	return r
end
local function fillHint(r, d)
	r.about = d.about
	r.text:SetWidth(LIST_W - 12)
	fillLine(r, { "|cff9d9d9d" .. d[1] .. "|r" })
end

-- One rank of the way: what it costs, what to do now, what comes next up to the rank after it, and what to know besides.
local function fillStage(list, line, guide, stage)
	local step, prof = math.ceil(stage.to / 75), S.profs[line]
	local current = stage == guide.stages[1]
	local learn = stage.train or not prof and step == 1
	if #stage.steps > 0 then
		local shop = S.shopping(line, stage.to)
		stretch(list, line, stage, stage.to)
		local sums = { T(L("Alınacak ", "Still to get ")) .. D.money(shop.cost) .. pending(shop.unknown) }
		if stage.learning > 0 then sums[#sums + 1] = T(L("tarifler ", "recipes ")) .. D.money(stage.learning) end
		if stage.back + stage.sold > 0 then sums[#sums + 1] = T(L("satarsan döner ", "back if you sell ")) .. D.money(stage.back + stage.sold) end
		list.add("hint", fillHint, { table.concat(sums, "   "), about = priceText() })
	end
	if learn then
		local name = RANKS[step]
		list.text("section", (current and T(L("Şimdi yap: ", "Do now: ")) or "") .. T(L(name[1] .. " kademesini öğren", "Learn the " .. name[2] .. " rank")))
		fillRank(list, line, step)
	end
	local first = 1
	if current and not learn and stage.steps[1] then
		list.text("section", T(L("Şimdi yap", "Do now")))
		addNow(list, line, stage.steps[1])
		first = 2
	end
	local after = step < #RANKS and S.rankWay(line, step + 1)
	if stage.steps[first] or after then list.text("section", T(current and L("Sonra", "Next") or L("Sırayla yap", "Craft in this order"))) end
	for i = first, #stage.steps do addStep(list, line, stage.steps[i], i) end
	if after then list.add("step", fillLineRank, { line = line, rank = step + 1, way = after, n = #stage.steps + 1 }) end
	if current then
		local keep = prof and S.toKeep(line) or {}
		if #keep > 0 then list.text("section", T(L("Satma, sonra lazım", "Keep, needed later")) .. " (" .. #keep .. ")") end
		for _, row in ipairs(keep) do list.add("material", fillKeep, row) end
	end
	local rods = {}
	for _, spell in ipairs(line == 333 and ns.RODS or {}) do
		local r = ns.Recipes[spell]
		if r and r[F.LEARN] < stage.to and (current or r[F.LEARN] >= stage.from) and S.held(r[F.MADE]) == 0 then rods[#rods + 1] = S.recipe(spell) end
	end
	if #rods > 0 then list.text("heading", T(L("Büyüler asa ister: birer tane yap, tutara dahil değil", "Enchants take rods: make one of each, not in the costs"))) end
	for _, e in ipairs(rods) do list.add("recipe", fillEntry, e) end
	local quests = S.questRecipes(line, step == 1 and 0 or stage.to - 75, stage.to)
	local key = line .. ":quests" .. step
	if #quests > 0 then list.add("other", fillAll, { key = key, count = #quests, quests = true }) end
	for _, q in ipairs(allOpen[key] and quests or {}) do
		local what = "|T" .. S.recipeIcon(q.spell) .. ":15:15|t |cffffffff" .. S.recipeName(q.spell) .. "|r  |cff9d9d9d" .. q.learnAt .. "|r"
		list.add("line", fillLine, { what })
		local quest = kindMark("quest") .. "|cffffd100" .. q.title .. "|r"
		if q.giver then
			list.add("place", fillPlace, { quest .. "  " .. q.giver.place.name .. ", " .. (q.giver.place.dungeon and q.giver.place.dungeon .. ", " or "") .. q.giver.place.text,
				place = q.giver.place, source = "quest", indent = 24 })
		else
			list.add("line", fillLine, { "     " .. quest .. "  |cff9d9d9d" .. T(L("vereni bilinmiyor", "who gives it is not known")) .. "|r" })
		end
	end
end

-- The way through a profession: rank by rank, or with `stage` only that one.
local function fillGuide(list, line, guide, stage)
	if not stage then stretch(list, line, guide, "all") end
	local dearer = S.dearer(line, guide)
	if dearer then
		list.add("action", fillAction, { "|cffff8040" .. T(L("300'e kadar en ucuz rotadan pahalı: ", "To 300, dearer than the cheapest route by ")) .. "|r" .. D.money(dearer), { { L("En ucuza geç", "Use the cheapest"), 126, function()
			db().routeBy = "cost"
			S.forgetRoutes()
			UI.refresh()
		end, true, L("\"En az malzeme\" fiyata bakmaz. Aradaki fark malzeme ve tarif parasıdır; ürünleri satınca dönen para sayılmaz.",
			"\"Fewest materials\" does not look at prices. The difference is in materials and recipes, before you sell what you make.") } } })
	end
	local picked = S.picked(line)
	if picked > 0 then
		list.add("action", fillAction, { T(L("Senin seçtiğin tarifle: ", "With the recipe you chose: ")) .. picked .. T(L(" puan", " points")), { { L("Geri al", "Take back"), 96, function()
			S.picked(line, true)
			UI.refresh()
		end, true, L("Bir adım için seçtiğin tarif o puanlarda kalır. Bu, seçimlerini siler ve rotayı baştan hesaplar.",
			"The recipe you choose for a step stays for its points. This forgets your choices and works the route out again.") } } })
	end
	for _, one in ipairs(stage and { stage } or guide.stages) do
		if not stage then list.text("section", "|cffffffff" .. rankName(math.ceil(one.to / 75)) .. "  " .. one.from .. " - " .. one.to .. "|r") end
		fillStage(list, line, guide, one)
	end
	if guide.reached < (stage and stage.to or guide.target) then
		list.text("note", "|cffff6060" .. T(L("Rota ", "The route stops at ")) .. guide.reached .. T(db().trainer
			and L(" becerisinde duruyor: sonrasında yalnız düşen ya da görevle gelen tarifler puan verir. Tarifler sekmesi hepsini gösterir.",
				": after that only recipes that drop or come from quests give points. The Recipes tab shows them all.")
			or L(" becerisinde duruyor: bildiğin hiçbir tarif puan vermiyor. Tarifler sekmesi neleri öğrenebileceğini gösterir.",
				": none of your recipes gives points. The Recipes tab shows what you can learn.")) .. "|r")
	end
end

return otherRow, tableHead, choiceRow, stepRow, openedRow, hintRow, fillGuide, RANKS, rankName, rankSkills
end)()

-- The rank the page shows: the one that was clicked, else the one you are in. Returns its number, and its stage of the guide:
-- nil when it is behind you.
local rankOf = {} -- [skill line] = the one that was clicked
local function shownRank(line)
	local guide = S.guide(line)
	local step = rankOf[line] or guide.stages[1] and math.ceil(guide.stages[1].to / 75) or #RANKS
	for _, stage in ipairs(guide.stages) do if stage.to == step * 75 then return step, stage end end
	return step
end
function UI.showRank(line, step) -- on the Route page
	rankOf[line], selected = step, line
	for i = #trail, 1, -1 do trail[i] = nil end
	win.pages[2].list.toTop()
	UI.refresh()
end
local function fillRoute(list, line)
	local route = S.route(line)
	local step, stage = shownRank(line)
	if stage then return fillGuide(list, line, S.guide(line), stage) end
	if not route.done or rankOf[line] and step < #RANKS then
		return list.text("heading", "|T" .. READY .. ":16:16|t " .. T(L("Bu kademe tamam: ", "This rank is done: ")) .. rankName(step) .. " " .. rankSkills(step))
	end
	doneHeading(list)
	if addGroups(list, { ready = UI.split(allOf(line)).ready, lacking = {}, now = {}, later = {} }) == 0 then
		list.text("note", T(L("Elindeki malzemeyle yapabileceğin bir şey yok. Tarifler sekmesi hepsini gösterir.",
			"Nothing can be made with the materials you hold. The Recipes tab shows them all.")))
	end
end

-- What each profession costs from where you are to 300. The page takes one of them a frame: each is a route of its own.
local SPELLS = { [129] = 3273, [164] = 2018, [165] = 2108, [171] = 2259, [185] = 2550, [197] = 3908, [202] = 4036, [333] = 7411 } -- for the pictures
local function professionRow(parent)
	local r = materialRow(parent)
	r:SetScript("OnEnter", function(self)
		local g = self.guide
		local function row(tr, en, copper) GameTooltip:AddDoubleLine(T(L(tr, en)), D.money(copper), 1, 1, 1, 1, 1, 1) end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(ns.profName(self.line) .. "  " .. g.from .. " > " .. g.target, 1, 0.82, 0)
		row("Bütün malzemeler", "All the materials", g.cost)
		row("Öğrenilecek tarifler (tahmini)", "Recipes to learn (est.)", g.learning)
		row("Ürünleri satıcıya satarsan döner", "Back, if vendors get what you make", -g.back)
		if g.sold > 0 then row("Açık artırmada satarsan döner (tahmini)", "Back, if you sell materials you make (est.)", -g.sold) end
		GameTooltip:AddLine(T(L("Tıkla: adım adım rehberi", "Click: its guide, step by step")), 0.25, 1, 0.25)
		GameTooltip:Show()
	end)
	r:SetScript("OnClick", function(self) UI.open({ guide = self.line }) end)
	return r
end
local function net(g) return g.cost + g.learning - g.back - g.sold end
local function fillProfession(r, d)
	local g, p = d.guide, S.profs[d.line]
	r.line, r.guide = d.line, g
	r.icon:SetTexture(p and p.icon or SPELLS[d.line] and C.spellIcon(SPELLS[d.line]) or C.NO_ICON)
	r.badge:SetTexture(nil)
	r.name:SetText(ns.profName(d.line, p and p.name) .. (p and "  |cffffd100" .. p.rank .. "/" .. p.max .. "|r" or ""))
	r.name:SetTextColor(1, 1, 1)
	r.verdict:SetText(g.done and T(L("Tamam", "Done")) or g.from .. " > " .. g.target)
	r.verdict:SetTextColor(GREY[1], GREY[2], GREY[3])
	r.recipe:SetText(g.done and "" or "|cffffffff" .. D.money(net(g)) .. "|r" .. pending(g.unknown))
	r.chance:SetText(g.reached < g.target and "|cffff6060" .. T(L(g.reached .. " becerisinde duruyor", "stops at " .. g.reached)) .. "|r" or "")
end
local counting
local function fillCompare(list)
	local rows, wait = {}, nil
	for line in pairs(ns.PROFS) do
		if S.hasRoute(line) then
			local guide = S.guide(line, true)
			if guide then rows[#rows + 1] = { line = line, guide = guide } else wait = wait or line end
		end
	end
	table.sort(rows, function(a, b)
		local x, y = a.guide, b.guide
		if (x.reached < x.target) ~= (y.reached < y.target) then return y.reached < y.target end
		if net(x) ~= net(y) then return net(x) < net(y) end
		return a.line < b.line
	end)
	list.text("note", T(L("Her mesleği 300'e çıkarmanın tahmini tutarı, en ucuzu önce: malzemeler ve satın alınan tarifler, ürünlerin getirdiği para düşülmüş.",
		"What it costs to bring each profession to 300 (est.), the cheapest first: materials and bought recipes, less what the products bring.")))
	for _, row in ipairs(rows) do list.add("profession", fillProfession, row) end
	if not wait then return priceNote(list) end
	list.text("note", T(L("Hesaplanıyor...", "Working it out...")))
	if counting then return end
	counting = true
	C_Timer.After(0, function()
		counting = nil
		S.guide(wait)
		UI.refresh()
	end)
end

-- The page's buttons: the four ranks, and under them how the route is chosen and the professions side by side.
local BY = {
	{ "routeBy", "cost", 110, "En ucuz", "Cheapest", "Puanı en az paraya veren tarifler. Ürünün satıcıda, malzemeyse senin açık artırmanda ettiği para düşülür.",
		"The recipes that give a point for the least money. What the product brings is taken off: at a vendor, or for a material at your auction house." },
	{ "routeBy", "units", 140, "En az malzeme", "Fewest materials", "Fiyata bakmaz: en az malzeme harcayan tarifler. Kendi yaptığın malzeme, yapıldığı ham madde kadar sayılır (1 top keten = 2 keten); satıcıda hep bulunanlar neredeyse hiç sayılmaz.",
		"Whatever the prices: the recipes that use up the fewest materials. What you make yourself counts as what it is made of (1 bolt of linen = 2 linen); what vendors always have hardly counts." },
}
local function buildRoute(page)
	page.route = true
	page.by, page.ranks = {}, {}
	local width = (PAGE_W - 3 * 4) / #RANKS
	for step, name in ipairs(RANKS) do
		page.ranks[step] = plainChip(page, (step - 1) * (width + 4), 0, width, function()
			rankOf[selected or 0] = step
			page.list.toTop()
			UI.refresh()
		end)
		tooltip(page.ranks[step], L(name[1] .. " kademesi", "The " .. name[2] .. " rank"),
			L("Kademe nereden öğrenilir, ne alınır ve sırayla ne yapılır.", "Where the rank is learned, what to get and what to craft, in order."))
	end
	local x = 0
	for _, by in ipairs(BY) do
		local key, value = by[1], by[2]
		local b = plainChip(page, x, 1, by[3], function()
			db()[key] = value
			S.forgetRoutes()
			page.list.toTop()
			UI.refresh()
		end)
		b.key = key
		b.label:SetText(T(L(by[4], by[5])))
		tooltip(b, L(by[4], by[5]), L(by[6], by[7]))
		page.by[value] = b
		x = x + by[3] + 4
	end
	page.compare = plainChip(page, x, 1, PAGE_W - x, function() UI.open({ compare = true }) end)
	page.compare.label:SetText(T(L("Meslekleri karşılaştır", "Compare professions")))
	tooltip(page.compare, L("Meslekleri karşılaştır", "Compare professions"),
		L("Her mesleği 300'e çıkarmak kaça gelir: sende olmayanlar da.", "What each profession costs to 300, also the ones you do not have."))
	lightChip(page.compare, false)
	page.list = scrollList(page.body, TILE_H + 6 + 2 * (CHIP_H + 3) + 2, { heading = headingRow, section = sectionRow, note = noteRow, line = lineRow, fact = factRow,
		place = placeRow, material = materialRow, recipe = recipeRow, other = otherRow, head = tableHead, choice = choiceRow, step = stepRow, opened = openedRow, hint = hintRow, action = actionRow })
	function page.refresh()
		local line = fillTiles(page)
		for value, b in pairs(page.by) do lightChip(b, (db()[b.key] or ns.DEFAULTS[b.key]) == value) end
		local shown = line and shownRank(line)
		local first = line and S.guide(line).stages[1]
		for step, b in ipairs(page.ranks) do
			local behind = line and (not first or step * 75 < first.to)
			b.label:SetText((behind and "|T" .. READY .. ":12:12|t " or "") .. rankName(step) .. " " .. rankSkills(step))
			lightChip(b, step == shown)
			b:SetShown(line ~= nil)
		end
		page.list.start()
		if line then fillRoute(page.list, line) else noProfession(page.list) end
		page.list.finish()
	end
end

-- ---------------------------------------------------------------------------------------------
-- Recipes

-- The page's buttons: one click chooses, the number is what it would list. UI.choose has the rules.
local function chip(page, x, row, w, key, label, ...)
	local b = plainChip(page, x, row, w, function()
		UI.choose(key, C.shiftDown())
		page.list.toTop()
		UI.refresh()
	end)
	b.name = T(label)
	if ... then tooltip(b, label, ...) end
	function b.refresh(counts)
		local show, n = db().show, counts[key] or 0
		local on = show.view == key or show[key] == true
		lightChip(b, on)
		b.label:SetText((KIND[key] and kindMark(key) or "") .. b.name .. "  |cff" .. (on and "ffffff" or "9d9d9d") .. n .. "|r")
		b:SetAlpha((on or n > 0) and 1 or 0.55)
	end
	page.chips[key] = b
	return b
end

local function searchBox(page, w)
	local box = CreateFrame("EditBox", nil, page.body, "SearchBoxTemplate")
	box:SetSize(w - 8, CHIP_H)
	box:SetPoint("TOPLEFT", page, "TOPLEFT", 7, -(TILE_H + 6))
	box:SetAutoFocus(false)
	if box.SetMaxLetters then box:SetMaxLetters(40) end
	if box.Instructions then box.Instructions:SetText(T(L("Tarif, malzeme, yer ara", "Recipe, material, place"))) end
	box:HookScript("OnTextChanged", function(self)
		local now = ns.Parser.words(self:GetText())
		if table.concat(now, " ") == table.concat(words, " ") then return end
		words = now
		page.list.toTop()
		UI.refresh()
	end)
	box:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(T(L("Ara", "Search")), 1, 0.82, 0)
		GameTooltip:AddLine(T(L("Tarifin ya da malzemenin adı, bölge, canavar, satıcı, görev. Birkaç kelime yazarsan hepsi geçenler listelenir.",
			"The name of a recipe or a material, a zone, a creature, a vendor, a quest. With several words, what has all of them.")), 1, 1, 1, true)
		GameTooltip:Show()
	end)
	box:HookScript("OnLeave", hideTip)
	return box
end

-- What is searched for is in these professions, when the chosen one has none of it: "Cooking (3), Fishing (1)", or nil.
local function foundElsewhere(line)
	local found = {}
	for _, p in ipairs(#words > 0 and UI.professions() or {}) do
		local n = 0
		for _, spell in ipairs(p.line ~= line and ns.Planner.recipesOf(ns.Recipes, p.line) or {}) do
			if ns.Parser.hasAll(S.searchText(spell), words) then n = n + 1 end
		end
		if n > 0 then found[#found + 1] = p.name .. " (" .. n .. ")" end
	end
	return found[1] and table.concat(found, ", ")
end

-- Retail: the same in every other branch, by the names of the recipes and their materials. They can have four thousand
-- recipes, so it looks through some of them a frame and makes the page anew when it is done. Until then: nil, true.
local hunt
local HUNT, MOST = 200, 4 -- recipes a frame; branches to name
local function huntElsewhere(line)
	if #words == 0 then return nil end
	local key = line .. " " .. table.concat(words, " ")
	if not hunt or hunt.key ~= key then
		local h, wanted = { key = key }, words
		local branches, found = UI.professions(nil, true), {}
		local at, i, n = 1, 0, 0
		local function look()
			if hunt ~= h then return end -- something else is searched for by now
			for _ = 1, HUNT do
				local p = branches[at]
				if not p or #found == MOST then
					h.done, h.found = true, found[1] and table.concat(found, ", ")
					return UI.refresh()
				end
				local spell = p.line ~= line and ns.Planner.recipesOf(ns.Recipes, p.line)[i + 1]
				if spell then
					i = i + 1
					if ns.Parser.hasAll(S.namesText(spell), wanted) and not S.skip(spell, C.recipeKnown(spell)) then n = n + 1 end
				else
					if n > 0 then found[#found + 1] = p.name .. " (" .. n .. ")" end
					at, i, n = at + 1, 0, 0
				end
			end
			C_Timer.After(0, look)
		end
		hunt = h
		C_Timer.After(0, look)
	end
	return hunt.found, not hunt.done
end

-- Retail: the branches of the profession, with your skill in each; the one it shows is on the button.
local function branchMenu(page, x, y, w)
	local menu = CreateFrame("DropdownButton", nil, page.body, "WowStyle1DropdownTemplate")
	menu:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
	menu:SetWidth(w)
	local function isShown(line) return line == selected end
	local function show(line)
		turnTo(line)
		page.list.toTop()
		C_Timer.After(0, UI.refresh) -- the menu is made anew with the page: not while it still handles this click
	end
	menu:SetupMenu(function(_, root)
		local at = S.profs[selected or 0]
		for _, line in ipairs(at and at.parent and C.branchesOf(at.parent) or {}) do
			local p = S.profs[line]
			if p and ns.Branches[line][4] > 0 then
				root:CreateRadio(p.learned and p.name .. "  |cffffd100" .. p.rank .. "/" .. p.max .. "|r" or "|cff9d9d9d" .. p.name .. "|r",
					isShown, show, line)
			end
		end
	end)
	function menu.refresh()
		menu:SetShown(selected ~= nil)
		menu:GenerateMenu()
	end
	return menu
end

local function buildRecipes(page)
	page.chips = {}
	local x, gap = 186, 3
	page.search = searchBox(page, x)
	for _, def in ipairs({ { "all", 78, L("Hepsi", "All") }, { "known", 104, L("Bildiklerim", "Known") }, { "missing", 118, L("Bilmediklerim", "Not known") } }) do
		chip(page, x, 0, def[2], def[1], def[3])
		x = x + def[2] + gap
	end
	page.clear = button(page.body, x, -(TILE_H + 6), PAGE_W - x, L("Temizle", "Clear"), function()
		UI.chosen(true)
		page.search:SetText("")
		page.search:ClearFocus()
		page.list.toTop()
		UI.refresh()
	end)

	local ADD = L("Tıkla: yalnız bunlar. Shift + tıkla: seçili olanlara ekle.", "Click: only these. Shift + click: beside the chosen ones.")
	local TIP = {
		trainer = L("Bilmediklerinden, eğitmenin öğrettikleri.", "Of the ones you miss, what a trainer teaches."),
		vendor = L("Bilmediklerinden, satıcıda olanlar.", "Of the ones you miss, what a vendor sells."),
		quest = L("Bilmediklerinden, görev ödülü olanlar.", "Of the ones you miss, what a quest rewards."),
		drop = L("Bilmediklerinden, canavarlardan düşenler, sandıktan ya da kilitli kutudan çıkanlar.",
			"Of the ones you miss, what creatures drop, or a chest or lockbox holds."),
		other = C.isRetail and L("Bilmediklerinden, kalanlar: başarım, etkinlik, keşif ve kaynağı bilinmeyenler.",
			"Of the ones you miss, the rest: achievements, events, discoveries, and what has no known source.")
			or L("Nereden geldiği bilinmeyenler ve yalnız karşı tarafın alabildikleri. Bazıları oyunda hiç olmayabilir; yalnız burada ve aramada görünürler.",
			"No source is known, or only the other side can get it. Some may not be in the game at all; they are listed only here and by a search."),
	}
	local w = (PAGE_W + gap) / #S.KINDS
	for i, kind in ipairs(S.KINDS) do chip(page, (i - 1) * w, 1, w - gap, kind, L(KIND[kind][1], KIND[kind][2]), TIP[kind], ADD) end

	chip(page, 0, 2, 140, "points", L("Puan verenler", "Gives points"),
		L("Şimdi ya da ileride beceri puanı kazandıranlar. Puanı en ucuza gelen önce.",
			"The ones that bring skill points, now or later. The one with the cheapest point first."))
	chip(page, 143, 2, 156, "mats", L("Malzemesi bende", "Materials at hand"),
		L("Çantanda ve bankanda en az bir kez üretmeye yetecek malzeme olanlar.", "Your bags and bank hold enough for at least one."))
	if C.isRetail then
		page.branches = branchMenu(page, 306, -(TILE_H + 6) - 2 * (CHIP_H + 3) + 1, PAGE_W - 310)
	else
		page.here = chip(page, 302, 2, PAGE_W - 302, "here", L("Bu bölgede", "In this zone"),
			L("Bilmediklerinden, bulunduğun bölgede alabileceklerin: satıcısı, eğitmeni, görevi ya da düşüreni burada.",
				"Of the ones you miss, what you can get in the zone you are in: from a vendor, a trainer, a quest or a creature here."))
	end
	page.list = scrollList(page.body, TILE_H + 6 + 3 * (CHIP_H + 3) + 2, { heading = headingRow, note = noteRow, recipe = recipeRow })

	function page.refresh()
		local line, list = fillTiles(page), page.list
		local all = line and UI.recipes(line) or { counts = {}, shown = 0 }
		local zone = page.here and C.zone()
		zone = zone and C.zoneName(zone)
		if page.here then page.here.name = T(L("Bu bölgede", "In this zone")) .. (zone and (": " .. zone) or "") end
		if page.branches then page.branches.refresh() end
		for _, b in pairs(page.chips) do b.refresh(all.counts) end
		page.clear:SetEnabled(UI.chosen())
		list.start()
		if not line then
			noProfession(list)
		else
			local route, p = S.route(line), S.profs[line]
			if route and route.train then rankNote(list, line) end
			if p.learned == false then
				list.text("note", "|cffffd100" .. T(L("Bunu henüz öğrenmedin: " .. p.name .. ". Eğitmeni öğretir.",
					"You have not learned " .. p.name .. " yet. Its trainer teaches it.")) .. "|r")
			end
			if addGroups(list, all) == 0 then
				local others, looking
				if C.isRetail then others, looking = huntElsewhere(line) else others = foundElsewhere(line) end
				list.text("note", looking and T(L("Burada yok. Diğer dallara bakılıyor...", "Not here. Looking in the other branches...")) or others and T(L("Bu meslekte yok. Aradığın şurada var: ", "Not in this profession. What you search for is in: ")) .. others
					or T(L("Bu seçimle tarif yok. Temizle'ye basınca hepsi geri gelir.", "No recipe fits what is chosen. Clear brings them all back.")))
			end
		end
		list.finish()
	end
end

-- ---------------------------------------------------------------------------------------------
-- Cooldowns

-- One of S.cooldowns(): as a recipe's row, with the time that is left in a bar where that one has its skills. Recipes
-- that wait together are one row, which shows the best of them; its tooltip names them all.
local function cooldownRow(parent)
	local r = recipeRow(parent)
	r.strip:Hide()
	r.back = r:CreateTexture(nil, "BACKGROUND")
	r.back:SetTexture(BAR)
	r.back:SetVertexColor(0, 0, 0)
	r.back:SetPoint("TOPLEFT", r, "TOPLEFT", 50, -23)
	r.back:SetSize(202, 16)
	r.bar = CreateFrame("StatusBar", nil, r)
	r.bar:SetStatusBarTexture(BAR)
	r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 51, -24)
	r.bar:SetSize(200, 14)
	r.time = oneLine(text(r.bar, GameFontHighlightSmall, nil, "CENTER", 196))
	r.time:SetPoint("CENTER", r.bar, "CENTER", 0, 0)
	r:SetScript("OnEnter", function(self)
		local row = self.row
		local t, lines = S.timed[row.spell], {}
		if t.item then return gameTip(self, t.item, nil, L(CLICK_ITEM[1], CLICK_ITEM[2])) end
		if #row.spells > 1 then
			lines[1] = { " " }
			lines[2] = { "|cffffd100" .. T(L("Aynı süreyi paylaşanlar", "They share one cooldown")) .. "|r" }
			for _, spell in ipairs(row.spells) do
				local n = S.crafts(spell)
				lines[#lines + 1] = { D.icon(S.recipeIcon(spell)) .. S.recipeName(spell), n > 0 and "|cff40ff40" .. T(L("malzemen var", "materials at hand")) .. "|r"
					or "|cff9d9d9d" .. T(L("malzemen eksik", "materials missing")) .. "|r" }
			end
		end
		lines[#lines + 1] = L(CLICK[1], CLICK[2])
		lines[#lines + 1] = L(CLICK_FACTS[1], CLICK_FACTS[2])
		gameTip(self, ns.Recipes[row.spell][F.MADE], row.spell, unpack(lines))
	end)
	r:SetScript("OnClick", function(self, mouse)
		local t = S.timed[self.row.spell]
		if t.item then
			UI.open({ item = t.made })
		elseif mouse == "RightButton" then
			UI.open({ spell = self.row.spell })
		else
			openRecipe(self.row.spell)
		end
	end)
	return r
end

local function fillCooldown(r, row)
	local others = #row.spells - 1
	fillRecipe(r, row.spell, false, 1)
	r.row = row
	r.name:SetText(S.recipeName(row.spell) .. (others > 0 and "  |cff9d9d9d+" .. others .. "|r" or ""))
	r.learn:SetText(craftsText(row) .. (row.more > 0 and "|cff9d9d9d" .. T(L(", " .. row.more .. " tarifin daha malzemesi var",
		", and for " .. row.more .. (row.more == 1 and " other recipe" or " other recipes"))) .. "|r" or ""))
	local left = row.at and row.at > 0 and row.at - C.serverTime() or 0
	local whole = math.max(S.timed[row.spell].seconds, left, 1)
	r.bar:SetMinMaxValues(0, whole)
	r.bar:SetValue(row.at and whole - left or 0)
	if row.at == 0 then r.bar:SetStatusBarColor(0.15, 0.55, 0.15) else r.bar:SetStatusBarColor(0.25, 0.35, 0.85) end
	r.time:SetText(ns.Parser.stripEscapes(D.ready(row.at)))
end

local function fillAltCooldown(r, row)
	local others = #row.spells - 1
	fillLine(r, { D.classColored(row.name, row.class) .. ":  " .. D.icon(S.recipeIcon(row.spell)) .. S.recipeName(row.spell) ..
		(others > 0 and "  |cff9d9d9d+" .. others .. "|r" or ""), D.ready(row.at) })
end

local function buildCooldowns(page)
	page.list = scrollList(page.body, 0, { heading = headingRow, note = noteRow, line = lineRow, cooldown = cooldownRow })
	local ticking
	local function tick() -- the times go on while the page is in sight
		ticking = false
		if UI.isShown() and page:IsShown() and page.body:IsShown() then page.refresh() end
	end
	function page.refresh()
		local list, mine, alts, unseen = page.list, S.cooldowns(), S.altCooldowns(), S.altsUnseen()
		local ready = 0
		for _, row in ipairs(mine) do if row.at == 0 then ready = ready + 1 end end
		list.start()
		for i, row in ipairs(mine) do
			if i == 1 and ready > 0 then list.text("heading", T(L("Hazır", "Ready")) .. " (" .. ready .. ")") end
			if i == ready + 1 then list.text("heading", T(L("Bekliyor", "Waiting")) .. " (" .. #mine - ready .. ")") end
			list.add("cooldown", fillCooldown, row)
		end
		if #mine == 0 then
			list.text("note", T(L("Bu karakter bekleme süresi olan bir tarif bilmiyor. Mooncloth ve transmute gibi tarifler burada, kalan süreleriyle çıkar.",
				"This character knows no recipe with a cooldown. Recipes like Mooncloth and the transmutes show here, with the time that is left.")))
		end
		if #alts > 0 then list.text("heading", T(L("Diğer karakterlerin", "Your other characters"))) end
		for _, row in ipairs(alts) do list.add("line", fillAltCooldown, row) end
		if #unseen > 0 then
			list.text("note", T(L("Süreleri henüz bilinmiyor, birer kez gir: ", "Their cooldowns are not known yet, log in once with: ")) .. table.concat(unseen, ", "))
		end
		list.finish()
		if not ticking then
			ticking = true
			C_Timer.After(30, tick)
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- What a click opens over the page: everything made of a material; what a recipe costs and brings, where it is learned and
-- what it takes; or what to get for a route. Each can lead to the next one; Back goes the same way back (`trail`).

local function materialOf(item, need)
	local all, bags = S.held(item)
	return { item = item, count = bags, bank = math.max(all - bags, 0), need = need, verdict = S.judge(item) or NO_VERDICT,
		untold = S.untold(item), name = S.itemName(item) }
end

local function fillUses(list, item)
	list.add("material", fillMaterial, materialOf(item))
	if S.untold(item) then unreadNote(list, item) end
	local n = addGroups(list, UI.split(UI.usesOf(item)))
	local other, names = {}, {}
	for _, spell in ipairs(S.uses[item] or {}) do
		local line = ns.Recipes[spell][F.SKILL]
		if not S.ranks[line] and not S.skip(spell, false) then
			line = ns.Branches and ns.Branches[line][1] or line
			if not S.unread[line] then
				if not other[line] then names[#names + 1] = line end
				other[line] = (other[line] or 0) + 1
			end
		end
	end
	if #names > 0 then
		table.sort(names, function(a, b) return other[a] > other[b] end)
		list.text("heading", T(n > 0 and L("Diğer mesleklerde", "In other professions") or L("Yalnız diğer mesleklerde", "Only in other professions")))
		for _, line in ipairs(names) do
			list.add("line", fillLine, { T(ns.profName(line)), other[line] .. T(L(" tarif", other[line] == 1 and " recipe" or " recipes")) })
		end
	end
end

local function fillSpell(list, spell)
	local e = S.recipe(spell)
	list.add("recipe", fillEntry, e)
	for _, fact in ipairs(D.facts(spell)) do list.add("fact", fillLine, fact) end
	list.add("bar", fillBar, spell)
	list.text("heading", T(e.known and L("Kaynağı", "Source") or L("Nereden öğrenilir", "Where to learn it")))
	for _, item in ipairs(not e.known and not C.isRetail and ns.Recipes[spell][F.ITEMS] or {}) do
		list.add("material", fillPlan, { item = item, spell = spell, sold = C.tradeable(item) })
	end
	local function source(left, right, kind, npc)
		local place = npc and S.place(npc)
		list.add(place and "place" or "line", place and fillPlace or fillLine, { left, right, place = place, source = kind })
	end
	for _, s in ipairs(S.sources(spell)) do
		if s.kind == "trainer" and #s.details == 0 then -- many teach it: those of your side, the one to go to first
			s.details = {}
			for i, t in ipairs(S.trainers(spell)) do s.details[i] = { S.npcText(t.npc), npc = t.npc } end
			s.title = s.details[1] and s.text or nil
		end
		local several = s.title ~= nil or #s.details > 1
		source(kindMark(s.kind) .. "|cffffd100" .. (s.title or s.text) .. "|r", nil, s.kind, not several and s.details[1] and s.details[1].npc or nil)
		for _, d in ipairs(several and s.details or {}) do source("        " .. d[1], d[2], s.kind, d.npc) end
	end
	local p = S.profs[e.line]
	if p and p.learned == false then
		list.add("line", fillLine, { "|cffff6060" .. T(L("Önce şunu öğren: ", "Learn this first: ")) .. p.name .. "|r" })
	end
	list.text("heading", T(L("Malzemeleri", "What it takes")))
	local re = S.reagents(spell)
	for i = 1, #re, 2 do list.add("material", fillMaterial, materialOf(re[i], re[i + 1])) end
end

-- What to get for the route of a profession or a stretch of its guide, after what you hold.
local toAuctionator
local function fillShop(list, line, to)
	local shop = S.shopping(line, to)
	if not shop then return doneHeading(list) end
	local actions = {}
	if C.canShop() then
		actions[1] = { L("Auctionator listesi yap", "Make an Auctionator list"), 166, function() toAuctionator(line, to) end, anyToBuy(line, to),
			L("Satıcıların satmadıkları, sayılarıyla. Açık artırmada Auctionator bu listeyi arar; önceki listenin yerine geçer.",
				"What vendors do not sell, with how many. At the auction house Auctionator searches for this list; it takes the place of the last one.") }
	end
	actions[#actions + 1] = shopButton(line, to)
	list.add("action", fillAction, { T(L("Tutarı ", "All of it ")) .. "|cffffffff" .. D.money(shop.cost) .. "|r" .. pending(shop.unknown), actions })
	local function group(rows, kind, fill, tr, en)
		if #rows > 0 then list.text("heading", T(L(tr, en)) .. " (" .. #rows .. ")") end
		for _, row in ipairs(rows) do list.add(kind, fill, row) end
	end
	local learn, sold, others, listed = {}, {}, {}, {}
	local function toLearn(spell)
		if listed[spell] then return end
		listed[spell] = true
		learn[#learn + 1] = S.recipe(spell)
	end
	for _, step in ipairs(S.stepsTo(line, to)) do if step.learn then toLearn(step.spell) end end
	for _, m in ipairs(shop.make) do if not (C.recipeKnown(m.spell) or S.starts(m.spell)) then toLearn(m.spell) end end
	for _, row in ipairs(shop.buy) do table.insert(row.how == "vendor" and sold or others, row) end
	group(learn, "recipe", fillEntry, "Öğrenilecek tarifler", "Recipes to learn")
	group(others, "material", fillBuy, "Açık artırmadan al ya da topla", "Buy at the auction house or gather")
	group(sold, "material", fillBuy, "Satıcılardan al", "Buy from vendors")
	group(shop.make, "material", fillMake, "Kendin yap", "Make yourself")
	if #shop.buy == 0 then list.text("note", T(L("Rotanın bütün malzemeleri sende var.", "You hold all the materials of the route."))) end
	priceNote(list)
end

-- The skills a list of S.shopping is for.
local function reach(line, to)
	local guide = to and S.guide(line)
	if not guide then return S.route(line).from, S.route(line).target end
	for _, stage in ipairs(guide.stages) do if stage.to == to then return stage.from, to end end
	return guide.from, guide.target
end

-- The part of the list that vendors do not sell, as a list in Auctionator.
function toAuctionator(line, to)
	local rows = toBuy(line, to)
	if not rows then return end
	local from, target = reach(line, to)
	local name = "Reagent Forever: " .. ns.profName(line, S.profs[line] and S.profs[line].name) .. (to and " " .. from .. "-" .. target or "")
	if C.shoppingList(name, rows) then
		ns.Print(L("Auctionator'da alışveriş listesi hazır: ", "The shopping list is in Auctionator: ") .. name .. " (" .. #rows .. ")")
	else
		ns.Print(L("Auctionator listeyi almadı.", "Auctionator did not take the list."))
	end
end

local function detailTitle(at)
	if at.item then return T(L("Neye yarar: ", "What it is good for: ")) .. S.itemName(at.item) end
	if at.spell then return S.recipeName(at.spell) end
	if at.compare then return T(L("Meslekler 300'e kaça gelir", "What each profession costs to 300")) end
	local line = at.shop or at.guide
	local p, done = S.profs[line], nil
	local from, target
	if at.guide then
		local guide = S.guide(line)
		from, target, done = guide.from, guide.target, guide.done
	else
		done = S.shopping(line, at.to) == nil
		if not done then from, target = reach(line, at.to) end
	end
	return T(at.guide and L("Rehber: ", "Guide: ") or L("Alışveriş listesi: ", "Shopping list: ")) .. ns.profName(line, p and p.name) ..
		(done and "" or " " .. from .. " > " .. target)
end

local function buildDetail(page)
	page.back = button(page, 0, 0, 90, L("Geri", "Back"), function() UI.back() end)
	page.title = oneLine(text(page, GameFontNormal, GOLD, "LEFT", PAGE_W - 104))
	page.title:SetPoint("LEFT", page.back, "RIGHT", 10, 0)
	page.list = scrollList(page, 28, { heading = headingRow, note = noteRow, line = lineRow, fact = factRow, bar = barRow, place = placeRow,
		section = sectionRow, head = tableHead, choice = choiceRow, step = stepRow, opened = openedRow, hint = hintRow, material = materialRow, recipe = recipeRow, other = otherRow, action = actionRow, profession = professionRow })
	function page.refresh(at)
		local list = page.list
		page.title:SetText(detailTitle(at))
		list.start()
		if at.item then
			fillUses(list, at.item)
		elseif at.spell then
			fillSpell(list, at.spell)
		elseif at.compare then
			fillCompare(list)
		elseif at.guide then
			local guide = S.guide(at.guide)
			if guide.done then doneHeading(list) else fillGuide(list, at.guide, guide) end
		else
			fillShop(list, at.shop, at.to)
		end
		list.finish()
	end
end

function UI.open(at)
	local last = trail[#trail]
	if last and last.item == at.item and last.spell == at.spell and last.shop == at.shop and last.to == at.to
		and last.guide == at.guide and last.compare == at.compare then return end
	hideTip()
	trail[#trail + 1] = at
	UI.refresh()
	win.detail.list.toTop()
end

function UI.back()
	trail[#trail] = nil
	UI.refresh()
	if #trail > 0 then win.detail.list.toTop() end
end

-- ---------------------------------------------------------------------------------------------
-- Settings

-- sub: greyed out while sub() is false
local function check(page, x, y, key, label, tip, sub, after)
	local cb = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
	local lab = oneLine(text(page, GameFontHighlight, nil, "LEFT", PAGE_W - x - 34))
	lab:SetPoint("LEFT", cb, "RIGHT", 2, 1)
	lab:SetText(T(label))
	cb:SetScript("OnClick", function(self)
		db()[key] = self:GetChecked() and true or false
		if after then after() end
		UI.refresh()
	end)
	if tip then tooltip(cb, label, tip) end
	function cb.refresh()
		cb:SetChecked(db()[key] and true or false)
		local on = sub == nil or sub()
		if on then cb:Enable() else cb:Disable() end
		local c = on and WHITE or GREY
		lab:SetTextColor(c[1], c[2], c[3])
	end
	controls[#controls + 1] = cb
	return cb
end

local function heading(page, x, y, s)
	local f = text(page, GameFontNormal, GOLD)
	f:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
	f:SetText(T(s))
	return f
end

local function askReload() StaticPopup_Show("REAGENTFOREVER_RELOAD") end

local function buildSettings(page)
	StaticPopupDialogs.REAGENTFOREVER_RELOAD = {
		text = T("Bu, arayüz yeniden yüklenince uygulanır. Şimdi yüklensin mi?\n\nThis applies after the interface reloads. Reload now?"),
		button1 = YES or "Yes", button2 = NO or "No",
		OnAccept = function() ReloadUI() end,
		timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
	}
	heading(page, 4, -2, L("Malzemeler", "Materials"))
	check(page, 0, -18, "tooltip", L("Eşya bilgisinde hükmü göster", "Show the verdict on item tooltips"),
		L("Neye yarıyor, elindekiyle ne yapabilirsin. Shift basılıyken daha çok tarif.",
			"What it is good for and what you can make with what you hold. With Shift held: more recipes."))
	check(page, 0, -42, "loot", L("İşe yarayan malzeme düşünce sohbete yaz", "Tell in chat when a useful material drops"),
		L("Her malzeme için bir satır. Savaşta bekler, savaş bitince yazar.",
			"One line for each material. Held back in combat and written after it."))
	check(page, 24, -66, "lootAll", L("İşe yaramayanları da yaz", "Tell about the others too"),
		L("Yalnız bilmediğin tariflerde ya da başka mesleklerde kullanılanlar.",
			"The ones only recipes you have not learned or other professions use."), function() return db().loot end)

	local y = -90
	if next(S.timed) then
		check(page, 0, y, "cooldown", L("Bekleme süresi dolunca sohbete yaz", "Tell in chat when a cooldown is over"),
			L("Mooncloth ya da transmute yeniden yapılabildiğinde ve malzemen varsa tek satır.",
				"One line when Mooncloth or a transmute can be made again and you have the materials."))
		check(page, 0, y - 24, "cooldownScreen", L("Bekleme süresi dolanı ekranda göster", "Show on the screen that a cooldown is over"),
			L("Oyuna girince hazır olanlar, diğer karakterlerininkiler de, ve oynarken süresi dolanlar; birkaç saniyeliğine ekranın üstünde.",
				"What is ready when you enter the game, your other characters' too, and what becomes so while you play; at the top of the screen for some seconds."))
		y = y - 48
	end
	check(page, 0, y, "click", L("Çantada Ctrl + tık: malzemenin tarifleri", "Ctrl + click in the bags: the material's recipes"),
		C.isRetail and L("Sohbetteki bağlantılarda da çalışır.", "Works on links in chat too.")
			or L("Ctrl + sağ tık: mesleğinin rotası. Sohbetteki bağlantılarda da çalışır.",
				"Ctrl + right click: its profession's route. Works on links in chat too."))

	y = y - 38
	if not C.isRetail then
		heading(page, 4, y, L("Rota", "Route"))
		check(page, 0, y - 16, "trainer", L("Öğrenebileceğin tarifleri de kullan", "Use recipes you can still learn too"),
			L("Rota henüz bilmediğin, eğitmenin öğrettiği ya da satıcının sattığı tarifleri de sayar ve bunu yazar.",
				"The route also counts recipes you do not know yet that a trainer teaches or a vendor sells, and says so."), nil, S.forgetRoutes)
		y = y - 54
	end

	heading(page, 4, y, L("Minimap", "Minimap"))
	check(page, 0, y - 16, "minimap", L("Minimap düğmesini göster", "Show the minimap button"),
		L("Shift + sol tık düğmeyi gizler, sürükleyince yeri değişir. /rf minimap de açıp kapatır.",
			"Shift + left click hides the button, dragging moves it. /rf minimap does the same as this box."), nil,
		function() UI.showMinimap(db().minimap) end)
	y = y - 54

	heading(page, 4, y, "Dil / Language")
	local lang = button(page, 0, y - 18, 180, "", function()
		db().lang = (db().lang or ns.lang) == "tr" and "en" or "tr"
		askReload()
		UI.refresh()
	end)
	function lang.refresh() lang:SetText((db().lang or ns.lang) == "tr" and T("Türkçe") or "English") end
	tooltip(lang, "Dil / Language", L("Arayüz yeniden yüklenince uygulanır.", "Applies after the interface reloads."),
		L("Tıkla: değiştir", "Click: change"))
	controls[#controls + 1] = lang
	page.lang = lang
	check(page, 200, y - 17, "realLetters", L("Gerçek Türkçe harfler", "Native Turkish letters"),
		L("Oyunun yazı tipinde ş, ğ ve ı yok, kutu görünürler. Yazı tipini değiştirdiysen aç.",
			"The game's font has no s-cedilla, g-breve and dotless i: they show as boxes. Turn it on if you changed the font."),
		nil, askReload)

	heading(page, 4, y - 58, L("Banka", "Bank"))
	page.bank = text(page, GameFontHighlightSmall, WHITE, "LEFT", PAGE_W - 8)
	page.bank:SetPoint("TOPLEFT", page, "TOPLEFT", 4, y - 76)

	local data = text(page, GameFontHighlightSmall, GREY, "LEFT", PAGE_W - 8)
	data:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 4, 2)
	data:SetText(T(L("Tarif verisi: ", "Recipe data: ")) .. (ns.DATA and ns.DATA.source .. ", " .. ns.DATA.built or "?"))
	function page.refresh()
		for _, c in ipairs(controls) do c.refresh() end
		local counts, addon
		if not C.isRetail then counts, addon = C.savedBank() end
		local best = C.BAG_ADDON
		if C.isRetail then
			page.bank:SetText(T(L("Bankanı ve birlik bankanı oyun kendisi sayar, ek bir addon gerekmez.",
				"The game itself counts your bank and your warband bank; no other addon is needed.")))
		elseif not addon then
			page.bank:SetText(T(L("Çanta addon'u bulunamadı. Önerilen: " .. best .. ". Bagnon ve Baganator da okunur.",
				"No bag addon found. Recommended: " .. best .. ". Bagnon and Baganator are read too.")))
		else
			page.bank:SetText(T(L("Okunduğu yer: ", "Read from: ")) .. "|cff40ff40" .. addon .. "|r" ..
				(addon ~= best and T(L(" (önerilen: " .. best .. ")", " (recommended: " .. best .. ")")) or "") ..
				(next(counts) == nil and ("\n" .. T(L("Bu karakterin bankası kayıtlı değil ya da boş: bankaya bir kez uğra.",
					"This character's bank is not recorded or is empty: visit the bank once."))) or ""))
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- The minimap button: a click opens or closes the window, Shift + left click hides the button (the settings and
-- /rf minimap bring it back), dragging moves it round the minimap.

local mini
-- Which quarters of the minimap are round, for addons that change its shape: bottom right, bottom left, top right, top left.
local ROUND = {
	ROUND = { true, true, true, true }, SQUARE = {},
	["CORNER-TOPLEFT"] = { [4] = true }, ["CORNER-TOPRIGHT"] = { [3] = true },
	["CORNER-BOTTOMLEFT"] = { [2] = true }, ["CORNER-BOTTOMRIGHT"] = { [1] = true },
	["SIDE-LEFT"] = { [2] = true, [4] = true }, ["SIDE-RIGHT"] = { [1] = true, [3] = true },
	["SIDE-TOP"] = { [3] = true, [4] = true }, ["SIDE-BOTTOM"] = { [1] = true, [2] = true },
	["TRICORNER-TOPLEFT"] = { [2] = true, [3] = true, [4] = true }, ["TRICORNER-TOPRIGHT"] = { [1] = true, [3] = true, [4] = true },
	["TRICORNER-BOTTOMLEFT"] = { [1] = true, [2] = true, [4] = true }, ["TRICORNER-BOTTOMRIGHT"] = { [1] = true, [2] = true, [3] = true },
}
local function placeMinimap()
	local angle = math.rad(tonumber(db().minimapAngle) or ns.DEFAULTS.minimapAngle)
	local x, y = math.cos(angle), math.sin(angle)
	local rx, ry = (Minimap:GetWidth() or 140) / 2 + 6, (Minimap:GetHeight() or 140) / 2 + 6
	local shape = ROUND[GetMinimapShape and GetMinimapShape() or "ROUND"] or ROUND.ROUND
	if shape[1 + (x < 0 and 1 or 0) + (y > 0 and 2 or 0)] then
		x, y = x * rx, y * ry
	else -- along the edges of a square corner
		x = math.max(-rx, math.min(x * (rx * math.sqrt(2) - 10), rx))
		y = math.max(-ry, math.min(y * (ry * math.sqrt(2) - 10), ry))
	end
	mini:ClearAllPoints()
	mini:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function UI.showMinimap(on)
	db().minimap = on and true or false
	if mini then mini:SetShown(db().minimap) end
end

function UI.buildMinimap()
	if mini or not Minimap then return end
	mini = CreateFrame("Button", "ReagentForeverMinimapButton", Minimap)
	mini:SetSize(31, 31)
	mini:SetFrameStrata("MEDIUM")
	mini:SetFrameLevel(8)
	mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	mini:RegisterForDrag("LeftButton")
	mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local icon = mini:CreateTexture(nil, "BACKGROUND")
	icon:SetTexture(LOGO)
	icon:SetSize(21, 21)
	icon:SetPoint("CENTER")
	local ring = mini:CreateTexture(nil, "OVERLAY")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	local function follow()
		local mx, my = Minimap:GetCenter()
		local cx, cy = GetCursorPosition()
		local scale = Minimap:GetEffectiveScale()
		if not (mx and cx and scale) then return end
		db().minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
		placeMinimap()
	end
	mini:SetScript("OnDragStart", function(self)
		hideTip()
		self:SetScript("OnUpdate", follow)
	end)
	mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	mini:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	mini:SetScript("OnClick", function(_, mouse)
		hideTip()
		if mouse == "LeftButton" and C.shiftDown() then
			UI.showMinimap(false)
			UI.refresh()
			ns.Print(L("Minimap düğmesi gizlendi. Geri getirmek için: /rf minimap ya da Ayarlar.",
				"The minimap button is hidden. To bring it back: /rf minimap or the Settings tab."))
		else
			UI.toggle()
		end
	end)
	mini:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Reagent Forever", 1, 0.82, 0)
		GameTooltip:AddLine(T(L("Sol ya da sağ tık: pencereyi aç / kapat", "Left or right click: open / close the window")), 1, 1, 1)
		GameTooltip:AddLine(T(L("Shift + sol tık: bu düğmeyi gizle", "Shift + left click: hide this button")), 1, 1, 1)
		GameTooltip:AddLine(T(L("Sürükle: yerini değiştir", "Drag: move it")), 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	mini:SetScript("OnLeave", hideTip)
	if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", placeMinimap) end
	placeMinimap()
	mini:SetShown(db().minimap ~= false)
end

-- ---------------------------------------------------------------------------------------------
-- On the screen: a cooldown that is over, in the frame the game uses for a recipe you learned, at the top of the screen.
-- It goes by itself, not while the mouse is over it; a click opens the recipe (another character's: the Cooldowns page), a
-- right click closes it. Three at a time.

local TOASTS, STAY, FADE = 3, 10, 1.5 -- seconds
local toasts, waiting = {}, {}

local function closeToast(f)
	if GameTooltip:IsOwned(f) then hideTip() end
	f:Hide()
	local row = table.remove(waiting, 1)
	if row then UI.toast(row) end
end

local function buildToast(i)
	local f = CreateFrame("Button", nil, UIParent)
	f:SetSize(312, 89)
	f:SetPoint("TOP", UIParent, "TOP", 0, -20 - (i - 1) * 86)
	f:SetFrameStrata("HIGH")
	f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	f.icon = f:CreateTexture(nil, "BACKGROUND", nil, -1)
	f.icon:SetSize(64, 64)
	f.icon:SetPoint("LEFT", f, "LEFT", 18, 0)
	f.icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	local art = f:CreateTexture(nil, "BACKGROUND")
	art:SetAtlas("recipetoast-bg")
	art:SetAllPoints(f)
	local title = oneLine(text(f, GameFontHighlight, nil, "CENTER", 200))
	title:SetPoint("TOP", f, "TOP", 33, -14)
	title:SetText(T(L("Bekleme süresi doldu", "Cooldown over")))
	f.name = oneLine(text(f, GameFontNormal, nil, "CENTER", 196))
	f.name:SetPoint("TOP", f, "TOP", 33, -40)
	f.crafts = oneLine(text(f, GameFontHighlightSmall, nil, "CENTER", 196))
	f.crafts:SetPoint("TOP", f.name, "BOTTOM", 0, -4)
	f:SetScript("OnUpdate", function(self, elapsed)
		self.age = self.age + math.min(elapsed, 0.1) -- a long hitch after the login does not eat its time
		if self:IsMouseOver() then self.age = math.min(self.age, STAY - 2) end
		if self.age >= STAY + FADE then return closeToast(self) end
		self:SetAlpha(math.min(self.age / 0.3, (STAY + FADE - self.age) / FADE, 1))
	end)
	f:SetScript("OnEnter", function(self)
		local spell = self.row.spell
		local t = S.timed[spell]
		gameTip(self, t.item or ns.Recipes[spell][F.MADE], spell, self.row.name and L("Tıkla: bütün süreler", "Click: all cooldowns")
			or t.item and L(CLICK_ITEM[1], CLICK_ITEM[2]) or L(CLICK[1], CLICK[2]), L("Sağ tık: kapat", "Right click: close"))
	end)
	f:SetScript("OnLeave", hideTip)
	f:SetScript("OnClick", function(self, mouse)
		local spell, name = self.row.spell, self.row.name
		closeToast(self)
		if mouse == "RightButton" then return end
		if not (name or S.timed[spell].item) then return openRecipe(spell) end
		if not (UI.isShown() and win.pages[UI.COOLDOWNS]:IsShown()) then UI.toggle(UI.COOLDOWNS) end
		if not name then UI.open({ item = S.timed[spell].made }) end
	end)
	f:Hide()
	toasts[i] = f
	return f
end

-- row: one of S.cooldowns() or S.altCooldowns()
function UI.toast(row)
	local f
	for i = TOASTS, 1, -1 do
		if not (toasts[i] and toasts[i]:IsShown()) then f = i end
	end
	if not f then
		waiting[#waiting + 1] = row
		return
	end
	f = toasts[f] or buildToast(f)
	f.row, f.age = row, 0
	f.icon:SetTexture(S.recipeIcon(row.spell))
	f.name:SetText(S.recipeName(row.spell) .. (#row.spells > 1 and "  |cff9d9d9d+" .. #row.spells - 1 .. "|r" or ""))
	f.crafts:SetText(row.name and D.classColored(row.name, row.class) or craftsText(row))
	f:SetAlpha(0)
	f:Show()
end
UI.toasts = toasts

-- ---------------------------------------------------------------------------------------------
-- The window

local TITLES = { { "Malzemeler", "Materials" }, { "Rota", "Route" }, { "Tarifler", "Recipes" }, { "Ayarlar", "Settings" },
	{ "Süreler", "Cooldowns" } }
local BUILD = { buildMaterials, buildRoute, buildRecipes, buildSettings, buildCooldowns }
local ORDER = { 1, 2, 3, 5, 4 } -- of the tabs; the numbers are saved (db.tab), so a new page comes last in the lists above
UI.COOLDOWNS = 5
local function hasTab(i) -- Retail has neither routes nor, yet, cooldowns: those pages stay away
	return BUILD[i] ~= nil and not (i == 2 and C.isRetail) and not (i == UI.COOLDOWNS and not next(S.timed))
end

local function build()
	win = CreateFrame("Frame", "ReagentForeverWindow", UIParent)
	UI.frame = win
	win:SetSize(W, H)
	win:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	win:SetFrameStrata("HIGH")
	win:SetToplevel(true)
	win:SetMovable(true)
	win:EnableMouse(true)
	win:SetClampedToScreen(true)
	win:Hide()

	-- the game's portrait frame (else a plain dark panel with the title on top)
	local title = "Reagent Forever v" .. ns.VERSION
	local ok, content = pcall(CreateFrame, "Frame", nil, win, "PortraitFrameTemplateNoCloseButton")
	local portrait = ok and content and true or false
	if portrait then
		content:SetAllPoints(win)
		if content.SetTitle then content:SetTitle(title) end
		if content.SetPortraitToAsset then pcall(content.SetPortraitToAsset, content, LOGO) end
	else
		content = CreateFrame("Frame", nil, win)
		content:SetAllPoints(win)
		local bg = content:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(content)
		bg:SetColorTexture(0.08, 0.07, 0.06, 0.97)
		local name = text(content, GameFontNormalLarge, GOLD, "CENTER")
		name:SetPoint("TOP", content, "TOP", 0, -10)
		name:SetText(title)
	end

	-- dragged by its title bar
	local drag = CreateFrame("Frame", nil, win)
	drag:SetPoint("TOPLEFT", win, "TOPLEFT", 60, 0)
	drag:SetPoint("TOPRIGHT", win, "TOPRIGHT", -30, 0)
	drag:SetHeight(28)
	drag:SetFrameLevel(content:GetFrameLevel() + 5)
	drag:EnableMouse(true)
	drag:RegisterForDrag("LeftButton")
	drag:SetScript("OnDragStart", function() win:StartMoving() end)
	drag:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)

	-- the close button, over the frame's border pieces (the portrait frame draws its title bar on high levels)
	local top = CreateFrame("Frame", nil, win)
	top:SetAllPoints(win)
	local close = CreateFrame("Button", nil, top, "UIPanelCloseButton")
	close:ClearAllPoints()
	if portrait then
		close:SetSize(19, 19)
		close:SetPoint("TOPRIGHT", win, "TOPRIGHT", -4, -1)
	else
		close:SetPoint("TOPRIGHT", win, "TOPRIGHT", -5, -5)
	end
	close:SetScript("OnClick", function() win:Hide() end)
	local function highest(f, best)
		best = math.max(best or 0, f:GetFrameLevel())
		if f.GetChildren then
			for _, child in ipairs({ f:GetChildren() }) do best = highest(child, best) end
		end
		return best
	end

	local okInset, inset = pcall(CreateFrame, "Frame", nil, content, "InsetFrameTemplate")
	if not (okInset and inset) then
		inset = CreateFrame("Frame", nil, content)
		local bg = inset:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(inset)
		bg:SetColorTexture(0, 0, 0, 0.5)
	end
	inset:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -86)
	inset:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -12, 14)

	local pages = {}
	win.pages = pages
	for i, def in ipairs(TITLES) do
		local page = CreateFrame("Frame", nil, inset)
		page:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -10)
		page:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -10, 10)
		page.title = L(def[1], def[2])
		page.body = CreateFrame("Frame", nil, page) -- what a detail hides
		page.body:SetAllPoints(page)
		BUILD[i](page)
		page:Hide()
		page:SetScript("OnShow", function()
			db().tab = i
			trail = {}
			UI.refresh()
		end)
		pages[i] = page
	end
	win.detail = CreateFrame("Frame", nil, inset)
	win.detail:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -10)
	win.detail:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -10, 10)
	buildDetail(win.detail)
	win.detail:Hide()

	-- the tabs: the game's, else plain buttons over the inset
	local tabsOk = TabSystemMixin and TabSystemOwnerMixin and Mixin and pcall(function()
		local tabs = CreateFrame("Frame", nil, inset, "TabSystemTemplate")
		tabs.tabTemplate = "TabSystemTopButtonTemplate"
		TabSystemMixin.OnLoad(tabs)
		tabs:SetPoint("BOTTOMLEFT", inset, "TOPLEFT", 18, 0)
		inset.TabSystem = tabs
		Mixin(inset, TabSystemOwnerMixin)
		TabSystemOwnerMixin.OnLoad(inset)
		inset:SetTabSystem(tabs)
		local ids = {}
		for _, i in ipairs(ORDER) do
			if hasTab(i) then ids[i] = inset:AddNamedTab(T(pages[i].title), pages[i]) end
		end
		inset:SetTab(ids[1])
		win.select = function(i) inset:SetTab(ids[i]) end
	end)
	if not tabsOk then
		if inset.TabSystem then inset.TabSystem:Hide() end
		local tabs = {}
		win.select = function(i)
			for j, page in ipairs(pages) do
				page:SetShown(j == i)
				if tabs[j] then tabs[j]:SetAlpha(j == i and 1 or 0.65) end
			end
		end
		local x = 8
		for _, i in ipairs(ORDER) do
			if hasTab(i) then
				local b = button(top, 0, 0, 110, pages[i].title, function() win.select(i) end)
				b:ClearAllPoints()
				b:SetPoint("BOTTOMLEFT", inset, "TOPLEFT", x, 3)
				tabs[i], x = b, x + 113
			end
		end
	end

	win:SetScript("OnShow", function()
		local level = highest(content) + 5
		top:SetFrameLevel(level)
		close:SetFrameLevel(level + 2)
		UI.refresh()
	end)
	tinsert(UISpecialFrames, "ReagentForeverWindow") -- Esc closes it
end

-- What is open, as things are now: the page, or the detail over it; and the list on the screen.
function UI.refresh()
	if ns.Tracker then ns.Tracker.refresh() end
	if not UI.isShown() then return end
	local at = trail[#trail]
	win.detail:SetShown(at ~= nil)
	if at then win.detail.refresh(at) end
	for _, page in ipairs(win.pages) do
		page.body:SetShown(at == nil)
		if not at and page:IsShown() then page.refresh() end
	end
end

-- Ctrl + click on a material in the bags: the Recipes page of the profession it is best for, searching for it (what was
-- chosen there is cleared); with the right button that profession's route. A material none of your professions use:
-- its own page.
function UI.showMaterial(item, route)
	if not ns.Recipes then return end
	if not win then build() end
	S.refreshProfs()
	local mine, line = {}, nil
	for _, p in ipairs(UI.professions(route, C.isRetail)) do mine[p.line] = true end
	local v = S.judge(item)
	for _, e in ipairs(v and v.entries or {}) do
		if mine[e.skillLine] then line = e.skillLine; break end
	end
	for i = #trail, 1, -1 do trail[i] = nil end
	away = nil
	hideTip()
	local tab = route and 2 or 3
	if not line then
		tab = 1
	else
		turnTo(line)
		if not route then
			local page = win.pages[3]
			UI.chosen(true)
			words = ns.Parser.words(S.itemName(item) or "")
			page.search:SetText(S.itemName(item) or "")
			page.search:ClearFocus()
		end
	end
	win:Show()
	win.select(tab) -- showing a page starts it anew, so its own page is opened after
	if line then
		UI.refresh()
		win.pages[tab].list.toTop()
	else
		UI.open({ item = item })
	end
end

function UI.isShown()
	return win ~= nil and win:IsShown() and true or false
end

-- Opens the Route page, of that profession, and `at` over it (as in `trail`).
function UI.show(line, at)
	if not win then build() end
	away = nil
	S.refreshProfs()
	if line then turnTo(line) end
	win:Show()
	win.select(2)
	trail = {}
	UI.refresh()
	if at then UI.open(at) end
end

-- /rf track: the profession on the Route page, or your first one; when one is tracked: stops.
function UI.track()
	if not ns.Tracker then return end
	local line = S.tracked()
	if not line then
		local first = UI.professions(true)[1]
		for _, p in ipairs(UI.professions(true)) do if p.line == selected then first = p end end
		line = first and first.line
	end
	if line then ns.Tracker.toggle(line) end
	return S.tracked()
end

-- Opens it (on that tab, else the last one); again: closes it.
function UI.toggle(tab)
	if not ns.Recipes then return end
	if not win then build() end
	away = nil
	local at = tab or db().tab or 1
	if not hasTab(at) then at = 1 end
	if win:IsShown() and (not tab or win.pages[tab]:IsShown()) then
		win:Hide()
		return
	end
	S.refreshProfs()
	win:Show()
	win.select(at)
	UI.refresh()
end
