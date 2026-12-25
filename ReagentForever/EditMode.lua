local ADDON, ns = ...

-- The game's Edit Mode for the list on the screen (Tracker.lua), through LibEditMode in libs\LibEditMode (its own licence):
-- a box with the addon's name, a place for each Edit Mode layout, the magnets of Snap.lua, when to show, a size, and a
-- button to the route. Without Edit Mode, or if the library fails, the list stands where it was last. A plain frame:
-- nothing here is protected in a fight.
--
-- The list hangs in a holder as big as the screen. "When to show" hides the holder, so whether the list itself is shown goes
-- on meaning that something is tracked.
local EditMode = {}
ns.EditMode = EditMode

local L, T = ns.L, ns.T

local lem             -- the library, once the box is in Edit Mode
local frame, holder
local editing, fighting = false, false
local waiting = false -- the dialog is to be filled again

local DEFAULT = { "TOPLEFT", 250, -240 } -- to the right of the party frames
local WHEN = { { "always", "Her zaman", "Always" }, { "peace", "Savaş dışında", "Out of a fight" },
	{ "outside", "Zindan ve baskın dışında", "Outside dungeons and raids" } }

local function db() return ns.Core.db() end

function EditMode.isEditing() return editing end

-- ---------------------------------------------------------------------------------------------
-- Places: { point, x, y } in UIParent's units, whatever the list's size. db.trackPlaces[layout], and db.trackPlace for a
-- layout that has none.

local function layoutName()
	if not (lem and lem.GetActiveLayoutName) then return nil end
	local ok, name = pcall(lem.GetActiveLayoutName, lem)
	return ok and type(name) == "string" and name or nil
end

local function places()
	if type(db().trackPlaces) ~= "table" then db().trackPlaces = {} end
	return db().trackPlaces
end

local function scale() return math.max(0.5, math.min(1.5, tonumber(db().trackScale) or 1)) end

local reset = { point = DEFAULT[1], x = DEFAULT[2], y = DEFAULT[3] } -- where the library's Reset Position puts it
function EditMode.place()
	if not frame then return end
	local s = scale()
	local p = places()[layoutName() or ""] or db().trackPlace or DEFAULT
	frame:SetScale(s)
	reset.x, reset.y = DEFAULT[2] / s, DEFAULT[3] / s
	frame:ClearAllPoints()
	frame:SetPoint(p[1], UIParent, p[1], p[2] / s, p[3] / s)
end

-- Saves where the list is now, hung by its top: it grows downwards. By the side of the screen it is nearest to.
local function savePlace()
	local s = frame:GetScale() or 1
	local l, r, t = frame:GetLeft(), frame:GetRight(), frame:GetTop()
	if not (l and r and t) then return end
	l, r, t = l * s, r * s, t * s
	local w, h = UIParent:GetSize()
	local middle = (l + r) / 2 - w / 2
	local p = { "TOP", middle, t - h }
	if l < w - r and l < math.abs(middle) then
		p[1], p[2] = "TOPLEFT", l
	elseif w - r < math.abs(middle) then
		p[1], p[2] = "TOPRIGHT", r - w
	end
	local layout = layoutName()
	if layout then places()[layout] = p end
	if not layout or not db().trackPlace then db().trackPlace = p end
	EditMode.place()
end

-- ---------------------------------------------------------------------------------------------
-- When to show

local function insideInstance()
	local ok, inside, kind = pcall(IsInInstance)
	return ok and inside == true and (kind == "party" or kind == "raid")
end

function EditMode.updateShown()
	if not holder then return end
	local when = db().trackWhen
	holder:SetShown(editing or not (when == "peace" and fighting or when == "outside" and insideInstance()))
end

-- ---------------------------------------------------------------------------------------------
-- Edit Mode

-- The dialog reads the list again: not while the mouse is down, or the slider is built anew under the player's hand
local function refreshDialog()
	if waiting then return end
	waiting = true
	local function try()
		if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then return C_Timer.After(0.1, try) end
		waiting = false
		pcall(lem.RefreshFrameSettings, lem, frame)
	end
	C_Timer.After(0, try)
end

