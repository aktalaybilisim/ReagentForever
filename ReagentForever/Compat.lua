local ADDON, ns = ...

-- The only file (with Tooltip.lua and UI.lua) that calls the game API for profession, item and bag data.
-- Every call goes "modern first, old global as fallback" inside pcall, and every value that comes back is
-- checked with issecretvalue before it is compared or indexed (WoW Forever runs the modern client).
local C = {}
ns.Compat = C

C.isForever = WOW_PROJECT_ID == 18 -- WOW_PROJECT_CAMELOT

local function secret(v)
	return issecretvalue ~= nil and issecretvalue(v) or false
end
C.secret = secret

local function clean(v)
	if secret(v) then return nil end
	return v
end

function C.spellName(id)
	local name
	if C_Spell and C_Spell.GetSpellName then
		local ok, n = pcall(C_Spell.GetSpellName, id)
		if ok then name = clean(n) end
	end
	if not name and GetSpellInfo then
		local ok, n = pcall(GetSpellInfo, id)
		if ok then name = clean(n) end
	end
	return type(name) == "string" and name ~= "" and name or nil
end

-- Item name, or nil while the client has not loaded the item yet (it then asks the server for it).
local asked = {} -- items whose data was asked for once: one that never loads is not asked for again and again
function C.itemName(id)
	local name
	if C_Item and C_Item.GetItemNameByID then
		local ok, n = pcall(C_Item.GetItemNameByID, id)
		if ok then name = clean(n) end
	end
	if not name and GetItemInfo then
		local ok, n = pcall(GetItemInfo, id)
		if ok then name = clean(n) end
	end
	if type(name) == "string" and name ~= "" then return name end
	if not asked[id] and C_Item and C_Item.RequestLoadItemDataByID then
		asked[id] = true
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	return nil
end

-- Pictures (file ids). The client knows every item's and spell's icon without asking the server.
C.NO_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
function C.itemIcon(id)
	local icon
	if C_Item and C_Item.GetItemIconByID then
		local ok, v = pcall(C_Item.GetItemIconByID, id)
		if ok then icon = clean(v) end
	end
	return icon or C.NO_ICON
end
function C.spellIcon(id)
	local icon
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, v = pcall(C_Spell.GetSpellTexture, id)
		if ok then icon = clean(v) end
	end
	return icon or C.NO_ICON
end

-- 0 (poor) to 5 (legendary), or nil while the client has not loaded the item.
function C.itemQuality(id)
	if not (C_Item and C_Item.GetItemQualityByID) then return nil end
	local ok, v = pcall(C_Item.GetItemQualityByID, id)
	v = ok and clean(v) or nil
	return type(v) == "number" and v or nil
end

-- The item as a chat link, or nil while the client has not loaded it.
function C.itemLink(id)
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local ok, _, link = pcall(C_Item.GetItemInfo, id)
	link = ok and clean(link) or nil
	return type(link) == "string" and link ~= "" and link or nil
end

-- The zone's name in the game's language: a UI map id, or minus the instance map id of a dungeon. nil: not known.
function C.zoneName(zone)
	local name
	if zone > 0 and C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, zone)
		if ok and type(info) == "table" then name = clean(info.name) end
	elseif zone < 0 and GetRealZoneText then
		local ok, v = pcall(GetRealZoneText, -zone)
		if ok then name = clean(v) end
	end
	return type(name) == "string" and name ~= "" and name or nil
end

-- The UI map the character is on, or nil.
function C.playerMap()
	if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
	local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
	return ok and clean(map) or nil
end

-- Where the character is, as the data names zones: the UI map, or minus the instance map id in a dungeon. nil: not known.
function C.zone()
	if GetInstanceInfo then
		local ok, _, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
		kind, id = clean(kind), clean(id)
		if ok and type(kind) == "string" and kind ~= "none" and type(id) == "number" then return -id end
	end
	return C.playerMap()
end

