local ADDON, ns = ...

-- The window (/rf), the Forever addons' own: the game's portrait frame with the logo and the version in its title, and
-- the game's tabs. Materials: what is in your bags and your bank and what it is good for. Route: what to craft next in
-- each of your professions. Recipes: all of them, what you can make now first, with where a missing one comes from, and
-- filters. Settings. A click on a material shows everything that is made of it; on a recipe you know, opens it in the
-- game's profession window; on a missing one, where it is learned and what it takes; and there on a vendor, a trainer, a
-- quest or a creature, puts a pin on the map. Every picture is the game's own. No secure frames, so nothing here is
-- restricted in combat. Esc closes it.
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

local win
local selected      -- skill line of the profession on the Route and the Recipes page
local controls = {} -- the controls of the Settings page, each with a refresh of its own
local words = {}    -- what the Recipes page searches for, folded
local trail = {}    -- what is open over the page, the one in sight last: { item = id } or { spell = id }

local function db() return ns.Core.db() end

-- ---------------------------------------------------------------------------------------------
-- What the pages show, without any frame (the test harness checks these too)

-- The materials in your bags and your bank: { { item, count = in the bags, bank, verdict, name }, ... }, best first.
function UI.materials()
	local out = {}
	if not S.ready() then return out end
	local bags = C.bagCounts(S.uses, {})
	for item in pairs(S.uses) do
		local n = bags[item] or 0
		local all, carried = S.held(item)
		local bank = math.max(all - carried, 0)
		if n > 0 or bank > 0 then
			out[#out + 1] = { item = item, count = n, bank = bank, verdict = S.judge(item), name = S.itemName(item) }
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

-- The character's crafting professions, sorted by name; with `route` only those a route can be made for.
function UI.professions(route)
	local has, out = {}, {}
	for _, r in pairs(ns.Recipes or {}) do has[r[F.SKILL]] = true end
	for line, p in pairs(S.profs) do
		if has[line] and not ns.GATHERING[line] and not (route and ns.NO_ROUTE[line]) then
			out[#out + 1] = { line = line, name = ns.profName(line, p.name), rank = p.rank, max = p.max, icon = p.icon }
		end
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

-- Recipes (S.recipe) by what you can do with them: { ready = you can make it now, lacking = you know it, materials are
-- missing, now = not learned, your skill is enough, later = it is not yet }, each with the best first.
function UI.split(entries)
	local out = { ready = {}, lacking = {}, now = {}, later = {} }
	for _, e in ipairs(entries) do
		table.insert(e.known and (e.crafts > 0 and out.ready or out.lacking) or e.state == V.SOON and out.later or out.now, e)
	end
	local function best(a, b)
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
	for i, spell in ipairs(ns.Planner.recipesOf(ns.Recipes, line)) do out[i] = S.recipe(spell) end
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
			local hidden = kinds.other and #words == 0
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
		if S.ranks[ns.Recipes[spell][F.SKILL]] then out[#out + 1] = S.recipe(spell) end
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
		C.openRecipe(spell)
	end
end

local CLICK = { "Tıkla: meslek penceresinde aç", "Click: open it in the profession window" }
local CLICK_MISSING = { "Tıkla: nereden öğrenilir (haritada), neler ister", "Click: where to learn it (on the map) and what it takes" }
local CLICK_ITEM = { "Tıkla: bununla neler yapılır", "Click: what is made of it" }

-- How a source of recipes is called and which of the game's pictures stands for it.
local KIND = {
	trainer = { "Eğitmen", "Trainer", "Interface\\Icons\\INV_Misc_Book_09" },
	vendor = { "Satıcı", "Vendor", "Interface\\MoneyFrame\\UI-GoldIcon" },
	quest = { "Görev", "Quest", "Interface\\GossipFrame\\AvailableQuestIcon" },
	drop = { "Düşen", "Drop", "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
	other = { "Diğer", "Other", C.NO_ICON },
}
local function kindMark(kind) return "|T" .. KIND[kind][3] .. ":13:13|t " end

-- The game's tooltip for a recipe, with every place a missing one comes from.
local function recipeTip(owner, spell, missing)
	local lines = {}
	if missing then
		lines[1] = { " " }
		for _, s in ipairs(S.sources(spell)) do
			lines[#lines + 1] = { kindMark(s.kind) .. "|cffffd100" .. s.text .. "|r" }
			for _, d in ipairs(#s.details > 1 and s.details or {}) do lines[#lines + 1] = { "    " .. d[1], d[2] or " " } end
		end
	end
	local click = missing and CLICK_MISSING or CLICK
	lines[#lines + 1] = L(click[1], click[2])
	gameTip(owner, ns.Recipes[spell][F.MADE], spell, unpack(lines))
end

-- A scrolling list, `top` below the page's top. start() begins a new fill, add(kind, fill, arg) puts a row of that kind
-- under the others, finish() shows them. Only the rows in sight exist: `makers[kind](child)` makes one when there is
-- none left to use again, and fill(row, arg) writes it. A kind's height is HEIGHT[kind].
local HEIGHT = { heading = 24, note = 34, line = 17, place = 20, material = 38, recipe = 66 }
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
local function fillPlace(r, d)
	r.place, r.source = d.place, d.source
	fillLine(r, d)
end

local function nameColor(f, item)
	local q = item and C.itemQuality(item)
	local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	if c then f:SetTextColor(c.r, c.g, c.b) else f:SetTextColor(1, 1, 1) end
end

-- ---------------------------------------------------------------------------------------------
-- Materials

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
	r:SetScript("OnEnter", function(self)
		gameTip(self, self.item, nil, L(CLICK_ITEM[1], CLICK_ITEM[2]))
	end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self) UI.open({ item = self.item }) end)
	return r
end

-- One of UI.materials(); with `need` how many of it a recipe takes.
local function fillMaterial(r, m)
	local v, best = m.verdict, m.verdict.entries[1]
	r.item = m.item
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
	r.verdict:SetText(D.headline(v))
	r.verdict:SetTextColor(c[1], c[2], c[3])
	r.verdict:SetWidth(best and 300 or LIST_W - 50)
	r.recipe:SetText(best and D.recipe(best) or "")
	r.chance:SetText(best and D.right(best) or "")
end

-- What the materials are good for, as the headings of the page.
local USE = {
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
		local _, addon = C.savedBank()
		if not addon then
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
		selected = self.line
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
	b.bar:SetMinMaxValues(0, p.max)
	b.bar:SetValue(p.rank)
	b.skill:SetText(p.rank .. "/" .. p.max)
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

-- A reagent of a recipe: its icon, what you hold of what it takes, and a coin on what a vendor sells.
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
	b:SetScript("OnEnter", function(self)
		if self.vendor then
			gameTip(self, self.item, nil, L("Satıcılar satar", "Vendors sell it"))
		else
			gameTip(self, self.item)
		end
	end)
	b:SetScript("OnLeave", hideTip)
	return b
end

local STRIP_W, STRIP_H = 132, 9

-- The skills of a recipe as the profession window shows them: a bar in its colours, orange, yellow, green, with the
-- skill each one starts at under it, the grey one at its end, and a white mark where your skill is.
local function skillStrip(parent)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(STRIP_W, STRIP_H + 13)
	f.back = f:CreateTexture(nil, "BACKGROUND")
	f.back:SetTexture(BAR)
	f.back:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1)
	f.back:SetSize(STRIP_W + 2, STRIP_H + 2)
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
		f.marks[i]:SetSize(2, STRIP_H + 4)
	end
	return f
end

-- `from`, and on a route `to`: the skills to mark.
local function fillStrip(f, spell, from, to)
	local r = ns.Recipes[spell]
	local stages = V.stages(r)
	local n = #stages
	local width = STRIP_W / math.max(n, 1)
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
				part:SetSize(width - (i < n and 1 or 0), STRIP_H)
			end
		end
		local value = s and s[2] or (i == n + 1 and (n > 0 and stages[n][3] or r[F.LEARN])) or nil
		number:SetShown(value ~= nil)
		if value then
			number:SetText(ns.hex(s and s[1] or "grey") .. value .. "|r")
			number:ClearAllPoints()
			if i == 1 then
				number:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -STRIP_H - 2)
			elseif i == n + 1 then
				number:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -STRIP_H - 2)
			else
				number:SetPoint("TOP", f, "TOPLEFT", (i - 1) * width, -STRIP_H - 2)
			end
		end
	end
	for i, skill in ipairs({ from or false, to or false }) do
		local at = skill and V.along(stages, skill)
		f.marks[i]:SetShown(at and true or false)
		if at then
			f.marks[i]:ClearAllPoints()
			f.marks[i]:SetPoint("TOP", f, "TOPLEFT", math.min(math.max(at * STRIP_W, 1), STRIP_W - 1), 2)
		end
	end
end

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
	r:SetScript("OnEnter", function(self) recipeTip(self, self.spell, self.missing) end)
	r:SetScript("OnLeave", hideTip)
	r:SetScript("OnClick", function(self)
		if self.missing then UI.open({ spell = self.spell }) else openRecipe(self.spell) end
	end)
	return r
end

-- The recipe's picture and its reagents, `crafts` times; the text gets the room they leave.
local function fillRecipe(r, spell, missing, crafts)
	local re = ns.Recipes[spell][F.REAGENTS]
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
	r.under:SetText(kind and T(kind) or "")
	if e.known then
		r.learn:SetText(craftsText(e))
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

local function capNote(list, line)
	local how, kind = S.nextRank(line)
	local s
	if how and kind == "book" then
		s = L("Beceri sınırındasın: sonraki kademeyi bir kitap öğretir: ", "You are at the skill cap: a book teaches the next rank: ")
	elseif how and kind == "quest" then
		s = L("Beceri sınırındasın: sonraki kademe bir görevle gelir: ", "You are at the skill cap: a quest gives the next rank: ")
	else
		s = L("Beceri sınırındasın: önce eğitmenden bir sonraki kademeyi öğren", "You are at the skill cap: train the next rank at your trainer first") ..
			(how and ": " or ".")
	end
	list.text("note", "|cffffd100" .. T(s) .. (how or "") .. "|r")
end

local function doneHeading(list)
	list.text("heading", T(L("Bu meslekte en yüksek beceriye ulaştın.", "You reached the highest skill in this profession.")))
end

local function noProfession(list)
	list.text("note", T(L("Bu karakterde üretim mesleği bulunamadı.", "No crafting profession found on this character.")))
end

-- ---------------------------------------------------------------------------------------------
-- Route

local function fillStep(r, step)
	fillRecipe(r, step.spell, step.learn, step.crafts)
	r.name:SetText(S.recipeName(step.spell))
	fillStrip(r.strip, step.spell, step.from, step.to)
	r.skill:SetText("|cffffd100x" .. step.crafts .. "|r")
	r.under:SetText(step.from .. " - " .. step.to)
	local learn = ""
	if step.learn then
		local how = step.how or "trainer"
		local _, source = S.sourceText(step.spell, { [how] = true })
		local who = source.kind == how and source.details[1] and source.details[1][1]
		if how == "vendor" then
			learn = "|cffffd100" .. T(L("Önce satın al: ", "Buy it first: ")) .. (who or T(L("satıcı", "a vendor"))) .. "|r"
		else
			learn = "|cffffd100" .. T(L("Önce öğren: ", "Learn it first: ")) .. (who or T(L("meslek eğitmeni", "profession trainer"))) .. "|r"
		end
	end
	r.learn:SetText(learn)
end

local function fillRoute(list, line)
	local route = S.route(line)
	if route.done then
		doneHeading(list)
		if addGroups(list, { ready = UI.split(allOf(line)).ready, lacking = {}, now = {}, later = {} }) == 0 then
			list.text("note", T(L("Elindeki malzemeyle yapabileceğin bir şey yok. Tarifler sekmesi hepsini gösterir.",
				"Nothing can be made with the materials you hold. The Recipes tab shows them all.")))
		end
		return
	end
	local plan = route.plan
	list.text("heading", route.prof.rank .. " > " .. route.target .. "  |cff9d9d9d" ..
		T(L("en az malzemeyle, tahmini sayılar", "with the fewest materials, estimated numbers")) .. "|r")
	if route.train then capNote(list, line) end
	for _, step in ipairs(plan.steps) do list.add("recipe", fillStep, step) end
	if plan.reached < route.target then
		list.text("note", "|cffff6060" .. T(L("Rota ", "The route stops at ")) .. plan.reached ..
			T(L(" becerisinde duruyor: bildiğin hiçbir tarif puan vermiyor. Tarifler sekmesi neleri öğrenebileceğini gösterir.",
				": none of your recipes gives points. The Recipes tab shows what you can learn.")) .. "|r")
	end
end

local function buildRoute(page)
	page.route = true
	page.list = scrollList(page.body, TILE_H + 6, { heading = headingRow, note = noteRow, recipe = recipeRow })
	function page.refresh()
		local line = fillTiles(page)
		page.list.start()
		if line then fillRoute(page.list, line) else noProfession(page.list) end
		page.list.finish()
	end
end

-- ---------------------------------------------------------------------------------------------
-- Recipes

-- The page's buttons: one click chooses, the number is what it would list. UI.choose has the rules.
local CHIP = { bgFile = BOX.bgFile, edgeFile = BOX.edgeFile, tile = true, tileSize = 16, edgeSize = 10,
	insets = { left = 2, right = 2, top = 2, bottom = 2 } }
local CHIP_H = 22
local function chip(page, x, row, w, key, label, ...)
	local b = CreateFrame("Button", nil, page.body, "BackdropTemplate")
	if b.SetBackdrop then b:SetBackdrop(CHIP) end
	b:SetSize(w, CHIP_H)
	b:SetPoint("TOPLEFT", page, "TOPLEFT", x, -(TILE_H + 6) - row * (CHIP_H + 3))
	light(b, ICON_LIGHT):SetAlpha(0.3)
	b.label = oneLine(text(b, GameFontHighlightSmall, nil, "CENTER", w - 8))
	b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
	b.name = T(label)
	b:SetScript("OnClick", function()
		UI.choose(key, C.shiftDown())
		page.list.toTop()
		UI.refresh()
	end)
	if ... then tooltip(b, label, ...) end
	function b.refresh(counts)
		local show, n = db().show, counts[key] or 0
		local on = show.view == key or show[key] == true
		paintChosen(b, on)
		local c = on and GOLD or WHITE
		b.label:SetTextColor(c[1], c[2], c[3])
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
		other = L("Nereden geldiği bilinmeyenler ve yalnız karşı tarafın alabildikleri. Bazıları oyunda hiç olmayabilir; yalnız burada ve aramada görünürler.",
			"No source is known, or only the other side can get it. Some may not be in the game at all; they are listed only here and by a search."),
	}
	local w = (PAGE_W + gap) / #S.KINDS
	for i, kind in ipairs(S.KINDS) do chip(page, (i - 1) * w, 1, w - gap, kind, L(KIND[kind][1], KIND[kind][2]), TIP[kind], ADD) end

	chip(page, 0, 2, 140, "points", L("Puan verenler", "Gives points"),
		L("Şimdi ya da ileride beceri puanı kazandıranlar.", "The ones that bring skill points, now or later."))
	chip(page, 143, 2, 156, "mats", L("Malzemesi bende", "Materials at hand"),
		L("Çantanda ve bankanda en az bir kez üretmeye yetecek malzeme olanlar.", "Your bags and bank hold enough for at least one."))
	page.here = chip(page, 302, 2, PAGE_W - 302, "here", L("Bu bölgede", "In this zone"),
		L("Bilmediklerinden, bulunduğun bölgede alabileceklerin: satıcısı, eğitmeni, görevi ya da düşüreni burada.",
			"Of the ones you miss, what you can get in the zone you are in: from a vendor, a trainer, a quest or a creature here."))
	page.list = scrollList(page.body, TILE_H + 6 + 3 * (CHIP_H + 3) + 2, { heading = headingRow, note = noteRow, recipe = recipeRow })

	function page.refresh()
		local line, list = fillTiles(page), page.list
		local all = line and UI.recipes(line) or { counts = {}, shown = 0 }
		local zone = C.zone()
		zone = zone and C.zoneName(zone)
		page.here.name = T(L("Bu bölgede", "In this zone")) .. (zone and (": " .. zone) or "")
		for _, b in pairs(page.chips) do b.refresh(all.counts) end
		page.clear:SetEnabled(UI.chosen())
		list.start()
		if not line then
			noProfession(list)
		else
			if S.route(line).train then capNote(list, line) end
			if addGroups(list, all) == 0 then
				local others = foundElsewhere(line)
				list.text("note", others and T(L("Bu meslekte yok. Aradığın şurada var: ", "Not in this profession. What you search for is in: ")) .. others
					or T(L("Bu seçimle tarif yok. Temizle'ye basınca hepsi geri gelir.", "No recipe fits what is chosen. Clear brings them all back.")))
			end
		end
		list.finish()
	end
end

-- ---------------------------------------------------------------------------------------------
-- What a click opens over the page: everything made of a material, or where a missing recipe is learned and what it
-- takes. Each can lead to the next one; Back goes the same way back (`trail`).

local function materialOf(item, need)
	local all, bags = S.held(item)
	return { item = item, count = bags, bank = math.max(all - bags, 0), need = need, verdict = S.judge(item), name = S.itemName(item) }
end

local function fillUses(list, item)
	list.add("material", fillMaterial, materialOf(item))
	local n = addGroups(list, UI.split(UI.usesOf(item)))
	local other, names = {}, {}
	for _, spell in ipairs(S.uses[item]) do
		local line = ns.Recipes[spell][F.SKILL]
		if not S.ranks[line] then
			if not other[line] then names[#names + 1] = line end
			other[line] = (other[line] or 0) + 1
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

local function fillSources(list, spell)
	local e = S.recipe(spell)
	list.add("recipe", fillEntry, e)
	list.text("heading", T(L("Nereden öğrenilir", "Where to learn it")))
	local function source(left, right, kind, npc)
		local place = npc and S.place(npc)
		list.add(place and "place" or "line", place and fillPlace or fillLine, { left, right, place = place, source = kind })
	end
	for _, s in ipairs(S.sources(spell)) do
		local several = #s.details > 1
		source(kindMark(s.kind) .. "|cffffd100" .. s.text .. "|r", nil, s.kind, not several and s.details[1] and s.details[1].npc or nil)
		for _, d in ipairs(several and s.details or {}) do source("        " .. d[1], d[2], s.kind, d.npc) end
	end
	if e.state == V.SOON and S.ranks[e.line] then
		list.add("line", fillLine, { "|cffff6060" .. T(L("Gereken beceri: ", "Skill needed: ")) .. e.learnAt .. T(L(", sende ", ", you have ")) .. S.ranks[e.line] .. "|r" })
	end
	list.text("heading", T(L("Malzemeleri", "What it takes")))
	local re = ns.Recipes[spell][F.REAGENTS]
	for i = 1, #re, 2 do list.add("material", fillMaterial, materialOf(re[i], re[i + 1])) end
end

local function buildDetail(page)
	page.back = button(page, 0, 0, 90, L("Geri", "Back"), function() UI.back() end)
	page.title = oneLine(text(page, GameFontNormal, GOLD, "LEFT", PAGE_W - 104))
	page.title:SetPoint("LEFT", page.back, "RIGHT", 10, 0)
	page.list = scrollList(page, 28, { heading = headingRow, note = noteRow, line = lineRow, place = placeRow, material = materialRow, recipe = recipeRow })
	function page.refresh(at)
		page.title:SetText(at.item and T(L("Neye yarar: ", "What it is good for: ")) .. S.itemName(at.item) or S.recipeName(at.spell))
		page.list.start()
		if at.item then fillUses(page.list, at.item) else fillSources(page.list, at.spell) end
		page.list.finish()
	end
end

function UI.open(at)
	local last = trail[#trail]
	if last and last.item == at.item and last.spell == at.spell then return end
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

	check(page, 0, -90, "click", L("Çantada Ctrl + tık: malzemenin tarifleri", "Ctrl + click in the bags: the material's recipes"),
		L("Ctrl + sağ tık: mesleğinin rotası. Sohbetteki bağlantılarda da çalışır.",
			"Ctrl + right click: its profession's route. Works on links in chat too."))

	heading(page, 4, -128, L("Rota", "Route"))
	check(page, 0, -144, "trainer", L("Öğrenebileceğin tarifleri de kullan", "Use recipes you can still learn too"),
		L("Rota henüz bilmediğin, eğitmenin öğrettiği ya da satıcının sattığı tarifleri de sayar ve bunu yazar.",
			"The route also counts recipes you do not know yet that a trainer teaches or a vendor sells, and says so."), nil, S.forgetRoutes)

	heading(page, 4, -182, "Dil / Language")
	local lang = button(page, 0, -200, 180, "", function()
		db().lang = (db().lang or ns.lang) == "tr" and "en" or "tr"
		askReload()
		UI.refresh()
	end)
	function lang.refresh() lang:SetText((db().lang or ns.lang) == "tr" and T("Türkçe") or "English") end
	tooltip(lang, "Dil / Language", L("Arayüz yeniden yüklenince uygulanır.", "Applies after the interface reloads."),
		L("Tıkla: değiştir", "Click: change"))
	controls[#controls + 1] = lang
	page.lang = lang
	check(page, 200, -199, "realLetters", L("Gerçek Türkçe harfler", "Native Turkish letters"),
		L("Oyunun yazı tipinde ş, ğ ve ı yok, kutu görünürler. Yazı tipini değiştirdiysen aç.",
			"The game's font has no s-cedilla, g-breve and dotless i: they show as boxes. Turn it on if you changed the font."),
		nil, askReload)

	heading(page, 4, -240, L("Banka", "Bank"))
	page.bank = text(page, GameFontHighlightSmall, WHITE, "LEFT", PAGE_W - 8)
	page.bank:SetPoint("TOPLEFT", page, "TOPLEFT", 4, -258)

	local data = text(page, GameFontHighlightSmall, GREY, "LEFT", PAGE_W - 8)
	data:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 4, 2)
	data:SetText(T(L("Tarif verisi: forever-db, ", "Recipe data: forever-db, ")) .. tostring(ns.DATA and ns.DATA.built or "?"))
	function page.refresh()
		for _, c in ipairs(controls) do c.refresh() end
		local counts, addon = C.savedBank()
		local best = C.BAG_ADDON
		if not addon then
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
-- The window

local TITLES = { { "Malzemeler", "Materials" }, { "Rota", "Route" }, { "Tarifler", "Recipes" }, { "Ayarlar", "Settings" } }
local BUILD = { buildMaterials, buildRoute, buildRecipes, buildSettings }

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
		for i, page in ipairs(pages) do ids[i] = inset:AddNamedTab(T(page.title), page) end
		inset:SetTab(ids[1])
		win.select = function(i) inset:SetTab(ids[i]) end
	end)
	if not tabsOk then
		if inset.TabSystem then inset.TabSystem:Hide() end
		local tabs = {}
		win.select = function(i)
			for j, page in ipairs(pages) do
				page:SetShown(j == i)
				tabs[j]:SetAlpha(j == i and 1 or 0.65)
			end
		end
		for i, page in ipairs(pages) do
			local b = button(top, 0, 0, 110, page.title, function() win.select(i) end)
			b:ClearAllPoints()
			b:SetPoint("BOTTOMLEFT", inset, "TOPLEFT", 8 + (i - 1) * 113, 3)
			tabs[i] = b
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

-- What is open, as things are now: the page, or the detail over it.
function UI.refresh()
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
	for _, p in ipairs(UI.professions(route)) do mine[p.line] = true end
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
		selected = line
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

-- Opens it (on that tab, else the last one); again: closes it.
function UI.toggle(tab)
	if not ns.Recipes then return end
	if not win then build() end
	away = nil
	local at = tab or db().tab or 1
	if not BUILD[at] then at = 1 end
	if win:IsShown() and (not tab or win.pages[tab]:IsShown()) then
		win:Hide()
		return
	end
	S.refreshProfs()
	win:Show()
	win.select(at)
	UI.refresh()
end
