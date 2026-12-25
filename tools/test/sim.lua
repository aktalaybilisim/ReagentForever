-- WoW Forever: logs in and walks scenarios (the stubs are in game.lua).
-- The game's Edit Mode, as LibEditMode (libs/LibEditMode, loaded for real) reads it. Showing EditModeManagerFrame opens it.
UIParent.GetSize = function() return 1920, 1080 end
UIParent.GetRect = function() return 0, 0, 1920, 1080 end
UIParent.GetEffectiveScale = function() return 1 end
EventRegistry = { _cb = {} }
function EventRegistry:RegisterCallback(event, fn, owner)
	self._cb[event] = self._cb[event] or {}
	table.insert(self._cb[event], function(...) fn(owner, ...) end)
end
function EventRegistry:TriggerEvent(event, ...) for _, fn in ipairs(self._cb[event] or {}) do fn(...) end end
EventRegistry.RegisterFrameEventAndCallback = EventRegistry.RegisterCallback
Mixin = function(t, ...)
	for _, m in ipairs({ ... }) do for k, v in pairs(m) do t[k] = v end end
	return t
end
CopyTable = function(t)
	local c = {}
	for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end
	return c
end
securecallfunction = function(fn, ...) return fn(...) end
GenerateClosure = function(fn, ...)
	local bound = { ... }
	return function(...) return fn(unpack(bound), ...) end