local function percent(v)
	v = math.floor((tonumber(v) or 0) + 0.5)
	return L("%" .. v, v .. "%")
end

local function setEditing(on) -- an example stands in the box while nothing is tracked
	editing = on
	ns.Tracker.refresh()
	EditMode.updateShown()
end

local function copyPlace(name, source)
	local all = places()
	local from = all[source or layoutName() or ""]
	if type(name) ~= "string" or all[name] or not from then return end -- (the library can name an old layout here)
	all[name] = { from[1], from[2], from[3] }
end

local function tenths(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end

local function hook()
	local lib = ns.LibEditMode
	if not (lib and lib.AddFrame and lib.SettingType and EditModeManagerFrame and ns.Snap) then return end
	lem = lib
	frame.editModeName = "Reagent Forever"
	lem:AddFrame(frame, savePlace, reset)
	ns.Snap.attach(lem, frame)
	local values = {}
	for i, w in ipairs(WHEN) do values[i] = { value = w[1], text = T(L(w[2], w[3])) } end
	lem:AddFrameSettings(frame, {
		{
			kind = lem.SettingType.Dropdown, name = T(L("Ne zaman görünsün", "When to show")), default = "always", values = values,
			desc = T(L("Takip edilen bir meslek varsa. Düzen Modu'nda her zaman görünür.", "While a profession is tracked. In Edit Mode it always shows.")),
			get = function() return db().trackWhen or "always" end,
			set = function(_, v)
				db().trackWhen = v
				EditMode.updateShown()
			end,
		},
		{
			kind = lem.SettingType.Slider, name = T(L("Boyut", "Size")), default = 100, minValue = 50, maxValue = 150, valueStep = 5,
			formatter = percent,
			get = function() return math.floor(scale() * 100 + 0.5) end,
			set = function(_, v)
				db().trackScale = (tonumber(v) or 100) / 100
				EditMode.place()
				refreshDialog()
			end,
		},
	})
	lem:AddFrameSettingsButtons(frame, { { text = T(L("Rota sayfasını aç", "Open the Route page")), click = function() ns.UI.show(ns.State.tracked()) end } })
	lem:RegisterCallback("enter", function() setEditing(true) end)
	lem:RegisterCallback("exit", function() setEditing(false) end)
	lem:RegisterCallback("layout", EditMode.place)
	lem:RegisterCallback("create", function(name, _, source) copyPlace(name, source) end)
	lem:RegisterCallback("rename", function(old, new)
		local all = places()
		all[new], all[old] = all[old], nil
	end)
	lem:RegisterCallback("delete", function(name) places()[name] = nil end)
	-- The library looks at the number of the layout in use only: a new one may take the number of the last one
	EventRegistry:RegisterFrameEventAndCallback("EDIT_MODE_LAYOUTS_UPDATED", function() C_Timer.After(0, EditMode.place) end, EditMode)
	-- A number typed in its X or Y box in a fight moves the list but is not saved: back to its place
	hooksecurefunc(lem.internal, "MoveParentToPoint", function(_, box)
		if box.parent == frame and InCombatLockdown() then EditMode.place() end
	end)
	-- Its X and Y boxes show raw numbers (-3.0517578125e-05)
	if lem.internal.dialog and lem.internal.dialog.Coords then
		hooksecurefunc(lem.internal.dialog.Coords, "Update", function(coords)
			for _, box in ipairs({ coords.XEditBox, coords.YEditBox }) do
				box.value = tenths(box.value)
				box:SetText(box.value)
			end
		end)
	end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		fighting = true
	elseif event == "PLAYER_REGEN_ENABLED" then
		fighting = false
	else
		fighting = InCombatLockdown() == true
	end
	EditMode.updateShown()
end)

-- At login, with the list and its holder
function EditMode.init(list, parent)
	frame, holder = list, parent
	fighting = InCombatLockdown() == true
	local ok, err = pcall(hook)
	if not ok then
		lem = nil
		ns.Core.log("ERROR (Edit Mode): " .. tostring(err))
	end
	EditMode.place()
	EditMode.updateShown()
	for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
		pcall(events.RegisterEvent, events, event)
	end
end