-- Puts the game's own pin on that map (x and y from 0 to 1), makes the game point the way to it, and opens the map there.
-- Returns whether the pin stands and whether the map is open: in combat it does not open. The map is opened by the game
-- itself, from its own event, so nothing of ours gets into it. Navigator Forever's arrow follows this pin too.
function C.showOnMap(map, x, y)
	local pinned, opened = false, false
	if C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint and UiMapPoint then
		local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, map)
		if ok and clean(can) then
			local made, point = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
			local done, set = pcall(C_Map.SetUserWaypoint, made and point or nil)
			pinned = made and done and set ~= false
		end
		if pinned and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
	end
	if C_Map and C_Map.OpenWorldMap and not (InCombatLockdown and InCombatLockdown()) then opened = pcall(C_Map.OpenWorldMap, map) end
	return pinned, opened
end

-- The quest's title in the game's language, or nil while the client has not loaded it.
function C.questTitle(id)
	if not (C_QuestLog and C_QuestLog.GetTitleForQuestID) then return nil end
	local ok, v = pcall(C_QuestLog.GetTitleForQuestID, id)
	v = ok and clean(v) or nil
	return type(v) == "string" and v ~= "" and v or nil
end

-- "H" or "A", or nil while the character has no side.
function C.side()
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	if secret(faction) then return nil end
	return faction == "Horde" and "H" or faction == "Alliance" and "A" or nil
end

-- What sort of thing the item is, in the game's words: "Chest", "Bag", "Potion"; nil when it says nothing of use.
function C.itemKind(id)
	if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
	local ok, _, _, sub, slot = pcall(C_Item.GetItemInfoInstant, id)
	if not ok then return nil end
	sub, slot = clean(sub), clean(slot)
	local word = type(slot) == "string" and slot ~= "" and _G[slot] -- INVTYPE_NON_EQUIP_IGNORE is "": take the sub type
	if type(word) ~= "string" or word == "" then word = sub end
	return type(word) == "string" and word ~= "" and word or nil
end

-- Opens the game's profession window on a recipe the character knows (the game does it by itself, from its own event).
-- One it does not know is not in the window's list: the window then stays on the recipe it showed before.
function C.openRecipe(spell)
	if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then pcall(C_TradeSkillUI.OpenRecipe, spell) end
end

-- The character's full name ("First Last" on WoW Forever), or nil.
function C.fullName()
	local name, last
	if UnitFullName then
		local ok, a, b = pcall(UnitFullName, "player")
		if ok then name, last = clean(a), clean(b) end
	end
	if type(name) ~= "string" or name == "" then name = clean(UnitName and UnitName("player")) end
	if type(name) ~= "string" or name == "" then return nil end
	return C.isForever and type(last) == "string" and last ~= "" and (name .. " " .. last) or name
end

-- ---------------------------------------------------------------------------------------------
-- The bank, as a bag addon saw it last. Bag Forever first, then the other two that keep it. Only their saved or public
-- tables are read, never written.

-- Their records of this character: one for every realm with that name on it; the one seen last is this one.
local function mine(realms)
	local who, best, bestAt = C.fullName(), nil, nil
	for _, chars in pairs(type(realms) == "table" and realms or {}) do
		local rec = type(chars) == "table" and chars[who]
		if type(rec) == "table" then
			local at = tonumber(rec.updated) or (rec.level == UnitLevel("player") and 1 or 0)
			if not best or at > bestAt then best, bestAt = rec, at end
		end
	end
	return best
end

-- A slot both Bag Forever and Bagnon write as the item's id, or as "id:more;count".
local function addSlots(out, slots)
	for _, v in pairs(type(slots) == "table" and slots or {}) do
		local id = tonumber(v) or type(v) == "string" and tonumber(v:match("^(%d+)"))
		if id then out[id] = (out[id] or 0) + (type(v) == "string" and tonumber(v:match(";(%d+)$")) or 1) end
	end
end

