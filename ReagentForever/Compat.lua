local ADDON, ns = ...

-- The only file (with Tooltip.lua and UI.lua) that calls the game API for profession, item and bag data.
-- Every call goes "modern first, old global as fallback" inside pcall, and every value that comes back is
-- checked with issecretvalue before it is compared or indexed (WoW Forever runs the modern client).
local C = {}
ns.Compat = C

C.isForever = WOW_PROJECT_ID == 18 -- WOW_PROJECT_CAMELOT
C.isRetail = WOW_PROJECT_ID == 1 -- WOW_PROJECT_MAINLINE: professions in branches, reagents in qualities (ns.Branches, ns.Qualities)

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

-- Item name, or nil while the client has not loaded the item yet (it then asks the server for it, unless `quiet`).
local asked = {} -- items whose data was asked for once: one that never loads is not asked for again and again
function C.itemName(id, quiet)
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
	if not quiet and not asked[id] and C_Item and C_Item.RequestLoadItemDataByID then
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

-- Where a spot of a map (x and y from 0 to 1) lies in the world: continent, x, y in yards; nil when the game does not say.
function C.worldSpot(map, x, y)
	if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D and map) then return nil end
	local ok, continent, at = pcall(function() return C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y)) end)
	continent = ok and clean(continent)
	if type(continent) ~= "number" or type(at) ~= "table" then return nil end
	local wx, wy = clean(at.x), clean(at.y)
	if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
	return continent, wx, wy
end

-- The character's map and spot on it; the spot is nil in dungeons.
function C.playerSpot()
	local map = C.playerMap()
	if not (map and C_Map.GetPlayerMapPosition) then return map end
	local ok, at = pcall(C_Map.GetPlayerMapPosition, map, "player")
	if not ok or type(at) ~= "table" then return map end
	local x, y = clean(at.x), clean(at.y)
	if type(x) ~= "number" or type(y) ~= "number" then return map end
	return map, x, y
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

-- The character's level, or nil.
function C.level()
	local level = UnitLevel and UnitLevel("player")
	return not secret(level) and type(level) == "number" and level or nil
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

-- The addon ForeverRecipes draws the profession window's list itself and goes to a recipe with this function of its own. nil: it is not there, or no longer has it.
local function otherList()
	local nav = type(ForeverRecipes) == "table" and ForeverRecipes.navigation
	return type(nav) == "table" and type(nav.Go) == "function" and nav or nil
end

local function seen(key) -- a page of the profession window is on the screen
	local ok, shown = pcall(function() return ProfessionsFrame[key]:IsVisible() end)
	return ok and shown == true
end

-- What hides recipes in the game's list: it opens only what the list holds, else it stays on the recipe before.
local FILTERS = { { "SetRecipeItemNameFilter", "" }, { "SetOnlyShowMakeableRecipes", false }, { "SetOnlyShowSkillUpRecipes", false },
	{ "SetShowLearned", true }, { "ClearInventorySlotFilter" }, { "ClearRecipeCategoryFilter" }, { "ClearRecipeSourceTypeFilter" } }

