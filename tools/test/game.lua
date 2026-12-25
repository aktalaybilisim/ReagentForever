-- A fake game: the stubs the scenarios share. sim.js puts this file in front of each of them (sim.lua: WoW Forever,
-- sim_retail.lua: Retail) and fills %DIR%, %FILES% (what the TOC loads there), %ADDON% and %PROJECT%. Grow the stubs as
-- the addon uses more API; add one scenario per feature, ending in expect(...) so a regression fails `npm test`.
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
	if k == "RegisterUnitEvent" then return function(self, ev, unit) self:RegisterEvent(ev); self._unit = unit end end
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

-- Only the ones set for `limit` seconds or less; the longer ones stay for later.
local function runTimersUpTo(limit)
	local later = {}
	for i = #timers, 1, -1 do
		if (timers[i].delay or 0) > limit then table.insert(later, 1, table.remove(timers, i)) end
	end
	runTimers()
	for i = #later, 1, -1 do table.insert(timers, 1, later[i]) end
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
local cursor = { 0, 0 }
Minimap.GetCenter = function() return 500, 500 end
Minimap.GetEffectiveScale = function() return 1 end
GetCursorPosition = function() return cursor[1], cursor[2] end
math.atan2 = math.atan2 or math.atan -- the game's Lua 5.1 has it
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
	After = function(delay, fn)
		timers[#timers + 1] = { fn = fn, delay = delay }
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
-- ReagentForever: the profession, item, bag and tooltip API it reads (WoW Forever shapes; sim_retail.lua has Retail's)

WOW_PROJECT_ID = %PROJECT%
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
-- Cooldowns: recipe[spell] = the moment (clock) it is over, which the game tells only while the window of that skill line
-- is open; spell[id] and item[id] = { start, duration }, which it always tells; linked = it is someone else's window.
-- changing = it is on its way to another profession.
local cool = { recipe = {}, spell = {}, item = {}, window = nil, linked = false, changing = false }
GetServerTime = function() return 1700000000 + math.floor(clock) end
C_TradeSkillUI = {
	GetRecipeInfo = function(spell) return { learned = knownSpells[spell] == true } end,
	OpenRecipe = function(spell) opened = spell end,
	GetRecipeCooldown = function(spell)
		local at = cool.window and cool.recipe[spell]
		return at and at > clock and at - clock or nil, false, 0, 0
	end,
	GetBaseProfessionInfo = function() return { professionID = cool.window or 0, professionName = "" } end,
	IsTradeSkillReady = function() return cool.window ~= nil end,
	IsTradeSkillLinked = function() return cool.linked end,
	IsDataSourceChanging = function() return cool.changing end,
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
	GetItemCooldown = function(id)
		local cd = cool.item[id] or { 0, 0 }
		return cd[1], cd[2], 1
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
C_Spell = { GetSpellName = function(id) return "Spell" .. id end, GetSpellTexture = function(id) return 500000 + id end,
	GetSpellCooldown = function(id)
		local cd = cool.spell[id] or { 0, 0 }
		return { startTime = cd[1], duration = cd[2], isEnabled = true, modRate = 1 }
	end }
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

local function loadAddon()
	local ns = {}
	for _, f in ipairs(files) do
		local chunk, err = loadfile(dir .. "/" .. f)
		if not chunk then error("load " .. f .. ": " .. tostring(err)) end
		chunk(ADDON, ns)
	end
	return ns
end