local BANKS = {
	{ "Bag Forever", function(out)
		if type(BagForeverDB) ~= "table" then return false end
		local rec = mine(BagForeverDB.realms)
		for _, bag in pairs(rec and type(rec.bank) == "table" and rec.bank or {}) do addSlots(out, type(bag) == "table" and bag.items) end
		return true
	end },
	{ "Bagnon", function(out)
		if type(BrotherBags) ~= "table" then return false end
		local tabs = Enum and Enum.BagIndex or {}
		for id, bag in pairs(mine(BrotherBags) or {}) do
			if type(id) == "number" and id >= (tabs.CharacterBankTab_1 or 6) and id <= (tabs.CharacterBankTab_9 or 14) then
				addSlots(out, type(bag) == "table" and bag.items)
			end
		end
		return true
	end },
	{ "Baganator", function(out)
		local api = type(Syndicator) == "table" and Syndicator.API
		if not (api and api.GetCharacter and api.GetCurrentCharacter) then return false end
		local who = api.GetCurrentCharacter()
		local rec = who and api.GetCharacter(who) or {}
		for _, bags in ipairs({ rec.bankTabs or {}, rec.bank or {} }) do
			for _, bag in pairs(bags) do
				for _, slot in pairs(bag.slots or bag) do
					if type(slot) == "table" and slot.itemID then
						out[slot.itemID] = (out[slot.itemID] or 0) + (slot.itemCount or 1)
					end
				end
			end
		end
		return true
	end },
}
C.BAG_ADDON = BANKS[1][1] -- the one to recommend

C.atBank = false -- the bank is open: the game's own counts are right and theirs may be one step behind
local saved, savedAt, savedBy

-- { [item] = count } of the bank as the first of those addons has it, and that addon's name (nil: none is there).
function C.savedBank()
	local now = GetTime()
	if saved and now - savedAt < 2 then return saved, savedBy end
	saved, savedAt, savedBy = {}, now, nil
	for _, b in ipairs(BANKS) do
		local ok, found = pcall(b[2], saved)
		if ok and found then savedBy = b[1]; break end
		saved = {}
	end
	return saved, savedBy
end
function C.forgetBank() saved = nil end

-- How many of the item the character holds: bags only, or bags + bank. The bank is the game's own count or, where it
-- does not give one away from the bank, the bag addon's.
local function gameCount(id, withBank)
	local n
	if C_Item and C_Item.GetItemCount then
		local ok, v = pcall(C_Item.GetItemCount, id, withBank and true or false)
		if ok then n = clean(v) end
	end
	if n == nil and GetItemCount then
		local ok, v = pcall(GetItemCount, id, withBank and true or false)
		if ok then n = clean(v) end
	end
	return type(n) == "number" and n or 0
end
function C.itemCount(id, withBank)
	local bags = gameCount(id, false)
	if not withBank then return bags end
	local bank = gameCount(id, true) - bags
	if not C.atBank then bank = math.max(bank, C.savedBank()[id] or 0) end
	return bags + math.max(bank, 0)
end

-- The character's professions: { [skillLine] = { name = localized name, rank = n, max = n, icon } }. A maximum the
-- game does not give counts as the highest one, so the profession is never taken for one that is stuck at its cap.
function C.professions()
	local out = {}
	if not (GetProfessions and GetProfessionInfo) then return out end
	local idx = { pcall(GetProfessions) }
	if not idx[1] then return out end
	for i = 2, 7 do
		local index = clean(idx[i])
		if type(index) == "number" then
			local ok, name, icon, rank, maxRank, _, _, skillLine = pcall(GetProfessionInfo, index)
			name, rank, maxRank, skillLine = clean(name), clean(rank), clean(maxRank), clean(skillLine)
			if ok and type(skillLine) == "number" and type(rank) == "number" then
				if type(maxRank) ~= "number" or maxRank <= 0 then maxRank = ns.Verdict.CAP end
				out[skillLine] = { name = name, rank = rank, max = maxRank, icon = clean(icon) }
			end
		end
	end
	return out
end

-- Does the character know the recipe? Asked from the profession API first, then the spell book.
-- Results are cached until C.forgetKnown() (a recipe was learned, the spell book changed).
local knownCache = {}
function C.forgetKnown() knownCache = {} end
function C.recipeKnown(spell)
	local cached = knownCache[spell]
	if cached ~= nil then return cached end
	local known = false
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spell)
		if ok and type(info) == "table" and not secret(info.learned) and info.learned == true then known = true end
	end
	if not known and C_SpellBook and C_SpellBook.IsSpellKnown then -- specialisations are spells, not recipes
		local ok, v = pcall(C_SpellBook.IsSpellKnown, spell)
		if ok and not secret(v) and v == true then known = true end
	end
	if not known and IsPlayerSpell then -- the old globals load only with the deprecation fallbacks
		local ok, v = pcall(IsPlayerSpell, spell)
		if ok and not secret(v) and v == true then known = true end
	end
	if not known and IsSpellKnown then
		local ok, v = pcall(IsSpellKnown, spell)
		if ok and not secret(v) and v == true then known = true end
	end
	knownCache[spell] = known
	return known