-- Opens the profession window on a recipe the character knows (the game does it by itself, from its own event). line: its
-- profession.
local asked = 0
function C.openRecipe(spell, line)
	if not (C_TradeSkillUI and C_TradeSkillUI.OpenRecipe) then return end
	asked = asked + 1
	local me, nav = asked, otherList()
	local function go()
		if not nav or nav.pending then return false end
		return (pcall(nav.Go, nav, { id = spell, line = line }))
	end
	if nav and seen("CraftingPage") and go() then return end
	if not seen("BookPage") then
		if not nav and seen("CraftingPage") then
			for _, f in ipairs(FILTERS) do if C_TradeSkillUI[f[1]] then pcall(C_TradeSkillUI[f[1]], f[2]) end end
		end
		pcall(C_TradeSkillUI.OpenRecipe, spell)
		return
	end
	-- the profession first, then the recipe, once its page is there
	if not (line and C_TradeSkillUI.OpenTradeSkill) then return end
	pcall(C_TradeSkillUI.OpenTradeSkill, line)
	local tries = 0
	local function wait()
		if me ~= asked then return end
		tries = tries + 1
		if seen("CraftingPage") then
			if not go() then pcall(C_TradeSkillUI.OpenRecipe, spell) end
		elseif tries < 30 then
			C_Timer.After(0.1, wait)
		end
	end
	C_Timer.After(0.1, wait)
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
-- does not give one away from the bank, the bag addon's. Retail always gives it, and the warband bank with it.
local function gameCount(id, withBank)
	local n
	if C_Item and C_Item.GetItemCount then
		local ok, v
		if C.isRetail and withBank then
			ok, v = pcall(C_Item.GetItemCount, id, true, false, true, true)
		else
			ok, v = pcall(C_Item.GetItemCount, id, withBank and true or false)
		end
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
	if not C.atBank and not C.isRetail then bank = math.max(bank, C.savedBank()[id] or 0) end
	return bags + math.max(bank, 0)
end

-- Both at once: with the bank, then the bags alone. Retail has thousands of materials to ask for, most of them not held.
function C.itemCounts(id)
	if not C.isRetail then return C.itemCount(id, true), C.itemCount(id, false) end
	local all = gameCount(id, true)
	return all, all > 0 and gameCount(id, false) or 0
end

-- Retail: how much of a currency the character has.
function C.currency(id)
	if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return 0 end
	local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
	local n = ok and type(info) == "table" and clean(info.quantity)
	return type(n) == "number" and n or 0
end

-- Retail: a profession is split into branches, one for each expansion, and each has a skill of its own.
local branchesOf -- [profession] = { its branches' skill lines }, the newest first
function C.branchesOf(profession)
	if not branchesOf then
		branchesOf = {}
		for line, b in pairs(ns.Branches or {}) do
			branchesOf[b[1]] = branchesOf[b[1]] or {}
			table.insert(branchesOf[b[1]], line)
		end
		for _, list in pairs(branchesOf) do
			table.sort(list, function(a, b) return ns.Branches[a][2] < ns.Branches[b][2] end)
		end
	end
	return branchesOf[profession] or {}
end

local function branchInfo(line)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID) then return {} end
	local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, line)
	return ok and type(info) == "table" and info or {}
end

-- "Outland Tailoring" in the game's language, or nil.
function C.branchName(line)
	local info = branchInfo(line)
	local name, parent, expansion = clean(info.professionName), clean(info.parentProfessionName), clean(info.expansionName)
	local function own(s) return type(s) == "string" and s ~= "" and s ~= parent end -- the branch's, not the profession's
	if own(name) then return name end
	if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
		local ok, s = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, line)
		name = ok and clean(s) or nil
		if own(name) then return name end
	end
	return own(expansion) and type(parent) == "string" and (expansion .. " " .. parent) or nil
end

-- The branches of those professions, one you have not learned with skill 0; { [profession] = its name } of the ones with
-- recipes that the game has not told the skills of yet (whoever has a profession has a branch of it); their branches;
-- and the professions themselves. Seen in the game: after a login it tells nothing until the profession window was open.
local function branches(profs)
	local out, unread, waiting = {}, {}, {}
	for parent, p in pairs(profs) do
		local learned, recipes, of = false, 0, {}
		for _, line in ipairs(C.branchesOf(parent)) do
			local info = branchInfo(line)
			local rank, max = clean(info.skillLevel), clean(info.maxSkillLevel)
			rank, max = type(rank) == "number" and rank or 0, type(max) == "number" and max or 0
			learned, recipes = learned or rank > 0, recipes + ns.Branches[line][4]
			of[line] = { name = ns.profName(line), rank = rank, max = rank > 0 and max < rank and ns.Verdict.CAP or max, icon = p.icon,
				learned = rank > 0, parent = parent, parentName = p.name }
		end
		if learned then
			for line, b in pairs(of) do out[line] = b end
		elseif recipes > 0 then
			unread[parent], waiting[parent] = ns.profName(parent, p.name), of
		end
	end
	return out, unread, waiting, profs
