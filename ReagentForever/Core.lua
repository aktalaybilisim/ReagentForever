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
local function on(event, fn, unit) -- with a unit only its own ones
	handlers[event] = fn
	if unit then frame:RegisterUnitEvent(event, unit) else frame:RegisterEvent(event) end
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
local said = {}     -- [item] = verdict state already announced this session; the qualities of a reagent count as one item
local queue = {}    -- what is held back during combat: { function, its argument }

local function whenCalm(fn, arg)
	if InCombatLockdown and InCombatLockdown() then
		queue[#queue + 1] = { fn, arg }
	else
		fn(arg)
	end
end
local function say(line) whenCalm(Print, line) end

local function flushQueue()
	local held = queue
	queue = {}
	for i = 1, #held do held[i][1](held[i][2]) end
end

local function announce(item, gained)
	local verdict = S.judge(item)
	if not verdict then return end
	local state = verdict.state
	local keep = S.keepFor(item, InCombatLockdown and InCombatLockdown())[1]
	if state < V.SOON and not (db.lootAll or keep) then return end
	local one = S.lowest(item)
	if said[one] == state then return end
	said[one] = state
	local text = ns.Describe and ns.Describe.headline(verdict) or ""
	if keep then
		local name = ns.profName(keep.line, S.profs[keep.line].name)
		text = text .. (text ~= "" and " - " or "") .. L("satma: " .. name .. " " .. keep.from .. " becerisinden sonra " .. keep.need .. " tane gerekiyor",
			"keep it: " .. name .. " takes " .. keep.need .. " from skill " .. keep.from .. " on")
	end
	say(ns.Describe.icon(C.itemIcon(item)) .. (C.itemLink(item) or S.itemName(item)) .. " x" .. tostring(gained) .. ": " .. text)
end

-- While the bank, a mailbox, a trade or a vendor is open, what comes into the bags is not loot: only remembered.
local busy = {}
Core.busy = busy

local function lookAtBags()
	if not (db and db.enabled and db.loot and S.ready()) then return end
	local seen = C.bagCounts(S.wanted, {})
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
-- Cooldowns: one chat line when one is over and you hold the materials, also when that happened while you were away. And a
-- picture on the screen, for what is ready when you enter the game and for what becomes so while you play.

local since            -- the moment the interface was loaded, in server time
local entering = false -- the game was entered, and the loading screen is still there
local greeting = 0     -- until then what is ready already is shown: recipes and bags can be told a little late
local armed            -- the moment the next look is set for
local lookAtCooldowns
function lookAtCooldowns()
	if not (db and S.ready() and next(S.timed)) then return end
	local changed, again = S.readCooldowns()
	if again then soon("cooldownsAgain", 4, lookAtCooldowns) end
	for _, row in ipairs(since and S.forScreen(since, now() < greeting) or {}) do -- before S.due, which forgets the ends
		if db.enabled and db.cooldownScreen then whenCalm(ns.UI.toast, row) end
	end
	for _, row in ipairs(S.due()) do
		changed = true
		if db.enabled and db.cooldown then
			say(ns.Describe.icon(S.recipeIcon(row.spell)) .. "|cffffd100" .. S.recipeName(row.spell) .. "|r: " .. (row.inBags > 0
				and L("bekleme süresi doldu, malzemen de var.", "its cooldown is over and you have the materials.")
				or L("bekleme süresi doldu, malzemen bankada.", "its cooldown is over and the materials are in your bank.")))
		end
	end
	local at = S.nextReady()
	if at and at ~= armed then
		armed = at
		C_Timer.After(math.max(at - C.serverTime(), 0) + 1, function()
			if armed ~= at then return end
			armed = nil
			soon("cooldowns", 0, lookAtCooldowns)
			soon("cooldownsUI", 0, refreshUI) -- "1 min left" is "ready" now, also where nothing else changed
		end)
	end
	if changed then refreshUI() end
end

local function greet()
	if not entering then return end
	entering, greeting = false, now() + 60
	S.refreshProfs()
	lookAtCooldowns()
end

-- ---------------------------------------------------------------------------------------------
-- Slash commands

local function describeItem(item)
	local verdict = S.judge(item)
	if not verdict and S.ready() and S.untold(item) then
		Print(S.itemName(item) .. ": " .. ns.Describe.untold(item))
		return
	end
	if not verdict then
		Print(S.itemName(item) .. ": " .. L("hiçbir tarifte kullanılmıyor.", "no recipe uses it."))
		return
	end
	Print(S.itemName(item) .. ": " .. ns.Describe.headline(verdict))
	local lines = ns.Describe.lines(verdict, item, true)
	for i = 1, #lines do Print("  " .. lines[i].left .. (lines[i].right and ("  " .. lines[i].right) or "")) end
end

-- Retail: what the game tells about the recipes of a branch, for a report from the user's screen.
local function debugBranch(line)
	local n, slots, texts, kinds = 0, 0, 0, {}
	for _, spell in ipairs(ns.Planner.recipesOf(ns.Recipes, line)) do
		local kind, text = C.recipeSource(spell)
		n = n + 1
		if C.recipeSlots(spell) then slots = slots + 1 end
		if text then texts = texts + 1 end
		if kind then kinds[kind] = (kinds[kind] or 0) + 1 end
	end
	local out = {}
	for kind = 0, 20 do if kinds[kind] then out[#out + 1] = kind .. "=" .. kinds[kind] end end
	return ", schematics " .. slots .. "/" .. n .. ", source texts " .. texts .. ", kinds " .. (out[1] and table.concat(out, " ") or "-")
end

local function debugReport()
	local n = 0
	for _ in pairs(ns.Recipes or {}) do n = n + 1 end
	Print("v" .. ns.VERSION .. ", project " .. tostring(WOW_PROJECT_ID) .. ", data " ..
		tostring(ns.DATA and ns.DATA.built) .. ", recipes " .. n .. ", tooltip hook " .. tostring(Core.tooltipHook))
	Print("API: C_TradeSkillUI.GetRecipeInfo " .. tostring(C_TradeSkillUI ~= nil and C_TradeSkillUI.GetRecipeInfo ~= nil) ..
		", GetProfessions " .. tostring(GetProfessions ~= nil) .. ", C_Item.GetItemCount " ..
		tostring(C_Item ~= nil and C_Item.GetItemCount ~= nil) .. ", C_Container " .. tostring(C_Container ~= nil) ..
		", prices from " .. tostring(C.priceAddon()))
	local any = false
	for prof, p in pairs(S.given) do -- Retail
		any = true
		Print("  " .. ns.profName(prof, p.name) .. " [" .. prof .. "]: the game says " .. p.rank .. "/" .. p.max .. " " .. tostring(p.branch) ..
			"; its branches " .. (S.told[prof] and "from the game" or S.unread[prof] and "not told yet" or "as saved, or without recipes"))
	end
	for line, p in pairs(S.profs) do if p.learned ~= false then
		any = true
		local known, total = 0, 0
		for spell, r in pairs(ns.Recipes or {}) do
			if r[1] == line then
				total = total + 1
				if C.recipeKnown(spell) then known = known + 1 end
			end
		end
		Print("  " .. ns.profName(line, p.name) .. " [" .. line .. "] " .. p.rank .. "/" .. p.max ..
			", known recipes " .. known .. "/" .. total .. (C.isRetail and debugBranch(line) or ""))
	end end
	if not any then Print("  " .. L("meslek bulunamadı.", "no professions found.")) end
	for _, row in ipairs(S.cooldowns()) do -- what the game says by itself, and what the addon makes of it
		for _, spell in ipairs(row.spells) do
			local t = S.timed[spell]
			local byRecipe, bySpell = C.cooldownLeft(spell, t.item)
			local function left(v) return v and math.floor(v) .. " s" or "-" end
			Print("  " .. S.recipeName(spell) .. " [" .. spell .. "]: recipe " .. left(byRecipe) .. ", " .. (t.item and "item " or "spell ") ..
				left(bySpell) .. ", window " .. tostring(C.windowShows(t.line, S.profs[t.line] and S.profs[t.line].name)) ..
				"; " .. P.stripEscapes(ns.Describe.ready(S.readyAt(spell))))
		end
	end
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
	elseif cmd == "minimap" then
		ns.UI.showMinimap(not db.minimap)
		Print(db.minimap and L("Minimap düğmesi gösteriliyor.", "The minimap button is shown.")
			or L("Minimap düğmesi gizlendi.", "The minimap button is hidden."))
		refreshUI()
	elseif cmd == "trainer" and not C.isRetail then
		toggleOption("trainer", "Rotada öğrenilecek tarifler (eğitmen, satıcı)", "Recipes to learn in routes (trainer, vendor)")
	elseif cmd == "track" and ns.Tracker then
		local line = ns.UI.track()
		Print(line and L("Rotanın malzemeleri ekranda: ", "The route's materials are on the screen: ") .. ns.profName(line, S.profs[line].name)
			or L("Ekranda takip edilen rota yok.", "No route is tracked on the screen."))
	elseif cmd == "cd" and next(S.timed) then
		ns.UI.toggle(ns.UI.COOLDOWNS)
	elseif cmd == "check" then
		local item = P.itemID(rest)
		if item then describeItem(item) else Print(L("Kullanım: /rf check <eşya bağlantısı ya da kimliği>", "Usage: /rf check <item link or id>")) end
	elseif cmd == "debug" then
		debugReport()
	elseif cmd == "help" or cmd == "?" then
		Print("/rf - " .. (C.isRetail and L("pencere: malzemeler, tarifler, ayarlar", "the window: materials, recipes, settings")
			or L("pencere: malzemeler, rota, tarifler, süreler, ayarlar", "the window: materials, route, recipes, cooldowns, settings")))
		if ns.Tracker then Print("/rf track - " .. L("rotanın malzemelerini ekranda tut / bırak", "keep the route's materials on the screen / stop")) end
		if next(S.timed) then Print("/rf cd - " .. L("bekleme süreli tarifler, bütün karakterlerin", "recipes with a cooldown, of all your characters")) end
		Print("/rf check <item> - " .. L("bir eşyanın hükmü", "verdict for an item"))
		Print("/rf loot | all | tip" .. (C.isRetail and "" or " | trainer") .. " - " .. L("seçenekleri aç/kapat", "toggle options"))
		Print("/rf minimap - " .. L("minimap düğmesini gizle / göster", "hide / show the minimap button"))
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
		Print(L("Bu sürüm yalnızca WoW Forever ve Retail için veri içeriyor.", "This version only ships data for WoW Forever and Retail."))
		return
	end
	S.init()
	S.refreshProfs()
	if ns.UI and ns.UI.buildMinimap then ns.UI.buildMinimap() end
	if ns.Tracker then ns.Tracker.init() end
	if ns.Tooltip and ns.Tooltip.install then Core.tooltipHook = ns.Tooltip.install() end
	-- Ctrl + click on a material: the Recipes page, searching for it; Ctrl + right click: the route of its profession
	-- (on Retail, where there is none, the same as a left one).
	Core.clickHook = C.hookItemClick(function(link)
		if not (db and db.enabled and db.click and C.onlyCtrl() and S.ready()) then return end
		local item = S.lowest(C.linkItem(link))
		if item and S.uses[item] and ns.UI and ns.UI.showMaterial then
			ns.UI.showMaterial(item, not C.isRetail and C.mouseButton() == "RightButton")
		end
	end)

	-- Skill lines change with every weapon skill point too: routes are planned again only when a profession changed,
	-- or the recipes you know may have.
	local relearn, toRead = false, false
	local function profsChanged(learned)
		relearn = relearn or learned
		soon("profs", 0.3, function()
			local changed = S.refreshProfs()
			if not (changed or relearn) then return end
			if C.isRetail and relearn then S.forgetTexts(true) end
			relearn = false
			C.forgetKnown()
			S.forgetPrices() -- and with them the routes: what you can make yourself has its own price
			if changed then said = {} end
			refreshUI()
			if toRead then
				toRead = false
				S.readRecipes()
			end
		end)
	end
	local function learned()
		profsChanged(true)
		soon("cooldowns", 1, lookAtCooldowns)
	end
	on("SKILL_LINES_CHANGED", function() profsChanged(false) end)
	on("PLAYER_ENTERING_WORLD", learned)
	on("NEW_RECIPE_LEARNED", function(spell)
		S.learnedRecipe(spell)
		learned()
	end)
	on("SPELLS_CHANGED", learned)
	local shown = false -- the profession window was opened, and its list has not come yet
	on("TRADE_SKILL_SHOW", function()
		if C.isRetail and C.othersCrafts() then return end
		shown = true
		learned()
	end)
	-- Retail: the skills of the branches and the recipes can come after the login, at the latest with that list.
	if C.isRetail then
		on("TRADE_SKILL_LIST_UPDATE", function()
			if C.othersCrafts() then return end
			local first = shown or S.unsaved(C.openProfession())
			shown, toRead = false, toRead or first
			profsChanged(first or next(S.unread) ~= nil)
		end)
	end
	if next(S.timed) then -- not on Retail, which has a handler of its own for this event: `on` keeps one for each
		on("TRADE_SKILL_LIST_UPDATE", function() soon("cooldowns", 0.5, lookAtCooldowns) end)
		on("PLAYER_ENTERING_WORLD", function(login) -- login: not after a /reload or a change of zone
			learned()
			since = since or C.serverTime()
			if login ~= true then return end
			entering = true
			C_Timer.After(15, function()
				greet() -- should the loading screen not have said that it is gone
				lookAtCooldowns() -- else once more, for what the game told late
			end)
		end)
		on("LOADING_SCREEN_DISABLED", function() if entering then C_Timer.After(3, greet) end end)
		on("UNIT_SPELLCAST_SUCCEEDED", function(_, _, spell)
			if S.startCooldown(spell) then soon("cooldowns", 1.5, lookAtCooldowns) end
		end, "player")
	end
	for show, hide in pairs({ MAIL_SHOW = "MAIL_CLOSED", TRADE_SHOW = "TRADE_CLOSED", MERCHANT_SHOW = "MERCHANT_CLOSED" }) do
		on(show, function() busy[show] = true end)
		on(hide, function() soon("busy" .. show, 0.5, function() busy[show] = nil end) end) -- after its last bag update
	end

	on("BAG_UPDATE_DELAYED", function()
		S.forgetHeld()
		soon("bags", 0.2, function()
			lookAtBags()
			S.lookAtPlans()
			lookAtCooldowns()
			refreshUI()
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
	-- New prices: Auctionator says so after a scan, the others have theirs when the auction house closes.
	local function newPrices()
		soon("prices", 1, function()
			S.forgetPrices()
			refreshUI()
		end)
	end
	C.onPrices(newPrices)
	on("AUCTION_HOUSE_CLOSED", newPrices)
	on("AUCTION_HOUSE_SHOW", function() soon("auction", 0, refreshUI) end) -- clicks on materials and a button do more there
	on("PLAYER_REGEN_ENABLED", flushQueue)
	on("MODIFIER_STATE_CHANGED", function(key) ns.Tooltip.shift(key) end)
	-- Names arrive one by one: the texts are made again once, for all that came in half a second.
	local function nameCame(_, success)
		if success == false then return end
		soon("names", 0.5, function()
			S.forgetTexts()
			refreshUI()
		end)
	end
	on("GET_ITEM_INFO_RECEIVED", nameCame)
	if C.isRetail then on("ITEM_DATA_LOAD_RESULT", nameCame) end -- what C.itemName asks for is answered by this one
	on("ZONE_CHANGED_NEW_AREA", function() soon("zone", 0.5, refreshUI) end)
	soon("bags", 1, lookAtBags) -- first look only sets the baseline
end)

_G[ADDON .. "_Toggle"] = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end

_G[ADDON .. "_OnAddonCompartmentClick"] = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end
