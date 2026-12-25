local ADDON, ns = ...

-- The materials of one profession's route on the screen, like the game's list of a tracked recipe and in its look: what to
-- craft now, and what of each material you hold of what the route takes, up to your next skill cap. The Track button of the
-- Route page and /rf track start and stop it; each character has its own (S.track). A click on a material does what it does
-- in the window: at the auction house it searches for it. Moved and set in the game's Edit Mode (EditMode.lua). WoW Forever
-- only, as the routes. A plain frame: nothing here is restricted in combat.
local Tracker = {}
ns.Tracker = Tracker

local L, T = ns.L, ns.T
local C, S = ns.Compat, ns.State

local W, HEAD, LINE = 260, 26, 18 -- as wide as the game's tracker
local MOST = 10 -- materials; the rest is in the shopping list
local HEADER, CHECK = "UI-QuestTracker-Secondary-Objective-Header", "ui-questtracker-tracker-check"
local GOLD, PLAIN, BRIGHT, DONE = { 0.75, 0.61, 0 }, { 0.8, 0.8, 0.8 }, { 1, 1, 1 }, { 0.6, 0.6, 0.6 } -- the game's tracker's
local EXAMPLE = { { 2835, 12, 40 }, { 2840, 3, 25 }, { 2589, 20, 20 } } -- Rough Stone, Copper Bar, Linen Cloth

local frame, holder
local lines = {}

local function hasAtlas(name) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil end

local function hideTip() GameTooltip:Hide() end
local function tell(owner, title, ...)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(title, 1, 0.82, 0)
	for _, s in ipairs({ ... }) do GameTooltip:AddLine(T(s), 0.25, 1, 0.25, true) end
	GameTooltip:Show()
end

-- One line: a picture, a text, and what it does.
local function lineAt(i)
	local b = lines[i]
	if b then return b end
	b = CreateFrame("Button", nil, frame)
	b:SetSize(W, LINE)
	b:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -HEAD - 4 - (i - 1) * LINE)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(14, 14)
	b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
	b.text = b:CreateFontString(nil, "ARTWORK")
	b.text:SetFontObject(ObjectiveTrackerLineFont or GameFontHighlightSmall)
	b.text:SetJustifyH("LEFT")
	b.text:SetWordWrap(false)
	b.text:SetWidth(W - 32)
	b.text:SetPoint("LEFT", b, "LEFT", 28, 0)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnEnter", function(self)
		self.text:SetTextColor(BRIGHT[1], BRIGHT[2], BRIGHT[3])
		if self.tip then self.tip(self) end
	end)
	b:SetScript("OnLeave", function(self)
		self.text:SetTextColor(self.color[1], self.color[2], self.color[3])
		hideTip()
	end)
	b:SetScript("OnClick", function(self, mouse) if self.click then self.click(mouse) end end)
	lines[i] = b
	return b
end

local function build()
	holder = CreateFrame("Frame", nil, UIParent) -- hidden and shown by "when to show" (EditMode.lua)
	holder:SetAllPoints(UIParent)
	frame = CreateFrame("Frame", "ReagentForeverTracker", holder)
	frame:SetSize(W, HEAD)
	frame:SetFrameStrata("LOW")
	frame:SetClampedToScreen(true)
	frame:Hide()
	Tracker.frame, Tracker.holder, Tracker.lines = frame, holder, lines

	local head = CreateFrame("Button", nil, frame)
	head:SetSize(W, HEAD)
	head:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	if hasAtlas(HEADER) then
		local back = head:CreateTexture(nil, "BACKGROUND")
		back:SetAtlas(HEADER, true)
		back:SetPoint("CENTER", head, "CENTER", 0, 0)
	end
	head.text = head:CreateFontString(nil, "ARTWORK")
	head.text:SetFontObject(ObjectiveTrackerHeaderFont or GameFontNormal)
	head.text:SetJustifyH("LEFT")
	head.text:SetWordWrap(false)
	head.text:SetWidth(W - 14)
	head.text:SetPoint("LEFT", head, "LEFT", 7, 0)
	head:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	head:SetScript("OnEnter", function(self)
		tell(self, self.text:GetText(), L("Tıkla: rotası", "Click: its route"), L("Sağ tık: takibi bırak", "Right click: stop tracking"),
			L("Yeri ve boyutu: Esc > Düzen Modu", "Its place and size: Esc > Edit Mode"))
	end)
	head:SetScript("OnLeave", hideTip)
	head:SetScript("OnClick", function(_, mouse)
		hideTip()
		local line = S.tracked()
		if not line then return end
		if mouse == "RightButton" then Tracker.toggle(line) else ns.UI.show(line) end
	end)
	Tracker.head = head

	Tracker.shop = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	Tracker.shop:SetSize(120, 22)
	Tracker.shop:SetText(T(L("Alışveriş yap", "Shop now")))
	Tracker.shop:SetScript("OnClick", function() ns.UI.shopNow(S.tracked()) end)
	Tracker.shop:SetScript("OnEnter", function(self)
		tell(self, T(L("Alışveriş yap", "Shop now")), L("Eksiklerin hepsini Auctionator'da tek seferde arar.", "Searches Auctionator for all that is missing at once."))
	end)
	Tracker.shop:SetScript("OnLeave", hideTip)
	Tracker.shop:Hide()