end

-- The open profession window shows someone else's recipes: a link, the guild's, or a crafter in a town.
function C.othersCrafts()
	for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }) do
		local fn = C_TradeSkillUI and C_TradeSkillUI[name]
		if fn then
			local ok, v = pcall(fn)
			if ok and clean(v) == true then return true end
		end
	end
	return false
end

-- What the game says of the profession whose window is open and has its list, or an empty table.
local function openInfo()
	if not (C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo) or C.othersCrafts() then return {} end
	if C_TradeSkillUI.IsTradeSkillReady then
		local ok, ready = pcall(C_TradeSkillUI.IsTradeSkillReady)
		if ok and clean(ready) == false then return {} end
	end
	local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
	return ok and type(info) == "table" and info or {}
end

-- Retail: that profession, or nil.
function C.openProfession()
	local id = clean(openInfo().professionID)
	return type(id) == "number" and id > 0 and id or nil
end

-- Is it the window of this profession of yours, and not on its way to another one? By its id or, should the game number it
-- otherwise, by its name.
function C.windowShows(line, name)
	if C_TradeSkillUI and C_TradeSkillUI.IsDataSourceChanging then
		local ok, changing = pcall(C_TradeSkillUI.IsDataSourceChanging)
		if ok and clean(changing) == true then return false end
	end
	local info = openInfo()
	local title = clean(info.professionName)
	return clean(info.professionID) == line or clean(info.parentProfessionID) == line or title ~= nil and title == name
end

-- The server's clock, in seconds: a moment saved with it holds after a restart and for your other characters.
function C.serverTime()
	local ok, v = pcall(GetServerTime)
	v = ok and clean(v) or nil
	return type(v) == "number" and v or time()
end

-- How long a cooldown of the game still lasts, or nil; and is it hidden, as it can be in combat? The short pause after every
-- spell counts too: State.lua tells it apart.
local function leftOf(start, duration)
	if secret(start) or secret(duration) then return nil, true end
	if type(start) ~= "number" or type(duration) ~= "number" then return nil end
	local now = GetTime()
	if start > now then start = start - 2 ^ 32 / 1000 end -- began before the computer was started: the clock went round
	local left = start + duration - now
	return left > 0 and left or nil
end

-- Seconds until the recipe can be made again, as the profession API says it and as the spell's own cooldown does; with an
-- item until that can be used again, as the second one. nil: that one names none. Before the profession window was open
-- this can also mean that the game does not know. Third: the game hides one now, so nil says nothing.
function C.cooldownLeft(spell, item)
	if item then
		local ok, start, duration = pcall(C_Container and C_Container.GetItemCooldown or C_Item and C_Item.GetItemCooldown, item)
		if not ok then return nil, nil, true end
		return nil, leftOf(start, duration)
	end
	local byRecipe, bySpell, hidden
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown then
		local ok, v = pcall(C_TradeSkillUI.GetRecipeCooldown, spell)
		hidden = not ok or secret(v)
		if not hidden and type(v) == "number" and v > 0 then byRecipe = v end
	end
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, spell)
		if ok and type(info) == "table" then
			local left, no = leftOf(info.startTime, info.duration)
			bySpell, hidden = left, hidden or no
		end
	end
	return byRecipe, bySpell, hidden or false
end

-- The character's professions: { [skillLine] = { name = localized name, rank = n, max = n, icon } }. A maximum the
-- game does not give counts as the highest one, so the profession is never taken for one that is stuck at its cap.
-- On Retail its branches, as above.
function C.professions()
	local out = {}
	if not (GetProfessions and GetProfessionInfo) then return out end
	local idx = { pcall(GetProfessions) }
	if not idx[1] then return out end
	for i = 2, 7 do
		local index = clean(idx[i])
		if type(index) == "number" then
			local ok, name, icon, rank, maxRank, _, _, skillLine, _, _, _, branch = pcall(GetProfessionInfo, index)
			name, rank, maxRank, skillLine = clean(name), clean(rank), clean(maxRank), clean(skillLine)
			if ok and type(skillLine) == "number" and type(rank) == "number" then
				if type(maxRank) ~= "number" or maxRank <= 0 then maxRank = ns.Verdict.CAP end
				out[skillLine] = { name = name, rank = rank, max = maxRank, icon = clean(icon), branch = clean(branch) }
			end
		end
	end
	if C.isRetail then return branches(out) end
	return out