end
Enum.EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 }
EDIT_MODE_MODERN_SYSTEM_MAP = {} -- the one preset layout here: 1 is "Modern", 2... are the player's
HEADER_COLON, RESET_TO_DEFAULT, HUD_EDIT_MODE_RESET_POSITION = ":", "Reset To Default", "Reset Position"
local editLayouts = { active = 1, layouts = {} }
C_EditMode = { GetLayouts = function()
	local l = {}
	for i, name in ipairs(editLayouts.layouts) do l[i] = { layoutName = name } end
	return { activeLayout = editLayouts.active, layouts = l }
end }
CreateUnsecuredObjectPool = function(create, reset)
	local pool = { free = {}, active = {} }
	function pool:Acquire()
		local o = table.remove(self.free)
		local new = o == nil
		if new then o = create(self) end
		self.active[#self.active + 1] = o
		return o, new
	end
	function pool:ReleaseAll()
		for _, o in ipairs(self.active) do
			if reset then reset(self, o) end
			self.free[#self.free + 1] = o
		end
		self.active = {}
	end
	return pool
end
do
	local create = CreateFrame
	CreateFrame = function(kind, name, parent, template)
		local f = create(kind, name, parent, template)
		if type(template) == "string" and template:find("^EditModeSystemSelection") then -- Edit Mode's box over a frame
			f.parent = parent
			f.ShowHighlighted = function(self) self.isSelected = false; self:Show() end
			f.ShowSelected = function(self) self.isSelected = true; self:Show() end
		end
		return f
	end
end
EditModeManagerFrame, EditModeSystemSettingsDialog = frameStub("EditModeManagerFrame"), frameStub("EditModeSystemSettingsDialog")
EditModeManagerFrame:Hide()
EditModeManagerFrame.IsSnapEnabled = function() return true end
EditModeManagerFrame.Grid = frameStub("EditModeGrid")
EditModeManagerFrame.Grid:Hide()

local ns = loadAddon()
fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
runTimers()

-- ---------------------------------------------------------------------------------------------
-- Scenarios (one block per feature)

local V, S, UI = ns.Verdict, ns.State, ns.UI
local F = V.F
expect(true, "the addon loaded and PLAYER_LOGIN ran")
expect(ns.Recipes ~= nil and S.ready(), "Forever data loaded and the reverse index is built")
expect(ns.Core.tooltipHook == "TooltipDataProcessor", "tooltip hook installed through TooltipDataProcessor")

-- Pick real rows from the data: a First Aid recipe learnable at skill 1 and its first reagent.
local faSpell, faItem
for spell, r in pairs(ns.Recipes) do
	if r[F.SKILL] == 129 and r[F.LEARN] == 1 and r[F.YELLOW] > 20 and (not faSpell or spell < faSpell) then faSpell = spell end
end
faItem = ns.Recipes[faSpell][F.REAGENTS][1]
expect(faSpell ~= nil and faItem ~= nil, "found a starter First Aid recipe in the data (spell " .. tostring(faSpell) .. ")")

-- 1. No professions: the material belongs to other professions.
local tip = showTip(faItem)
expect(tip.lines[1] == " " and tip.lines[2]:find("Reagent Forever", 1, true) ~= nil and tip.head:find("Not used by your professions", 1, true) ~= nil,
	"no profession: tooltip says it is not used by your professions")

-- 2. First Aid 10, recipe known: useful now.
profs = { { "First Aid", 10, 75, 129 } }
knownSpells[faSpell] = true
fire("SKILL_LINES_CHANGED"); runTimers()
tip = showTip(faItem)
expect(tip.head:find("Keep - gives skill points", 1, true) ~= nil, "known recipe below grey: Keep - gives skill points")
expect(tip.lines[4]:find("First Aid|r || |cffffd10010/75", 1, true) ~= nil, "under it the profession with its skill")
expect(tip.lines[5]:find("|cffff8040Spell" .. faSpell, 1, true) ~= nil and tip.lines[5]:find("orange ~100%", 1, true) ~= nil,
	"and the recipe in its colour, with the chance")
local need = tip.body:match("For your route: First Aid 75 || |cffff6060(0/%d+)")
expect(need ~= nil and need ~= "0/0", "how many the route takes, in red while you hold too few (" .. tostring(need) .. ")")
bank[faItem] = 5000
expect(showTip(faItem).body:find("|cff40ff405000/", 1, true) ~= nil, "in green once the bags and the bank hold enough")
bank[faItem] = nil
ns.VendorGoods[faItem] = true
expect(showTip(faItem).body:find("Vendors sell it", 1, true) ~= nil, "a material vendors sell: says so")
ns.VendorGoods[faItem] = nil

-- 3. Recipe not known: missing, with its source.
knownSpells[faSpell] = nil
fire("SPELLS_CHANGED"); runTimers()
tip = showTip(faItem)
expect(tip.head:find("learn the recipe first", 1, true) ~= nil or tip.head:find("gives skill points", 1, true) ~= nil,
	"unknown recipe: verdict is missing (or another known recipe keeps it useful)")
knownSpells[faSpell] = true
fire("SPELLS_CHANGED"); runTimers()

-- 3b. Shift: more recipes, also when it is pressed over the open tooltip.
local silk, most = nil, 0
profs = { { "Tailoring", 150, 225, 197 } }
fire("SKILL_LINES_CHANGED"); runTimers()
for item in pairs(S.uses) do
	local v = S.judge(item)
	if #v.entries > most then silk, most = item, #v.entries end
end
tip = showTip(silk)
local _, shortList = tip.body:gsub("   |T", "")
expect(shortList == 3 and tip.body:find("Shift: " .. (most - 3) .. " more recipes", 1, true) ~= nil, "three recipes and a hint for the other " .. (most - 3))
GameTooltip = newTip()
GameTooltip.shown = true
function GameTooltip:IsShown() return self.shown end
function GameTooltip:Show() end
function GameTooltip:GetPrimaryTooltipData() return { id = self.item } end
function GameTooltip:RefreshData() self.lines = {}; self.again = (self.again or 0) + 1; showTip(self.item, self) end
GameTooltip.item = silk
showTip(silk, GameTooltip)
shift = true
fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
local _, longList = GameTooltip.body:gsub("   |T", "")
expect(GameTooltip.again == 1 and longList == 12 and GameTooltip.body:find("and " .. (most - 12) .. " more recipes", 1, true) ~= nil,
	"Shift over it: twelve of them, and how many more there are")
expect(#GameTooltip.lines <= 36, "which still fits on a screen (" .. #GameTooltip.lines .. " lines)")
shift = false
fire("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
_, longList = GameTooltip.body:gsub("   |T", "")
expect(longList == 3, "Shift let go: three again")
GameTooltip.item = 1
fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
GameTooltip.item, inCombat = silk, true
fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
inCombat = false
expect(GameTooltip.again == 2, "left alone when it shows something else, and in combat")
GameTooltip = frameStub("GameTooltip")

-- 3c. Your other characters: named when the material is of no use to you but is to them; same faction only.
profs = { { "Tailoring", 300, 300, 197 } }
fire("SKILL_LINES_CHANGED"); runTimers()
RAID_CLASS_COLORS = { WARLOCK = { colorStr = "ff8788ee" } }
ReagentForeverDB.chars["Sim-Alt One"] = { profs = { [129] = 10 }, class = "WARLOCK", faction = "Horde" }
ReagentForeverDB.chars["Sim-Other"] = { profs = { [129] = 10 }, faction = "Alliance" }
ReagentForeverDB.chars["Sim-Done"] = { profs = { [129] = 300 }, faction = "Horde" }
tip = showTip(faItem)
expect(tip.body:find("|cff8788eeAlt One|r || |cff40ff40First Aid 10, can use it", 1, true) ~= nil, "an alt that can use it is named, in its class colour")
expect(not tip.body:find("Other", 1, true) and not tip.body:find("Done", 1, true), "not one of the other faction, nor one that is past it")
expect(ReagentForeverDB.chars["Sim-Mage Last"].class == "MAGE" and ReagentForeverDB.chars["Sim-Mage Last"].faction == "Horde", "this character's class and faction are remembered")
ReagentForeverDB.chars["Sim-Alt One"], ReagentForeverDB.chars["Sim-Other"], ReagentForeverDB.chars["Sim-Done"] = nil, nil, nil

-- 3d. With Bag Forever's counts on the tooltip ours are left out.
profs = { { "First Aid", 10, 75, 129 } }
fire("SKILL_LINES_CHANGED"); runTimers()
local unrouted
for item in pairs(S.uses) do
	if #S.judge(item).entries > 0 and #S.routeNeeds(item) == 0 then unrouted = item; break end
end
expect(showTip(unrouted).body:find("You have", 1, true) ~= nil, "a material outside the route: how many you hold")
C_AddOns, BagForeverDB = { IsAddOnLoaded = function(n) return n == "BagForever" end }, { showTooltips = true }
expect(not showTip(unrouted).body:find("You have", 1, true), "not with Bag Forever's own counts there")
BagForeverDB.showTooltips = false
expect(showTip(unrouted).body:find("You have", 1, true) ~= nil, "again when those are turned off")
C_AddOns, BagForeverDB = nil, nil

-- 4. A secret item id must be ignored without an error.
local t2 = newTip()
for _, fn in ipairs(tooltipCalls) do fn(t2, { id = SECRET }) end
expect(#t2.lines == 0, "secret tooltip id: nothing added, no error")

-- 5. Loot: the first look is the baseline, a gain is announced once, the same verdict is not repeated.
local before = #chat
fire("BAG_UPDATE_DELAYED"); runTimers()
expect(#chat == before, "first bag look only sets the baseline")
bag[1] = { faItem, 3 }
fire("BAG_UPDATE_DELAYED"); runTimers()
expect(#chat == before + 1 and chat[#chat]:find("x3", 1, true) ~= nil, "gaining 3 of a useful material prints one line")
bag[1] = { faItem, 5 }
fire("BAG_UPDATE_DELAYED"); runTimers()
expect(#chat == before + 1, "same verdict again: no second line")

-- 6. In combat nothing is printed or added; the line arrives after combat.
local otherItem
for item, list in pairs(S.uses) do
	if item ~= faItem then
		local v = S.judge(item)
		if v and v.state >= V.SOON then otherItem = item; break end
	end
end
if otherItem then
	inCombat = true
	bag[2] = { otherItem, 1 }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#chat == before + 1, "in combat: the loot line is held back")
	expect(#showTip(faItem).lines == 0, "in combat: the tooltip is left alone")
	inCombat = false
	fire("PLAYER_REGEN_ENABLED"); runTimers()
	expect(#chat == before + 2, "after combat: the held line is printed")
end

-- 6b. The bank: what the game counts away from it, else what a bag addon wrote down; Bag Forever before the others.
do
	local C = ns.Compat
	local function at(n) clock = clock + 3; return (S.held(n)) end
	local carried = at(faItem)
	expect(select(2, C.savedBank()) == nil and carried == 5, "no bag addon: the bags only")
	SYNDICATOR = true
	Syndicator = { API = { GetCurrentCharacter = function() return "Mage Last-Sim" end, GetCharacter = function()
		return { bank = {}, bankTabs = { { slots = { { itemID = faItem, itemCount = 7 }, {}, { itemID = faItem } } } } }
	end } }
	expect(at(faItem) == 13 and select(2, C.savedBank()) == "Baganator", "Baganator's bank is added")
	BrotherBags = { PvP = { ["Mage Last"] = { class = "MAGE", level = 60, money = 5, equip = {},
		[0] = { items = { tostring(faItem) .. ";90" } }, [6] = { items = { [3] = tostring(faItem) .. ";20" } },
		[15] = { items = { tostring(faItem) .. ";500" } } }, ["Other One"] = { [6] = { items = { tostring(faItem) .. ";99" } } } } }
	expect(at(faItem) == 25 and select(2, C.savedBank()) == "Bagnon", "Bagnon's: the bank tabs only, this character only")
	BagForeverDB = { realms = {
		PvE = { ["Mage Last"] = { updated = 5, bank = { [6] = { items = { faItem .. ";400" } } } } },
		PvP = { ["Mage Last"] = { updated = 9, bank = { [6] = { items = { [2] = faItem .. ";30", [9] = tostring(faItem) } },
			[7] = { items = { faItem .. ":0:12:0;2", false } } } }, ["Mage"] = { updated = 99, bank = { [6] = { items = { faItem .. ";1" } } } } } } }
	expect(at(faItem) == 38 and select(2, C.savedBank()) == "Bag Forever", "Bag Forever's before both, from the record seen last")
	bank[faItem] = 50
	expect(at(faItem) == 55, "the game's own count when it is higher")
	bank[faItem] = nil
	fire("BANKFRAME_OPENED"); runTimers()
	expect(at(faItem) == 5, "at the bank only the game's")
	fire("BANKFRAME_CLOSED"); runTimers()
	expect(at(faItem) == 38, "and theirs again after it")
	BagForeverDB = { realms = "broken" }
	expect(at(faItem) == 5 and select(2, C.savedBank()) == "Bag Forever", "a table it does not understand: no bank, no error")
	BagForeverDB, BrotherBags, Syndicator, SYNDICATOR = nil, nil, nil, nil
	expect(at(faItem) == 5, "all of them gone")
end

-- 7. The window. Frames are looked at through the rows a page shows: { kind, ... } with their texts.
local function rowsOf(page, kind)
	local out = {}
	for _, r in ipairs(UI.frame.pages[page].list.rows) do if r.kind == kind then out[#out + 1] = r end end
	return out
end
ReagentForever_Toggle()
runTimers()
expect(UI.isShown() and UI.frame.pages[1]:IsShown(), "the window opens on the materials")
expect(ReagentForeverFrame == nil and ReagentForeverWindow == UI.frame, "there is only the new window")
local rows = rowsOf(1, "material")
expect(#rows == 2, "both materials in the bags are listed")
expect(rows[1].item == faItem and rows[1].name:GetText():find("x5", 1, true) ~= nil, "the useful one first, with its count")
expect(rows[1].verdict:GetText():find("Keep - gives skill points", 1, true) ~= nil and rows[1].chance:GetText():find("orange", 1, true) ~= nil,
	"with its verdict and its chance")
expect(rowsOf(1, "heading")[1].text:GetText():find("Gives skill points (", 1, true) ~= nil, "under a heading that counts them")
expect(rowsOf(1, "note")[1].text:GetText():find("Bag Forever (recommended)", 1, true) ~= nil, "without a bag addon it names ours for the bank")
rows[1]._OnEnter(rows[1])
BagForeverDB = { realms = { PvP = { ["Mage Last"] = { updated = 1, bank = { [6] = { items = { silk .. ";40" } } } } } } }
clock = clock + 3
UI.refresh()
local only
for _, e in ipairs(UI.frame.pages[1].list.entries) do if e.kind == "material" and e.arg.item == silk then only = e.arg end end
expect(only and only.count == 0 and only.bank == 40, "a material that is only in the bank is listed too")
do
	local state, heads = math.huge, 0
	for _, e in ipairs(UI.frame.pages[1].list.entries) do
		if e.kind == "heading" then heads = heads + 1 end
		if e.kind == "material" then
			expect(e.arg.verdict.state <= state and heads > 0, "Item" .. e.arg.item .. " stands under \"" .. heads .. "\", the better ones above it")
			state = e.arg.verdict.state
		end
	end
end
expect(#rowsOf(1, "note") == 0, "with Bag Forever there is nothing to recommend")
BagForeverDB = nil
clock = clock + 3
UI.refresh()

-- 7a. A click on a material: everything that is made of it. On a recipe: the profession window or where to learn it.
local detail = UI.frame.detail
local function inDetail(kind, test)
	local out = {}
	for _, e in ipairs(detail.list.entries) do if e.kind == kind and (not test or test(e.arg)) then out[#out + 1] = e.arg end end
	return out
end
rows[1]._OnClick(rows[1])
expect(detail:IsShown() and not UI.frame.pages[1].body:IsShown() and opened == nil, "a click on a material opens its own page")
expect(detail.list.rows[1].item == faItem and detail.title:GetText():find("Item" .. faItem, 1, true) ~= nil, "with the material on top")
local uses = inDetail("recipe")
expect(uses[1].spell == faSpell and uses[1].known and uses[1].crafts == 5, "what you can make now comes first, with how many (" .. #uses .. " recipes)")
expect(inDetail("heading")[1]:find("You can make now (1)", 1, true) ~= nil, "under its heading")
expect(#inDetail("line") > 0, "the professions you do not have are only counted: " .. inDetail("line")[1][1] .. ", " .. inDetail("line")[1][2])
local knownRow, missingRow
for _, r in ipairs(detail.list.rows) do
	if r.kind == "recipe" then if r.missing then missingRow = missingRow or r else knownRow = knownRow or r end end
end
knownRow._OnClick(knownRow)
expect(opened == faSpell, "a click on a recipe you know opens the profession window on it")
opened, inCombat = nil, true
knownRow._OnClick(knownRow)
expect(opened == nil, "not in combat")
inCombat = false
local wanted = missingRow.spell
missingRow._OnEnter(missingRow)
missingRow._OnClick(missingRow, "LeftButton")
expect(opened == nil and pin == nil and detail:IsShown() and detail.list.rows[1].spell == wanted, "a click on a missing one: its own page, no map")
expect(inDetail("heading")[1] == "Where to learn it" and #inDetail("line") > 0, "where it is learned: " .. ns.Parser.stripEscapes(inDetail("line")[1][1]))
expect(#inDetail("material") == #ns.Recipes[wanted][F.REAGENTS] / 2 and inDetail("material")[1].need == ns.Recipes[wanted][F.REAGENTS][2], "and what it takes")
local n = #detail.list.entries
detail.list.rows[1]._OnClick(detail.list.rows[1], "RightButton")
expect(#detail.list.entries == n, "another click on it changes nothing")
detail.back._OnClick(detail.back)
expect(detail.list.rows[1].item == faItem, "Back: the material again")
detail.back._OnClick(detail.back)
expect(not detail:IsShown() and UI.frame.pages[1].body:IsShown() and UI.frame.pages[1].list.rows[1] ~= nil, "Back again: the list")
rows = rowsOf(1, "material")
rows[1]._OnClick(rows[1])

UI.toggle(2)
expect(UI.isShown() and UI.frame.pages[2]:IsShown() and not UI.frame.pages[1]:IsShown(), "another tab: the window stays open")
expect(not detail:IsShown() and UI.frame.pages[2].body:IsShown(), "and the detail over the last one is gone")
local tiles = UI.frame.pages[2].tiles
expect(#tiles == 1 and tiles[1].line == 129 and tiles[1].skill:GetText() == "10/75", "the profession with its skill")
local steps = rowsOf(2, "recipe")
expect(#steps > 0 and steps[1].under:GetText():find("^10 %- %d+$") ~= nil, "First Aid route starts at the current skill (10)")
expect(steps[1].cells[1].item == faItem and steps[1].cells[1].count:GetText():find("5/%d+") ~= nil,
	"the step shows its reagent with have / need")
expect(steps[1].name:GetText() == "Spell" .. steps[1].spell and steps[1].skill:GetText():find("^|cffffd100x%d+|r") ~= nil,
	"how many times stands on its own line, so a long name cannot cut it off")
opened = nil
for _, step in ipairs(steps) do if not step.missing then step._OnClick(step); expect(opened == step.spell, "a click on a step opens its recipe"); break end end
profs = { { "First Aid", 10, 75, 129 }, { "Fishing", 10, 75, 356 }, { "Cooking", 300, 300, 185 } }
fire("SKILL_LINES_CHANGED"); runTimers()
expect(#UI.professions() == 2 and tiles[2]:IsShown(), "a new profession gets its tile; fishing has no route")
tiles[1]._OnClick(tiles[1])
expect(#rowsOf(2, "recipe") == 0 and rowsOf(2, "heading")[1].text:GetText():find("highest skill", 1, true) ~= nil
	and rowsOf(2, "note")[1].text:GetText():find("Nothing can be made", 1, true) ~= nil, "Cooking at 300, no materials: it says so")
do
	local dish
	for spell, r in pairs(ns.Recipes) do
		if r[F.SKILL] == 185 and r[F.GREY] < 300 and (not dish or spell < dish) then dish = spell end
	end
	local re, kept = ns.Recipes[dish][F.REAGENTS], bag
	bag = {}
	for i = 1, #re, 2 do bag[#bag + 1] = { re[i], re[i + 1] * 2 } end
	knownSpells[dish] = true
	fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	local row = rowsOf(2, "recipe")[1]
	expect(row and row.spell == dish and rowsOf(2, "heading")[2].text:GetText() == "You can make now (1)", "with materials: what you can make with them, at 300 and grey too")
	expect(row.learn:GetText():find("Materials for 2", 1, true) ~= nil and row.skill:GetText():find("no points", 1, true) ~= nil
		and row.under:GetText() == "Chest", "how many, that it gives no points, and what sort of thing it is")
	tip = showTip(re[1])
	expect(tip.head:find("Useful - you can make 1 thing with what you hold", 1, true) ~= nil, "the tooltip says so too: " .. ns.Parser.stripEscapes(tip.head))
	expect(tip.body:find("Spell" .. dish .. "|r", 1, true) ~= nil and tip.body:find("can make 2", 1, true) ~= nil, "with the recipe and how many")
	knownSpells[dish], bag = nil, kept
	fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
end
profs = { { "First Aid", 10, 75, 129 } }
fire("SKILL_LINES_CHANGED"); runTimers()
expect(not tiles[2]:IsShown() and #rowsOf(2, "recipe") == #steps, "back to one profession: its route again")

-- 7b. Where recipes are learned.
expect(S.sourceText(13948) == "Trainer: Annora (Dungeon70)", "a recipe only one trainer teaches: who and where")
local few, sold, dropped, world, alliance, quest
for spell, r in pairs(ns.Recipes) do
	local item = r[F.ITEMS][1]
	local kinds = S.sourceKinds(spell)
	local v, d = item and ns.RecipeVendors[item], item and ns.RecipeDrops[item]
	if r[F.TRAINER] > 0 and not ns.RecipeTrainers[spell] then few = spell end
	if kinds.vendor and not kinds.trainer and #r[F.ITEMS] == 1 then sold = spell end
	if kinds.drop and not kinds.vendor and not kinds.quest and not kinds.trainer and d and d[2] >= 100 then
		if ns.RecipeWorld[item] then world = spell else dropped = spell end
	end
	if v and #v == 2 and not d and #r[F.ITEMS] == 1 and r[F.TRAINER] == 0 and not ns.RecipeQuests[item] and ns.Npcs[v[1]][2] == "A" then alliance = spell end
	if kinds.quest and not kinds.vendor and not kinds.trainer then quest = spell end
end
expect(S.sourceText(13815) == "Trainer: Hgarth (Zone1442) +1" and #S.sources(13815)[1].details == 3,
	"several: the one outside a dungeon first, the Alliance's not counted but listed")
expect(S.sourceText(few) == "Taught by profession trainers", "one that many teach")
expect(S.sourceText(sold):find("^Vendor: .+") ~= nil, "a sold one: " .. S.sourceText(sold))
expect(S.sourceText(dropped):find("^Dropped by: .+ [%d%.]+%%") ~= nil, "a dropped one, with its chance: " .. S.sourceText(dropped))
expect(S.sourceText(world):find("^World drop: level %d+") ~= nil, "a world drop: " .. S.sourceText(world))
expect(S.sourceText(world, nil, function() return true end):find(S.sources(world)[1].details[1][1], 1, true) ~= nil, "a world drop when a creature is asked for: names it")
expect(S.sourceText(quest):find("^Quest: .+") ~= nil, "a quest reward: " .. S.sourceText(quest))
expect(S.sourceKinds(alliance).other and not S.sourceKinds(alliance).vendor and S.sourceText(alliance):find("Alliance only", 1, true) ~= nil,
	"sold to the Alliance only: no vendor for a Horde character, and it says so")
do
	local wrong = 0
	for item, d in pairs(ns.RecipeDrops) do
		for i = 1, #d, 2 do
			for j = 1, #(ns.RecipeVendors[item] or {}), 2 do if ns.RecipeVendors[item][j] == d[i] then wrong = wrong + 1 end end
		end
	end
	expect(wrong == 0, "no vendor is listed as a creature that drops what it sells")
end

-- 7b2. A click on who sells, teaches, gives or drops it: the game's pin, and the map opens there.
do
	local function placesOf(spell)
		UI.open({ spell = spell })
		local out = {}
		for _, r in ipairs(detail.list.rows) do if r.kind == "place" then out[#out + 1] = r end end
		return out
	end
	for _, p in ipairs(UI.frame.pages) do -- in the game a window that is shown again shows its page anew
		UI.frame:HookScript("OnShow", function() if p:IsShown() then p._OnShow(p) end end)
	end
	local function closeMap() WorldMapFrame:Hide(); runTimers() end
	local function pinned(r)
		closeMap()
		pin, mapOpen = nil, nil
		r._OnEnter(r)
		r._OnClick(r)
		return pin
	end
	local linguine -- the recipe of the user's picture: dropped by Spitelash Enchantress in Azshara
	for spell, r in pairs(ns.Recipes) do if r[F.ITEMS][1] == 250189 then linguine = spell end end
	local row = placesOf(linguine)[1]
	expect(row and row.place.name == "Spitelash Enchantress" and row.place.map == 1447 and row.source == "drop", "a creature that drops a recipe: a row with a pin")
	expect(row.text:GetText():find("Spitelash Enchantress (Zone1447) 1 in 11 kills", 1, true) ~= nil, "from a few kills only: how many, not a chance")
	expect(math.abs(row.place.x - 0.70) < 0.03 and math.abs(row.place.y - 0.84) < 0.05, "where most of them are: " .. row.place.text)
	local p = pinned(row)
	expect(p and p.map == 1447 and p.x == row.place.x and p.y == row.place.y and p.followed and mapOpen == 1447, "a click puts the game's pin there and opens the map on it")
	expect(chat[#chat]:find("Marked on the map - Spitelash Enchantress: Zone1447 70.", 1, true) ~= nil, "and says where it is")
	runTimers()
	expect(not UI.isShown(), "the window makes way for the map it covers")
	WorldMapFrame:Hide()
	expect(not UI.isShown(), "the Esc that closes the map does not reach it")
	runTimers()
	expect(UI.isShown() and detail:IsShown() and detail.list.rows[1].spell == linguine, "and it is back on the same recipe when the map is closed")
	local function at(f, left, right) f.GetLeft, f.GetRight, f.GetTop, f.GetBottom, f.GetEffectiveScale = function() return left end, function() return right end, function() return 900 end, function() return 300 end, function() return 1 end end
	at(UI.frame, 1000, 1610); at(WorldMapFrame, 10, 990)
	pinned(row); runTimers()
	expect(UI.isShown(), "side by side: it stays")
	at(WorldMapFrame, 10, 1100)
	pinned(row); runTimers()
	expect(not UI.isShown(), "side by side but over its edge: it makes way")
	UI.toggle()
	expect(UI.isShown(), "/rf brings it back over the map")
	UI.open({ spell = linguine })
	closeMap()
	expect(UI.isShown() and detail:IsShown(), "and closing the map changes nothing then")
	inCombat = true
	p = pinned(row)
	expect(p and mapOpen == nil and chat[#chat]:find("does not open in combat", 1, true) ~= nil, "in combat: the pin, but not the map")
	inCombat = false
	noPins[1447] = true
	expect(pinned(row) == nil and mapOpen == 1447 and chat[#chat]:find("No pin can be put on this map", 1, true) ~= nil, "a map that takes no pin: it opens, and the chat has the place")
	noPins[1447] = nil

	row = placesOf(13948)[1] -- Annora, in Uldaman
	p = pinned(row)
	expect(row.place.dungeon == "Dungeon70" and p.map == 1418 and p.x == 0.446 and p.y == 0.121, "someone in a dungeon: the pin is on its entrance")
	expect(chat[#chat]:find("Annora: Dungeon70 entrance, Zone1418 44.6, 12.1", 1, true) ~= nil, "and the chat says so")
	local deep
	for id, n in pairs(ns.Npcs) do if n[3] == -230 then deep = id end end
	expect(S.place(deep).map == 1427, "a dungeon with an entrance on two maps: the first one")
	playerMap = 1428
	expect(S.place(deep).map == 1428, "but the one on the map you are on")
	playerMap = 1454

	placesOf(13815) -- three trainers: one row each, none for the line over them
	local rows, lines = 0, 0
	for _, e in ipairs(detail.list.entries) do
		if e.kind == "place" then rows = rows + 1 elseif e.kind == "line" then lines = lines + 1 end
	end
	expect(rows == 3 and lines == 1, "several: each has its own pin")
	local giver = placesOf(quest)[1]
	expect(giver and giver.source == "quest" and pinned(giver) ~= nil, "a quest: who gives it - " .. giver.place.name)
	placesOf(few)
	for _, r in ipairs(detail.list.rows) do expect(r.kind ~= "place", "taught by every trainer: nobody to mark") break end
	while detail:IsShown() do UI.back() end

	local wrong, spots = nil, 0
	for id, n in pairs(ns.Npcs) do
		local at = n[1] ~= "" and n[3] ~= 0 and S.place(id)
		if n[1] ~= "" and n[3] ~= 0 and not at then wrong = id end
		if at then
			spots = spots + 1
			if at.map <= 0 or at.x < 0 or at.x > 1 or at.y < 0 or at.y > 1 then wrong = id end
		end
	end
	expect(wrong == nil and spots > 1300, "everyone whose zone is known has a spot on a map (" .. spots .. ")")
end

-- 7c. The Recipes page: every recipe, and its filters.
profs = { { "Tailoring", 232, 300, 197 }, { "Enchanting", 225, 225, 333 } }
fire("SKILL_LINES_CHANGED"); runTimers()
UI.toggle(3)
local page = UI.frame.pages[3]
local function listed(test)
	local n = 0
	for _, e in ipairs(page.list.entries) do if e.kind == "recipe" and (not test or test(e.arg)) then n = n + 1 end end
	return n
end
local function press(key, withShift)
	shift = withShift or false
	page.chips[key]._OnClick(page.chips[key])
	shift = false
end
local function count(key) return tonumber(ns.Parser.stripEscapes(page.chips[key].label:GetText()):match("(%d+)$")) end
local function search(words)
	page.search:SetText(words)
	page.search._OnTextChanged(page.search)
end
local show = ReagentForeverDB.show
page.tiles[2]._OnClick(page.tiles[2])
expect(page:IsShown() and page.tiles[2].line == 197, "the recipes tab opens, with the same professions")
local all = listed()
expect(all > 100 and #page.list.rows < 12, all .. " recipes are listed, but only the rows in sight exist (" .. #page.list.rows .. ")")
expect(show.view == "all" and count("all") == all and count("all") == count("known") + count("missing"), "every button says how many it would list")
expect(listed(function(e) return e.kinds and e.kinds.other end) == 0 and not UI.chosen(), "the ones nobody knows the source of are not among them")

-- one click: only that source
page.list.scroll:SetVerticalScroll(3000)
expect(#page.list.rows > 3 and #page.list.rows < 12, "scrolling shows the next ones")
local vendors = count("vendor")
press("vendor")
expect(page.list.scroll:GetVerticalScroll() == 0, "a button goes back to the top")
expect(listed() == vendors and vendors > 0 and vendors < all and listed(function(e) return e.known or not S.sourceKinds(e.spell).vendor end) == 0,
	"one click: only what a vendor sells of the ones you miss, as many as the button said (" .. vendors .. ")")
expect(show.view == "missing" and page.list.rows[2].learn:GetText():find("Vendor: ", 1, true) ~= nil, "each with its vendor")
local drops = count("drop")
press("drop")
expect(listed() == drops and not show.vendor and listed(function(e) return not S.sourceKinds(e.spell).drop end) == 0, "another source: that one instead (" .. drops .. ")")
press("vendor", true)
expect(show.vendor and show.drop and listed() > math.max(vendors, drops) and listed() <= vendors + drops, "with Shift: both (" .. listed() .. ")")
press("vendor")
expect(show.vendor and not show.drop and listed() == vendors, "a click without it: only that one again")
press("vendor")
expect(listed() == all and show.view == "all", "and once more: none is chosen, back to all of them")
press("other")
expect(listed() > 0 and listed(function(e) return not S.sourceKinds(e.spell).other end) == 0, "the ones without a known source, when they are asked for (" .. listed() .. ")")
press("all")
expect(not show.other and listed() == all, "All: no source is chosen any more")

-- what it gives, what you hold
local points = count("points")
press("points")
expect(listed() == points and points < all and points > 100 and listed(function(e) return ns.Recipes[e.spell][F.GREY] <= 232 end) == 0,
	"only the ones that give points: " .. points .. ", none that is grey")
expect(count("vendor") < vendors, "the other buttons count with it")
press("points")
local mine
for spell, r in pairs(ns.Recipes) do
	if r[F.SKILL] == 197 and r[F.LEARN] <= 232 and r[F.GREY] > 240 and #r[F.REAGENTS] > 2 and (not mine or spell < mine) then mine = spell end
end
knownSpells[mine] = true
fire("SPELLS_CHANGED"); runTimers()
press("known")
expect(listed() == 1 and page.list.rows[2].spell == mine and count("known") == 1, "only the ones you know")
expect(page.list.rows[2].learn:GetText():find("Materials missing", 1, true) ~= nil, "without its materials")
press("mats")
expect(listed() == 0 and rowsOf(3, "note")[1].text:GetText():find("Clear brings them all back", 1, true) ~= nil, "only with materials at hand: nothing, and it says what to do")
local oldBag = bag
bag = {}
for i = 1, #ns.Recipes[mine][F.REAGENTS], 2 do bag[#bag + 1] = { ns.Recipes[mine][F.REAGENTS][i], ns.Recipes[mine][F.REAGENTS][i + 1] * 3 } end
fire("BAG_UPDATE_DELAYED"); runTimers()
expect(listed() == 1 and page.list.rows[2].learn:GetText():find("Materials for 3", 1, true) ~= nil, "back with materials for three")
page.list.rows[2]._OnEnter(page.list.rows[2])
press("quest")
expect(show.view == "missing" and listed(function(e) return e.known end) == 0, "a source while looking at the known ones: the ones you miss")
expect(UI.chosen(), "something is chosen")
page.clear._OnClick(page.clear)
expect(listed() == all and not UI.chosen() and not show.mats, "Clear: all of them")

-- the skills of a recipe as a bar in their colours
profs = { { "Tailoring", 233, 300, 197 }, { "Enchanting", 225, 225, 333 } }
knownSpells[12073] = true -- Black Mageweave Boots
fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); runTimers()
search("spell12073")
do
	local row = page.list.rows[2]
	local strip, said, tints = row.strip, {}, {}
	for i, number in ipairs(strip.numbers) do said[i] = ns.Parser.stripEscapes(number:GetText()) end
	for i, part in ipairs(strip.parts) do tints[i] = part:IsShown() and table.concat(part._tint, " ") end
	local function tint(c) return table.concat(ns.COLORS[c], " ") end
	expect(row.spell == 12073 and table.concat(said, " ") == "190 205 220 235", "the skills of a recipe as the profession window has them: " .. table.concat(said, " "))
	expect(tints[1] == tint("orange") and tints[2] == tint("yellow") and tints[3] == tint("green"), "in their colours")
	local x = strip.marks[1]._pt[4]
	expect(strip.marks[1]:IsShown() and x > strip._w * 0.94 and x < strip._w and not strip.marks[2]:IsShown(), "your skill (233) is marked near the end of green")
	expect(ns.Parser.stripEscapes(row.skill:GetText()) == "~7%", "with its chance")
	profs[1][2] = 180
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(not page.list.rows[2].strip.marks[1]:IsShown(), "no mark while the skill is below all of them")
end
search("")
profs, knownSpells[12073] = { { "Tailoring", 232, 300, 197 }, { "Enchanting", 225, 225, 333 } }, nil
fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); runTimers()

-- the search
local sold
for _, e in ipairs(page.list.entries) do
	if e.kind == "recipe" and not e.arg.known and S.sourceKinds(e.arg.spell).vendor and #S.sources(e.arg.spell)[1].details == 1 and S.sources(e.arg.spell)[1].kind == "vendor" then sold = e.arg.spell end
end
local seller = S.sources(sold)[1].details[1].npc
search(ns.Npcs[seller][1]:upper())
expect(listed(function(e) return e.spell == sold end) == 1 and listed() < 40, "a vendor's name, in any case: what it sells (" .. listed() .. ")")
expect(count("all") == listed() and count("vendor") <= listed(), "the buttons count what was found")
local cloth = ns.Recipes[mine][F.REAGENTS][1]
search("item" .. cloth)
expect(listed(function(e) return e.spell == mine end) == 1 and listed() < all, "a material: what is made of it (" .. listed() .. ")")
search("item" .. cloth .. " spell" .. mine)
expect(listed(function(e) return e.spell == mine end) == 1 and listed(function(e) return not S.searchText(e.spell):find("spell" .. mine, 1, true) end) == 0, "two words: both")
local far -- a recipe whose second creature is in another zone than its first
for spell, r in pairs(ns.Recipes) do
	local d = r[F.SKILL] == 197 and #r[F.ITEMS] == 1 and r[F.TRAINER] == 0 and not ns.RecipeVendors[r[F.ITEMS][1]] and not ns.RecipeQuests[r[F.ITEMS][1]] and ns.RecipeDrops[r[F.ITEMS][1]]
	if d and d[3] and ns.Npcs[d[1]][3] > 0 and ns.Npcs[d[3]][3] > 0 and ns.Npcs[d[1]][3] ~= ns.Npcs[d[3]][3] and (not far or spell < far.spell) then far = { spell = spell, zone = ns.Npcs[d[3]][3] } end
end
search("zone" .. far.zone .. " spell" .. far.spell)
local found = page.list.rows[2]
expect(found.spell == far.spell and found.learn:GetText():find("Zone" .. far.zone, 1, true) ~= nil, "a zone: the row names the creature that is there - " .. ns.Parser.stripEscapes(found.learn:GetText()))
profs = { { "Tailoring", 232, 300, 197 }, { "Enchanting", 225, 225, 333 }, { "Cooking", 300, 300, 185 } }
fire("SKILL_LINES_CHANGED"); runTimers()
search("item250189x")
expect(listed() == 0, "nothing like it")
search("spitelash enchantress zone1447 " .. "spell" .. (function() for spell, r in pairs(ns.Recipes) do if r[F.ITEMS][1] == 250189 then return spell end end end)())
expect(listed() == 0 and rowsOf(3, "note")[1].text:GetText():find("What you search for is in: Cooking (1)", 1, true) ~= nil, "found in another profession: it says where")
page.clear._OnClick(page.clear)
expect(page.search:GetText() == "" and listed() == all, "Clear empties the search")

-- the zone you are in
playerMap = far.zone
fire("ZONE_CHANGED_NEW_AREA"); runTimers()
local here = count("here")
expect(here > 0 and page.chips.here.label:GetText():find("In this zone: Zone" .. far.zone, 1, true) ~= nil, "what you can get in this zone has a button with the zone's name")
press("here")
expect(listed() == here and listed(function(e) return e.spell == far.spell end) == 1 and listed(function(e) return next(S.sourceKinds(e.spell, far.zone)) == nil end) == 0,
	"only what is sold, taught, rewarded or dropped here (" .. here .. ")")
local elsewhere = 0
for _, e in ipairs(page.list.entries) do
	if e.kind == "recipe" then
		page.list.scroll:SetVerticalScroll(e.y)
		for _, r in ipairs(page.list.rows) do
			if r.kind == "recipe" and not r.learn:GetText():find("Zone" .. far.zone, 1, true) then elsewhere = elsewhere + 1 end
		end
	end
end
expect(elsewhere == 0, "and every row names the one who is here")
local zoneDrops = count("drop")
press("drop")
expect(listed() == zoneDrops and show.here and zoneDrops <= here, "together with a source: only what drops here (" .. zoneDrops .. ")")
press("here")
expect(not show.here and show.drop and show.view == "missing", "the zone off: the source stays")
press("drop")
expect(show.view == "all" and listed() == all, "and without it all of them again")
GetInstanceInfo = function() return "Uldaman", "party", 1, "Normal", 5, 0, false, 70 end
expect(ns.Compat.zone() == -70 and next(S.sourceKinds(13948, -70)) ~= nil, "in a dungeon: what is inside it")
GetInstanceInfo = function() return "Kalimdor", "none", 0, "", 0, 0, false, 1 end
playerMap = 1454
profs = { { "Tailoring", 232, 300, 197 }, { "Enchanting", 225, 225, 333 } }
fire("SKILL_LINES_CHANGED"); fire("ZONE_CHANGED_NEW_AREA"); runTimers()
local GT = GameTooltip
GameTooltip = newTip()
function GameTooltip:SetOwner() self.lines = {} end
function GameTooltip:SetItemByID() end
function GameTooltip:Hide() end
function GameTooltip:SetSpellByID() end
function GameTooltip:Show() end
for i = 1, #page.list.entries do
	local e = page.list.entries[i]
	if e.kind == "recipe" then
		page.list.scroll:SetVerticalScroll(e.y)
		for _, r in ipairs(page.list.rows) do if r.kind == "recipe" then r._OnEnter(r) end end
	end
end
expect(#GameTooltip.lines > 0, "every row and its tooltip can be made")
GameTooltip = GT
page.tiles[1]._OnClick(page.tiles[1])
expect(rowsOf(3, "note")[1].text:GetText():find("Annora", 1, true) ~= nil, "Enchanting at 225/225: who teaches the next rank")
knownSpells[mine] = nil
bag = oldBag
profs = { { "First Aid", 10, 75, 129 } }
fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()

UI.toggle(4)
expect(UI.frame.pages[4]:IsShown(), "the settings tab opens")
SlashCmdList["REAGENTFOREVER"]("loot")
expect(ReagentForeverDB.loot == false, "a slash command changes the setting")
SlashCmdList["REAGENTFOREVER"]("loot")
UI.frame.pages[4].lang._OnClick()
expect(ReagentForeverDB.lang == "tr" and ns.lang == "en", "the language button saves the choice and asks for a reload")
ReagentForeverDB.lang = nil
UI.toggle(2)
SlashCmdList["REAGENTFOREVER"]("check " .. faItem)
SlashCmdList["REAGENTFOREVER"]("debug")
ReagentForever_Toggle()
expect(not UI.isShown(), "the window closes")
ReagentForever_Toggle()
expect(UI.frame.pages[2]:IsShown(), "and opens on the tab it was left on")
ReagentForever_Toggle()

expect(#ReagentForeverDB.log == 0, "the addon logged no errors (" .. tostring(ReagentForeverDB.log[1]) .. ")")
expectNoCombatViolations("no protected calls in combat")

-- 8. The skill cap: Cooking 300/300 gives no points any more, Enchanting 225/225 only after the next rank.
local function materialOf(line, rank)
	local best, spellOf
	for item, list in pairs(S.uses) do
		local r = #list == 1 and ns.Recipes[list[1]]
		if r and r[F.SKILL] == line and r[F.LEARN] <= rank and r[F.GREY] > rank and (not best or item < best) then
			best, spellOf = item, list[1]
		end
	end
	return best, spellOf
end
local foodItem, foodSpell = materialOf(185, 300)
local dustItem, dustSpell = materialOf(333, 225)
expect(foodItem ~= nil and dustItem ~= nil, "found a cooking and an enchanting material that are not grey at the cap")
knownSpells[foodSpell], knownSpells[dustSpell] = true, true
profs = { { "Cooking", 299, 300, 185 }, { "Enchanting", 225, 225, 333 } }
fire("SKILL_LINES_CHANGED"); runTimers()
expect(showTip(foodItem).head:find("Keep - gives skill points", 1, true) ~= nil, "Cooking 299/300: still gives points")
profs[1][2] = 300
fire("SKILL_LINES_CHANGED"); runTimers()
tip = showTip(foodItem)
expect(tip.head:find("Useful - 1 recipe you know uses it", 1, true) ~= nil, "Cooking 300/300: useful, as a recipe you know uses it")
knownSpells[foodSpell] = nil
fire("SPELLS_CHANGED"); runTimers()
expect(showTip(foodItem).head:find("Only for recipes you have not learned (1)", 1, true) ~= nil, "not known: says that only a missing recipe uses it")
knownSpells[foodSpell] = true
fire("SPELLS_CHANGED"); runTimers()
tip = showTip(dustItem)
expect(tip.head:find("Keep - train the next rank first (Enchanting 225/225)", 1, true) ~= nil, "Enchanting 225/225: train first")
before = #chat
bag[3], bag[4] = { foodItem, 1 }, { dustItem, 1 }
fire("BAG_UPDATE_DELAYED"); runTimers()
expect(#chat == before + 2 and (chat[#chat] .. chat[#chat - 1]):find("train the next rank", 1, true) ~= nil
	and (chat[#chat] .. chat[#chat - 1]):find("Useful - ", 1, true) ~= nil, "loot: a line for each, with what it is good for")
profs[2][3] = 300
fire("SKILL_LINES_CHANGED"); runTimers()
expect(showTip(dustItem).head:find("Keep - gives skill points", 1, true) ~= nil, "after training the next rank: gives points")
profs[2][3] = SECRET
fire("SKILL_LINES_CHANGED"); runTimers()
expect(showTip(dustItem).head:find("Keep - gives skill points", 1, true) ~= nil, "maximum not readable: not taken for a cap")
expect(#ReagentForeverDB.log == 0, "no errors logged at the cap (" .. tostring(ReagentForeverDB.log[1]) .. ")")

-- 8b. Every profession: a rank a book or a quest gives, recipes only a specialisation learns, recipes bought on the
-- route, and no route for Mining.
do
	local kept = profs
	profs = { { "Cooking", 150, 150, 185 }, { "Mining", 120, 150, 186 }, { "Engineering", 210, 225, 202 } }
	fire("SKILL_LINES_CHANGED"); runTimers()
	local text, kind = S.nextRank(185)
	expect(kind == "book" and text:find("Wulan", 1, true) ~= nil, "Cooking 150/150: the book that teaches the next rank, and who sells it: " .. tostring(text))
	profs[1][2], profs[1][3] = 225, 225
	fire("SKILL_LINES_CHANGED"); runTimers()
	text, kind = S.nextRank(185)
	expect(kind == "quest" and text:find("To Gadgetzan You Go!", 1, true) ~= nil, "Cooking 225/225: the quest chain that gives Artisan, from its start: " .. tostring(text))
	local who, how = S.nextRank(202)
	expect(how == "trainer" and who ~= nil, "Engineering 210/225: the one who teaches Artisan is named: " .. tostring(who))
	profs[3][2], profs[3][3] = 70, 75
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(S.nextRank(202) == nil, "at 75: many trainers teach Journeyman, none is named")
	profs[3][2], profs[3][3] = 210, 225
	fire("SKILL_LINES_CHANGED"); runTimers()
	UI.toggle(2)
	local lines = {}
	for _, t in ipairs(UI.frame.pages[2].tiles) do if t:IsShown() then lines[t.line] = true end end
	expect(lines[185] and lines[202] and not lines[186], "Route: no Mining, its points come from the veins")
	-- the Route page: how the next rank is learned, with a pin for the one to go to
	local function onRoute() -- everything it says, and the first place
		local list, said, place = UI.frame.pages[2].list, {}, nil
		for i = 1, #list.entries do
			local e = list.entries[i]
			list.scroll:SetVerticalScroll(e.y)
			for _, r in ipairs(list.rows) do
				if r.text then said[r.text:GetText() or ""] = true end
				if r.right then said[r.right:GetText() or ""] = true end
				if r.kind == "place" and not place then place = r.place end
			end
		end
		local all = {}
		for text in pairs(said) do all[#all + 1] = ns.Parser.stripEscapes(text) end
		return table.concat(all, "\n"), place
	end
	local function has(all, ...) for _, x in ipairs({ ... }) do if not all:find(x, 1, true) then return false, x end end return true end
	local tiles = UI.frame.pages[2].tiles
	local function choose(line) for _, t in ipairs(tiles) do if t:IsShown() and t.line == line then t._OnClick(t) end end end
	choose(185)
	local all, place = onRoute()
	expect(has(all, "Do now: Learn the Artisan rank", "Clamlette Surprise", "To Gadgetzan You Go!", "Level 35", "Skill 225", "Still to get", "Next"), "Cooking 225/225: the quest that gives Artisan, and the one that leads to it")
	expect(place and place.name == "Dirge Quikcleave", "first the one who gives the rank: " .. tostring(place and place.name))
	expect(has(all, "Item7974", "Item12207", "Item8932"), "and what he asks for")
	local ranks = UI.frame.pages[2].ranks
	ranks[2]._OnClick(ranks[2])
	expect(has(onRoute(), "This rank is done: Journeyman"), "a rank behind you is done")
	ranks[4]._OnClick(ranks[4])
	choose(202)
	profs[3][2], profs[3][3] = 225, 225
	fire("SKILL_LINES_CHANGED"); runTimers()
	all, place = onRoute()
	expect(has(all, "Learn the Artisan rank", "Skill 200", "Training fee") and place.name == "Buzzek Bracketswing", "Engineering: the only trainer of Artisan, " .. place.name)
	profs[3][2], profs[3][3] = 150, 150
	fire("SKILL_LINES_CHANGED"); runTimers()
	ranks[3]._OnClick(ranks[3])
	all, place = onRoute()
	expect(has(all, "Learn the Expert rank", "Level 20", "Skill 125", "Roxxik"), "at 150 the trainers of Expert of your side")
	expect(not all:find("Springspindle", 1, true), "not the other side's")
	expect(has(all, "Recipes from quests in this rank"), "and the recipes that quests give")
	profs[3][2], profs[3][3] = 75, 75
	fire("SKILL_LINES_CHANGED"); runTimers()
	ranks[2]._OnClick(ranks[2])
	local n = 0
	for _, e in ipairs(UI.frame.pages[2].list.entries) do if e.kind == "place" and e.arg.source == "trainer" and not e.arg.indent then n = n + 1 end end
	expect(n == 3, "of the many who teach Journeyman the nearest three")
	for line in pairs({ [164] = 1, [165] = 1, [171] = 1, [197] = 1, [202] = 1, [333] = 1, [185] = 1, [129] = 1 }) do
		for _, mine in ipairs({ "H", "A" }) do
			local side, lost = ns.Compat.side, nil
			ns.Compat.side = function() return mine end
			for step = 1, 4 do
				local way = S.rankWay(line, step)
				local go = way and (way.who[1] or way.quests and way.quests[1] and way.quests[1].giver)
				if not (go and go.place.text ~= "") then lost = step end
			end
			ns.Compat.side = side
			expect(not lost, ns.profName(line) .. " " .. mine .. ": every rank has someone to go to; missing: " .. tostring(lost))
		end
	end
	profs[3][2], profs[3][3] = 210, 225
	fire("SKILL_LINES_CHANGED"); runTimers()
	UI.toggle(3)
	lines = {}
	for _, t in ipairs(UI.frame.pages[3].tiles) do if t:IsShown() then lines[t.line] = true end end
	expect(lines[186], "Recipes: Mining's smelting is there")
	UI.toggle(3)

	expect(S.locked(10619) ~= nil and S.sourceText(10619):find("only for", 1, true) ~= nil, "Dragonscale Gauntlets: only Dragonscale leatherworkers learn them - " .. ns.Parser.stripEscapes(S.sourceText(10619)))
	expect(not S.recipe(10619).points and S.learnable(10619) == nil, "so they give you no points and the route leaves them out")
	knownSpells[10656] = true
	fire("SPELLS_CHANGED"); runTimers()
	expect(S.locked(10619) == nil and S.learnable(10619) == "trainer", "with the specialisation: the trainer teaches them")
	knownSpells[10656] = nil
	fire("SPELLS_CHANGED"); runTimers()

	profs = { { "Cooking", 260, 300, 185 } }
	local dishes = {} -- none known: what an earlier scenario learned would do
	for spell in pairs(knownSpells) do if ns.Recipes[spell] and ns.Recipes[spell][F.SKILL] == 185 then dishes[spell] = true end end
	for spell in pairs(dishes) do knownSpells[spell] = nil end
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); runTimers()
	local route = S.route(185)
	local bought
	for _, step in ipairs(route.steps) do if step.how == "vendor" then bought = bought or step end end
	expect(route.reached == 300 and bought ~= nil, "Cooking 260 > 300: the route buys a recipe on the way")
	UI.toggle(2)
	local said
	local list = UI.frame.pages[2].list
	for _, e in ipairs(list.entries) do
		if e.kind == "step" and e.arg.step and e.arg.step.spell == bought.spell then
			list.scroll:SetVerticalScroll(e.y)
			for _, r in ipairs(list.rows) do if r.kind == "step" and r.spell == bought.spell then r._OnClick(r, "LeftButton") break end end
			break
		end
	end
	for _, r in ipairs(rowsOf(2, "recipe")) do if r.spell == bought.spell then said = r.learn:GetText() end end
	for _, r in ipairs(rowsOf(2, "opened")) do if r.spell == bought.spell then said = r.name:GetText() end end
	expect(said and said:find("Buy the recipe from a vendor:", 1, true) ~= nil and #rowsOf(2, "place") > 0, "and says where: " .. ns.Parser.stripEscapes(tostring(said)))
	UI.toggle(2)
	profs = kept
	for spell in pairs(dishes) do knownSpells[spell] = true end
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

-- 8c. What the review before 0.1.0 found: the reagent bag is read, a material only a specialisation uses has a verdict
-- and a page, specialisations are known without the old globals, nothing from a mailbox is announced as loot, and a
-- weapon skill point does not plan the routes again.
do
	local kept, bagSize = profs, #bag
	profs = { { "Leatherworking", 200, 225, 165 } }
	fire("SKILL_LINES_CHANGED"); runTimers()
	fire("BAG_UPDATE_DELAYED"); runTimers()
	local before = #chat
	reagentBag[1] = { 4304, 7 }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#chat == before + 1 and chat[#chat]:find("x7", 1, true) ~= nil, "Thick Leather looted into the reagent bag is announced")
	local all, carried = S.held(4304)
	expect(all == 7 and carried == 7, "and counted as carried: " .. tostring(all) .. " " .. tostring(carried))

	fire("MAIL_SHOW")
	bag[#bag + 1] = { 4234, 20 }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#chat == before + 1, "Heavy Leather taken from the mailbox: no loot line")
	fire("MAIL_CLOSED"); runTimers()
	bag[#bag][2] = 24
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#chat == before + 2 and chat[#chat]:find("x4", 1, true) ~= nil, "after the mailbox: 4 more looted are announced")

	local tip = showTip(8368)
	expect(tip.head:find("Only for recipes you have not learned", 1, true) ~= nil, "Thick Wolfhide without Tribal Leatherworking: " .. tip.head)
	expect(tip.body:find("only for", 1, true) ~= nil, "and says who can learn its recipe")
	UI.open({ spell = 10621 })
	UI.toggle(1)
	UI.toggle(1)
	expect(#ReagentForeverDB.log == 0, "Wolfshead Helm's page and the Materials tab paint without an error (" .. tostring(ReagentForeverDB.log[1]) .. ")")

	local oldPlayer, oldKnown, oldInfo = IsPlayerSpell, IsSpellKnown, C_TradeSkillUI.GetRecipeInfo
	IsPlayerSpell, IsSpellKnown = nil, nil
	C_TradeSkillUI.GetRecipeInfo = function(spell) if not ns.Specs[spell] then return oldInfo(spell) end end
	knownSpells[10660] = true
	fire("SPELLS_CHANGED"); runTimers()
	expect(S.locked(10621) == nil and S.learnable(10621) == "trainer", "Tribal Leatherworking known through C_SpellBook alone")
	knownSpells[10660] = nil
	IsPlayerSpell, IsSpellKnown, C_TradeSkillUI.GetRecipeInfo = oldPlayer, oldKnown, oldInfo
	fire("SPELLS_CHANGED"); runTimers()

	local route = S.route(165)
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(S.route(165) == route, "a skill line changed, but no profession: the route is kept")
	profs[1][2] = 201
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(S.route(165) ~= route and S.route(165).prof.rank == 201, "a leatherworking point: planned again")

	for i = #bag, bagSize + 1, -1 do bag[i] = nil end
	reagentBag[1] = nil
	profs = kept
	fire("SKILL_LINES_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

-- 8d. Ctrl + click on a material in the bags: the Recipes page searching for it, with the right button the route; a
-- material of no profession of yours: its own page. With Shift its tooltip says so.
do
	local kept = profs
	profs = { { "Tailoring", 233, 300, 197 }, { "First Aid", 234, 300, 129 } }
	fire("SKILL_LINES_CHANGED"); runTimers()
	if UI.isShown() then UI.toggle() end
	local function click(id, button, withCtrl)
		ctrl, mouse = withCtrl ~= false, button or "LeftButton"
		HandleModifiedItemClick("|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[Item" .. id .. "]|h|r")
		ctrl, mouse = false, "LeftButton"
		runTimers()
	end
	expect(ns.Core.clickHook == true, "the click is hooked")
	click(4339, "LeftButton", false)
	expect(not UI.isShown(), "a plain click on Bolt of Mageweave: nothing")
	click(4339)
	local rows, all = rowsOf(3, "recipe"), true
	for _, r in ipairs(rows) do
		local uses = false
		local re = ns.Recipes[r.spell][F.REAGENTS]
		for i = 1, #re, 2 do uses = uses or re[i] == 4339 end
		all = all and uses and ns.Recipes[r.spell][F.SKILL] == 197
	end
	expect(UI.isShown() and UI.frame.pages[3]:IsShown() and #rows > 0 and all,
		"Ctrl + click: the Recipes page, Tailoring, only what uses Bolt of Mageweave (" .. #rows .. ")")
	click(4339, "RightButton")
	local steps = rowsOf(2, "recipe")
	expect(UI.frame.pages[2]:IsShown() and steps[1] and ns.Recipes[steps[1].spell][F.SKILL] == 197, "Ctrl + right click: Tailoring's route")
	UI.toggle()
	click(6948)
	expect(not UI.isShown(), "not a material (Hearthstone): nothing")
	click(12359)
	expect(UI.isShown() and UI.frame.detail:IsShown() and UI.frame.pages[1]:IsShown(), "Thorium Bar, of no profession of yours: its own page")
	UI.toggle()
	ReagentForeverDB.click = false
	click(4339)
	expect(not UI.isShown(), "turned off in the settings: nothing")
	ReagentForeverDB.click = true
	shift = true
	local tip = showTip(4339)
	shift = false
	expect(tip.body:find("Ctrl + click: its recipes, Ctrl + right click: its route", 1, true) ~= nil, "with Shift the tooltip says how")
	expect(not showTip(4339).body:find("Ctrl + click", 1, true), "without Shift it does not")
	-- An alt with Blacksmithing 1: Thorium Bar is of use to it, but only from the skill of its first such recipe
	ReagentForeverDB.chars["Realm-Alt Smith"] = { profs = { [164] = 1 }, class = "PALADIN" }
	local smith
	for _, a in ipairs(ns.State.altsFor(12359)) do if a.name == "Alt Smith" then smith = a end end
	expect(smith and smith.useful and smith.from > 1, "an alt at skill 1: useful from " .. tostring(smith and smith.from))
	expect(showTip(12359).body:find("Blacksmithing 1, useful at " .. smith.from, 1, true) ~= nil, "and the tooltip says from what skill")
	ReagentForeverDB.chars["Realm-Alt Smith"] = nil
	UI.chosen(true)
	ns.UI.frame.pages[3].search:SetText("")
	profs = kept
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

-- 8e. The minimap button: a click opens the window, Shift + left click hides it, dragging moves it.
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

-- 8f. Cooldowns: Mooncloth, the transmutes that share one, and the Salt Shaker. The game is asked through both of its
-- functions; until it has said something nothing is called ready. What is saved holds without it, for alts too.
do
	local kept, keptBag, MOON, FELCLOTH, page5 = profs, bag, 18560, 14256, UI.COOLDOWNS
	local rec = function() return ReagentForeverDB.chars["Sim-Mage Last"].cds end
	local function plain(s) return (ns.Parser.stripEscapes(s or ""):gsub(" +", " ")) end
	local function look() fire("TRADE_SKILL_LIST_UPDATE"); runTimers() end
	local function window(line) cool.window = line; fire("TRADE_SKILL_SHOW"); look() end
	local function cast(spell) fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", spell); runTimers() end
	local function tipOf(item, withShift)
		shift = withShift or false
		local body = plain(showTip(item).body)
		shift = false
		return body
	end
	local function pageText()
		local out = {}
		for _, r in ipairs(UI.frame.pages[page5].list.rows) do
			out[#out + 1] = r.kind .. "| " .. plain(r.kind == "cooldown" and r.name:GetText() .. " | " .. r.time:GetText() .. " | " .. r.learn:GetText()
				or r.text:GetText() .. (r.right and " | " .. (r.right:GetText() or "") or ""))
		end
		return table.concat(out, "\n")
	end
	if UI.isShown() then UI.toggle() end

	profs, bag = { { "Tailoring", 260, 300, 197 } }, {}
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(not tipOf(FELCLOTH):find("(cooldown)", 1, true), "Felcloth, Mooncloth not learned: nothing about its cooldown")
	SlashCmdList.REAGENTFOREVER("cd")
	expect(UI.isShown() and UI.frame.pages[page5]:IsShown() and pageText():find("knows no recipe with a cooldown", 1, true) ~= nil, "/rf cd opens the page, which says what it is for")
	knownSpells[MOON] = true
	fire("NEW_RECIPE_LEARNED", MOON); runTimers()
	expect(tipOf(FELCLOTH):find("Spell18560 (cooldown) || open the profession window once", 1, true) ~= nil, "learned, the game says nothing: not called ready")
	expect(pageText():find("Waiting (1)", 1, true) and pageText():find("cooldown| Spell18560 | open the profession window once", 1, true), "nor on the page")
	cool.linked = true
	window(197)
	expect(rec()[MOON] == nil, "someone else's profession window says nothing about yours")
	cool.linked, cool.window = false, 333
	look()
	expect(rec()[MOON] == nil, "nor does the window of another profession")
	local said = #chat
	window(197)
	expect(rec()[MOON] == 0 and tipOf(FELCLOTH):find("Spell18560 (cooldown) || ready", 1, true) ~= nil and #chat == said, "the window open and no cooldown: ready, without a chat line")
	bag = { { FELCLOTH, 5 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(pageText():find("Ready (1)", 1, true) and pageText():find("cooldown| Spell18560 | ready | Materials for 2", 1, true), "on the page: ready, and for how many the materials are")

	-- made
	said = #chat
	cast(MOON)
	cool.window = nil
	expect(tipOf(FELCLOTH):find("Spell18560 (cooldown) || 3 d 23 h left", 1, true) ~= nil, "made: 3 d 23 h left at once, before the game says it")
	expect(pageText():find("Waiting (1)", 1, true) and pageText():find("Spell18560 | 3 d 23 h left", 1, true), "and on the page")
	local bar = UI.frame.pages[page5].list.rows[2]
	expect(bar.cells[1].item == FELCLOTH and bar.cells[1].count:GetText():find("5/2", 1, true) ~= nil, "with its material beside it")
	opened = nil
	bar._OnEnter(bar); bar._OnClick(bar)
	expect(opened == MOON, "a click opens it in the profession window")
	window(197)
	clock = clock + 5
	look()
	expect(rec()[MOON] > GetServerTime() + 341000, "the window open and the game still silent, some seconds after the craft: it waits")
	cool.window = nil
	clock = clock + 55
	look()
	expect(rec()[MOON] > GetServerTime() + 341000, "a minute later, the window closed and the game silent: it still waits")
	cool.recipe[MOON] = clock + 100000.4
	window(197)
	expect(math.abs(rec()[MOON] - GetServerTime() - 100000) <= 1, "the game says another time: that one counts")
	local at = rec()[MOON]
	local start, moved = clock, false
	for i = 1, 10 do -- the game's clock has fractions, the server's has none
		clock = start + i * 0.3
		look()
		moved = moved or rec()[MOON] ~= at
	end
	clock = start + 3
	expect(not moved, "looking at the same cooldown again and again saves the same moment")
	cool.recipe[MOON], cool.window = nil, nil
	fire("TRADE_SKILL_LIST_UPDATE"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(rec()[MOON] == at and #chat == said, "still waiting after all that, no chat line so far")

	-- over
	bag = { { FELCLOTH, 1 } }
	clock = clock + 100001
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#chat == said and tipOf(FELCLOTH):find("(cooldown) || ready", 1, true) ~= nil, "over, but one Felcloth is not enough: ready, no chat line")
	bag = { { FELCLOTH, 4 } }
	inCombat = true
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#chat == said, "the materials are there, in combat: held back")
	inCombat = false
	fire("PLAYER_REGEN_ENABLED"); runTimers()
	local function told(what) local n = 0; for i = said + 1, #chat do if chat[i]:find(what, 1, true) then n = n + 1 end end return n end
	expect(told("Spell18560|r: its cooldown is over and you have the materials.") == 1, "then one line: " .. plain(chat[#chat]))
	fire("BAG_UPDATE_DELAYED"); runTimers(); look()
	expect(told("its cooldown is over") == 1 and ns.State.readyAt(MOON) == 0 and rec()[MOON] > 0, "only once, and it stays known as one this character makes")
	cast(MOON)
	clock = clock + 400000
	ReagentForeverDB.cooldown = false
	fire("PLAYER_ENTERING_WORLD", true, false); runTimers()
	ReagentForeverDB.cooldown = true
	fire("PLAYER_ENTERING_WORLD", true, false); runTimers()
	expect(told("its cooldown is over") == 1 and ns.State.readyAt(MOON) == 0, "turned off in the settings: no line, nor a late one when it is turned on again")
	cast(MOON)
	clock = clock + 400000
	bag = {}
	BagForeverDB = { realms = { PvP = { ["Mage Last"] = { updated = 1, bank = { [6] = { items = { FELCLOTH .. ";8" } } } } } } }
	fire("PLAYER_ENTERING_WORLD", true, false); runTimers()
	expect(told("its cooldown is over and the materials are in your bank") == 1, "it ended while you were away: told after the login, also that the Felcloth is in the bank")
	BagForeverDB = nil

	-- what the spell says without any window, and the pauses that are no cooldown
	cool.spell[MOON] = { clock, 1.5 }
	look()
	expect(ns.State.readyAt(MOON) == 0, "the pause after every spell is no cooldown")
	cool.spell[MOON] = { clock - 5000, 342000 }
	look()
	expect(math.abs(rec()[MOON] - GetServerTime() - 337000) <= 1, "the spell's own cooldown is read without the window")
	cool.spell[MOON] = { clock - 5000 + 2 ^ 32 / 1000, 342000 }
	look()
	expect(math.abs(rec()[MOON] - GetServerTime() - 337000) <= 1, "also one that began before the computer was started")
	at = rec()[MOON]
	cool.spell[MOON], cool.window = { SECRET, SECRET }, 197
	look()
	clock = clock + 5
	look()
	expect(rec()[MOON] == at and #ReagentForeverDB.log == 0, "hidden, as in combat: no error, and not taken for none")
	cool.spell[MOON], cool.window = nil, nil
	look()
	expect(rec()[MOON] == at, "without the window a game that names none is not believed against what is saved")
	said = #chat
	bag = { { FELCLOTH, 4 } }
	cool.changing = true
	window(197)
	clock = clock + 5
	look()
	expect(rec()[MOON] == at, "nor while the window goes from one profession to another")
	cool.changing = false
	look()
	expect(rec()[MOON] == at, "with the window, once can be a list that is not there yet")
	clock = clock + 5
	look()
	expect(rec()[MOON] == 0 and #chat == said, "twice, some seconds apart, is believed: ready, but nothing ended, so no chat line")
	cool.recipe[MOON], cool.window = clock + 40, nil
	rec()[MOON] = nil
	window(197)
	expect(rec()[MOON] == nil, "40 seconds left of something not known before: not called ready")
	cool.recipe[MOON], cool.window, bag = nil, nil, {}
	look()

	-- the transmutes
	local ARCANITE, LEGION, AIR, GOLD = 17187, 1317279, 17559, 11479
	for _, spell in ipairs({ ARCANITE, LEGION, AIR, GOLD }) do knownSpells[spell] = true end
	profs, bag = { { "Alchemy", 300, 300, 171 } }, { { 7082, 3 } }
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(rec()[MOON] == nil, "Tailoring unlearned: its cooldown is forgotten")
	expect(rec()[GOLD] == nil, "the transmutes are not known yet")
	cool.spell[ARCANITE] = { clock - 100, 169200 }
	look(); look()
	expect(rec()[ARCANITE] > GetServerTime() and rec()[GOLD] == 0, "the game names one from before the login without the window: so it names them all, and Iron to Gold is ready")
	cool.spell[ARCANITE] = nil
	window(171)
	clock = clock + 5
	look()
	expect(pageText():find("Ready (2)", 1, true) and pageText():find("cooldown| Spell17559 +2 | ready | Materials for 3", 1, true) and pageText():find("cooldown| Spell11479 | ready | Materials missing", 1, true),
		"transmutes that share a cooldown are one row, with the one you hold the materials for; Iron to Gold has its own")
	bag = { { 7082, 3 }, { 12359, 1 }, { 12363, 1 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(pageText():find("Spell17187 +2 | ready | Materials for 1, and for 1 other recipe", 1, true) ~= nil, "materials for two of them: the one with the longest cooldown, and that there is another")
	local GT, lines = GameTooltip, {}
	GameTooltip = setmetatable({ AddLine = function(_, s) lines[#lines + 1] = plain(s) end, AddDoubleLine = function(_, l, r) lines[#lines + 1] = plain(l) .. " || " .. plain(r) end },
		{ __index = function() return function() end end })
	local row = UI.frame.pages[page5].list.rows[2]
	row._OnEnter(row)
	GameTooltip = GT
	lines = table.concat(lines, "\n")
	expect(lines:find("They share one cooldown", 1, true) and lines:find("Spell17559 || materials at hand", 1, true) and lines:find("Spell1317279 || materials missing", 1, true), "its tooltip names them all")
	cast(AIR)
	expect(tipOf(12359):find("Spell17187 (cooldown) || 23 h left", 1, true) ~= nil and tipOf(7082):find("Spell17559 (cooldown) || 23 h left", 1, true) ~= nil,
		"Air to Fire made: Arcanite waits 23 hours too")
	expect(rec()[GOLD] == 0 and pageText():find("cooldown| Spell11479 | ready", 1, true) ~= nil and pageText():find("Spell17187 +2 | 23 h left", 1, true) ~= nil, "Iron to Gold does not")
	said = #chat
	clock = clock + 60
	cool.recipe[AIR] = clock + 80005
	look()
	clock = clock + 5
	look()
	expect(#chat == said, "Arcanite's materials are in the bags, but nothing came to an end: no chat line")
	expect(rec()[ARCANITE] == 0 and pageText():find("Spell17187 +1 | ready", 1, true) ~= nil and pageText():find("Spell17559 | 22 h 14 min left", 1, true) ~= nil,
		"should the game not share it after all: the ones it names wait, the others are ready")
	SlashCmdList.REAGENTFOREVER("debug")
	local seen = false
	for i = #chat - 12, #chat do seen = seen or plain(chat[i]):find("Spell17559 [17559]: recipe 80000 s, spell -, window true; 22 h 14 min left", 1, true) ~= nil end
	expect(seen, "/rf debug says what the game says")
	cool.recipe[AIR], cool.window = nil, nil
	knownSpells[25146] = true -- Elemental Fire, ten minutes
	fire("SPELLS_CHANGED"); runTimers()
	rec()[ARCANITE] = GetServerTime() + 144000
	cast(25146)
	expect(rec()[25146] == GetServerTime() + 600 and rec()[ARCANITE] == GetServerTime() + 144000, "a short transmute does not shorten a longer wait")
	bag = {}
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(pageText():find("Spell1317279 +1 | 10 min left", 1, true) ~= nil, "ten minutes to go on the page, with the one that has to wait for it")
	UI.toggle(3)
	search("spell25146")
	local function onRecipes() return plain(page.list.rows[2] and page.list.rows[2].learn:GetText()) end
	expect(onRecipes() == "Materials missing, cooldown: 10 min left", "and on the Recipes page: " .. onRecipes())
	clock = clock + 601
	runTimers()
	expect(onRecipes() == "Materials missing, cooldown: ready", "which follows when it ends, without any event: " .. onRecipes())
	search("")
	UI.toggle(page5)
	knownSpells[25146] = nil
	fire("SPELLS_CHANGED"); runTimers()

	-- your other characters
	ReagentForeverDB.chars["Sim-Alt Tailor"] = { profs = { [197] = 300 }, faction = "Horde", class = "WARLOCK", cds = { [MOON] = GetServerTime() - 50 } }
	ReagentForeverDB.chars["Sim-Alt Two"] = { profs = { [171] = 300 }, faction = "Alliance", cds = { [ARCANITE] = GetServerTime() + 7200, [AIR] = GetServerTime() + 7201, [12345] = 7 } }
	ReagentForeverDB.chars["Sim-Old One"] = { profs = { [197] = 300 }, faction = "Horde" }
	ReagentForeverDB.chars["Sim-Old Cook"] = { profs = { [185] = 300 }, faction = "Horde" }
	expect(tipOf(FELCLOTH):find("Alt Tailor: Spell18560 (cooldown) || ready", 1, true) ~= nil, "Felcloth on the alchemist: the tailor's Mooncloth is ready")
	expect(not tipOf(12359, true):find("Alt Two: Spell17187", 1, true), "no character of the other faction there")
	UI.refresh()
	expect(pageText():find("line| Alt Tailor: Spell18560 | ready\nline| Alt Two: Spell17187 +1 | 2 h left", 1, true) ~= nil, "the page has both, the ready one first")
	expect(pageText():find("log in once with: Old One", 1, true) ~= nil and not pageText():find("Old Cook", 1, true), "and names who has to log in once, not the cook")
	for _, name in ipairs({ "Alt Tailor", "Alt Two", "Old One", "Old Cook" }) do ReagentForeverDB.chars["Sim-" .. name] = nil end

	-- the Salt Shaker: a thing that is used
	local SALT, SHAKER, SHAKE = 8150, 15846, 19566
	profs, bag = { { "Leatherworking", 240, 300, 165 } }, { { SHAKER, 1 }, { SALT, 2 } }
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(not tipOf(SALT):find("(cooldown)", 1, true), "Leatherworking 240: the Salt Shaker is not yours to use")
	profs[1][2] = 250
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(tipOf(SALT):find("Spell19566 (cooldown) || ready", 1, true) ~= nil, "at 250 with one in the bags: ready, the game always tells an item's cooldown")
	cool.item[SHAKER] = { clock, 255600 }
	cast(SHAKE)
	expect(tipOf(SALT):find("Spell19566 (cooldown) || 2 d 23 h left", 1, true) ~= nil and pageText():find("cooldown| Spell19566 | 2 d 23 h left | Materials for 2", 1, true) ~= nil, "used: 2 d 23 h left")
	row = UI.frame.pages[page5].list.rows[2]
	row._OnEnter(row); row._OnClick(row)
	expect(UI.frame.detail:IsShown() and UI.frame.detail.list.rows[1].item == 15409, "a click on it: what the refined salt is good for")
	UI.back()
	bag = { { SALT, 2 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(not tipOf(SALT):find("(cooldown)", 1, true) and rec()[SHAKE] ~= nil, "it is gone from the bags: not listed, its time is kept")
	clock = clock + 300000
	look()
	expect(rec()[SHAKE] == nil, "until that is over")
	cool.item[SHAKER] = nil

	-- on the Recipes page, and never on a route
	for _, spell in ipairs({ ARCANITE, LEGION, AIR, GOLD }) do knownSpells[spell] = nil end
	profs, bag = { { "Tailoring", 230, 300, 197 } }, { { FELCLOTH, 2 } }
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	cast(MOON)
	UI.toggle(3)
	local found
	for _, e in ipairs(UI.frame.pages[3].list.entries) do if e.kind == "recipe" and e.arg.spell == MOON then found = e end end
	UI.frame.pages[3].list.scroll:SetVerticalScroll(found.y)
	for _, r in ipairs(UI.frame.pages[3].list.rows) do if r.spell == MOON then found = plain(r.learn:GetText()) end end
	expect(found == "Materials for 1, cooldown: 3 d 23 h left", "the Recipes page says it too: " .. tostring(found))
	local shorter, timed, before = {}, 0, 0
	for _, line in ipairs({ 197, 171, 165, 164, 202, 333, 185, 129 }) do
		for rank = 1, 299, 13 do
			profs = { { "P", rank, math.min(300, math.ceil((rank + 1) / 75) * 75), line } }
			fire("SKILL_LINES_CHANGED"); runTimers()
			local route = S.route(line)
			for _, step in ipairs(route.steps) do if ns.Cooldowns[step.spell] then timed = timed + 1 end end
			local all = S.timed
			S.timed = {}
			S.forgetRoutes()
			local with = S.route(line)
			S.timed = all
			S.forgetRoutes()
			if route.reached < with.reached then shorter[#shorter + 1] = line .. " at " .. rank end
			for _, step in ipairs(with.steps) do if ns.Cooldowns[step.spell] then before = before + 1 end end
		end
	end
	expect(timed == 0 and before > 0, "no route asks for a recipe with a cooldown (" .. before .. " of them would)")
	expect(#shorter == 0, "and none gets less far without them (" .. table.concat(shorter, ", ") .. ")")

	UI.toggle(4)
	UI.toggle()
	knownSpells[MOON], profs, bag = nil, kept, keptBag
	ReagentForeverDB.chars["Sim-Mage Last"].cds = nil
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

-- 8g. A cooldown that is over, on the screen: at the login what is ready, while you play what becomes ready.
do
	local kept, keptBag, MOON, FELCLOTH = profs, bag, 18560, 14256
	local rec = function() return ReagentForeverDB.chars["Sim-Mage Last"].cds end
	local function shown() -- what the pictures on the screen say
		local out = {}
		for _, f in ipairs(UI.toasts) do
			if f:IsShown() then out[#out + 1] = ns.Parser.stripEscapes(f.name:GetText() .. ", " .. f.crafts:GetText()) end
		end
		return table.concat(out, "; ")
	end
	local function clear() while shown() ~= "" do for _, f in ipairs(UI.toasts) do if f:IsShown() then f._OnClick(f, "RightButton") end end end end
	local function enter(login) fire("PLAYER_ENTERING_WORLD", login, not login); fire("LOADING_SCREEN_DISABLED"); runTimers() end
	local function wait(seconds, f) for _ = 1, seconds * 10 do if f:IsShown() then f._OnUpdate(f, 0.1) end end end
	local function again(spell, at) -- it waited, as after a new login nothing was shown yet
		clock = clock + 100
		rec()[spell] = GetServerTime() + 50
		fire("BAG_UPDATE_DELAYED"); runTimers()
		clear()
		rec()[spell] = at
	end
	local LONG_AGO = GetServerTime() - math.floor(clock) -- it ended while you were away
	ReagentForeverDB.chars["Sim-Mage Last"].cds = {}
	knownSpells[MOON], profs, bag = true, { { "Tailoring", 260, 300, 197 } }, { { FELCLOTH, 5 } }
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	clear()

	again(MOON, LONG_AGO)
	enter(false)
	expect(shown() == "", "a /reload or another zone: nothing on the screen")
	again(MOON, LONG_AGO)
	fire("PLAYER_ENTERING_WORLD", true, false)
	expect(shown() == "", "entering the game, the loading screen still there: not yet")
	fire("LOADING_SCREEN_DISABLED"); runTimers()
	expect(shown() == "Spell18560, Materials for 2", "then Mooncloth is on the screen, with how many the materials are for")
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(shown() == "Spell18560, Materials for 2", "once")
	local f = UI.toasts[1]
	wait(9, f)
	expect(f:IsShown(), "nine seconds later it is there")
	f.IsMouseOver = function() return true end
	wait(30, f)
	expect(f:IsShown(), "and stays under the mouse")
	f.IsMouseOver = nil
	wait(5, f)
	expect(not f:IsShown(), "then it goes by itself")
	again(MOON, 0)
	enter(true)
	expect(shown() == "Spell18560, Materials for 2", "ready and told at an earlier login, the materials are there: shown again")
	opened = nil
	f._OnEnter(f); f._OnClick(f, "LeftButton")
	expect(opened == MOON and shown() == "", "a click opens the recipe and closes it")
	again(MOON, 0)
	enter(true)
	opened = nil
	f._OnClick(f, "RightButton")
	expect(opened == nil and shown() == "", "a right click only closes it")
	again(MOON, GetServerTime() + 7200)
	enter(true)
	expect(shown() == "", "two hours to go, the materials are there: nothing")
	again(MOON, 0)
	bag = {}
	fire("BAG_UPDATE_DELAYED"); runTimers()
	enter(true)
	expect(shown() == "", "ready and told, without materials: nothing")
	again(MOON, LONG_AGO)
	enter(true)
	expect(shown() == "Spell18560, Materials missing", "it ended while you were away, without materials: shown")

	-- what the game tells late: the professions, then a recipe
	again(MOON, LONG_AGO)
	local known = profs
	profs = {}
	fire("PLAYER_ENTERING_WORLD", true, false); runTimersUpTo(2)
	expect(next(ns.State.profs) == nil and shown() == "", "a login at which the game does not tell the professions at first")
	profs = known
	fire("LOADING_SCREEN_DISABLED"); runTimersUpTo(5)
	expect(shown() == "Spell18560, Materials missing", "they are asked for again when the loading screen is gone")
	runTimers()
	again(MOON, LONG_AGO)
	knownSpells[MOON] = nil
	fire("SPELLS_CHANGED"); runTimers()
	rec()[MOON] = LONG_AGO
	fire("PLAYER_ENTERING_WORLD", true, false); fire("LOADING_SCREEN_DISABLED"); runTimersUpTo(5)
	expect(shown() == "", "a login at which the game does not tell the recipe at first")
	knownSpells[MOON] = true
	ns.Compat.forgetKnown()
	runTimers()
	expect(shown() == "Spell18560, Materials missing", "it is looked for once more")

	again(MOON, nil)
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", MOON); runTimers()
	expect(shown() == "", "made: nothing")
	clock = clock + 342001
	inCombat = true
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(shown() == "", "over while you play, but in combat: held back")
	inCombat = false
	fire("PLAYER_REGEN_ENABLED")
	expect(shown() == "Spell18560, Materials missing", "shown after it")
	clear()
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(shown() == "", "once")
	ReagentForeverDB.cooldownScreen = false
	again(MOON, LONG_AGO)
	enter(true)
	expect(shown() == "", "turned off in the settings: nothing")
	ReagentForeverDB.cooldownScreen = true

	-- your other characters: what they make, not what they only know
	ReagentForeverDB.chars["Sim-Alt Tailor"] = { profs = { [197] = 300 }, faction = "Alliance", class = "WARLOCK", cds = { [MOON] = LONG_AGO } }
	ReagentForeverDB.chars["Sim-Alt Two"] = { profs = { [171] = 300 }, faction = "Horde", cds = { [17187] = GetServerTime() + 7200, [11479] = 0, [11480] = 1 } }
	again(MOON, 0)
	enter(false)
	expect(shown() == "", "a /reload: nothing of them")
	enter(true)
	expect(shown() == "Spell18560, Alt Tailor; Spell11480, Alt Two", "at the login the ready ones of the others by name; not what still waits or was never made: " .. shown())
	f = UI.toasts[1]
	f._OnEnter(f); f._OnClick(f, "LeftButton")
	expect(UI.isShown() and UI.frame.pages[UI.COOLDOWNS]:IsShown() and not UI.frame.detail:IsShown(), "a click on one opens the Cooldowns page")
	UI.toasts[2]._OnClick(UI.toasts[2], "LeftButton")
	expect(UI.isShown() and UI.frame.pages[UI.COOLDOWNS]:IsShown(), "which stays open on the next click")
	UI.toggle(4)
	UI.toggle()
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(shown() == "", "once")
	for _, name in ipairs({ "Alt Tailor", "Alt Two" }) do ReagentForeverDB.chars["Sim-" .. name] = nil end

	-- more than three
	local ARCANITE, GOLD, SILVER, SHAKER, SHAKE = 17187, 11479, 11480, 15846, 19566
	for _, spell in ipairs({ ARCANITE, GOLD, SILVER }) do knownSpells[spell] = true end
	profs, bag = { { "Alchemy", 300, 300, 171 }, { "Leatherworking", 300, 300, 165 } }, { { SHAKER, 1 } }
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	clock = clock + 100
	for _, spell in ipairs({ ARCANITE, GOLD, SILVER, SHAKE }) do rec()[spell] = LONG_AGO end
	enter(true)
	local _, three = shown():gsub(";", "")
	expect(three == 2 and not shown():find("Spell19566", 1, true), "four are ready: three on the screen: " .. shown())
	UI.toasts[2]._OnClick(UI.toasts[2], "RightButton")
	expect(shown():find("Spell19566, Materials missing", 1, true) ~= nil, "one closed: the fourth comes")
	f = UI.toasts[2]
	f._OnEnter(f); f._OnClick(f, "LeftButton")
	expect(UI.isShown() and UI.frame.detail:IsShown() and UI.frame.detail.list.rows[1].item == 15409, "a click on the Salt Shaker: what its salt is good for")
	UI.back()
	UI.toggle(4)
	UI.toggle()
	clear()
	for _, spell in ipairs({ MOON, ARCANITE, GOLD, SILVER }) do knownSpells[spell] = nil end
	profs, bag = kept, keptBag
	ReagentForeverDB.chars["Sim-Mage Last"].cds = nil
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

-- 8h. For levelling: prices, what a recipe costs and brings, the cheapest route, the shopping list.
do
	local LINEN, BOLT, THREAD, BOLT_SPELL = 2589, 2996, 2320, 2963
	local kept, keptBag, keptKnown = profs, bag, {}
	local detail
	local function plain(s) return ns.Parser.stripEscapes(tostring(s)) end
	local function entries(list, kind)
		local out = {}
		for _, e in ipairs(list.entries) do if e.kind == kind then out[#out + 1] = e.arg end end
		return out
	end
	local function fact(name) -- of the page that is open, or of the route
		for _, f in ipairs(entries(detail:IsShown() and detail.list or UI.frame.pages[2].list, "fact")) do
			if f[1]:find(name, 1, true) then return plain(f[2]), f[2] end
		end
	end
	local function rowOf(list, spell)
		for _, e in ipairs(list.entries) do
			if e.kind == "recipe" and e.arg.spell == spell then
				list.scroll:SetVerticalScroll(e.y)
				for _, r in ipairs(list.rows) do if r.spell == spell then return r end end
			end
		end
	end
	for spell in pairs(knownSpells) do keptKnown[spell] = true end
	for spell in pairs(keptKnown) do knownSpells[spell] = nil end
	for spell, r in pairs(ns.Recipes) do if r[F.SKILL] == 197 and r[F.LEARN] <= 75 and r[F.TRAINER] > 0 then knownSpells[spell] = true end end
	knownSpells[BOLT_SPELL] = true
	profs, bag = { { "Tailoring", 75, 150, 197 } }, {}
	ReagentForeverDB.routeBy, ReagentForeverDB.trainer = nil, true
	fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()

	-- prices without any other addon
	local function price(item) local p, how = S.price(item); return string.format("%g %s", p or -1, tostring(how)) end
	local linen = ns.MarketPrices[LINEN]
	expect(price(LINEN) == linen .. " estimate", "no auction addon: what it usually costs on WoW Forever (" .. price(LINEN) .. ")")
	expect(price(THREAD) == "10 vendor", "what vendors sell has their price")
	expect(price(BOLT) == 2 * linen .. " craft" and select(3, S.price(BOLT)) == BOLT_SPELL and 2 * linen < ns.MarketPrices[BOLT],
		"a bolt is cheaper to make: two linen (" .. price(BOLT) .. ")")
	knownSpells[BOLT_SPELL] = nil
	fire("SPELLS_CHANGED"); runTimers()
	expect(price(BOLT) == ns.MarketPrices[BOLT] .. " estimate", "not when you do not know how")
	knownSpells[BOLT_SPELL] = true
	fire("SPELLS_CHANGED"); runTimers()
	local dark, unknown
	for spell, r in pairs(ns.Recipes) do
		if r[F.SKILL] == 197 and not dark then
			local cost, item = S.cost(spell)
			if not cost then dark, unknown = spell, item end
		end
	end
	expect(dark and S.price(unknown) == nil, "a material without a price has none, never zero")
	local said
	for _, f in ipairs(ns.Describe.facts(dark)) do if f[1]:find("Craft cost", 1, true) then said = plain(f[2]) end end
	expect(said == "not known, no price for: Item" .. unknown, "and the recipe's cost says so: " .. tostring(said))

	-- the player's own auction house
	local scan, lists, broken = { [LINEN] = 20 }, {}, false
	Auctionator = { API = { v1 = {
		GetAuctionPriceByItemID = function(who, item) assert(who == "Reagent Forever"); if broken then error("not ready") end; return scan[item] end,
		RegisterForDBUpdate = function(_, fn) lists.told = fn end,
	} } }
	fire("AUCTION_HOUSE_CLOSED"); runTimers()
	expect(price(LINEN) == "20 auction" and price(BOLT) == "40 craft", "Auctionator's scan goes first, after the auction house was open")
	expect(price(8343):find("vendor", 1, true) ~= nil, "what it has not seen is as before")
	scan[THREAD] = 9
	S.forgetPrices()
	expect(price(THREAD) == "10 vendor", "a copper less is not worth leaving the vendor for")
	scan[THREAD] = SECRET
	S.forgetPrices()
	expect(price(THREAD) == "10 vendor", "a price the game hides is no price")
	scan[LINEN] = 500
	S.forgetPrices()
	expect(price(BOLT) == ns.MarketPrices[BOLT] .. " estimate" and S.maker(BOLT) == nil, "with dear linen the bolt is bought")
	broken = true
	S.forgetPrices()
	expect(price(LINEN) == linen .. " estimate", "Auctionator has an error: as without it")
	broken = false
	scan = { [LINEN] = 20 }
	expect(ns.Compat.onPrices(function() lists.fresh = true end) and lists.told, "it can say when it has new prices")
	lists.told()
	expect(lists.fresh, "and is heard")
	S.forgetPrices()

	-- a button in the headings of a list: the row it is in, and the button; press() clicks it
	local function knob(list, label, nth)
		for _, e in ipairs(list.entries) do
			for i, a in ipairs(e.kind == "action" and e.arg[2] or {}) do
				if (a[1] == label or a[1]:find(label, 1, true)) then
					nth = (nth or 1) - 1
					if nth == 0 then
						list.scroll:SetVerticalScroll(e.y)
						for _, row in ipairs(list.rows) do if row.kind == "action" and row.buttons[i] and row.buttons[i].action == a then return row, row.buttons[i] end end
					end
				end
			end
		end
	end
	local function press(list, label, nth)
		local _, b = knob(list, label, nth)
		b._OnClick(b)
	end

	local function openSteps(list) -- a click on each step that is closed
		for i = 1, 60 do
			local e = list.entries[i]
			while e and not (e.kind == "step" and e.arg.step and not (list.entries[i + 1] and list.entries[i + 1].kind == "opened")) do i = i + 1; e = list.entries[i] end
			if not e then break end
			list.scroll:SetVerticalScroll(e.y)
			for _, r in ipairs(list.rows) do if r.kind == "step" and r.key == e.arg.line .. ":" .. e.arg.step.from then r._OnEnter(r); r._OnClick(r, "LeftButton") break end end
		end
		list.toTop()
	end

	-- the route to the next cap
	ReagentForeverDB.routeBy = "cost"
	UI.toggle(2)
	detail = UI.frame.detail
	local page = UI.frame.pages[2]
	page.ranks[2]._OnClick(page.ranks[2])
	expect(plain(page.ranks[2].label:GetText()) == "Journeyman 75-150", "a button for each rank: " .. page.ranks[2].label:GetText())
	local cheap = S.route(197)
	expect(cheap.reached == 150 and cheap.cost > 0 and cheap.unknown == 0, "a route from 75 to 150, its materials for " .. plain(ns.Describe.money(cheap.cost)))
	local sums = entries(page.list, "hint")[1]
	expect(plain(entries(page.list, "action")[1][1]) == "75 > 150  " .. plain(ns.Describe.money(cheap.cost)) and plain(sums[1]):find("Still to get ~.+back if you sell ~"), "the page has the sums: " .. plain(sums[1]))
	local first = rowOf(page.list, cheap.steps[1].spell)
	expect(plain(first.skill:GetText()):find("^x%d+  ~%d") ~= nil, "and every step what it costs: " .. plain(first.skill:GetText()))
	expect(plain(sums.about):find("your Auctionator scan", 1, true) ~= nil, "a note says where the prices are from")
	;(function() -- one thing to do now, the others in a line each, the next rank the last of them
		local steps = entries(page.list, "step")
		expect(#entries(page.list, "recipe") == 1 and #entries(page.list, "opened") == 0 and #steps == #cheap.steps, "only the step to do now is large, " .. #steps .. " lines after it")
		local act, what = knob(page.list, cheap.steps[1].learn and "Show on the map" or "Open recipe")
		expect(plain(act.text:GetText()):find("^Missing: %d+ Item") ~= nil, "it says what is missing: " .. plain(act.text:GetText()))
		opened, pin = nil, nil
		what._OnClick(what)
		expect(cheap.steps[1].learn and pin or opened == cheap.steps[1].spell, "and its button does the next thing about it")
		WorldMapFrame:Hide(); runTimers()
		if not UI.isShown() then UI.toggle(2) end
		local function last()
			local e = page.list.entries
			for i = #e, 1, -1 do
				if e[i].kind == "step" then
					page.list.scroll:SetVerticalScroll(e[i].y)
					for _, r in ipairs(page.list.rows) do if r.kind == "step" and r.rank then return r end end
				end
			end
		end
		local row = last()
		expect(row and row.rank == 3 and plain(row.name:GetText()):find("^Expert rank: %a") ~= nil and row.range:GetText() == "125+", "the next rank with its trainer and skill: " .. plain(row.name:GetText()))
		row._OnEnter(row)
		pin = nil
		row._OnClick(row, "LeftButton")
		expect(pin and pin.map == row.place.map, "a click marks the trainer on the map")
		WorldMapFrame:Hide(); runTimers()
		if not UI.isShown() then UI.toggle(2) end
		row = last()
		row._OnClick(row, "RightButton")
		expect(#entries(page.list, "recipe") == 0 and plain(entries(page.list, "section")[1]) == "Learn the Expert rank", "a right click goes to that rank's page")
		page.ranks[2]._OnClick(page.ranks[2])
	end)()
	page.by.units._OnClick(page.by.units)
	local few = S.route(197)
	local function units(route)
		local n = 0
		for _, s in ipairs(route.steps) do for _, re in ipairs(s.reagents) do n = n + re.need end end
		return n
	end
	expect(ReagentForeverDB.routeBy == "units" and few ~= cheap and units(few) < units(cheap) and few.cost - few.back > cheap.cost - cheap.back,
		"the other button: fewer materials (" .. units(few) .. " for " .. units(cheap) .. "), for more money")
	page.by.cost._OnClick(page.by.cost)
	expect(S.route(197).cost == cheap.cost, "and back")
	local other, made -- one the route does not take, though it could from the start
	for spell, r in pairs(ns.Recipes) do
		if knownSpells[spell] and r[F.MADE] > 0 and V.chance(r, 75) == 1 and spell ~= cheap.steps[1].spell and (not other or spell < other) then other, made = spell, r[F.MADE] end
	end
	local sells = ns.SellPrices[made]
	ns.SellPrices[made] = 100000
	S.forgetPrices()
	expect(S.route(197) ~= cheap and S.route(197).steps[1].spell == other, "one whose product a vendor pays for well goes first")
	ns.SellPrices[made] = sells
	S.forgetPrices(); UI.refresh()
	expect(S.route(197).steps[1].spell == cheap.steps[1].spell, "with its own price it does not")

	-- the shopping list
	press(page.list, "Shopping list")
	expect(detail:IsShown() and detail.title:GetText():find("Shopping list: Tailoring 75 > 150", 1, true) ~= nil, "the button opens the shopping list: " .. detail.title:GetText())
	local shop = S.shopping(197)
	local total, vendors, cloth = 0, 0, nil
	for _, row in ipairs(entries(detail.list, "material")) do
		if row.spell == nil then
			total = total + (row.cost or 0)
			if row.how == "vendor" then vendors = vendors + 1 end
			if row.item == LINEN then cloth = row end
		end
	end
	expect(math.abs(total - shop.cost) < 1 and vendors > 0 and vendors < #shop.buy and plain(entries(detail.list, "action")[1][1]) == "All of it " .. plain(ns.Describe.money(shop.cost)),
		"what to buy from vendors and what elsewhere, with the sum: " .. plain(ns.Describe.money(shop.cost)))
	local LIST = "Make an Auctionator list"
	expect(not knob(detail.list, LIST), "no button for Auctionator while it has no lists")
	local learn = 0
	for _, s in ipairs(cheap.steps) do if s.learn then learn = learn + 1 end end
	expect(learn > 0 and #entries(detail.list, "recipe") == learn, "and the recipes to learn (" .. learn .. ")")
	local wanted = shop.buy[1]
	local before = wanted.count
	bag = { { wanted.item, 3 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	for _, row in ipairs(S.shopping(197).buy) do if row.item == wanted.item then wanted = row end end
	expect(wanted.count == before - 3, "three of them in the bags: three less to get")
	local needs = S.routeNeeds(wanted.item)
	expect(needs[1] and needs[1].need == before, "the tooltip still counts all that the route takes")

	Auctionator.API.v1.ConvertToSearchString = function(_, term) assert(term.isExact); return term.searchString .. "*" .. term.quantity end
	Auctionator.API.v1.CreateShoppingList = function(_, name, terms) lists[#lists + 1] = { name, terms } end
	UI.refresh()
	expect(knob(detail.list, LIST), "with it there is one")
	press(detail.list, LIST)
	expect(#lists == 1 and lists[1][1] == "Reagent Forever: Tailoring 75-150" and #lists[1][2] == #S.shopping(197).buy - vendors, "which makes the list there")
	local thread = false
	for _, term in ipairs(lists[1][2]) do for item in pairs(ns.VendorPrices) do thread = thread or term:find("^Item" .. item .. "%*") ~= nil end end
	expect(not thread and table.concat(lists[1][2], " "):find("Item" .. wanted.item .. "*" .. wanted.count, 1, true) ~= nil, "with the counts, without what vendors sell")
	expect(chat[#chat]:find("The shopping list is in Auctionator: Reagent Forever: Tailoring 75-150", 1, true) ~= nil, "and says so")
	Auctionator.API.v1.CreateShoppingList = function() error("no") end
	press(detail.list, LIST)
	expect(chat[#chat]:find("did not take the list", 1, true) ~= nil, "also when it fails")
	local bought = detail.list.rows
	detail.list.scroll:SetVerticalScroll(60)
	bought = detail.list.rows
	for _, r in ipairs(bought) do if r.kind == "material" then r._OnClick(r, "LeftButton") break end end
	expect(#entries(detail.list, "heading") > 0 and detail.title:GetText():find("What it is good for", 1, true) ~= nil, "a click on a material: what it is good for")
	UI.back()
	UI.back()

	-- a recipe's own page: a right click, on a known one too
	scan[THREAD] = nil
	bag = {}
	fire("BAG_UPDATE_DELAYED"); runTimers()
	UI.toggle(3)
	page = UI.frame.pages[3]
	local SHIRT
	for spell, r in pairs(ns.Recipes) do
		if knownSpells[spell] and r[F.MADE] > 0 and r[F.GREY] > 75 and r[F.YELLOW] < 75 and spell ~= BOLT_SPELL and S.cost(spell) and (not SHIRT or spell < SHIRT) then SHIRT = spell end
	end
	local r, row = ns.Recipes[SHIRT], rowOf(page.list, SHIRT)
	local chance = V.chance(r, 75)
	expect(plain(row.under:GetText()) == "per point " .. plain(ns.Describe.money((S.cost(SHIRT) - (S.brings(SHIRT) or 0)) / chance)), "the list has what a point costs: " .. plain(row.under:GetText()))
	opened = nil
	row._OnClick(row, "LeftButton")
	expect(opened == SHIRT and not detail:IsShown(), "a left click on a known recipe opens the profession window, as before")
	row._OnClick(row, "RightButton")
	expect(detail:IsShown() and detail.list.rows[1].spell == SHIRT, "a right click its page")
	expect(fact("Skill needed") == "Tailoring " .. r[F.LEARN] and fact("Craft cost") == plain(ns.Describe.money(S.cost(SHIRT)))
		and fact("Skill-up chance") == "~" .. math.floor(chance * 100 + 0.5) .. "%", "with the skill it needs, its cost and the chance: " .. fact("Craft cost") .. ", " .. fact("Skill-up chance"))
	expect(#entries(detail.list, "bar") == 1 and entries(detail.list, "heading")[1] == "Source" and #entries(detail.list, "material") == #r[F.REAGENTS] / 2,
		"its colours, its source and its materials")
	local made = r[F.MADE]
	local keptSell, keptMarket = ns.SellPrices[made], ns.MarketPrices[made]
	ns.SellPrices[made], ns.MarketPrices[made], scan[made] = 5, nil, nil
	UI.refresh()
	local text, raw = fact("Best profit")
	expect(text:find("^%-%d.*vendor$") ~= nil and raw:find("^|cffff6060") ~= nil, "a loss at the vendor: " .. text)
	scan[made] = 20000
	S.forgetPrices(); UI.refresh()
	text, raw = fact("Best profit")
	expect(text == "+" .. plain(ns.Describe.money(19000 - S.cost(SHIRT))):sub(2) .. "  auction house" and raw:find("^|cff40ff40") ~= nil, "a profit at the auction house, after its cut: " .. text)
	C_TradeSkillUI.GetRecipeSchematic = function(spell) return { quantityMin = spell == SHIRT and 2 or 1, quantityMax = spell == SHIRT and 4 or 1 } end
	S.forgetPrices(); UI.refresh()
	expect(S.sale(SHIRT) == 3 * 19000, "three from one craft bring three times as much")
	C_TradeSkillUI.GetRecipeSchematic = nil
	ns.SellPrices[made], ns.MarketPrices[made] = keptSell, keptMarket
	UI.back()

	-- its tooltip has the same, and says what the clicks do
	local tipLines, old = {}, GameTooltip
	GameTooltip = setmetatable({ AddLine = function(_, s) tipLines[#tipLines + 1] = s end, AddDoubleLine = function(_, a, b) tipLines[#tipLines + 1] = a .. " || " .. b end },
		{ __index = function() return function() end end })
	row = rowOf(page.list, SHIRT)
	row._OnEnter(row)
	GameTooltip = old
	local whole = plain(table.concat(tipLines, "\n"))
	expect(whole:find("Craft cost (est.) || ~", 1, true) ~= nil and whole:find("Right click: its cost, source and materials", 1, true) ~= nil, "its tooltip has the same")

	-- the ones that give points, the cheapest point first
	page.chips.points._OnClick(page.chips.points)
	local last, sorted, some = {}, true, 0
	for _, e in ipairs(entries(page.list, "recipe")) do
		local group = e.known and "known" or e.state
		if e.chance > 0 and e.perPoint then
			some = some + 1
			if (last[group] or 0) > e.perPoint + 1e-6 then sorted = false end
			last[group] = e.perPoint
		end
	end
	expect(sorted and some > 3, "the ones that give points: the cheapest point first (" .. some .. ")")
	page.clear._OnClick(page.clear)
	UI.toggle(4)
	UI.toggle()

	-- 8i. Clicks on materials at the auction house and links; the guide to 300; what each profession costs.
	local house, tab, linked, searched, active = false, false, {}, {}, false
	AuctionHouseFrame = { IsShown = function() return house end }
	AuctionatorShoppingFrame = { IsVisible = function() return tab end }
	ChatFrameUtil = { InsertLink = function(link) linked[#linked + 1] = link; return active end }
	IsModifiedClick = function(what) return what == "CHATLINK" and shift end
	local function lookup() return table.concat(linked, " ") end
	ReagentForeverDB.routeBy = "cost"
	S.forgetRoutes()
	UI.toggle(2)
	page = UI.frame.pages[2]
	local function aCell()
		page.list.toTop()
		for _, e in ipairs(page.list.entries) do
			if e.kind == "recipe" then
				page.list.scroll:SetVerticalScroll(e.y)
				for _, row in ipairs(page.list.rows) do if row.kind == "recipe" then return row.cells[1], row end end
			end
		end
	end
	local cell = aCell()
	cell._OnClick(cell, "LeftButton")
	expect(detail:IsShown() and #linked == 0 and detail.title:GetText():find("Item" .. cell.item, 1, true) ~= nil, "a click on a recipe's material opens its page")
	UI.back()
	shift, active = true, true
	cell = aCell()
	cell._OnClick(cell, "LeftButton")
	expect(#linked == 1 and linked[1]:find("Hitem:" .. cell.item .. "|h", 1, true) ~= nil and not detail:IsShown(), "Shift + click links it where a line is being written")
	active = false
	cell._OnClick(cell, "LeftButton")
	expect(chat[#chat]:find("Start a line in chat or open the auction house first", 1, true) ~= nil, "nothing took the link: it says what to do")
	shift, house, tab = false, true, true
	fire("AUCTION_HOUSE_SHOW"); runTimers()
	cell = aCell()
	local n, saidBefore = #linked, #chat
	cell._OnClick(cell, "LeftButton")
	expect(#linked == n + 1 and #chat == saidBefore and not detail:IsShown(), "with the auction house open a plain click puts it into Auctionator's search: " .. ns.Parser.stripEscapes(linked[#linked]))
	cell._OnClick(cell, "RightButton")
	expect(#linked == n + 1 and detail:IsShown(), "and the right button opens its page")
	detail.list.toTop()
	local own = detail.list.rows[1]
	own._OnClick(own, "LeftButton")
	expect(#linked == n + 1, "a material's own page: nothing to search for")
	UI.back()
	tab = false
	cell = aCell()
	cell._OnClick(cell, "LeftButton")
	expect(chat[#chat]:find("Buy tab first", 1, true) ~= nil, "on another tab, without Auctionator's search: the Buy tab first")
	expect(not knob(page.list, "Shop now"), "and no button to shop")
	Auctionator.API.v1.MultiSearchAdvanced = function(who, terms) assert(who == "Reagent Forever" and house, "closed"); searched[#searched + 1] = terms end
	UI.refresh()
	cell = aCell()
	cell._OnClick(cell, "LeftButton")
	expect(#searched == 1 and #searched[1] == 1 and searched[1][1].searchString == "Item" .. cell.item and searched[1][1].isExact, "with it Auctionator goes to its Shopping tab by itself")
	shift, house = true, false
	cell._OnClick(cell, "LeftButton")
	expect(#searched == 1 and chat[#chat]:find("open the auction house first", 1, true) ~= nil, "but only while the auction house is open")
	shift, house = false, true
	C_Item.GetItemInfo, own = function() end, C_Item.GetItemInfo
	cell._OnClick(cell, "LeftButton")
	expect(#searched == 1 and chat[#chat]:find("not loaded this item yet", 1, true) ~= nil, "an item the game has not loaded: try again")
	C_Item.GetItemInfo = own

	;(function() -- the plan of a recipe you miss: on its page, to link and to search for
		local SPIKE, PLAN = 7221, ns.Recipes[7221][F.ITEMS][1]
		while detail:IsShown() do UI.back() end
		local before = searched
		searched = {}
		UI.open({ spell = SPIKE })
		local function planRow()
			for _, e in ipairs(detail.list.entries) do
				if e.kind == "material" and e.arg.sold ~= nil then
					detail.list.scroll:SetVerticalScroll(e.y)
					for _, r in ipairs(detail.list.rows) do if r.kind == "material" and r.plan then return r end end
				end
			end
		end
		local r = planRow()
		expect(r and r.item == PLAN, "Iron Shield Spike's page has its plan: " .. plain(r.name:GetText()) .. " | " .. plain(r.verdict:GetText()))
		r._OnEnter(r)
		r._OnClick(r, "LeftButton")
		expect(#searched == 1 and searched[1][1].searchString == "Item" .. PLAN, "a click searches the open auction house for it")
		local popup, show = nil, StaticPopup_Show
		StaticPopup_Show = function(which, words, _, data) popup = { text = plain(words), data = data, d = StaticPopupDialogs[which] } end
		detail.list.toTop()
		local top = detail.list.rows[1]
		top._OnClick(top, "LeftButton")
		expect(popup and popup.d.button1 == "Search the auctions" and popup.d.button3 == "Show on the map" and popup.text:find("Item" .. PLAN, 1, true), "the question offers the search first: " .. popup.text:gsub("\n", " / "))
		popup.d.OnAccept(nil, popup.data)
		expect(#searched == 2 and searched[2][1].searchString == "Item" .. PLAN, "and searches, without the map")
		house = false
		top._OnClick(top, "LeftButton")
		expect(popup.d.button1 == "Show on the map" and popup.d.button3 == nil, "away from the auction house: the map only")
		StaticPopup_Show = show
		shift, active = true, true
		local n = #linked
		top._OnClick(top, "LeftButton")
		r = planRow()
		r._OnClick(r, "LeftButton")
		expect(#linked == n + 2 and linked[n + 1]:find("Hitem:" .. PLAN .. "|h", 1, true) and linked[n + 2] == linked[n + 1], "Shift + click links the plan, on the recipe and on the plan")
		shift, active = false, false
		local info = C_Item.GetItemInfo
		C_Item.GetItemInfo = function(id) return "Item" .. id, "l", 1, 1, 1, "", "", 1, "", 1, 1, 1, 1, 1 end
		UI.refresh()
		r = planRow()
		expect(plain(r.verdict:GetText()):find("Cannot be sold", 1, true) == 1 and not r.wanted, "a plan bound when picked up is not searched for")
		C_Item.GetItemInfo, house, searched = info, true, before
		UI.back()
		UI.refresh()
	end)()

	-- the guide
	local guide = S.guide(197)
	expect(guide.from == 75 and guide.reached == 300 and #guide.stages == 3 and guide.stages[1].to == 150 and guide.stages[3].to == 300, "a guide from 75 to 300 in three stretches")
	local at, sum, gaps = 75, 0, 0
	for _, stage in ipairs(guide.stages) do
		sum = sum + stage.cost
		for _, step in ipairs(stage.steps) do
			if step.from ~= at or step.to > stage.to or ns.Recipes[step.spell][F.LEARN] > step.from or ns.Recipes[step.spell][F.GREY] < step.to then gaps = gaps + 1 end
			at = step.to
		end
	end
	expect(gaps == 0 and at == 300 and math.abs(sum - guide.cost) < 1, "without a gap, and its stretches add up to " .. plain(ns.Describe.money(guide.cost)))
	expect(S.route(197).target == 150 and S.route(197).steps == guide.stages[1].steps, "the first of them is the route")
	local headings = {}
	UI.open({ guide = 197 })
	for _, e in ipairs(entries(detail.list, "action")) do headings[#headings + 1] = plain(e[1]):match("^%d+ > %d+") end
	expect(table.concat(headings, ", ") == "75 > 300, 75 > 150, 150 > 225, 225 > 300", "its page has them all: " .. table.concat(headings, ", "))
	local parts = {}
	for _, t in ipairs(entries(detail.list, "section")) do local rank = plain(t):match("Learn the (%a+) rank"); parts[#parts + 1] = rank end
	expect(table.concat(parts, " ") == "Expert Artisan", "and says where the next rank is learned: " .. table.concat(parts, " "))
	press(detail.list, "Shop now")
	local all = {}
	for _, row in ipairs(S.shopping(197, "all").buy) do if row.how ~= "vendor" then all["Item" .. row.item] = row.count end end
	local right = #searched == 2
	for _, term in ipairs(searched[2] or {}) do right, all[term.searchString] = right and all[term.searchString] == term.quantity, nil end
	expect(right and next(all) == nil, "Shop now searches for all that is missing at once, with how many, and for nothing vendors sell (" .. #(searched[2] or {}) .. ")")
	UI.back()
	page.ranks[3]._OnClick(page.ranks[3])
	press(page.list, "Shopping list")
	expect(detail.title:GetText() == "Shopping list: Tailoring 150 > 225", "each stretch has its own list: " .. detail.title:GetText())
	press(detail.list, "Make an Auctionator list")
	Auctionator.API.v1.CreateShoppingList = function(_, name, terms) lists[#lists + 1] = { name, terms } end
	press(detail.list, "Make an Auctionator list")
	expect(lists[#lists][1] == "Reagent Forever: Tailoring 150-225", "with a name of its own in Auctionator: " .. lists[#lists][1])
	press(detail.list, "Shop now")
	expect(#searched == 3 and #searched[3] == #lists[#lists][2], "and a search of its own")
	-- what you hold is used up once
	local first = S.shopping(197, 150).buy[1]
	local later, whole = 0, 0
	bag = { { first.item, first.count + 1 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	for _, stage in ipairs(guide.stages) do for _, b in ipairs(S.shopping(197, stage.to).buy) do if b.item == first.item then later = later + b.count end end end
	for _, b in ipairs(S.shopping(197, "all").buy) do if b.item == first.item then whole = b.count end end
	expect(later == whole, "what you hold counts for one stretch, not for each of them (" .. later .. " left to get)")
	bag = {}
	fire("BAG_UPDATE_DELAYED"); runTimers()
	house = false
	fire("AUCTION_HOUSE_CLOSED"); runTimers()
	UI.refresh()
	local _, shopNow = knob(detail.list, "Shop now")
	expect(shopNow and shopNow.action[4] == false, "the button waits for the auction house")
	UI.back()
	page.ranks[2]._OnClick(page.ranks[2])

	-- the professions side by side
	page.compare._OnClick(page.compare)
	expect(#entries(detail.list, "profession") < 8, "one profession a frame")
	for _ = 1, 10 do runTimers() end
	local rows, sorted2, last2 = entries(detail.list, "profession"), true, nil
	for _, d in ipairs(rows) do
		local g = d.guide
		local cost = g.cost + g.learning - g.back - g.sold
		if last2 and g.reached == g.target and cost < last2 then sorted2 = false end
		last2 = g.reached == g.target and cost or last2
	end
	expect(#rows == 8 and sorted2, "all eight that can be levelled by crafting, the cheapest first")
	local strange
	detail.list.toTop()
	for _, row in ipairs(detail.list.rows) do if row.kind == "profession" and row.line ~= 197 and not strange then strange = row end end
	expect(strange.guide.from == 1 and strange.guide.prof == nil and strange.guide.stages[4].to == 300, "one you do not have starts at 1")
	strange._OnClick(strange, "LeftButton")
	expect(detail.title:GetText():find("^Guide: .+ 1 > 300$") ~= nil and #entries(detail.list, "step") > 5, "a click opens its guide: " .. detail.title:GetText())
	expect(S.guide(164).steps[1].how == nil and ns.Recipes[S.guide(164).steps[1].spell][F.TRAINER] == 2, "Blacksmithing begins with what comes with the profession")
	press(detail.list, "Shopping list")
	expect(detail.title:GetText():find("^Shopping list: .+ 1 > 300$") ~= nil and #entries(detail.list, "material") > 3, "and has its shopping lists")
	UI.back(); UI.back(); UI.back()

	-- recipes that come with the profession
	local WHEEL, HORDE, ALLIANCE, VEST = 1230171, 1229504, 1263425, 12260
	expect(S.sourceText(WHEEL) == "Learned together with the profession (camp item)" and not S.sourceKinds(WHEEL).other, "the first camp item: " .. S.sourceText(WHEEL))
	expect(S.sources(WHEEL)[2].kind == "quest" and S.sources(WHEEL)[2].text:find("Camping 101", 1, true) ~= nil, "and the quest that teaches it too")
	expect(S.sourceText(VEST) == "Learned together with the profession", "what every smith starts with")
	expect(S.sourceKinds(HORDE).trainer and not S.sourceKinds(ALLIANCE).trainer and not S.sources(ALLIANCE)[1].ok, "the other side's banner is not yours")
	expect(S.learnable(WHEEL) == nil and not S.starts(WHEEL) and S.starts(VEST), "no route counts on a camp item")
	-- 8i2. A click opens the recipe in the profession window, whatever the window shows; for a missing one, the way to it
	;(function()
		local api = C_TradeSkillUI
		local known = S.route(197).steps[1].spell
		if S.route(197).steps[1].learn then known = SHIRT end
		local crafting, book, calls, went = false, false, {}, {}
		ProfessionsFrame = { CraftingPage = { IsVisible = function() return crafting end }, BookPage = { IsVisible = function() return book end } }
		api.SetRecipeItemNameFilter = function(v) calls[#calls + 1] = "name=" .. v end
		api.SetOnlyShowSkillUpRecipes = function(v) calls[#calls + 1] = "skillups=" .. tostring(v) end
		opened, crafting = nil, true
		UI.openRecipe(known)
		expect(opened == known and table.concat(calls, " ") == "name= skillups=false", "a search or a filter in the profession window does not hide the recipe")
		local line
		api.OpenTradeSkill = function(l) line, crafting, book = l, true, false; return true end
		opened, crafting, book = nil, false, true
		UI.openRecipe(known)
		expect(opened == nil and line == 197, "on the window's overview page: the profession first")
		runTimers()
		expect(opened == known, "then the recipe")

		ForeverRecipes = { navigation = { Go = function(_, t) went[#went + 1] = t end } }
		opened = nil
		UI.openRecipe(known)
		expect(#went == 1 and went[1].id == known and opened == nil, "with ForeverRecipes its own list goes there while the window is open")
		ForeverRecipes.navigation.pending = {}
		UI.openRecipe(known)
		expect(#went == 1 and opened == known, "while it is busy: the game's own way")

		-- a missing one: the way to who has it, on the map
		local oldMap, oldSpot, oldWorld, side = playerMap, C_Map.GetPlayerMapPosition, C_Map.GetWorldPosFromMapPos, ns.Compat.side()
		local ROUGH = 2668 -- Rough Bronze Leggings: many trainers
		CreateVector2D = function(x, y) return { x = x, y = y } end
		local function stand(map, x, y)
			playerMap = map
			C_Map.GetPlayerMapPosition = function() return { x = x, y = y } end
		end
		local function names(spell) local out = {} for i, t in ipairs(S.trainers(spell)) do out[i] = t.place.name end return out end
		local inCity = side == "H" and 1454 or 1453
		stand(inCity, 0.8, 0.2)
		local first = S.whereTo(ROUGH)
		expect(first.kind == "trainer" and first.place.map == inCity, "in a city: the trainer of that city (" .. first.place.name .. ", " .. first.place.text .. ")")
		if side == "H" then
			expect(first.place.name == "Snarl" or first.place.name == "Saru Steelfury", "one of the two in Orgrimmar")
			stand(1454, 0.825, 0.231)
			expect(S.whereTo(ROUGH).place.name == "Saru Steelfury", "of two in one city the one you stand next to")
		end
		-- no trainer on this map: the nearest on the continent
		local near = names(ROUGH)[3]
		C_Map.GetWorldPosFromMapPos = function(map, at)
			for _, t in ipairs(S_all or {}) do if t.place.map == map and t.place.x == at.x then return 1, { x = t.place.name == near and 10 or 900, y = 0 } end end
			return 1, { x = 0, y = 0 }
		end
		S_all = S.trainers(ROUGH)
		stand(947, 0.5, 0.5)
		expect(S.whereTo(ROUGH).place.name == near, "none on your map: the nearest one on the continent (" .. near .. ")")
		C_Map.GetWorldPosFromMapPos, S_all = nil, nil

		local want, seen = { vendor = true, drop = true, quest = true }, {}
		for id, r in pairs(ns.Recipes) do
			local go = r[F.TRAINER] == 0 and S.whereTo(id)
			if go and want[go.kind] and (not seen[go.kind] or id < seen[go.kind]) then seen[go.kind] = id end
		end
		for kind in pairs(want) do
			UI.back()
			UI.open({ spell = seen[kind] })
			local top, go = detail.list.rows[1], S.whereTo(seen[kind])
			local popup, show = nil, StaticPopup_Show
			StaticPopup_Show = function(which, words, _, data) popup = { which = which, text = plain(words), data = data } end
			opened, pin = nil, nil
			top._OnClick(top, "RightButton")
			expect(popup == nil and pin == nil, "a right click on its own page: nothing")
			top._OnClick(top, "LeftButton")
			StaticPopup_Show = show
			expect(opened == nil and pin == nil and popup and popup.text:find(go.place.name, 1, true) ~= nil,
				"a recipe from a " .. kind .. ": on its page a click says where from, without the map: " .. popup.text:gsub("\n", " / "))
			StaticPopupDialogs[popup.which].OnAccept(nil, popup.data)
			expect(pin and pin.map == go.place.map and chat[#chat]:find(go.place.name, 1, true) ~= nil, "Show on the map: the pin")
			if WorldMapFrame and WorldMapFrame.Hide then WorldMapFrame:Hide(); runTimers() end
		end
		if not UI.isShown() then UI.toggle(2) end
		UI.open({ spell = ROUGH })
		local rows = 0
		for _, e in ipairs(detail.list.entries) do if e.kind == "place" then rows = rows + 1 end end
		expect(rows == #S.trainers(ROUGH) and rows > 3, "its page lists every trainer of your side, each with its pin (" .. rows .. ")")
		while detail:IsShown() do UI.back() end
		playerMap, C_Map.GetPlayerMapPosition, C_Map.GetWorldPosFromMapPos, CreateVector2D = oldMap, oldSpot, oldWorld, nil
		ForeverRecipes, ProfessionsFrame, api.OpenTradeSkill, api.SetRecipeItemNameFilter, api.SetOnlyShowSkillUpRecipes, opened = nil, nil, nil, nil, nil, nil
	end)()

	-- 8i3. "Fewest materials" counts what is used up in the end.
	;(function()
		local by = ReagentForeverDB.routeBy
		ReagentForeverDB.routeBy = "units"
		S.forgetPrices()
		local n, maker = S.raw(2996, 197, 75)
		expect(n == 2 and maker == 2963 and S.maker(2996, 197, 75) == 2963, "a bolt of linen is two pieces of cloth, and the list has the cloth")
		expect(S.raw(4304, 165, 300) == 1 and S.maker(4304, 165, 300) == nil, "leather is gathered, not made of 6 thinner ones")
		expect(S.raw(3371) == 0.1, "what vendors always have hardly counts")
		for _, line in ipairs({ 197, 164, 333 }) do
			local guide, used, least = S.guide(line), 0, 0
			local function each(spell) return S.units(spell, line, ns.Recipes[spell][F.LEARN]) end
			for _, step in ipairs(guide.steps) do used = used + step.crafts * each(step.spell) end
			for at = guide.from, guide.reached - 1 do
				local best
				for spell, r in pairs(ns.Recipes) do
					if r[F.SKILL] == line and r[F.LEARN] <= at and at < r[F.GREY] and not S.timed[spell]
						and (ns.Compat.recipeKnown(spell) or not S.profs[line] and S.starts(spell) or S.learnable(spell)) then
						local cost = each(spell) / ns.Verdict.chance(r, at)
						if not best or cost < best then best = cost end
					end
				end
				least = least + (best or 0)
			end
			expect(used < least * 1.15, string.format("%s to %d: %.0f materials, no way takes fewer than %.0f", ns.profName(line), guide.reached, used, least))
		end
		ReagentForeverDB.routeBy = by
		S.forgetPrices()
	end)()

	-- 8i4. No change of recipe for a few points and back, recipes from your auction house, and what to keep for later.
	;(function()
		for _, line in ipairs({ 164, 165, 171, 185, 197, 202, 333 }) do
			local steps, ok = S.guide(line).steps, true
			for i = 2, #steps - 1 do
				local s = steps[i]
				if steps[i - 1].spell == steps[i + 1].spell and s.to - s.from < 5 and s.from % 75 ~= 0 and s.to % 75 ~= 0 then ok = false end
			end
			expect(ok, ns.profName(line) .. ": no change for fewer than 5 points and back")
		end
		local spell = 2671 -- Rough Bronze Bracers: only a plan that drops
		local item, ask, scan = ns.Recipes[spell][F.ITEMS][1], ns.Compat.marketPrice, nil
		ns.Compat.marketPrice = function(id) if id == item then return scan end return ask(id) end
		expect(S.learnable(spell) == nil and S.recipeAtAuction(spell) == nil, "a plan that drops is not for a route")
		scan = 1500
		local price, which = S.recipeAtAuction(spell)
		expect(price == 1500 and which == item, "it is when your auction house has it")
		scan = nil

		-- a plan that drops and would be cheaper is named, and used once it is in the bags
		local known, step, wish = S.profs[164], nil, nil
		S.profs[164] = { name = "Blacksmithing", rank = 130, max = 150, icon = 1 }
		S.forgetRoutes()
		for _, st in ipairs(S.route(164).steps) do S.others(164, st); if st.wish then step, wish = st, st.wish break end end
		expect(wish and wish.saves > 0 and not S.learnable(wish.spell), "a plan that drops and saves money is named under the step: " .. S.recipeName(wish.spell))
		local plan, held, before = ns.Recipes[wish.spell][F.ITEMS][1], S.held, S.route(164)
		S.held = function(id) if id == plan then return 1, 1 end return held(id) end
		S.lookAtPlans()
		local taken
		for _, st in ipairs(S.route(164).steps) do taken = taken or st.spell == wish.spell and st.how end
		expect(S.route(164) ~= before and taken == "held", "with the plan in the bags the route takes it: " .. tostring(taken))
		before = S.route(164)
		S.lookAtPlans()
		expect(S.route(164) == before, "and is not worked out again for every change of the bags")
		S.held = held
		UI.open({ guide = 164 }); openSteps(detail.list)
		local shown
		for _, e in ipairs(detail.list.entries) do if e.kind == "other" and e.arg.wish then shown = e break end end
		S.lookAtPlans()
		UI.refresh()
		for _, e in ipairs(detail.list.entries) do if e.kind == "other" and e.arg.wish then shown = e break end end
		detail.list.scroll:SetVerticalScroll(shown.y)
		for _, r in ipairs(detail.list.rows) do if r.kind == "other" and r.wish then shown = r break end end
		expect(plain(shown.text:GetText()):find("If you find the recipe: ", 1, true) == 1, "it is on the page: " .. plain(shown.text:GetText()))
		shown._OnEnter(shown)
		shown._OnClick(shown, "LeftButton")
		expect(S.picked(164) == 0, "a click shows where it is from and leaves the route alone")
		UI.back(); UI.back()

		-- what you hold counts: Iron Shield Spike with 22 stones and 74 bars at 130, though its plan has to drop
		S.profs[164] = { name = "Blacksmithing", rank = 130, max = 150, icon = 1 }
		local count, bags = S.held, { [3478] = 22, [3575] = 74 }
		S.held = function(id) return bags[id] or 0, bags[id] or 0 end
		S.forgetRoutes()
		local one = S.route(164).steps[1]
		S.others(164, one)
		local spike = one.ready or one.wish
		expect(spike and spike.spell == 7221 and spike.hand == 5, "Iron Shield Spike is under the first step, with materials for 5")
		UI.open({ guide = 164 }); openSteps(detail.list)
		local line
		for _, e in ipairs(detail.list.entries) do
			if e.kind == "other" and e.arg.wish and e.arg.other.spell == 7221 then
				detail.list.scroll:SetVerticalScroll(e.y)
				for _, r in ipairs(detail.list.rows) do if r.kind == "other" and r.wish and r.spell == 7221 then line = r end end
			end
		end
		expect(line and plain(line.text:GetText()):find("you hold materials for 5", 1, true), "the page says so: " .. plain(line.text:GetText()))
		UI.back()
		bags = {}
		S.forgetHeld()
		S.others(164, one)
		expect(one.ready == nil, "not without the materials")

		-- the same recipe at 150, learned or with its plan in the bags: it turns green at 170, before the step to 175 ends
		local isKnown = ns.Compat.recipeKnown
		for _, way in ipairs({ "known", "held" }) do
			bags = { [3478] = 22, [3575] = 74, [6044] = way == "held" and 1 or nil }
			ns.Compat.recipeKnown = function(id) return way == "known" and id == 7221 or isKnown(id) end
			S.profs[164] = { name = "Blacksmithing", rank = 150, max = 150, icon = 1 }
			S.forgetHeld()
			S.forgetRoutes()
			local first, own = S.route(164).steps[1], nil
			S.others(164, first)
			for _, o in ipairs(first.mine) do if o.spell == 7221 then own = o end end
			for _, o in ipairs(first.others) do if o.spell == 7221 then own = o end end
			expect(first.spell == 7221 or own and own.hand == 5, "Iron Shield Spike at 150 is offered (" .. way .. ")")
			if own then
				S.choose(164, first, 7221, own.from, own.to)
				local now = S.route(164).steps[1]
				expect(now.spell == 7221 and now.from == 150 and now.to == own.to, "and taken for the points it is offered for: 150-" .. now.to)
				S.picked(164, true)
			end
		end
		ns.Compat.recipeKnown = isKnown

		local function theirs(spell) -- all its known sources are for the other side
			local none = true
			for _, from in ipairs(S.sources(spell)) do none = none and not from.ok and from.kind ~= "other" end
			return none
		end
		-- every recipe that gives points is in the list of the step, whatever you hold or know, in every profession
		bags = {}
		S.forgetHeld()
		for line in pairs({ [164] = 1, [165] = 1, [197] = 1, [202] = 1, [171] = 1, [333] = 1, [185] = 1, [129] = 1 }) do
			local had, lost, rows = S.profs[line], nil, 0
			S.profs[line] = { name = ns.profName(line), rank = 1, max = 75, icon = 1 }
			S.forgetRoutes()
			for _, st in ipairs(S.guide(line).steps) do
				local on, last = { [st.spell] = true }, 0
				for _, o in ipairs(S.every(line, st)) do
					on[o.spell], rows = true, rows + 1
					if (o.each or math.huge) < last then error("not the cheapest first") end
					last = o.each or math.huge
					local ok = not o.plan
					for _, from in ipairs(S.sources(o.spell)) do ok = ok or from.ok or from.kind == "other" end
					if not ok then error("listed, but only the other side can learn it: " .. o.spell) end
				end
				for spell, r in pairs(ns.Recipes) do
					local camp = r[F.LEARN] >= r[F.GREEN] or r[F.TRAINER] == 2 and r[F.YELLOW] == r[F.GREY]
					if r[F.SKILL] == line and r[F.LEARN] < st.to and r[F.GREEN] > st.from and not on[spell] and not camp and not S.timed[spell] and not S.locked(spell)
						and not theirs(spell) then lost = spell end
				end
			end
			expect(not lost and rows > 0, ns.profName(line) .. ": every recipe that gives points is listed (" .. rows .. "), missing: " .. tostring(lost))
			S.profs[line] = had
		end

		-- on the page: closed at first, a click opens it
		S.profs[164] = { name = "Blacksmithing", rank = 150, max = 150, icon = 1 }
		S.forgetRoutes()
		UI.open({ guide = 164 }); openSteps(detail.list)
		local function toggle()
			local n, row = 0, nil
			for _, e in ipairs(detail.list.entries) do
				if e.kind == "choice" then n = n + 1 end
				if e.kind == "other" then
					if e.arg.key and not row then
						detail.list.scroll:SetVerticalScroll(e.y)
						for _, r in ipairs(detail.list.rows) do if r.kind == "other" and r.toggle == e.arg.key then row = r end end
					end
				end
			end
			return n, row
		end
		local few, row = toggle()
		expect(row and plain(row.text:GetText()):find("Other recipes", 1, true), "the page has a row for all of them: " .. plain(row.text:GetText()))
		row._OnEnter(row)
		row._OnClick(row, "LeftButton")
		local many, open = toggle()
		local priced
		for _, r in ipairs(detail.list.rows) do
			if r.kind == "choice" then
				priced = priced or plain(r.columns[3]:GetText()):find("^~%d") and r.columns[5]:GetText() ~= ""
				r._OnEnter(r)
			end
		end
		expect(priced, "with what a point costs, by which they are sorted, and where the recipe is from")
		expect(few == 0 and many == 8, "a click lists the best eight: " .. few .. " > " .. many)
		for _, e in ipairs(detail.list.entries) do
			if e.kind == "other" and e.arg.more then
				detail.list.scroll:SetVerticalScroll(e.y)
				for _, r in ipairs(detail.list.rows) do if r.kind == "other" and r.more and r.toggle then r._OnClick(r, "LeftButton") break end end
				break
			end
		end
		local whole
		whole, open = toggle()
		expect(whole == #S.every(164, S.guide(164).steps[1]) and whole > 20, "and another one all of them: " .. whole)
		open._OnClick(open, "LeftButton")
		expect(toggle() == few, "and another one closes it")
		UI.back()
		S.held = count

		-- no recipe in its green part while another one is not green, what gives materials first, and what to keep of them
		for line in pairs({ [164] = 1, [197] = 1, [202] = 1, [165] = 1 }) do
			local had, green = S.profs[line], nil
			S.profs[line] = { name = ns.profName(line), rank = 1, max = 75, icon = 1 }
			S.forgetRoutes()
			local steps = S.guide(line).steps
			for _, st in ipairs(steps) do
				local r = ns.Recipes[st.spell]
				if st.to > r[F.GREEN] then
					for spell, o in pairs(ns.Recipes) do
						if o[F.SKILL] == line and o[F.LEARN] <= st.to - 1 and st.to - 1 < o[F.GREEN] and S.learnable(spell) and not S.timed[spell] and S.cost(spell, line) then green = st.spell .. " at " .. st.to - 1 .. ", not " .. spell end
					end
				end
			end
			expect(not green, ns.profName(line) .. ": nothing green is made: " .. tostring(green))
			local again -- Blacksmithing has nothing of the kind before Rough Grinding Stone at 25
			for i = 1, line == 164 and 2 or 1 do
				for _, use in ipairs(S.uses[ns.Recipes[steps[i].spell][F.MADE]] or {}) do again = again or ns.Recipes[use][F.SKILL] == line and steps[i].spell end
			end
			expect(again, ns.profName(line) .. ": it starts with a material of its own: " .. tostring(again))
			for i, st in ipairs(steps) do
				local save = st.save
				if save then
					local taken = 0
					for j = i + 1, #steps do for _, re in ipairs(steps[j].reagents) do if re.item == save.item then taken = taken + re.need end end end
					expect(save.count > 0 and save.count <= st.crafts * ns.Compat.yield(st.spell) and save.from >= st.to and save.item == ns.Recipes[st.spell][F.MADE],
						"keep " .. save.count .. " of " .. st.crafts .. " crafts for skill " .. save.from .. " (later steps take " .. taken .. ")")
				end
			end
			if line == 197 then
				expect(steps[1].save and steps[1].save.count > 0, "bolts of the first step are kept for a later one")
				UI.open({ guide = 197 }); openSteps(detail.list)
				local at
				for _, e in ipairs(detail.list.entries) do if e.kind == "other" and e.arg.save then at = at or e end end
				detail.list.scroll:SetVerticalScroll(at.y)
				local r
				for _, x in ipairs(detail.list.rows) do if x.kind == "other" and x.item then r = r or x end end
				expect(plain(r.text:GetText()):find("Keep, do not sell: ", 1, true) == 1, "the step says so: " .. plain(r.text:GetText()))
				r._OnEnter(r); r._OnClick(r, "LeftButton")
				UI.back(); UI.back()
			end
			S.profs[line] = had
			S.forgetRoutes()
		end
		S.profs[164] = known
		S.forgetRoutes()
		-- a material you make is worth what your auction house pays, gear only what a vendor gives
		local stone, sword, half = 3326, 2742, nil
		ns.Compat.marketPrice = function(id) return half and (id == 3478 or id == 2850) and 1000 or nil end
		S.forgetPrices()
		local before = S.brings(stone)
		half = true
		S.forgetPrices()
		local after, sold = S.brings(stone)
		expect(before < 100 and math.abs(after - 700) < 1 and sold, "Coarse Grinding Stone: part of its price at the auction house (" .. before .. " > " .. after .. ")")
		expect(select(2, S.brings(sword)) == false, "Bronze Shortsword: the vendor's price, gear may not sell")
		ns.Compat.marketPrice = ask
		S.forgetPrices()

		local first = S.guide(197).stages[1].to
		local n, wrong = 0, nil
		for id, row in pairs(S.keep(197)) do
			n = n + 1
			if row.need <= 0 or row.from < first and not row.near or ns.VendorPrices[id] then wrong = id end
		end
		expect(n > 0 and not wrong, "what later ranks take, after skill " .. first .. ": " .. n .. " materials, none from vendors")
		local id, row = next(S.keep(197))
		local told
		for _, l in ipairs(ns.Describe.lines(S.judge(id) or { entries = {}, otherProfs = {} }, id)) do if plain(l.left):find("^Keep: ") then told = plain(l.left) .. " " .. l.right end end
		expect(told and told:find("x" .. row.need, 1, true), "the tooltip says to keep it: " .. tostring(told))

		-- both pages drawn with these rows, from top to bottom
		local function drawn(list)
			local seen = {}
			for i = 1, #list.entries, 6 do -- more than that are in sight at once
				local e = list.entries[i]
				list.scroll:SetVerticalScroll(e.y)
				list.scroll._OnVerticalScroll(list.scroll, e.y)
				for _, r in ipairs(list.rows) do if r.kind == "material" then seen[r.item] = plain(r.name:GetText()) .. " | " .. plain(r.verdict:GetText()) end end
			end
			list.toTop()
			return seen
		end
		local held = S.held
		S.held = function(item) if item == id then return 5000, 5000 end return held(item) end
		while detail:IsShown() do UI.back() end
		if not UI.isShown() then UI.toggle(2) end
		UI.refresh()
		local seen = drawn(page.list)
		expect(seen[id] and seen[id]:find("From skill " .. row.from, 1, true), "the Route page shows it: " .. tostring(seen[id]))
		local had = S.profs[333]
		S.profs[333] = had or { name = "Enchanting", rank = 60, max = 75, icon = 1 }
		S.forgetRoutes()
		UI.open({ guide = 333 })
		drawn(detail.list)
		local rods = 0
		for _, e in ipairs(detail.list.entries) do
			if e.kind == "recipe" and not e.arg.from then -- a step of the route has its skill
				for _, rod in ipairs(ns.RODS) do if e.arg.spell == rod then rods = rods + 1 end end
			end
		end
		expect(rods == 4, "Enchanting's guide lists its four rods (" .. rods .. ")")
		S.profs[333], S.held = had, held

		-- the fewest materials cost more: by how much, and a click changes to the cheapest
		while detail:IsShown() do UI.back() end
		if not UI.isShown() then UI.toggle(2) end
		do
			local by, had = ReagentForeverDB.routeBy, S.profs[164]
			S.profs[164] = { name = "Blacksmithing", rank = 1, max = 75, icon = 1 }
			ReagentForeverDB.routeBy = "cost"
			S.forgetRoutes()
			local cheap = S.guide(164)
			expect(S.dearer(164, cheap) == nil, "the cheapest route has no such warning")
			local least = cheap.cost + cheap.learning
			ReagentForeverDB.routeBy = "units"
			S.forgetRoutes()
			local few = S.guide(164)
			local more = S.dearer(164, few)
			expect(more and math.abs(more - (few.cost + few.learning - least)) < 1, "fewest materials to 300: dearer by " .. plain(ns.Describe.money(more)))
			UI.open({ guide = 164 }); openSteps(detail.list)
			local row, use = knob(detail.list, "Use the cheapest")
			expect(row and plain(row.text:GetText()):find("dearer than the cheapest route by", 1, true), "the page says so: " .. plain(row.text:GetText()))
			use._OnEnter(use)
			use._OnClick(use)
			expect(ReagentForeverDB.routeBy == "cost" and knob(detail.list, "Use the cheapest") == nil, "and changes to the cheapest with a click")
			UI.back()
			ReagentForeverDB.routeBy, S.profs[164] = by, had
		end

		-- what else could be made at a step: a click takes it, and it can be taken back
		S.forgetRoutes()
		UI.refresh()
		local step, others = nil, nil
		for _, st in ipairs(S.route(197).steps) do others = S.others(197, st); if #others == 2 then step = st break end end
		expect(step and others[1].worth <= others[2].worth and others[1].spell ~= step.spell, "a step says what else could be made there")
		local offered
		while detail:IsShown() do UI.back() end
		openSteps(page.list)
		local function click(test) -- the first row of the Route page that fits
			for _, e in ipairs(page.list.entries) do
				if test(e) then
					page.list.scroll:SetVerticalScroll(e.y)
					for _, r in ipairs(page.list.rows) do if r.kind == e.kind and (r.toggle and r.toggle == e.arg.key or e.arg.other and r.spell == e.arg.other.spell) then return r end end
				end
			end
		end
		for _, more in ipairs({ false, true }) do
			local r = click(function(e) return e.kind == "other" and e.arg.key == "197:" .. step.from and (e.arg.more ~= nil) == more end)
			if r then r._OnClick(r, "LeftButton") end
		end
		offered = click(function(e) return e.kind == "choice" and e.arg.step.from == step.from and e.arg.other.spell == others[2].spell end)
		expect(offered and offered.from == step.from and offered.to == step.to, "it is in the list of the step: " .. plain(offered.columns[1]:GetText()))
		offered._OnEnter(offered)
		offered._OnClick(offered, "LeftButton")
		local used, reached = 0, S.route(197).reached
		for _, st in ipairs(S.route(197).steps) do
			if st.spell == others[2].spell then used = used + math.max(math.min(st.to, step.to) - math.max(st.from, step.from), 0) end
		end
		expect(used == step.to - step.from and S.picked(197) == used and reached == 150, "a click takes it for all " .. used .. " points of the step")
		local back
		for _, st in ipairs(S.route(197).steps) do
			if st.spell == others[2].spell then for _, o in ipairs(S.others(197, st)) do back = back or o.spell == step.spell end end
		end
		expect(back, "and the one before is among the others now")
		local _, undo = knob(page.list, "Take back")
		undo._OnClick(undo)
		local again
		for _, st in ipairs(S.route(197).steps) do again = again or st.spell == step.spell and st.from == step.from end
		expect(S.picked(197) == 0 and again and knob(page.list, "Take back") == nil, "and it can be taken back")
		S.forgetRoutes()
		UI.back()
		UI.refresh()
	end)()

	-- 8j. The route's materials on the screen, and the game's Edit Mode for them.
	;(function() -- a function of its own: Lua allows 200 locals in one
	local tracker, lem = ns.Tracker, ns.LibEditMode
	local list = tracker.frame
	local function text(i) return plain(tracker.lines[i].text:GetText()) end
	local function shownLines()
		local out = 0
		for _, b in ipairs(tracker.lines) do if b:IsShown() then out = out + 1 end end
		return out
	end
	expect(list and not list:IsShown() and S.tracked() == nil, "nothing is tracked: nothing on the screen")
	press(page.list, "Track")
	expect(S.tracked() == 197 and ReagentForeverDB.chars[S.me].track == 197 and list:IsShown(), "the button of the route puts its materials on the screen, for this character")
	expect(tracker.head.text:GetText() == "Tailoring  75 > 150", "up to the next cap: " .. tracker.head.text:GetText())
	expect(knob(page.list, "Stop tracking") ~= nil and #entries(page.list, "action")[1][2] >= 2, "and the button stops it now")
	local now, step = S.tracking(), S.route(197).steps[1]
	expect(text(1) == "Craft: Spell" .. step.spell .. " x" .. step.crafts, "first what to craft now: " .. text(1))
	opened = nil
	tracker.lines[1]._OnClick(tracker.lines[1], "LeftButton")
	expect(opened == step.spell, "a click opens it in the profession window")
	expect(text(2) == "0/" .. now.rows[1].need .. " Item" .. now.rows[1].item and not now.rows[1].vendor, "then the materials like the game's tracker: " .. text(2))
	local needs = S.shopping(197).needs
	local whole2, wrong = 0, 0
	for _, row in ipairs(now.rows) do
		whole2 = whole2 + 1
		if needs[row.item] ~= row.need then wrong = wrong + 1 end
		for _, m in ipairs(S.shopping(197).make) do if m.item == row.item then wrong = wrong + 1 end end
	end
	expect(wrong == 0 and whole2 > 2 and shownLines() == 1 + math.min(whole2, 11), "all of them, but not what you make yourself (" .. whole2 .. ")")
	local target = now.rows[1]
	UI.toggle() -- closed: the list goes on
	bag = { { target.item, target.need - 1 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(text(2) == target.need - 1 .. "/" .. target.need .. " Item" .. target.item and not UI.isShown(), "it counts what lands in the bags: " .. text(2))
	bag = { { target.item, target.need + 5 } }
	fire("BAG_UPDATE_DELAYED"); runTimers()
	local lastLine = 1 + math.min(whole2, 11)
	local rowsNow = S.tracking().rows
	expect(S.tracking().missing == whole2 - 1 and rowsNow[#rowsNow].item == target.item and text(2) ~= target.need .. "/" .. target.need, "one you have enough of goes to the end")
	expect(tracker.lines[lastLine].item == target.item and tracker.lines[lastLine].color[1] == 0.6, "and turns grey")
	bag = {}
	fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(not tracker.shop:IsShown(), "no button to shop while the auction house is closed")
	house, tab = true, true
	fire("AUCTION_HOUSE_SHOW"); runTimers()
	expect(tracker.shop:IsShown(), "with it open there is one")
	local many, links = #searched, #linked
	tracker.shop._OnClick(tracker.shop)
	expect(#searched == many + 1 and #searched[#searched] == #S.shopping(197).buy - (function() local v = 0 for _, b in ipairs(S.shopping(197).buy) do if b.how == "vendor" then v = v + 1 end end return v end)(), "which searches for all that is missing")
	tracker.lines[2]._OnClick(tracker.lines[2], "LeftButton")
	expect(#linked == links + 1 and not UI.isShown(), "a click on a material searches for that one")
	house, tab = false, false
	fire("AUCTION_HOUSE_CLOSED"); runTimers()
	expect(not tracker.shop:IsShown(), "the button goes with the auction house")
	tracker.lines[2]._OnClick(tracker.lines[2], "LeftButton")
	expect(UI.isShown() and detail:IsShown() and detail.title:GetText():find("Item" .. S.tracking().rows[1].item, 1, true) ~= nil, "away from it the click opens the material's page")
	UI.toggle()
	tracker.head._OnClick(tracker.head, "LeftButton")
	expect(UI.isShown() and UI.frame.pages[2]:IsShown() and not detail:IsShown(), "a click on the title opens the route")
	UI.toggle()

	-- Edit Mode
	local function placed() return list._pt[1], list._pt[4] * list:GetScale(), list._pt[5] * list:GetScale() end
	local function at3() local a, b, c = placed(); return string.format("%s %.0f %.0f", a, b, c) end
	local function use(active, names)
		editLayouts = { active = active, layouts = names or editLayouts.layouts }
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		runTimers()
	end
	use(1, { "Raid" })
	expect(at3() == "TOPLEFT 250 -240", "its first place: " .. at3())
	local corner = { 1500, 1750, 900 } -- left, right, top
	list.GetLeft, list.GetRight, list.GetTop = function(f) return corner[1] / f:GetScale() end, function(f) return corner[2] / f:GetScale() end, function(f) return corner[3] / f:GetScale() end
	lem.frameCallbacks[list](list, "Modern", "TOPLEFT", 1500, -180)
	expect(at3() == "TOPRIGHT -170 -180" and ReagentForeverDB.trackPlaces.Modern[1] == "TOPRIGHT", "dragged there: hung by its top and the nearer side: " .. at3())
	use(2)
	corner = { 100, 350, 500 }
	lem.frameCallbacks[list](list, "Raid", "TOPLEFT", 100, -580)
	expect(at3() == "TOPLEFT 100 -580", "another layout has a place of its own")
	use(1)
	expect(at3() == "TOPRIGHT -170 -180", "and the first keeps its")
	local settings = lem.frameSettings[list]
	settings[2].set(nil, 120)
	expect(list:GetScale() == 1.2 and at3() == "TOPRIGHT -170 -180", "bigger, in the same place")
	settings[2].set(nil, 100)
	settings[1].set(nil, "peace")
	expect(tracker.holder:IsShown(), "out of a fight only: it shows")
	fire("PLAYER_REGEN_DISABLED")
	expect(not tracker.holder:IsShown() and list:IsShown(), "in one it does not")
	EditModeManagerFrame:Show(); EventRegistry:TriggerEvent("EditMode.Enter")
	expect(tracker.holder:IsShown(), "but in Edit Mode always")
	EditModeManagerFrame:Hide(); EventRegistry:TriggerEvent("EditMode.Exit")
	fire("PLAYER_REGEN_ENABLED")
	settings[1].set(nil, "always")
	tracker.head._OnClick(tracker.head, "RightButton")
	expect(S.tracked() == nil and not list:IsShown(), "a right click on the title stops it")
	EditModeManagerFrame:Show(); EventRegistry:TriggerEvent("EditMode.Enter")
	expect(list:IsShown() and shownLines() == 3 and text(1) == "12/40 Item2835" and tracker.lines[1].click == nil, "in Edit Mode an example stands in the box: " .. text(1))
	EditModeManagerFrame:Hide(); EventRegistry:TriggerEvent("EditMode.Exit")
	expect(not list:IsShown(), "and goes with it")
	SlashCmdList.REAGENTFOREVER("track")
	expect(S.tracked() == 197 and chat[#chat]:find("on the screen: Tailoring", 1, true) ~= nil, "/rf track does the same")
	profs = { { "Tailoring", 300, 300, 197 } }
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(not list:IsShown(), "at 300 there is nothing left to show")
	profs = { { "Tailoring", 150, 150, 197 } }
	fire("SKILL_LINES_CHANGED"); runTimers()
	expect(text(1) == "Learn the next rank first" and tracker.head.text:GetText() == "Tailoring  150 > 225", "at the skill cap: the next rank first")
	SlashCmdList.REAGENTFOREVER("track")
	expect(S.tracked() == nil, "and /rf track again stops it")
	profs = { { "Tailoring", 75, 150, 197 } }
	fire("SKILL_LINES_CHANGED"); runTimers()
	UI.toggle(2)
	end)()
	AuctionHouseFrame, AuctionatorShoppingFrame, ChatFrameUtil, IsModifiedClick = nil, nil, nil, nil
	UI.toggle()

	Auctionator = nil
	for spell in pairs(ns.Recipes) do knownSpells[spell] = nil end
	for spell in pairs(keptKnown) do knownSpells[spell] = true end
	profs, bag = kept, keptBag
	fire("AUCTION_HOUSE_CLOSED"); fire("SKILL_LINES_CHANGED"); fire("SPELLS_CHANGED"); fire("BAG_UPDATE_DELAYED"); runTimers()
	expect(#ReagentForeverDB.log == 0, "no errors logged (" .. tostring(ReagentForeverDB.log[1]) .. ")")
end

-- 9. Language: a new install follows the game client, a saved choice wins, and the default is never saved.
local function loginWith(locale, saved)
	for _, f in ipairs(frames) do f._events = nil end -- the earlier logins no longer listen
	GetLocale = function() return locale end
	ReagentForeverDB = saved
	local fresh = loadAddon()
	fire("PLAYER_LOGIN"); runTimers()
	return fresh.lang
end
expect(loginWith("enUS", nil) == "en" and ReagentForeverDB.lang == nil, "new install on enUS: English, nothing saved")
expect(loginWith("deDE", nil) == "en", "new install on deDE: English")
expect(loginWith("trTR", nil) == "tr" and ReagentForeverDB.lang == nil, "new install on trTR: Turkish, nothing saved")
expect(loginWith("enUS", { lang = "tr" }) == "tr", "a saved choice wins over the client")
print("SIM DONE")