end

-- Counts of the wanted items in the bags: fills `into` as { [item] = count } for items where want[item] is set.
function C.bagCounts(want, into)
	if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then return into end
	for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do -- the reagent bag (5) too
		local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
		slots = ok and clean(slots) or 0
		for slot = 1, (type(slots) == "number" and slots or 0) do
			local ok2, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
			if ok2 and type(info) == "table" then
				local id, n = clean(info.itemID), clean(info.stackCount)
				if type(id) == "number" and want[id] then
					into[id] = (into[id] or 0) + (type(n) == "number" and n or 1)
				end
			end
		end
	end
	return into
end

-- Calls fn(tooltip, itemID) whenever an item tooltip is filled. Returns which hook was installed (or nil).
-- Calls fn(link) after the game has handled a modified click on an item: in the bags (the game's, Bag Forever's,
-- Bagnon's, Baganator's), on a chat link, in the loot window. A post hook: the game's own click is left alone.
function C.hookItemClick(fn)
	if not (hooksecurefunc and HandleModifiedItemClick) then return false end
	hooksecurefunc("HandleModifiedItemClick", function(link)
		local ok, err = pcall(fn, clean(link))
		if not ok and ns.Core and ns.Core.log then ns.Core.log("CLICK: " .. tostring(err)) end
	end)
	return true
end

-- The item ID in an item link, or nil.
function C.linkItem(link)
	if type(link) ~= "string" then return nil end
	return tonumber(link:match("item:(%d+)"))
end

-- Is Ctrl the only modifier held? Alt + click is Bag Forever's (it reserves the item), Shift + click links it in chat.
function C.onlyCtrl()
	return IsControlKeyDown and IsControlKeyDown() and not (IsShiftKeyDown and IsShiftKeyDown())
		and not (IsAltKeyDown and IsAltKeyDown()) or false
end

-- The mouse button of the click being handled; "LeftButton" when the game does not say.
function C.mouseButton()
	if GetMouseButtonClicked then
		local ok, b = pcall(GetMouseButtonClicked)
		b = ok and clean(b)
		if type(b) == "string" then return b end
	end
	return "LeftButton"
end

function C.hookItemTooltip(fn)
	local function safe(tooltip, id)
		if type(id) ~= "number" or secret(id) then return end
		if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
		local ok, err = pcall(fn, tooltip, id)
		if not ok and ns.Core and ns.Core.log then ns.Core.log("TOOLTIP: " .. tostring(err)) end
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
		and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if type(data) ~= "table" or secret(data.id) then return end
			safe(tooltip, tonumber(data.id))
		end)
		return "TooltipDataProcessor"
	end
	if GameTooltip and GameTooltip.HookScript then
		local ok = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tooltip)
			if not tooltip.GetItem then return end
			local _, link = tooltip:GetItem()
			if secret(link) then return end
			safe(tooltip, ns.Parser.itemID(link))
		end)
		if ok then return "OnTooltipSetItem" end
	end
	return nil
end

-- Has the game fill the tooltip again if it still shows that item (Shift was pressed or let go over it).
function C.refillTooltip(tip, item)
	if not (tip and tip.IsShown and tip:IsShown() and tip.GetPrimaryTooltipData and tip.RefreshData) then return end
	local ok, data = pcall(tip.GetPrimaryTooltipData, tip)
	if not ok or type(data) ~= "table" or secret(data.id) or data.id ~= item then return end
	if tip.IsTooltipType and Enum and Enum.TooltipDataType and not tip:IsTooltipType(Enum.TooltipDataType.Item) then return end
	if pcall(tip.RefreshData, tip) then tip:Show() end
end

-- Bag Forever writes the counts of every character on the tooltip itself: ours would only repeat them.
function C.countsShown()
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("BagForever")
	return loaded and type(BagForeverDB) == "table" and BagForeverDB.showTooltips and true or false
end

function C.shiftDown()
	return IsShiftKeyDown ~= nil and IsShiftKeyDown() or false
end
