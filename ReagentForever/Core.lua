local ADDON, ns = ...
local L = ns.L
local P = ns.Parser
local C, S, V = ns.Compat, ns.State, ns.Verdict

local Core = {}
ns.Core = Core

local db
local LOG_MAX = 400
local lastBlockedSay = -1000

local function now() return GetTime() end

local function Print(msg)
	local line = "|cff69ccf0" .. ADDON .. ":|r " .. ns.T(tostring(msg))
	local f = DEFAULT_CHAT_FRAME or ChatFrame1
	if f then f:AddMessage(line) end
end
ns.Print = Print

local function log(msg)
	if not db then return end
	if type(db.log) ~= "table" then db.log = {} end
	local clock = (date and date("%H:%M:%S")) or (os and os.date and os.date("%H:%M:%S")) or "?"
	local text = P.stripEscapes(tostring(msg)):gsub("|", "/")
	db.log[#db.log + 1] = clock .. " " .. text
	while #db.log > LOG_MAX do table.remove(db.log, 1) end
end
Core.log = log

local function copyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

function Core.db() return db end

-- The modern client may deliver secret values in combat or instances; skip such events before comparing.
local function hasSecret(...)
	if not issecretvalue then return false end
	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then return true end
	end
	return false
end

local frame = CreateFrame("Frame")
local handlers = {}
local function on(event, fn)
	handlers[event] = fn
	frame:RegisterEvent(event)
end
Core.on = on

frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if not fn or hasSecret(...) then return end
	local ok, err = pcall(fn, ...)
	if not ok then
		log("ERROR (" .. event .. "): " .. tostring(err))
		Print("Error (" .. event .. "): " .. tostring(err))
	end
end)

local function onBlocked(kind, addon, fn)
	if addon ~= ADDON then return end
	local combat = InCombatLockdown and InCombatLockdown()
	log("BLOCKED (" .. kind .. "): " .. tostring(fn) .. " [combat=" .. (combat and "yes" or "no") .. "]")
	if debugstack then
		local ok, stack = pcall(debugstack, 2, 6, 0)
		if ok and type(stack) == "string" then log("  " .. stack:gsub("\n", " | ")) end
	end
	if combat or now() - lastBlockedSay < 30 then return end
	lastBlockedSay = now()
	Print(L("Oyun şu işlemi engelledi: ", "The game blocked this call: ") .. tostring(fn))
end

-- Runs fn once, shortly after the last call (event storms become one pass).
local pending = {}
local function soon(key, delay, fn)
	if pending[key] then return end
	pending[key] = true
	C_Timer.After(delay, function()
		pending[key] = nil
		local ok, err = pcall(fn)
		if not ok then log("ERROR (" .. key .. "): " .. tostring(err)) end
	end)
end
Core.soon = soon

local function refreshUI()
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

-- ---------------------------------------------------------------------------------------------
-- Loot: one chat line when a material lands in the bags and its verdict is worth knowing.

local bags          -- [item] = count at the last look (nil until the first look)
local said = {}     -- [item] = verdict state already announced this session
local queue = {}    -- lines held back during combat