end

-- Does the character know the recipe? Asked from the profession API first, then the spell book.
-- Results are cached until C.forgetKnown() (a recipe was learned, the spell book changed); on Retail not a no that only
-- means that the game has nothing to say yet.
local knownCache = {}
function C.forgetKnown() knownCache = {} end
function C.recipeKnown(spell)
	local cached = knownCache[spell]
	if cached ~= nil then return cached end
	local known, answered = false, false
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spell)
		answered = ok and type(info) == "table"
		if answered and not secret(info.learned) and info.learned == true then known = true end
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
	if not known and C.savedKnown and C.savedKnown[spell] then known = true end -- Retail: State.lua remembers them
	if known or answered or not C.isRetail then knownCache[spell] = known end
	return known
end

-- Retail: where the game says a recipe you miss comes from - the number of the kind of source and a text, each nil when
-- it does not say.
function C.recipeSource(spell)
	local kind, text
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spell)
		if ok and type(info) == "table" then kind = clean(info.sourceType) end
	end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSourceText then
		local ok, s = pcall(C_TradeSkillUI.GetRecipeSourceText, spell)
		if ok then text = clean(s) end
	end
	return type(kind) == "number" and kind or nil, type(text) == "string" and text ~= "" and text or nil
end

-- Retail: the places of the recipe that have to be filled, each with the materials that fit and how many of that one it
-- takes: { { { item, count }, ... }, ..., currencies = { { currency, count }, ... } }; nil when the game does not say.
function C.recipeSlots(spell)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return nil end
	local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, spell, false)
	local slots = ok and type(schematic) == "table" and schematic.reagentSlotSchematics
	if type(slots) ~= "table" then return nil end
	local out = { currencies = {} }
	local function count(n) return type(n) == "number" and n > 0 and n or 1 end
	for _, slot in ipairs(slots) do
		if clean(slot.required) then
			local fits, own = {}, {} -- own: the count of a material that takes another one than the place does
			for _, v in ipairs(slot.variableQuantities or {}) do
				local id = v.reagent and clean(v.reagent.itemID)
				if type(id) == "number" then own[id] = clean(v.quantity) end
			end
			local currency
			for _, reagent in ipairs(slot.reagents or {}) do
				local id = clean(reagent.itemID)
				if type(id) == "number" then
					fits[#fits + 1] = { id, count(own[id] or clean(slot.quantityRequired)) }
				else
					currency = clean(reagent.currencyID)
				end
			end
			if fits[1] then
				out[#out + 1] = fits
			elseif type(currency) == "number" then
				out.currencies[#out.currencies + 1] = { currency, count(clean(slot.quantityRequired)) }
			end
		end
	end
	return out[1] and out or nil
end

-- How many of its item one craft makes, on average; 1 when the game does not say.
local yields = {}
function C.yield(spell)
	if yields[spell] then return yields[spell] end
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return 1 end
	local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, spell, false)
	if not ok or type(schematic) ~= "table" then return 1 end
	local low, high = clean(schematic.quantityMin), clean(schematic.quantityMax)
	if type(low) ~= "number" or type(high) ~= "number" or low <= 0 or high < low then return 1 end
	yields[spell] = (low + high) / 2
	return yields[spell]
end

-- What a vendor gives for one of the item, in copper; nil: nothing, or the client has not loaded it.
function C.sellPrice(id)
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local v = { pcall(C_Item.GetItemInfo, id) }
	local price = v[1] and clean(v[12]) or nil
	return type(price) == "number" and price > 0 and price or nil
end

-- Auction prices of your own realm come from the addon that scans them: Auctionator, else TradeSkillMaster. Both have
-- functions for other addons; nothing else of theirs is read.
local CALLER = "Reagent Forever"
local function auctionator(name)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	return api and api[name] or nil
end
function C.priceAddon()
	if auctionator("GetAuctionPriceByItemID") then return "Auctionator" end
	return TSM_API and TSM_API.GetCustomPriceValue and "TradeSkillMaster" or nil
end

-- What one of the item costs on your auction house, in copper, as the last scan has it; nil = not seen there.
local TSM_PRICES = { "DBMinBuyout", "DBMarket" }
function C.marketPrice(id)
	local ask = auctionator("GetAuctionPriceByItemID")
	local ok, price
	if ask then
		ok, price = pcall(ask, CALLER, id)
	elseif TSM_API and TSM_API.GetCustomPriceValue then
		for _, source in ipairs(TSM_PRICES) do
			ok, price = pcall(TSM_API.GetCustomPriceValue, source, "i:" .. id)
			if ok and clean(price) then break end
		end
	end
	price = ok and clean(price) or nil
	return type(price) == "number" and price > 0 and price or nil
end

-- Calls fn whenever Auctionator has new prices.
function C.onPrices(fn)
	local register = auctionator("RegisterForDBUpdate")
	return register ~= nil and pcall(register, CALLER, fn)
end

-- Makes a shopping list in Auctionator, in place of the one of that name; at the auction house it is searched for at once.
-- rows = { { item's name, count }, ... }
function C.canShop()
	return auctionator("CreateShoppingList") ~= nil and auctionator("ConvertToSearchString") ~= nil
end
function C.shoppingList(name, rows)
	if not C.canShop() then return false end
	return (pcall(function()
		local terms = {}
		for i, row in ipairs(rows) do
			terms[i] = auctionator("ConvertToSearchString")(CALLER, { searchString = row[1], isExact = true, quantity = row[2] })
		end
		auctionator("CreateShoppingList")(CALLER, name, terms)
	end))
end

-- Searches the open auction house for all of the rows at once, on Auctionator's Shopping tab: { { item's name, count }, ... }
function C.canSearch() return auctionator("MultiSearchAdvanced") ~= nil end
function C.searchFor(rows)
	if not (C.canSearch() and C.auctionOpen() and rows[1]) then return false end
	local terms = {}
	for i, row in ipairs(rows) do terms[i] = { searchString = row[1], isExact = true, quantity = row[2] } end
	return (pcall(auctionator("MultiSearchAdvanced"), CALLER, terms))
end

-- Can the item be sold to others? Bind type 1 is bound when picked up, 4 a quest item; true while the game has not loaded it.
function C.tradeable(id)
	if not (C_Item and C_Item.GetItemInfo) then return true end
	local ok, bind = pcall(function() return (select(14, C_Item.GetItemInfo(id))) end)
	bind = ok and clean(bind) or nil
	return bind ~= 1 and bind ~= 4
end

function C.auctionOpen()
	local ok, shown = pcall(function() return AuctionHouseFrame:IsShown() end)
	return ok and shown == true
end

-- Is it a click that links things in chat (Shift, unless the player changed that)?
function C.linkClick()
	if IsModifiedClick then return IsModifiedClick("CHATLINK") and true or false end
	return C.shiftDown()
end

-- Puts a link where such a click in the bags puts it: into the line being written in chat, or as a name into the auction
-- house's search box. Auctionator listens to the same function and searches at once while its Shopping tab is in sight.
-- False when nothing took it.
function C.linkTo(link)
	local insert = ChatFrameUtil and ChatFrameUtil.InsertLink or ChatEdit_InsertLink
	if not insert then return false end
	if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
		local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
		if ok and clean(locked) == true then return false end
	end
	local ok, taken = pcall(insert, link)
	if ok and clean(taken) then return true end
	local tab, seen = AuctionatorShoppingFrame, false
	if tab and tab.IsVisible then seen = tab:IsVisible() end
	return ok and seen == true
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

-- Calls fn(tooltip, itemID) whenever an item tooltip is filled. Returns which hook was installed (or nil).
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