end

-- { icon or atlas, text, color, click(mouse), tip(owner) }
local function fill(b, d)
	if d.atlas then
		b.icon:SetAtlas(d.atlas)
	else
		b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		b.icon:SetTexture(d.icon)
	end
	b.text:SetText(d.text)
	b.color, b.click, b.tip, b.item = d.color, d.click, d.tip, d.item
	b.text:SetTextColor(d.color[1], d.color[2], d.color[3])
	b:Show()
end

local function material(row, dead) -- dead: the example, which does nothing
	local done = row.have >= row.need
	return { icon = C.itemIcon(row.item), atlas = done and hasAtlas(CHECK) and CHECK or nil, color = done and DONE or PLAIN, item = row.item,
		text = row.have .. "/" .. row.need .. " " .. S.itemName(row.item),
		click = not dead and function(mouse) ns.UI.clickMaterial(row.item, mouse, true) end or nil,
		tip = not dead and function(owner) ns.UI.materialTip(owner, row.item, true) end or nil }
end

-- What to craft now, or to learn first.
local function nextStep(step)
	local learn = step.learn
	return { icon = S.recipeIcon(step.spell), color = GOLD,
		text = T(learn and L("Öğren: ", "Learn: ") or L("Üret: ", "Craft: ")) .. S.recipeName(step.spell) .. (learn and "" or " x" .. step.crafts),
		click = function(mouse)
			if mouse ~= "RightButton" and not learn then return ns.UI.openRecipe(step.spell) end
			ns.UI.show(S.tracked(), { spell = step.spell })
		end,
		tip = function(owner) ns.UI.recipeTip(owner, step.spell, learn) end }
end

local function content(t)
	local out = {}
	if not t then
		for i, e in ipairs(EXAMPLE) do out[i] = material({ item = e[1], have = e[2], need = e[3] }, true) end
		return T(L("Rotanın malzemeleri", "Your route's materials")), out
	end
	local function openRoute() ns.UI.show(t.line) end
	if t.train then
		out[1] = { icon = C.NO_ICON, color = GOLD, text = T(L("Önce sonraki kademeyi öğren", "Learn the next rank first")), click = openRoute }
	end
	if t.step then out[#out + 1] = nextStep(t.step) end
	for i = 1, math.min(#t.rows, #t.rows == MOST + 1 and MOST + 1 or MOST) do out[#out + 1] = material(t.rows[i]) end
	if #t.rows > MOST + 1 then
		local more = #t.rows - MOST
		out[#out + 1] = { icon = C.NO_ICON, color = DONE, text = T(L(more .. " malzeme daha", more .. " more materials")),
			click = function() ns.UI.show(t.line, { shop = t.line, to = nil }) end }
	end
	local p = S.profs[t.line]
	return ns.profName(t.line, p and p.name) .. "  " .. t.from .. " > " .. t.to, out
end

function Tracker.refresh()
	if not frame then return end
	local editing = ns.EditMode and ns.EditMode.isEditing()
	local t = S.tracking()
	if not (t or editing) then return frame:Hide() end
	local title, rows = content(t)
	Tracker.head.text:SetText(title)
	for i, d in ipairs(rows) do fill(lineAt(i), d) end
	for i = #rows + 1, #lines do lines[i]:Hide() end
	local height = HEAD + 4 + #rows * LINE
	local shop = t and C.canSearch() and C.auctionOpen() and ns.UI.anyToBuy(t.line) and true or false
	Tracker.shop:SetShown(shop)
	if shop then
		Tracker.shop:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -height - 4)
		height = height + 28
	end
	frame:SetHeight(height)
	frame:Show()
end

-- Starts tracking the profession's route; the one that is tracked: stops.
function Tracker.toggle(line)
	if S.tracked() == line then line = nil end
	S.track(line)
	ns.UI.refresh()
end

-- At login, once
function Tracker.init()
	if frame then return end
	build()
	if ns.EditMode then ns.EditMode.init(frame, holder) end
	Tracker.refresh()
end