local function say(line)
	if InCombatLockdown and InCombatLockdown() then
		queue[#queue + 1] = line
	else
		Print(line)
	end
end

local function flushQueue()
	for i = 1, #queue do Print(queue[i]) end
	queue = {}
end

local function announce(item, gained)
	local verdict = S.judge(item)
	if not verdict then return end
	local state = verdict.state
	if state < V.SOON and not db.lootAll then return end
	if said[item] == state then return end
	said[item] = state
	local text = ns.Describe and ns.Describe.headline(verdict) or ""
	say(ns.Describe.icon(C.itemIcon(item)) .. (C.itemLink(item) or S.itemName(item)) .. " x" .. tostring(gained) .. ": " .. text)
end

-- While the bank, a mailbox, a trade or a vendor is open, what comes into the bags is not loot: only remembered.
local busy = {}
Core.busy = busy

local function lookAtBags()
	if not (db and db.enabled and db.loot and S.ready()) then return end
	local seen = C.bagCounts(S.uses, {})
	if bags and not (C.atBank or next(busy)) then
		for item, n in pairs(seen) do
			local before = bags[item] or 0
			if n > before then announce(item, n - before) end
		end
	end
	bags = seen
end
Core.lookAtBags = lookAtBags

-- ---------------------------------------------------------------------------------------------
-- Slash commands

local function describeItem(item)
	local verdict = S.judge(item)
	if not verdict then
		Print(S.itemName(item) .. ": " .. L("hiçbir tarifte kullanılmıyor.", "no recipe uses it."))
		return
	end
	Print(S.itemName(item) .. ": " .. ns.Describe.headline(verdict))
	local lines = ns.Describe.lines(verdict, item, true)
	for i = 1, #lines do Print("  " .. lines[i].left .. (lines[i].right and ("  " .. lines[i].right) or "")) end
end

local function debugReport()
	local n = 0
	for _ in pairs(ns.Recipes or {}) do n = n + 1 end
	Print("v" .. ns.VERSION .. ", project " .. tostring(WOW_PROJECT_ID) .. ", data " ..
		tostring(ns.DATA and ns.DATA.built) .. ", recipes " .. n .. ", tooltip hook " .. tostring(Core.tooltipHook))
	Print("API: C_TradeSkillUI.GetRecipeInfo " .. tostring(C_TradeSkillUI ~= nil and C_TradeSkillUI.GetRecipeInfo ~= nil) ..
		", GetProfessions " .. tostring(GetProfessions ~= nil) .. ", C_Item.GetItemCount " ..
		tostring(C_Item ~= nil and C_Item.GetItemCount ~= nil) .. ", C_Container " .. tostring(C_Container ~= nil))
	local any = false
	for line, p in pairs(S.profs) do
		any = true
		local known, total = 0, 0
		for spell, r in pairs(ns.Recipes or {}) do
			if r[1] == line then
				total = total + 1
				if C.recipeKnown(spell) then known = known + 1 end
			end
		end
		Print("  " .. ns.profName(line, p.name) .. " [" .. line .. "] " .. p.rank .. "/" .. p.max ..
			", known recipes " .. known .. "/" .. total)
	end
	if not any then Print("  " .. L("meslek bulunamadı.", "no professions found.")) end
end

local function toggleOption(key, trText, enText)
	db[key] = not db[key]
	S.forgetRoutes()
	Print(L(trText, enText) .. ": " .. (db[key] and L("açık", "on") or L("kapalı", "off")))
	refreshUI()
end

local function onSlash(raw)
	local cmd, rest = strtrim(raw or ""):match("^(%S*)%s*(.*)$")
	cmd = (cmd or ""):lower()
	if cmd == "log" then
		local list = (db and db.log) or {}
		local start = math.max(1, #list - 19)
		for i = start, #list do Print(list[i]) end
	elseif cmd == "lang" and (rest == "tr" or rest == "en") then
		db.lang, ns.lang = rest, rest
		ns.setBindingNames()
		Print(L("Dil değiştirildi. Değişiklik için /reload yapın.", "Language changed. Type /reload to apply."))
	elseif cmd == "harf" then
		db.realLetters = not db.realLetters
		ns.realLetters = db.realLetters
		Print(L("Gerçek Türkçe harfler: ", "Native Turkish letters: ") .. tostring(db.realLetters))
	elseif cmd == "loot" then
		toggleOption("loot", "Ganimet bildirimi", "Loot messages")
	elseif cmd == "all" then
		toggleOption("lootAll", "İşine yaramayan malzemeleri de bildir", "Also announce materials of no use to you")
	elseif cmd == "tip" then
		toggleOption("tooltip", "Tooltip satırları", "Tooltip lines")
	elseif cmd == "trainer" then
		toggleOption("trainer", "Rotada öğrenilecek tarifler (eğitmen, satıcı)", "Recipes to learn in routes (trainer, vendor)")
	elseif cmd == "check" then
		local item = P.itemID(rest)
		if item then describeItem(item) else Print(L("Kullanım: /rf check <eşya bağlantısı ya da kimliği>", "Usage: /rf check <item link or id>")) end
	elseif cmd == "debug" then
		debugReport()
	elseif cmd == "help" or cmd == "?" then
		Print("/rf - " .. L("pencere: malzemeler, rota, tarifler, ayarlar", "the window: materials, route, recipes, settings"))
		Print("/rf check <item> - " .. L("bir eşyanın hükmü", "verdict for an item"))
		Print("/rf loot | all | tip | trainer - " .. L("seçenekleri aç/kapat", "toggle options"))
		Print("/rf lang tr|en, /rf harf, /rf debug, /rf log")
	else
		if ns.UI and ns.UI.toggle then ns.UI.toggle() else Print("v" .. ns.VERSION) end
	end
end

on("PLAYER_LOGIN", function()
	local svName = ADDON .. "DB"
	if type(_G[svName]) ~= "table" then _G[svName] = {} end
	db = _G[svName]
	copyDefaults(db, ns.DEFAULTS)
	db.filter = nil -- the first test version's boxes
	if db.lang ~= "tr" and db.lang ~= "en" then db.lang = nil end
	ns.lang = db.lang or ((GetLocale and GetLocale() == "trTR") and "tr" or "en")
	ns.realLetters = db.realLetters
	ns.setBindingNames()

	on("ADDON_ACTION_BLOCKED", function(...) onBlocked("BLOCKED", ...) end)
	on("ADDON_ACTION_FORBIDDEN", function(...) onBlocked("FORBIDDEN", ...) end)

	SLASH_REAGENTFOREVER1 = "/rf"
	SLASH_REAGENTFOREVER2 = "/reagentforever"
	SlashCmdList["REAGENTFOREVER"] = onSlash

	if not ns.Recipes then
		Print(L("Bu sürüm yalnızca WoW Forever için veri içeriyor.", "This version only ships data for WoW Forever."))
		return
	end
	S.init()
	S.refreshProfs()
	if ns.Tooltip and ns.Tooltip.install then Core.tooltipHook = ns.Tooltip.install() end
	-- Ctrl + click on a material: the Recipes page, searching for it; Ctrl + right click: the route of its profession.
	Core.clickHook = C.hookItemClick(function(link)
		if not (db and db.enabled and db.click and C.onlyCtrl() and S.ready()) then return end
		local item = C.linkItem(link)
		if item and S.uses[item] and ns.UI and ns.UI.showMaterial then
			ns.UI.showMaterial(item, C.mouseButton() == "RightButton")
		end
	end)

	-- Skill lines change with every weapon skill point too: routes are planned again only when a profession changed,
	-- or the recipes you know may have.
	local relearn = false
	local function profsChanged(learned)
		relearn = relearn or learned
		soon("profs", 0.3, function()
			local changed = S.refreshProfs()
			if not (changed or relearn) then return end
			relearn = false
			C.forgetKnown()
			S.forgetRoutes()
			if changed then said = {} end
			refreshUI()
		end)
	end
	local function learned() profsChanged(true) end
	on("SKILL_LINES_CHANGED", function() profsChanged(false) end)
	on("PLAYER_ENTERING_WORLD", learned)
	on("NEW_RECIPE_LEARNED", learned)
	on("SPELLS_CHANGED", learned)
	on("TRADE_SKILL_SHOW", learned)
	for show, hide in pairs({ MAIL_SHOW = "MAIL_CLOSED", TRADE_SHOW = "TRADE_CLOSED", MERCHANT_SHOW = "MERCHANT_CLOSED" }) do
		on(show, function() busy[show] = true end)
		on(hide, function() soon("busy" .. show, 0.5, function() busy[show] = nil end) end) -- after its last bag update
	end

	on("BAG_UPDATE_DELAYED", function()
		S.forgetHeld()
		soon("bags", 0.2, function()
			lookAtBags()
			if ns.UI and ns.UI.isShown and ns.UI.isShown() then refreshUI() end
		end)
	end)
	-- At the bank the game counts it itself; after it the bag addon has written down what it saw.
	on("BANKFRAME_OPENED", function()
		C.atBank = true
		S.forgetHeld()
		soon("bank", 0.5, refreshUI)
	end)
	on("BANKFRAME_CLOSED", function()
		C.atBank = false
		soon("bank", 0.5, function()
			C.forgetBank()
			S.forgetHeld()
			refreshUI()
		end)
	end)
	on("PLAYER_REGEN_ENABLED", flushQueue)
	on("MODIFIER_STATE_CHANGED", function(key) ns.Tooltip.shift(key) end)
	-- Names arrive one by one: the texts are made again once, for all that came in half a second.
	on("GET_ITEM_INFO_RECEIVED", function(_, success)
		if success == false then return end
		soon("names", 0.5, function()
			S.forgetTexts()
			if ns.UI and ns.UI.isShown and ns.UI.isShown() then refreshUI() end
		end)
	end)
	on("ZONE_CHANGED_NEW_AREA", function() soon("zone", 0.5, refreshUI) end)
	soon("bags", 1, lookAtBags) -- first look only sets the baseline
end)

_G[ADDON .. "_Toggle"] = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end

_G[ADDON .. "_OnAddonCompartmentClick"] = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end
