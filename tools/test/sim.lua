-- A fake game: loads the addon's files in TOC order, fires PLAYER_LOGIN and walks scenarios. Grow the stubs as the
-- addon uses more API; add one scenario per feature, ending in expect(...) so a regression fails `npm test`.
-- sim.js fills %DIR%, %FILES% and %ADDON%.
local dir, files, ADDON = "%DIR%", %FILES%, "%ADDON%"
local clock = 1000
local frames, sent, timers, drivers, combatCalls = {}, {}, {}, {}, {}

local function expect(ok, what)
	if not ok then error("FAILED: " .. what, 2) end
	print("  ok  " .. what)
end

-- Protected frame calls blocked by the game during InCombatLockdown(): moving, sizing, showing, hiding or changing
-- attributes on a secure frame or any ancestor holding one. Every violation is recorded in `combatCalls`.
local GUARDED = {
	Show = true, Hide = true, SetShown = true, SetPoint = true, ClearAllPoints = true, SetSize = true,
	SetWidth = true, SetHeight = true, SetScale = true, SetAttribute = true, SetParent = true, SetAllPoints = true,
	StartMoving = true, StopMovingOrSizing = true, EnableMouse = true, SetFrameLevel = true, SetFrameStrata = true,
	RegisterForClicks = true, SetAlpha = true,
}
local function guard(self, k)
	if GUARDED[k] and rawget(self, "_protected") and InCombatLockdown and InCombatLockdown() then
		combatCalls[#combatCalls + 1] = (rawget(self, "_name") or "frame") .. ":" .. k .. "\n" .. debug.traceback("", 3)
	end
end

local function expectNoCombatViolations(what)
	if #combatCalls > 0 then
		error("FAILED: " .. (what or "combat lockdown violation") .. "\n" .. table.concat(combatCalls, "\n"), 2)
	end
	print("  ok  " .. (what or "no combat lockdown violations"))
end

-- Every frame, texture and font string: methods are no-ops unless listed. Capitalized fields that templates provide
-- as child objects (button.Text, frame.TabSystem) must be nil, or code that does `if f.Text then f.Text:SetText()`
-- calls a function as a table.
local FIELDS = { Text = true, TabSystem = true, NineSlice = true, Bg = true, TitleText = true, CloseButton = true, Instructions = true }
local frameStub
local function frameMethod(k)
	if k == "SetScript" then return function(self, ev, fn) self["_" .. ev] = fn end end
	if k == "GetScript" then return function(self, ev) return self["_" .. ev] end end
	if k == "HookScript" then return function(self, ev, fn)
		local old = self["_" .. ev]
		self["_" .. ev] = function(...) if old then old(...) end fn(...) end
	end end
	if k == "RegisterEvent" then return function(self, ev) self._events = self._events or {}; self._events[ev] = true end end
	if k == "UnregisterEvent" then return function(self, ev) if self._events then self._events[ev] = nil end end end
	if k == "CreateTexture" or k == "CreateFontString" or k == "CreateAnimationGroup" then return function() return frameStub() end end
	if k == "SetVertexColor" then return function(self, ...) self._tint = { ... } end end
	if k == "SetText" then return function(self, s) self._text = s end end
	if k == "GetText" then return function(self) return self._text end end
	if k == "SetAttribute" then return function(self, a, v) self["@" .. a] = v end end
	if k == "GetAttribute" then return function(self, a) return self["@" .. a] end end
	if k == "SetPoint" then return function(self, ...) self._pt = { ... } end end
	if k == "GetPoint" then return function(self)
		if self._pt then return unpack(self._pt) end
		return "CENTER", nil, "CENTER", 0, 0
	end end
	if k == "GetParent" then return function(self) return rawget(self, "_parent") end end
	if k == "SetParent" then return function(self, p) self._parent = p end end
	if k == "GetFrameLevel" then return function() return 1 end end
	if k == "SetSize" then return function(self, w, h) self._w, self._h = w, h end end
	if k == "SetWidth" then return function(self, w) self._w = w end end
	if k == "SetHeight" then return function(self, h) self._h = h end end
	if k == "GetWidth" then return function(self) return self._w or 100 end end
	if k == "GetHeight" then return function(self) return self._h or 100 end end
	if k == "SetScale" then return function(self, v) self._scale = v end end
	if k == "GetScale" then return function(self) return self._scale or 1 end end
	if k == "GetVerticalScroll" then return function(self) return self._scroll or 0 end end
	if k == "SetVerticalScroll" then return function(self, v)
		self._scroll = v
		if self._OnVerticalScroll then self._OnVerticalScroll(self, v) end
	end end
	if k == "SetChecked" then return function(self, v) self._checked = v and true or false end end
	if k == "GetChecked" then return function(self) return self._checked or false end end
	if k == "GetLeft" or k == "GetTop" then return function() return 100 end end
	if k == "IsShown" or k == "IsVisible" then return function(self) return self._shown ~= false end end
	if k == "Show" then return function(self)
		local was = self._shown ~= false
		self._shown = true
		if not was and self._OnShow then self._OnShow(self) end
	end end
	if k == "Hide" then return function(self)
		local was = self._shown ~= false
		self._shown = false
		if was and self._OnHide then self._OnHide(self) end
	end end
	if k == "SetShown" then return function(self, v)
		if v then self:Show() else self:Hide() end
	end end
	if k == "GetName" then return function(self) return self._name end end
	if k == "GetChildren" or k == "GetRegions" then return function() end end
	if FIELDS[k] or not k:match("^%u") then return nil end
	return function() end
end

frameStub = function(name, parent)
	local f = { _name = name, _parent = parent, _shown = true }
	frames[#frames + 1] = f
	return setmetatable(f, { __index = function(_, k)
		local fn = frameMethod(k)
		if type(fn) ~= "function" or not GUARDED[k] then return fn end
		return function(self, ...) guard(self, k) return fn(self, ...) end
	end })
end

-- Fires an event at every frame that registered it, like the game.
local function fire(event, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[event] and f._OnEvent then f._OnEvent(f, event, ...) end
	end
end

-- Advances simulated clock (seconds).
local function advance(seconds)
	clock = clock + (seconds or 1)
end

-- Runs the C_Timer callbacks queued so far (and the ones they queue), at most `rounds` times.
-- Any error inside a timer callback fails the simulation immediately.
local function runTimers(rounds)
	for _ = 1, rounds or 5 do
		local now = timers
		timers = {}
		if #now == 0 then return end
		for _, item in ipairs(now) do
			if not item._cancelled then
				local ok, err = pcall(item.fn, item)
				if not ok then error("timer error: " .. tostring(err), 2) end
			end
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- WoW Lua 5.1 standard globals (fengari runs Lua 5.3)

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
if not bit then
	bit = {
		band = function(a, b) return a & b end,
		bor = function(a, b) return a | b end,
		bxor = function(a, b) return a ~ b end,
		lshift = function(a, n) return a << n end,
		rshift = function(a, n) return a >> n end,
	}
end

-- ---------------------------------------------------------------------------------------------
-- The game API the addon uses (grow this list)

GetTime = function() return clock end
time, date = os.time, os.date
UIParent, GameTooltip, Minimap = frameStub("UIParent"), frameStub("GameTooltip"), frameStub("Minimap")
CreateFrame = function(_, name, parent, template)
	local f = frameStub(name, parent)
	if name then _G[name] = f end
	-- A secure frame and every ancestor holding it are protected in combat.
	if type(template) == "string" and template:find("Secure") then
		local p = f
		while p and p ~= UIParent do rawset(p, "_protected", true); p = rawget(p, "_parent") end
	end
	return f
end
CreateFont = function() return frameStub() end
RegisterStateDriver = function(f, kind, cond) drivers[#drivers + 1] = { f = f, kind = kind, cond = cond } end
UnregisterStateDriver = function(f, kind) drivers[#drivers + 1] = { f = f, kind = kind, cond = false } end
hooksecurefunc = function(tbl, name, fn)
	if type(tbl) == "string" then name, fn, tbl = tbl, name, _G end
	local old = tbl[name]
	tbl[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end
end
issecretvalue = function() return false end
UISpecialFrames, StaticPopupDialogs = {}, {}
StaticPopup_Show = function(which, a1, a2, data) print("  popup: " .. which .. " " .. tostring(a1)) end
InCombatLockdown = function() return false end
BackdropTemplateMixin = {}
C_Timer = {
	After = function(_, fn)
		timers[#timers + 1] = { fn = fn }
	end,
	NewTicker = function(_, fn)
		local handle = { fn = fn, Cancel = function(self) self._cancelled = true end }
		timers[#timers + 1] = handle
		return handle
	end,
}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("  [chat] " .. m) end }
SendChatMessage = function(msg, kind, _, target) sent[#sent + 1] = kind .. " " .. tostring(target) .. ": " .. msg end
Ambiguate = function(name) return type(name) == "string" and name:gsub("%-.+$", "") or name end
UnitName = function(u) if u == "player" then return "Mage" end end
UnitFactionGroup = function() return "Horde" end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 60 end
UnitFullName = function() return "Mage", "Last" end
INVTYPE_CHEST = "Chest"
IsInGroup, IsInRaid = function() return false end, function() return false end
GetNumGroupMembers = function() return 0 end
UnitExists = function(u) return u == "player" end
GetRealZoneText = function(map) return map and ("Dungeon" .. map) or "Orgrimmar" end
local pin, mapOpen, playerMap, noPins = nil, nil, 1454, {} -- the game's map pin, the map it was opened on, maps without pins
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, position = { x = x, y = y } } end }
C_Map = {
	GetMapInfo = function(map) return { name = "Zone" .. map } end,
	GetBestMapForUnit = function() return playerMap end,
	CanSetUserWaypointOnMap = function(map) return not noPins[map] end,
	SetUserWaypoint = function(point)
		assert(point.position.x >= 0 and point.position.x <= 1 and point.position.y >= 0 and point.position.y <= 1, "pin outside the map")
		pin = { map = point.uiMapID, x = point.position.x, y = point.position.y }
		return true
	end,
	OpenWorldMap = function(map) mapOpen = map; WorldMapFrame:Show() end,
}
WorldMapFrame = frameStub("WorldMapFrame")
WorldMapFrame:Hide()
C_SuperTrack = { SetSuperTrackedUserWaypoint = function(on) pin.followed = on end }
C_QuestLog = { GetTitleForQuestID = function() end }
GetMoney = function() return 0 end
GetItemCount = function() return 0 end
GetItemInfo = function(id) return "Item" .. tostring(id) end
GetSpellInfo = function(id) return "Spell" .. tostring(id) end
IsSpellKnown = function() return false end
C_Container = { GetContainerNumSlots = function() return 0 end }
NUM_BAG_SLOTS = 4
SlashCmdList = {}


-- ---------------------------------------------------------------------------------------------
-- ReagentForever: the profession, item, bag and tooltip API it reads (WoW Forever shapes)

WOW_PROJECT_ID = 18
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m; print("  [chat] " .. m) end }
local inCombat = false
InCombatLockdown = function() return inCombat end
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
issecretvalue = function(v) return v == SECRET end
GetRealmName = function() return "Sim" end
local shift = false
IsShiftKeyDown = function() return shift end
local ctrl, mouse = false, "LeftButton"
IsControlKeyDown = function() return ctrl end
IsAltKeyDown = function() return false end
GetMouseButtonClicked = function() return mouse end
HandleModifiedItemClick = function() return false end -- the game's: Ctrl + click a material dresses up nothing
local profs = {}        -- { { name, rank, max, skillLine }, ... } in GetProfessions order
GetProfessions = function()
	local out = {}
	for i = 1, #profs do out[i] = i end
	return unpack(out)
end
GetProfessionInfo = function(i)
	local p = profs[i]
	return p[1], 7000 + p[4], p[2], p[3], 0, 0, p[4]
end
local knownSpells = {}
local opened            -- the recipe the profession window was opened on
C_TradeSkillUI = {
	GetRecipeInfo = function(spell) return { learned = knownSpells[spell] == true } end,
	OpenRecipe = function(spell) opened = spell end,
}
IsPlayerSpell = function(spell) return knownSpells[spell] == true end
C_SpellBook = { IsSpellKnown = function(spell) return knownSpells[spell] == true end }
local bag = {}          -- { { itemID, stackCount }, ... } slots of bag 0
local reagentBag = {}   -- slots of bag 5, the reagent bag
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
C_Container = {
	GetContainerNumSlots = function(b) return b == 0 and #bag or b == 5 and #reagentBag or 0 end,
	GetContainerItemInfo = function(b, slot)
		local s = b == 0 and bag[slot] or b == 5 and reagentBag[slot]
		if s then return { itemID = s[1], stackCount = s[2] } end
	end,
}
local bank = {}
C_Item = {
	GetItemNameByID = function(id) return "Item" .. id end,
	GetItemCount = function(id, withBank)
		local n = 0
		for _, s in ipairs(bag) do if s[1] == id then n = n + s[2] end end
		for _, s in ipairs(reagentBag) do if s[1] == id then n = n + s[2] end end
		return n + (withBank and (bank[id] or 0) or 0)
	end,
	RequestLoadItemDataByID = function() end,
	GetItemIconByID = function(id) return 100000 + id end,
	GetItemQualityByID = function() return 1 end,
	GetItemInfoInstant = function(id) return id, "Armor", "Cloth", "INVTYPE_CHEST", 100000 + id end,
	GetItemInfo = function(id) return "Item" .. id, "|cffffffff|Hitem:" .. id .. "|h[Item" .. id .. "]|h|r" end,
}
C_Spell = { GetSpellName = function(id) return "Spell" .. id end, GetSpellTexture = function(id) return 500000 + id end }
local tooltipCalls = {}
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) tooltipCalls[#tooltipCalls + 1] = fn end }
local function newTip()
	local t = { lines = {} }
	function t:AddLine(text) self.lines[#self.lines + 1] = text end
	function t:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. " || " .. r end
	function t:IsForbidden() return false end
	return t
end
-- lines: all of them; head: the verdict; body: what stands under it, as one text.
local function showTip(id, t)
	t = t or newTip()
	clock = clock + 3 -- what you hold is asked again after two seconds
	for _, fn in ipairs(tooltipCalls) do fn(t, { id = id }) end
	t.head, t.body = t.lines[3] or "", table.concat(t.lines, "\n", 4)
	return t
end

-- ---------------------------------------------------------------------------------------------
-- Load the addon like the game: every file gets (addon name, shared namespace table)

local ns = {}
for _, f in ipairs(files) do
	local chunk, err = loadfile(dir .. "/" .. f)
	if not chunk then error("load " .. f .. ": " .. tostring(err)) end
	chunk(ADDON, ns)
end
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
missingRow._OnClick(missingRow)
expect(opened == nil and detail:IsShown() and detail.list.rows[1].spell == wanted, "on a missing one: its own page, the game's window is left alone")
expect(inDetail("heading")[1] == "Where to learn it" and #inDetail("line") > 0, "where it is learned: " .. ns.Parser.stripEscapes(inDetail("line")[1][1]))
expect(#inDetail("material") == #ns.Recipes[wanted][F.REAGENTS] / 2 and inDetail("material")[1].need == ns.Recipes[wanted][F.REAGENTS][2], "and what it takes")
local n = #detail.list.entries
detail.list.rows[1]._OnClick(detail.list.rows[1])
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
	expect(rowsOf(2, "note")[1] and rowsOf(2, "note")[1].text:GetText():find("a quest gives the next rank", 1, true) ~= nil, "and at the cap it names the quest")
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
	fire("SKILL_LINES_CHANGED"); runTimers()
	local route = S.route(185)
	local bought
	for _, step in ipairs(route.plan.steps) do if step.how == "vendor" then bought = bought or step end end
	expect(route.plan.reached == 300 and bought ~= nil, "Cooking 260 > 300: the route buys a recipe on the way")
	UI.toggle(2)
	local said
	for _, r in ipairs(rowsOf(2, "recipe")) do if r.spell == bought.spell then said = r.learn:GetText() end end
	expect(said and said:find("Buy it first: ", 1, true) ~= nil, "and says where: " .. ns.Parser.stripEscapes(tostring(said)))
	UI.toggle(2)
	profs = kept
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

-- 9. Language: a new install follows the game client, a saved choice wins, and the default is never saved.
local function loginWith(locale, saved)
	for _, f in ipairs(frames) do f._events = nil end -- the earlier logins no longer listen
	GetLocale = function() return locale end
	ReagentForeverDB = saved
	local fresh = {}
	for _, f in ipairs(files) do assert(loadfile(dir .. "/" .. f))(ADDON, fresh) end
	fire("PLAYER_LOGIN"); runTimers()
	return fresh.lang
end
expect(loginWith("enUS", nil) == "en" and ReagentForeverDB.lang == nil, "new install on enUS: English, nothing saved")
expect(loginWith("deDE", nil) == "en", "new install on deDE: English")
expect(loginWith("trTR", nil) == "tr" and ReagentForeverDB.lang == nil, "new install on trTR: Turkish, nothing saved")
expect(loginWith("enUS", { lang = "tr" }) == "tr", "a saved choice wins over the client")
print("SIM DONE")
