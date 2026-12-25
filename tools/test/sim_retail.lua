-- Retail: professions in branches, reagents in qualities, recipes with ranks (the shared stubs are in game.lua).

-- ---------------------------------------------------------------------------------------------
-- What differs from WoW Forever

NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
UnitFullName = function() return "Mage", "Sim" end
local branchSkill = {}  -- [branch's skill line] = { skill, maximum }; the others are not learned: 0, 0
local slotsOf = {}      -- [spell] = reagentSlotSchematics
local toldOf = {}       -- [spell] = { sourceType, source text }
local openProf, linked, ready = nil, false, true -- the profession window: what it shows, someone else's, its list came
local ns
C_TradeSkillUI = {
	GetRecipeInfo = function(spell)
		return { learned = knownSpells[spell] == true, sourceType = toldOf[spell] and toldOf[spell][1] }
	end,
	GetRecipeSourceText = function(spell) return toldOf[spell] and toldOf[spell][2] end,
	GetRecipeSchematic = function(spell, recraft)
		assert(recraft == false, "isRecraft has to be given")
		return { recipeID = spell, reagentSlotSchematics = slotsOf[spell] or {} }
	end,
	GetProfessionInfoBySkillLineID = function(line)
		local b, s = ns.Branches[line], branchSkill[line] or { 0, 0 }
		return { professionID = line, professionName = b[3], parentProfessionID = b[1], parentProfessionName = ns.PROFS[b[1]][2],
			skillLevel = s[1], maxSkillLevel = s[2] }
	end,
	OpenRecipe = function(spell) opened = spell end,
	GetBaseProfessionInfo = function() return { professionID = openProf or 0 } end,
	IsTradeSkillLinked = function() return linked end,
	IsTradeSkillReady = function() return ready end,
}
local currencies = {}
C_CurrencyInfo = { GetCurrencyInfo = function(id) return { quantity = currencies[id] or 0 } end }
local warband, counted = {}, 0
do
	local old = C_Item.GetItemCount
	C_Item.GetItemCount = function(id, withBank, _, withReagents, withWarband)
		counted = counted + 1
		return old(id, withBank) + (withWarband and (warband[id] or 0) or 0)
	end
end
local menu -- the dropdown of the branches: menu.radios = { { text, on, pick }, ... }
do
	local old = CreateFrame
	CreateFrame = function(kind, name, parent, template)
		local f = old(kind, name, parent, template)
		if kind == "DropdownButton" then
			assert(template == "WowStyle1DropdownTemplate", "the game's dropdown")
			menu = f
			function f:SetupMenu(generator) self.generator = generator; self:GenerateMenu() end
			function f:GenerateMenu()
				self.radios = {}
				self.generator(self, { CreateRadio = function(_, label, isSelected, setSelected, data)
					self.radios[#self.radios + 1] = { text = label, on = isSelected(data), pick = function() setSelected(data) end }
				end })
			end
		end
		return f
	end
end

ns = loadAddon()
fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
runTimers()

local V, S, UI, C = ns.Verdict, ns.State, ns.UI, ns.Compat
local F = V.F
local CLASSIC, OUTLAND, MIDNIGHT = 2540, 2539, 2918 -- Tailoring's
local function reread() fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); runTimers() end
local function rebag() clock = clock + 3; fire("BAG_UPDATE_DELAYED"); runTimers() end
local function rowsOf(page, kind)
	local out = {}
	for _, r in ipairs(UI.frame.pages[page].list.rows) do if r.kind == kind then out[#out + 1] = r end end
	return out
end
local function entriesOf(list, kind)
	local out = {}
	for _, e in ipairs(list.entries) do if e.kind == kind then out[#out + 1] = e.arg end end
	return out
end

-- 1. The data: Retail's own, nothing of Forever's.
expect(ns.DATA.flavor == "retail" and S.ready() and ns.Core.tooltipHook == "TooltipDataProcessor", "Retail data loaded, the tooltip is hooked")
expect(ns.Npcs == nil and ns.VendorGoods == nil, "and none of WoW Forever's")

-- 2. No profession: the professions, not their branches.
local LINEN, BOLT = 2589, 2963
expect(showTip(LINEN).head:find("Not used by your professions: ", 1, true) ~= nil, "no profession: " .. ns.Parser.stripEscapes(showTip(LINEN).head))
local _, tailors = showTip(LINEN).head:gsub("Tailoring", "")
expect(tailors == 1, "a profession is named once, not each of its branches")

-- 3. A branch with its own skill.
profs = { { "Tailoring", 10, 300, 197 } }
branchSkill[CLASSIC] = { 10, 300 }
knownSpells[BOLT] = true
reread()
local tip = showTip(LINEN)
expect(tip.head:find("Keep - gives skill points", 1, true) ~= nil and tip.lines[4]:find("Classic Tailoring|r || |cffffd10010/300", 1, true) ~= nil,
	"a known recipe: keep, under the branch with its own skill")
expect(S.ranks[OUTLAND] == 0 and S.profs[OUTLAND].learned == false and S.profs[2548] == nil, "the profession's other branches are there as not learned, Cooking's are not")

-- 4. A branch that is not learned.
local NETHERWEAVE = 21877
tip = showTip(NETHERWEAVE)
expect(tip.head:find("Keep - learn Outland Tailoring first", 1, true) ~= nil, "a material of a branch you have not learned: learn it first")
expect(tip.lines[4]:find("Outland Tailoring|r || |cff808080not learned yet", 1, true) ~= nil, "and no 0/0 next to it")

-- 5. Every branch has its own highest skill, and nothing is trained in between.
do
	local LEGION = 2534
	local spell, item
	for s, r in pairs(ns.Recipes) do
		if r[F.SKILL] == LEGION and r[F.GREY] > 100 and r[F.TRAINER] >= 0 and not ns.RankBefore[s] and (not spell or s < spell) then spell, item = s, r[F.REAGENTS][1] end
	end
	local function entry()
		for _, e in ipairs(S.judge(item).entries) do if e.spell == spell then return e end end
	end
	knownSpells[spell] = true
	branchSkill[LEGION] = { 99, 100 }
	reread()
	expect(entry().state == V.NOW and entry().points, "Legion 99/100, a recipe that is grey at " .. ns.Recipes[spell][F.GREY] .. ": points")
	branchSkill[LEGION] = { 100, 100 }
	reread()
	expect(entry().state == V.MAKE and not entry().points, "at 100/100 none, and not \"train the next rank\"")
	expect(not S.recipe(spell).points and S.recipe(spell).state == V.MAKE, "the window agrees")
	knownSpells[spell], branchSkill[LEGION] = nil, nil
	reread()
end

-- 6. The qualities of a reagent are one material.
do
	local first, spell
	for item, better in pairs(ns.Qualities) do
		for _, s in ipairs(#better == 2 and S.uses[item] or {}) do
			local r = ns.Recipes[s]
			if r[F.SKILL] == 2831 and r[F.TRAINER] >= 0 and not ns.RankBefore[s] and (not first or item < first) then first, spell = item, s end
		end
	end
	local second, third = ns.Qualities[first][1], ns.Qualities[first][2]
	branchSkill[2831] = { 1, 100 }
	reread()
	expect(showTip(third).head == showTip(first).head and showTip(first).head ~= "", "item " .. third .. " has the verdict of " .. first .. ": " .. ns.Parser.stripEscapes(showTip(first).head))
	local before = #chat
	rebag() -- the baseline
	bag = { { second, 2 }, { third, 3 } }
	warband[first] = 10
	rebag()
	expect(#chat == before + 1 and (chat[#chat]:find("Hitem:" .. second, 1, true) or chat[#chat]:find("Hitem:" .. third, 1, true)),
		"two qualities at once: one line in the chat, with the link of the one that came")
	local all, bags = S.held(third)
	expect(all == 15 and bags == 5, "what you hold is all of them, with the warband bank: " .. bags .. " and " .. (all - bags))
	expect(showTip(second).body:find("You have || 5, in the bank 10", 1, true) ~= nil, "and the tooltip says so")
	S.forgetHeld()
	counted = 0
	local rows = UI.materials()
	expect(counted < 2500, "the game is asked once for a material you do not hold (" .. counted .. " times in all)")
	expect(#rows == 1 and rows[1].item == first and rows[1].count == 5 and rows[1].bank == 10, "one row on the Materials page")
	BagForeverDB = { realms = { Sim = { Mage = { updated = 1, bank = { [6] = { items = { first .. ";400" } } } } } } }
	clock = clock + 3
	expect((S.held(first)) == 15, "the game counts the bank itself: no bag addon is asked")
	BagForeverDB = nil
	bag, warband = {}, {}
	rebag()
end

-- 7. A place in a recipe that takes any of several materials.
do
	local spell = 1228994
	local re = ns.Recipes[spell][F.REAGENTS]
	local function slot(n, ...)
		local out = { required = true, quantityRequired = n, reagentType = 1, reagents = {} }
		for i, id in ipairs({ ... }) do out.reagents[i] = { itemID = id } end
		return out
	end
	expect(S.reagents(spell) == re, "the game does not say: the list in the data")
	local a, b, c = re[1], re[3], re[5]
	slotsOf[spell] = { slot(4, a, b), slot(6, c), { required = false, quantityRequired = 1, reagents = { { itemID = 1 } } },
		{ required = true, quantityRequired = 5, reagents = { { currencyID = 1 } } } }
	bag = { { b, 9 }, { c, 12 } }
	rebag()
	local now = S.reagents(spell)
	expect(#now == 4 and now[1] == b and now[2] == 4 and now[3] == c and now[4] == 6, "either of two: the one you hold; nothing optional, no currency")
	expect((S.crafts(spell)) == 0, "without the currency it takes as well: not one")
	currencies[1] = 50
	expect((S.crafts(spell)) == 2, "with it the materials are enough for 2")
	bag = { { a, 40 }, { c, 12 } }
	rebag()
	expect(S.reagents(spell)[1] == a, "the other one when you hold more of it")
	local free -- a recipe the game has not been asked about yet: what it said is kept
	for s, r in pairs(ns.Recipes) do if s ~= spell and r[F.SKILL] == MIDNIGHT and (not free or s < free) then free = s end end
	slotsOf[free] = { slot(8, a, b), slot(2, c), slot(3, c) }
	slotsOf[free][1].variableQuantities = { { reagent = { itemID = b }, quantity = 2 } }
	bag = { { a, 9 }, { b, 6 }, { c, 12 } }
	rebag()
	now = S.reagents(free)
	expect(now[1] == b and now[2] == 2, "a material that takes another count than the others: 6 at 2 each go further than 9 at 8 each")
	expect(#now == 4 and now[3] == c and now[4] == 5 and (S.crafts(free)) == 2, "the same material in two places: both counts together")
	slotsOf[free] = nil
	bag = {}
	rebag()
end

-- 8. Recipes with ranks, and ones nobody can learn any more.
do
	local third
	for s, before in pairs(ns.RankBefore) do
		if ns.RankBefore[before] and ns.Recipes[s][F.SKILL] == 2534 and ns.Recipes[s][F.TRAINER] >= 0 and (not third or s < third) then third = s end
	end
	local second = ns.RankBefore[third]
	local first = ns.RankBefore[second]
	profs, branchSkill[2534] = { { "Tailoring", 10, 300, 197 } }, { 100, 100 }
	local function shown()
		reread()
		local out = {}
		for _, s in ipairs({ first, second, third }) do out[#out + 1] = S.skip(s, C.recipeKnown(s)) and "-" or "+" end
		return table.concat(out)
	end
	expect(shown() == "+--", "a recipe with three ranks: the first")
	knownSpells[first] = true
	expect(shown() == "++-", "with it: the next one too")
	knownSpells[second] = true
	expect(shown() == "-++", "the one below what you have goes")
	knownSpells[first], knownSpells[second], knownSpells[third] = nil, nil, true
	expect(shown() == "--+", "with the last: only that, also when the game no longer counts the lower ones as known")
	knownSpells[third] = nil

	local gone, item
	for s, r in pairs(ns.Recipes) do
		if r[F.TRAINER] < 0 and #S.uses[r[F.REAGENTS][1]] > 1 and (not gone or s < gone) then gone, item = s, r[F.REAGENTS][1] end
	end
	local line = ns.Recipes[gone][F.SKILL]
	local parent = ns.Branches[line][1]
	profs = { { ns.PROFS[parent][2], 10, 300, parent } }
	branchSkill[line] = { 1, 100 }
	local function listed()
		reread()
		local v = S.judge(item)
		for _, e in ipairs(v and v.entries or {}) do if e.spell == gone then return true end end
		return false
	end
	expect(not listed(), "a recipe nobody can learn any more is left out")
	knownSpells[gone] = true
	expect(listed(), "unless you have it")
	knownSpells[gone], branchSkill[line], branchSkill[2534] = nil, nil, nil
	profs = { { "Tailoring", 10, 300, 197 } }
	reread()
end

-- 9. The window: no route, a tile for each profession, a menu of its branches.
branchSkill[MIDNIGHT] = { 20, 100 }
reread()
local lists = {}
for s, r in pairs(ns.Recipes) do lists[r[F.SKILL]] = (lists[r[F.SKILL]] or 0) + 1 end
UI.toggle(2)
expect(UI.isShown() and not UI.frame.pages[2]:IsShown() and UI.frame.pages[1]:IsShown(), "there is no Route page: the materials open instead")
expect(next(S.timed) == nil and #S.cooldowns() == 0 and #S.altCooldowns() == 0, "no cooldowns there yet")
UI.toggle(UI.COOLDOWNS)
for _, page in ipairs(UI.frame.pages) do expect(page:IsShown() == (page == UI.frame.pages[1]), "only that one: " .. page.title) end
expect(#rowsOf(1, "note") == 1, "without materials one note, and nothing about a bag addon")
UI.toggle(3)
local tiles = UI.frame.pages[3].tiles
expect(#tiles == 1 and tiles[1].name:GetText() == "Tailoring" and tiles[1].line == MIDNIGHT and tiles[1].skill:GetText() == "20/100",
	"one tile for Tailoring, on the newest branch you have learned")
expect(#menu.radios == 12 and menu.radios[1].on and menu.radios[1].text:find("Midnight Tailoring  |cffffd10020/100", 1, true) ~= nil, "a menu with its twelve branches")
expect(menu.radios[11].text == "|cff9d9d9dOutland Tailoring|r", "one you have not learned is grey")
local shown = UI.recipes(MIDNIGHT).shown
expect(shown > 20 and shown <= lists[MIDNIGHT] and entriesOf(UI.frame.pages[3].list, "recipe")[1].line == MIDNIGHT, "its recipes: " .. shown .. " of " .. lists[MIDNIGHT])
menu.radios[12].pick()
runTimers()
expect(tiles[1].line == CLASSIC and tiles[1].skill:GetText() == "10/300" and menu.radios[12].on and not menu.radios[1].on, "a click on Classic Tailoring: that branch")
local all = entriesOf(UI.frame.pages[3].list, "recipe")
local other = 0
for _, e in ipairs(all) do if ns.Recipes[e.spell][F.SKILL] ~= CLASSIC then other = other + 1 end end
expect(#all > 100 and other == 0 and #rowsOf(3, "note") == 0, "and its recipes only (" .. #all .. ")")
menu.radios[11].pick()
runTimers()
expect(rowsOf(3, "note")[1].text:GetText():find("You have not learned Outland Tailoring yet", 1, true) ~= nil and tiles[1].skill:GetText() == "not learned yet",
	"one you have not learned: it says so")
profs = { { "Tailoring", 10, 300, 197 }, { "Alchemy", 5, 100, 171 }, { "Fishing", 5, 100, 356 }, { "Herbalism", 5, 100, 182 } }
branchSkill[2906], branchSkill[2832] = { 5, 100 }, { 5, 100 }
reread()
expect(S.unread[356] == nil and #UI.professions() == 2 and tiles[1].name:GetText() == "Alchemy" and tiles[2].line == OUTLAND, "another profession gets its tile, the branch you chose stays; Fishing and Herbalism have none")

do
	local MIDNIGHT_MINING, CLASSIC_MINING = 2916, 2572
	local kept = profs
	profs = { { "Mining", 5, 100, 186 } }
	branchSkill[MIDNIGHT_MINING] = { 5, 100 }
	reread()
	expect(ns.Branches[MIDNIGHT_MINING][4] == 0 and next(S.unread) == nil and #UI.professions() == 0, "a miner with Midnight's only, which has no recipes: nothing is missing, no tile")
	branchSkill[CLASSIC_MINING] = { 5, 300 }
	reread()
	expect(UI.professions()[1].line == CLASSIC_MINING, "with Classic's too: its smelting")
	local lines = 0
	for _, r in ipairs(menu.radios) do lines = lines + 1; expect(not r.text:find("Midnight", 1, true), "in the menu: " .. ns.Parser.stripEscapes(r.text)) end
	expect(lines == 6, "only branches with recipes")
	branchSkill[MIDNIGHT_MINING], branchSkill[CLASSIC_MINING] = nil, nil
	profs = kept
	reread()
	tiles[2]._OnClick(tiles[2])
end

-- 10. Where a recipe comes from: the game says it.
do
	local sold, taught
	for _, e in ipairs(all) do
		local r = ns.Recipes[e.spell]
		if r[F.TRAINER] == 0 and not sold then sold = e.spell end
		if r[F.TRAINER] == 1 and e.spell ~= BOLT and not taught then taught = e.spell end
	end
	toldOf[taught] = { 3, "Vendor: Somebody" }
	expect(S.sourceKinds(taught).vendor, "the game's word on the kind of source goes before the data's")
	toldOf[taught] = nil
	toldOf[sold] = { 3, "|cFFFFD200Vendor: |rDrake Lindgren|n|cFFFFD200Zone: |rElwynn Forest|n|cFFFFD200Cost: |r5|TInterface\\MoneyFrame\\UI-SilverIcon:0|t" }
	local s = S.sources(sold)
	expect(#s == 1 and s[1].kind == "vendor" and s[1].title == "Vendor: Drake Lindgren" and #s[1].details == 2, "a sold one, in the game's words: " .. ns.Parser.stripEscapes(s[1].text))
	expect(S.sourceText(taught) == "Taught by profession trainers" and S.sourceKinds(taught).trainer, "one a trainer teaches, when the game does not say more")
	menu.radios[1].pick()
	tiles[2]._OnClick(tiles[2]) -- before the page was made anew for the branch just chosen
	runTimers()
	expect(tiles[2].line == OUTLAND and menu.radios[11].on, "a click on a tile shows what the tile shows")
	menu.radios[12].pick()
	runTimers()
	UI.choose("vendor"); UI.refresh()
	all = entriesOf(UI.frame.pages[3].list, "recipe")
	expect(#all == 1 and all[1].spell == sold and UI.frame.pages[3].chips.here == nil, "the Vendor button lists it; there is no button for your zone")
	local row = rowsOf(3, "recipe")[1]
	expect(row.learn:GetText():find("Vendor: Drake Lindgren, Zone: Elwynn Forest", 1, true) ~= nil, "with where it is on its row")
	row._OnEnter(row)
	row._OnClick(row)
	local said = entriesOf(UI.frame.detail.list, "line")
	expect(said[1][1]:find("Vendor: Drake Lindgren", 1, true) and said[2][1]:find("Zone: Elwynn Forest", 1, true) and #entriesOf(UI.frame.detail.list, "place") == 0,
		"and a click has it line by line, with no pin")
	UI.back()
	UI.choose("vendor"); UI.choose("other"); UI.refresh()
	expect(#entriesOf(UI.frame.pages[3].list, "recipe") > 10, "Other: the ones the game says nothing of")
	UI.chosen(true)
	UI.refresh()
	expect(UI.recipes(CLASSIC).counts.all == UI.recipes(CLASSIC).shown, "and All hides none of them")
end

-- 11. Ctrl + click, left or right: the Recipes page on the branch that uses it.
do
	local function click(id, button)
		ctrl, mouse = true, button
		HandleModifiedItemClick("|cffffffff|Hitem:" .. id .. "::::::::80:::::|h[Item" .. id .. "]|h|r")
		ctrl, mouse = false, "LeftButton"
		runTimers()
	end
	UI.toggle()
	click(NETHERWEAVE, "LeftButton")
	expect(UI.frame.pages[3]:IsShown() and tiles[2].line == OUTLAND and #rowsOf(3, "recipe") > 0, "Ctrl + click on Netherweave Cloth: Outland Tailoring")
	UI.toggle()
	click(LINEN, "RightButton")
	local found = rowsOf(3, "recipe")
	expect(UI.frame.pages[3]:IsShown() and tiles[2].line == CLASSIC and found[1].spell == BOLT, "the right button does the same")
	shift = true
	tip = showTip(LINEN)
	shift = false
	expect(tip.body:find("Ctrl + click: its recipes", 1, true) ~= nil and not tip.body:find("route", 1, true), "and the tooltip names no route")
	local box = UI.frame.pages[3].search
	box:SetText("Item" .. NETHERWEAVE)
	box._OnTextChanged(box)
	expect(rowsOf(3, "note")[1].text:GetText():find("Looking in the other branches", 1, true) ~= nil, "nothing here: it looks on, some recipes a frame")
	runTimers(60)
	local note = rowsOf(3, "note")[1].text:GetText()
	expect(note:find("What you search for is in: Outland Tailoring (", 1, true) ~= nil, "searched in the wrong branch: " .. note)
	box:SetText("no such thing")
	box._OnTextChanged(box)
	runTimers(60)
	expect(rowsOf(3, "note")[1].text:GetText():find("No recipe fits", 1, true) ~= nil, "and when it is nowhere it says so")
	UI.chosen(true)
	box:SetText("")
	UI.toggle()
end

-- 12. The page of a material: the professions you lack are counted as professions.
do
	UI.toggle(1)
	UI.open({ item = LINEN })
	local lines = entriesOf(UI.frame.detail.list, "line")
	local names = {}
	for _, l in ipairs(lines) do
		expect(not names[l[1]] and not l[1]:find("Classic", 1, true), "other professions: " .. l[1] .. ", " .. l[2])
		names[l[1]] = true
	end
	UI.back()
	UI.toggle()
end

-- 13. The game has not told the skills of a profession yet: no wrong verdict, and what was saved stays.
do
	local kept = branchSkill
	local saved = ReagentForeverDB.chars["Sim-Mage"]
	expect(saved.profs[CLASSIC] == 10 and saved.tops[CLASSIC] == 300 and saved.profs[OUTLAND] == nil, "a character is saved with the branches it has learned")
	branchSkill = { [2906] = { 5, 100 }, [2832] = { 5, 100 } }
	reread()
	expect(S.unread[197] == "Tailoring" and table.concat(showTip(LINEN).lines, " "):find("has not told your skill yet in: Tailoring. Open the profession window once", 1, true) ~= nil
		and not table.concat(showTip(LINEN).lines, " "):find("Keep", 1, true), "no branch of Tailoring read: the tooltip says so, and no verdict")
	expect(ReagentForeverDB.chars["Sim-Mage"].profs[CLASSIC] == 10 and ReagentForeverDB.chars["Sim-Mage"].tops[CLASSIC] == 300, "and what was saved is kept")
	local before = #chat
	SlashCmdList.REAGENTFOREVER("check " .. LINEN)
	expect(#chat == before + 1 and chat[#chat]:find("has not told your skill yet in: Tailoring", 1, true) ~= nil, "/rf check says that too, not \"no recipe uses it\"")
	UI.toggle(1)
	UI.open({ item = LINEN })
	local named = {}
	for _, l in ipairs(entriesOf(UI.frame.detail.list, "line")) do named[l[1]] = true end
	expect(named.Blacksmithing and not named.Tailoring and #entriesOf(UI.frame.detail.list, "note") == 1, "its page does not call your own profession another one")
	UI.back()
	expect(rowsOf(1, "note")[1].text:GetText():find("The game has not told your skill yet in: Tailoring", 1, true) ~= nil, "the window says what to do")
	branchSkill = kept
	fire("TRADE_SKILL_LIST_UPDATE"); runTimers()
	expect(next(S.unread) == nil and showTip(LINEN).head:find("Keep - gives skill points", 1, true) ~= nil, "with the profession window it is there")
	UI.toggle()

	-- The recipes can come later than the skills: a no that was no answer is not kept.
	local info = C_TradeSkillUI.GetRecipeInfo
	local spellBook, isPlayerSpell = C_SpellBook.IsSpellKnown, IsPlayerSpell
	C_SpellBook.IsSpellKnown, IsPlayerSpell = function() return false end, function() return false end
	C_TradeSkillUI.GetRecipeInfo = function() end
	reread()
	expect(not C.recipeKnown(BOLT), "the game says nothing of the recipe")
	C_TradeSkillUI.GetRecipeInfo = info
	expect(C.recipeKnown(BOLT), "asked again when it does")
	C_TradeSkillUI.GetRecipeInfo = function() return { learned = false } end
	reread()
	fire("TRADE_SKILL_SHOW"); runTimers()
	expect(not C.recipeKnown(BOLT), "a list that is not there yet when the profession window opens")
	C_TradeSkillUI.GetRecipeInfo = info
	fire("TRADE_SKILL_LIST_UPDATE"); runTimers()
	expect(C.recipeKnown(BOLT), "and is right once it came")
	C_SpellBook.IsSpellKnown, IsPlayerSpell = spellBook, isPlayerSpell
	reread()
end

-- 13b. What the profession window showed is remembered: after the next login the game tells neither skills nor recipes.
do
	local kept, info = branchSkill, C_TradeSkillUI.GetRecipeInfo
	local spellBook, isPlayerSpell = C_SpellBook.IsSpellKnown, IsPlayerSpell
	C_SpellBook.IsSpellKnown, IsPlayerSpell = function() return false end, function() return false end
	local rec = ReagentForeverDB.chars["Sim-Mage"]
	local function login() -- nothing told but the professions' names
		branchSkill, openProf = {}, nil
		C_TradeSkillUI.GetRecipeInfo = function() return { learned = false } end
		reread()
	end
	local function window(prof) -- the profession window of it is opened
		branchSkill, openProf = kept, prof
		C_TradeSkillUI.GetRecipeInfo = info
		fire("TRADE_SKILL_SHOW"); fire("TRADE_SKILL_LIST_UPDATE"); runTimers(40)
	end
	expect(knownSpells[BOLT] and not (rec.read or {})[197], "not read so far")
	login()
	expect(S.unread[197] ~= nil, "skills seen without the window are not enough: the recipes may be missing")
	local oldBag = bag
	bag = { { LINEN, 5 } }
	rebag()
	UI.toggle(1)
	local waiting = entriesOf(UI.frame.pages[1].list, "material")
	expect(#waiting == 1 and waiting[1].untold[1] == "Tailoring" and rowsOf(1, "material")[1].verdict:GetText() == "Your skill is not known yet: Tailoring",
		"the Materials page lists what waits for a skill")
	UI.toggle()
	linked = true
	window(197)
	expect(not rec.read[197], "someone else's recipes are not taken for yours")
	linked, ready = false, false
	window(197)
	expect(not rec.read[197], "nor a list that has not come")
	ready = true
	window(197)
	expect(rec.read[197] == true and rec.known[BOLT] == true, "the window was open once: saved")
	login()
	expect(S.unread[197] == nil and S.ranks[CLASSIC] == 10 and S.tops[CLASSIC] == 300 and C.recipeKnown(BOLT)
		and showTip(LINEN).head:find("Keep - gives skill points", 1, true) ~= nil, "after the next login the verdict is there at once")
	expect(S.profs[OUTLAND] and S.profs[OUTLAND].learned == false, "a branch that is not learned still is not")
	local new
	for spell, r in pairs(ns.Recipes) do if r[F.SKILL] == CLASSIC and not knownSpells[spell] then new = spell break end end
	fire("NEW_RECIPE_LEARNED", new); runTimers()
	expect(rec.known[new] and C.recipeKnown(new), "a recipe learned meanwhile is added")
	rec.known[new] = nil
	local oldProfs = profs
	profs = {}
	profs[1] = { "Alchemy", 5, 100, 171 }
	reread()
	expect(rec.read[197] == nil and rec.known[BOLT] == nil and rec.profs[CLASSIC] == nil, "a profession you gave up is forgotten")
	profs, bag = oldProfs, oldBag
	branchSkill, openProf, C_TradeSkillUI.GetRecipeInfo = kept, nil, info
	C_SpellBook.IsSpellKnown, IsPlayerSpell = spellBook, isPlayerSpell
	rebag(); reread()
end

-- 14. Your other characters, of both factions, each against the highest skill of its branch.
do
	ReagentForeverDB.chars["Sim-Alt"] = { profs = { [OUTLAND] = 10 }, tops = { [OUTLAND] = 75 }, class = "MAGE", faction = "Alliance" }
	ReagentForeverDB.chars["Sim-Full"] = { profs = { [OUTLAND] = 75 }, tops = { [OUTLAND] = 75 }, class = "MAGE", faction = "Horde" }
	local useful = {}
	for _, a in ipairs(S.altsFor(NETHERWEAVE)) do useful[a.name] = a.useful end
	expect(useful.Alt == true and useful.Full == false, "one of the other faction that can use it; not one at 75/75")
	ReagentForeverDB.chars["Sim-Alt"], ReagentForeverDB.chars["Sim-Full"] = nil, nil
end

-- 15. The settings have nothing about routes, and the report names the branches.
UI.toggle(4)
expect(UI.frame.pages[4].bank:GetText():find("warband bank", 1, true) ~= nil, "the settings say who counts the bank")
UI.toggle()
do
	local before = #chat
	SlashCmdList.REAGENTFOREVER("debug")
	local report = table.concat(chat, "\n", before + 1)
	expect(report:find("Classic Tailoring [2540] 10/300, known recipes 1/", 1, true) ~= nil and report:find("schematics ", 1, true) ~= nil
		and not report:find("Outland Tailoring", 1, true), "/rf debug: the branches you have learned and what the game tells of them")
	before = #chat
	SlashCmdList.REAGENTFOREVER("trainer")
	expect(#chat == before and UI.isShown(), "/rf trainer is not there: it opens the window")
	UI.toggle()
end

expect(#(ReagentForeverDB.log or {}) == 0, "no errors logged (" .. tostring(ReagentForeverDB.log and ReagentForeverDB.log[1]) .. ")")
-- The minimap button: a click opens the window, Shift + left click hides it, dragging moves it.
do
	local UI, b = ns.UI, ReagentForeverMinimapButton
	if UI.isShown() then UI.toggle() end
	expect(b and b:GetParent() == Minimap and b:IsShown(), "there is a button at the minimap")
	b._OnClick(b, "LeftButton")
	expect(UI.isShown(), "left click opens the window")
	b._OnClick(b, "LeftButton")
	expect(not UI.isShown(), "and closes it")
	b._OnClick(b, "RightButton")
	expect(UI.isShown(), "right click opens it too")
	UI.toggle()
	local tip = {}
	local old = GameTooltip
	GameTooltip = setmetatable({ AddLine = function(_, s) tip[#tip + 1] = s end }, { __index = function() return function() end end })
	b._OnEnter(b)
	GameTooltip = old
	expect(table.concat(tip, "\n"):find("Shift + left click: hide this button", 1, true) ~= nil, "its tooltip says what the clicks do")
	b._OnDragStart(b)
	cursor[1], cursor[2] = 500, 900
	b._OnUpdate(b)
	b._OnDragStop(b)
	local _, _, _, x, y = b:GetPoint()
	expect(math.abs(ReagentForeverDB.minimapAngle - 90) < 0.01 and math.abs(x) < 0.01 and y > 50 and b._OnUpdate == nil, "dragged to the top it stays there")
	GetMinimapShape = function() return "SQUARE" end
	cursor[1], cursor[2] = 900, 900
	b._OnDragStart(b); b._OnUpdate(b); b._OnDragStop(b)
	_, _, _, x, y = b:GetPoint()
	expect(x > 45 and y > 45, "in the corner of a square minimap")
	GetMinimapShape = nil
	shift = true
	local before = #chat
	b._OnClick(b, "LeftButton")
	shift = false
	expect(not b:IsShown() and not UI.isShown() and ReagentForeverDB.minimap == false and #chat == before + 1
		and chat[#chat]:find("/rf minimap", 1, true) ~= nil, "Shift + left click hides it and says how to bring it back")
	SlashCmdList.REAGENTFOREVER("minimap")
	expect(b:IsShown() and ReagentForeverDB.minimap == true, "/rf minimap brings it back")
	UI.showMinimap(false)
	expect(not b:IsShown(), "and so does the box in the settings, both ways")
	UI.showMinimap(true)
end

-- 16. What a recipe costs and brings: only with an addon that knows the auction house.
do
	local D, spell = ns.Describe, nil
	for s, r in pairs(ns.Recipes) do
		if S.ranks[r[F.SKILL]] and r[F.LEARN] <= S.ranks[r[F.SKILL]] and r[F.MADE] > 0 and #r[F.REAGENTS] == 4 and (not spell or s < spell) then spell = s end
	end
	local r = ns.Recipes[spell]
	local function has(name)
		for _, f in ipairs(D.facts(spell)) do if f[1]:find(name, 1, true) then return ns.Parser.stripEscapes(f[2]) end end
	end
	expect(not S.priced() and #D.facts(spell) == 2 and has("Skill needed") and has("Skill-up chance") and not has("Craft cost"), "no such addon: the skill and the chance, nothing about money")
	local asked = {}
	local worth = { [r[F.REAGENTS][1]] = 100, [r[F.REAGENTS][3]] = 200, [r[F.MADE]] = 1000000 }
	TSM_API = { GetCustomPriceValue = function(source, item)
		asked[source] = true
		return source == "DBMarket" and worth[tonumber(item:match("^i:(%d+)$"))] or nil
	end }
	S.forgetPrices()
	local cost = 100 * r[F.REAGENTS][2] + 200 * r[F.REAGENTS][4]
	expect(S.priced() and S.cost(spell) == cost and asked.DBMinBuyout and has("Craft cost") == ns.Parser.stripEscapes(D.money(cost)), "TradeSkillMaster has them: " .. has("Craft cost"))
	expect(has("Best profit"):find("^%+9.*auction house$") ~= nil, "and the profit: " .. has("Best profit"))
	local first, better = next(ns.Qualities)
	worth[first], worth[better[1]] = 500, 300
	S.forgetPrices()
	expect(S.price(better[1]) == 300 and S.price(first) == 300, "of a reagent's qualities the cheapest one counts")
	worth[r[F.REAGENTS][3]] = nil
	S.forgetPrices()
	expect(S.cost(spell) == nil and has("Craft cost"):find("not known, no price for: ", 1, true) ~= nil and not has("Best profit"), "one without a price: the cost is not known")
	TSM_API = nil
	S.forgetPrices()

	-- a material: its page, a link, the auction house; and no list on the screen, which is about routes
	expect(ns.Tracker == nil and ns.EditMode == nil and ns.LibEditMode == nil, "no list on the screen, and nothing of it is loaded")
	if not UI.isShown() then UI.toggle(3) end
	UI.open({ spell = spell })
	local list = UI.frame.detail.list
	local mat
	for _, row in ipairs(list.rows) do if row.kind == "material" and row:IsShown() and row.item == r[F.REAGENTS][1] then mat = mat or row end end
	expect(mat ~= nil, "a recipe's page has its materials")
	local house, linked, taken, searched = false, {}, true, {}
	AuctionHouseFrame = { IsShown = function() return house end }
	ChatFrameUtil = { InsertLink = function(link) linked[#linked + 1] = link; return taken end }
	shift = true
	mat._OnClick(mat, "LeftButton")
	expect(#linked == 1 and linked[1]:find("item:" .. mat.item, 1, true) ~= nil, "Shift + click links one")
	shift, house, taken = false, true, false
	Auctionator = { API = { v1 = { MultiSearchAdvanced = function(_, terms) searched[#searched + 1] = terms end } } }
	mat._OnClick(mat, "LeftButton")
	expect(#searched == 1 and #searched[1] == 1, "with the auction house open a click searches for it")
	house, Auctionator, AuctionHouseFrame, ChatFrameUtil = false, nil, nil, nil
	mat._OnClick(mat, "LeftButton")
	expect(UI.frame.detail.title:GetText():find("Item" .. mat.item, 1, true) ~= nil, "away from it: the material's page")
	UI.toggle()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

print("SIM DONE")
