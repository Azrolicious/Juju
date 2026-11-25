-- Juju emote ring: a small Juju button on the edge of your portrait.
--
-- Click it and up to six emote buttons fan out around it, away from the
-- portrait. Click one to do that emote (aimed at your target, if you have
-- one). The ring closes again after an emote, with Escape, or with a click
-- anywhere else.
--
--   * Right-click a button in the ring to choose which emote goes there.
--   * Right-click the Juju button to choose all six at once.
--   * Drag the Juju button to slide it round the portrait.
--
-- The buttons are Blizzard's own round minimap-button parts. Shown while
-- "Emote ring by your portrait" is ticked and troll speech is on.

local _, ns = ...

local cos, sin, rad, deg, atan2 = math.cos, math.sin, math.rad, math.deg, math.atan2
local max, floor = math.max, math.floor

local SLOTS = 6
ns.RING_SLOTS = SLOTS

local SIZE = 31            -- a minimap-style round button
local GAP = 2              -- between neighbouring buttons in the ring
local AROUND = 36          -- portrait centre to the Juju button
local SPREAD = 180         -- how far round the ring fans, in degrees
local SMALLEST_RADIUS = 46 -- Juju button to the ring

local BUTTON_ICON = "Interface\\Icons\\Racial_Troll_Berserk"
local OWN_ICON = "Interface\\Icons\\INV_Misc_Note_01"   -- your own emotes

---------------------------------------------------------------------------
-- Geometry, kept apart so it can be checked on its own
---------------------------------------------------------------------------

-- Where the Juju button sits, from the middle of the portrait: angle in
-- degrees, 0 to the right, 90 straight up.
function ns.RingButtonOffset(angle)
	return AROUND * cos(rad(angle)), AROUND * sin(rad(angle))
end

-- How far the ring sits from the Juju button, so that count buttons
-- spread over SPREAD degrees do not overlap.
function ns.RingRadius(count)
	if count < 2 then
		return SMALLEST_RADIUS
	end
	local step = rad(SPREAD / (count - 1))
	return max(SMALLEST_RADIUS, (SIZE + GAP) / (2 * sin(step / 2)))
end

-- The angles of count buttons fanned round direction, in order from one
-- side to the other.
function ns.RingAngles(count, direction)
	if count == 1 then
		return { direction }
	end
	local angles = {}
	local step = SPREAD / (count - 1)
	for index = 1, count do
		angles[index] = direction + SPREAD / 2 - step * (index - 1)
	end
	return angles
end

-- The angle from (x, y) to (toX, toY), in degrees between 0 and 360.
local function angleTo(x, y, toX, toY)
	return (deg(atan2(toY - y, toX - x)) + 360) % 360
end
ns.RingAngleTo = angleTo

---------------------------------------------------------------------------
-- What is in the ring
---------------------------------------------------------------------------

-- The emote in each slot, "" for an empty one.
local function slots()
	return ns.db.ringSlots
end

-- The emotes on show, in slot order: empty slots and emotes that no longer
-- exist (one of yours you removed) are skipped.
function ns.RingEmotes()
	local shown = {}
	for index = 1, SLOTS do
		local key = slots()[index]
		if type(key) == "string" and key ~= "" and ns.FindEmote(key) then
			shown[#shown + 1] = { slot = index, emote = key }
		end
	end
	return shown
end

-- SetRingSlot(3, "teef"), or SetRingSlot(3, "") to empty it.
function ns.SetRingSlot(index, key)
	if type(index) ~= "number" or index < 1 or index > SLOTS then
		return false
	end
	if key ~= "" and not ns.FindEmote(key) then
		return false
	end
	slots()[index] = key
	if ns.RefreshRing then
		ns.RefreshRing()
	end
	return true
end

local function iconOf(key)
	local emote = ns.Lexicon.emotes[key]
	return emote and emote.icon or OWN_ICON
end

---------------------------------------------------------------------------
-- The buttons
---------------------------------------------------------------------------

local button      -- the Juju button on the portrait
local ring        -- holds the emote buttons
local ringButtons = {}
local portrait

-- A round button made of the same parts as the game's minimap buttons.
local function roundButton(name, parent, icon)
	local made = CreateFrame("Button", name, parent)
	made:SetSize(SIZE, SIZE)
	made:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	made:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = made:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("TOPLEFT", 7, -5)

	local art = made:CreateTexture(nil, "ARTWORK")
	art:SetSize(17, 17)
	art:SetPoint("TOPLEFT", 7, -6)
	art:SetTexture(icon)
	-- Round off the square icon, the way the game rounds portraits.
	if made.CreateMaskTexture and art.AddMaskTexture then
		local mask = made:CreateMaskTexture()
		mask:SetAllPoints(art)
		mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		art:AddMaskTexture(mask)
	end

	local border = made:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")

	made.Icon = art
	return made
end

local function readable(value)
	return type(value) == "string" and not (issecretvalue and issecretvalue(value))
end

local function currentTarget()
	local ok, name = pcall(function()
		if UnitExists("target") and not UnitIsUnit("target", "player") then
			return UnitName("target")
		end
	end)
	return ok and readable(name) and name or nil
end

local function playerName()
	local ok, name = pcall(UnitName, "player")
	return ok and readable(name) and name or "You"
end

local function closeRing()
	if ring then
		ring:Hide()
	end
end

---------------------------------------------------------------------------
-- Choosing the emotes: Blizzard's own right-click menus
---------------------------------------------------------------------------

local function emoteLabel(key)
	return ns.IsOwnEmote(key) and ("|cff3fbfaf/" .. key .. "|r") or ("/" .. key)
end

-- One radio button per emote, and one for an empty slot.
local function addChoices(description, index)
	local function isSelected(key)
		return slots()[index] == key
	end
	local function setSelected(key)
		ns.SetRingSlot(index, key)
	end
	for _, key in ipairs(ns.EmoteNames()) do
		description:CreateRadio(emoteLabel(key), isSelected, setSelected, key)
	end
	description:CreateRadio("Empty", isSelected, setSelected, "")
end

local function slotTitle(index)
	local key = slots()[index]
	if key == "" or not ns.FindEmote(key) then
		return "Slot " .. index .. ": empty"
	end
	return "Slot " .. index .. ": " .. emoteLabel(key)
end

local function hasMenus()
	return MenuUtil ~= nil and MenuUtil.CreateContextMenu ~= nil
end

-- Right-click on a ring button: what goes in this slot.
local function slotMenu(owner, index)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle(slotTitle(index))
		addChoices(root, index)
	end)
end

-- Right-click on the Juju button: all six slots, and the way out.
local function ringMenu(owner)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle("Juju emote ring")
		for index = 1, SLOTS do
			addChoices(root:CreateButton(slotTitle(index)), index)
		end
		root:CreateDivider()
		root:CreateButton("Open the Emotes page", function()
			ns.OpenBox(nil, "emotes")
		end)
		root:CreateButton("Hide this button", function()
			ns.SetRingShown(false)
		end)
	end)
end

-- Without the menus (an old client), right-click moves a slot on to the
-- next emote instead.
local function nextEmote(index)
	local names = ns.EmoteNames()
	local current = slots()[index]
	for position, key in ipairs(names) do
		if key == current then
			ns.SetRingSlot(index, names[position % #names + 1])
			return
		end
	end
	ns.SetRingSlot(index, names[1])
end

---------------------------------------------------------------------------
-- Laying out the ring
---------------------------------------------------------------------------

-- Which way the ring fans out: away from the portrait, unless that would
-- run off the screen, in which case towards the middle of the screen.
local function fanDirection(count)
	local direction = ns.db.ringAngle
	local ok, x, y = pcall(button.GetCenter, button)
	if not ok or not x or not y then
		return direction
	end
	local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
	x, y = x * scale, y * scale
	local reach = (ns.RingRadius(count) + SIZE) * scale
	local width, height = UIParent:GetWidth(), UIParent:GetHeight()
	local edgeX = x + reach * cos(rad(direction))
	local edgeY = y + reach * sin(rad(direction))
	if edgeX < 0 or edgeX > width or edgeY < 0 or edgeY > height then
		return angleTo(x, y, width / 2, height / 2)
	end
	return direction
end

local function showSlotTooltip(self)
	local key = self.emote
	if not key then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(emoteLabel(key))
	GameTooltip:AddLine(playerName() .. " " .. (ns.EmoteText(key, currentTarget()) or ""), 1, 1, 1, true)
	GameTooltip:AddLine(hasMenus() and "Right-click to put a different emote here."
		or "Right-click for the next emote in this spot.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function ringButton(index)
	local made = ringButtons[index]
	if made then
		return made
	end
	made = roundButton(nil, ring, OWN_ICON)
	made:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			if hasMenus() then
				slotMenu(self, self.slot)
			else
				nextEmote(self.slot)
				if self:IsMouseOver() then
					showSlotTooltip(self)
				end
			end
		else
			ns.DoEmote(self.emote)
			closeRing()
		end
	end)
	made:SetScript("OnEnter", showSlotTooltip)
	made:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ringButtons[index] = made
	return made
end

local function layoutRing()
	local shown = ns.RingEmotes()
	local radius = ns.RingRadius(#shown)
	local angles = ns.RingAngles(#shown, fanDirection(#shown))
	for index, entry in ipairs(shown) do
		local made = ringButton(index)
		made.emote, made.slot = entry.emote, entry.slot
		made.Icon:SetTexture(iconOf(entry.emote))
		made:ClearAllPoints()
		made:SetPoint("CENTER", button, "CENTER",
			floor(radius * cos(rad(angles[index])) + 0.5), floor(radius * sin(rad(angles[index])) + 0.5))
		made:Show()
	end
	for index = #shown + 1, #ringButtons do
		ringButtons[index]:Hide()
		ringButtons[index].emote = nil
	end
end

---------------------------------------------------------------------------
-- The Juju button
---------------------------------------------------------------------------

local function findPortrait()
	local frame = PlayerFrame
	local container = frame and frame.PlayerFrameContainer
	return (container and container.PlayerPortrait) or PlayerPortrait or frame
end

local function placeButton()
	button:ClearAllPoints()
	local x, y = ns.RingButtonOffset(ns.db.ringAngle)
	if portrait then
		button:SetPoint("CENTER", portrait, "CENTER", x, y)
	else
		button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 60 + x, -60 + y)
	end
end

local function showButtonTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Juju emotes")
	GameTooltip:AddLine("Click for your emote ring.", 1, 1, 1, true)
	GameTooltip:AddLine(hasMenus() and "Right-click to choose which emotes are in it."
		or "Right-click to open the Emotes page.", 1, 1, 1, true)
	GameTooltip:AddLine("Drag to move this button round your portrait.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

-- Dragging: the button follows the cursor round the edge of the portrait.
local function followCursor()
	if not portrait then
		return
	end
	local ok, centerX, centerY = pcall(portrait.GetCenter, portrait)
	if not ok or not centerX or not centerY then
		return
	end
	local cursorX, cursorY = GetCursorPosition()
	local scale = portrait:GetEffectiveScale()
	ns.db.ringAngle = floor(angleTo(centerX, centerY, cursorX / scale, cursorY / scale) + 0.5) % 360
	placeButton()
end

-- Clicking anywhere else closes the ring. A click in one of the game's
-- menus (choosing an emote for a slot) does not.
local function onGlobalMouseDown()
	if not ring:IsShown() or button:IsMouseOver() then
		return
	end
	for _, made in ipairs(ringButtons) do
		if made:IsShown() and made:IsMouseOver() then
			return
		end
	end
	local manager = Menu and Menu.GetManager and Menu.GetManager()
	if manager and manager.GetOpenMenu and manager:GetOpenMenu() then
		return
	end
	closeRing()
end

-- Built once the player frame exists (see Juju.lua, PLAYER_LOGIN).
function ns.BuildRing()
	if button or not ns.db then
		return
	end
	portrait = findPortrait()
	button = roundButton("JujuRingButton", PlayerFrame or UIParent, BUTTON_ICON)
	button:SetFrameStrata("MEDIUM")
	button:SetMovable(true)
	button:RegisterForDrag("LeftButton")

	ring = CreateFrame("Frame", "JujuRingFrame", button)
	ring:SetSize(1, 1)
	ring:SetPoint("CENTER")
	ring:SetFrameStrata("HIGH")
	ring:Hide()
	table.insert(UISpecialFrames, "JujuRingFrame") -- Escape closes it
	ring:SetScript("OnShow", function(self)
		layoutRing()
		self:RegisterEvent("GLOBAL_MOUSE_DOWN")
	end)
	ring:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
	end)
	ring:SetScript("OnEvent", onGlobalMouseDown)

	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			closeRing()
			if hasMenus() then
				ringMenu(self)
			else
				ns.OpenBox(nil, "emotes")
			end
		elseif ring:IsShown() then
			closeRing()
		else
			ring:Show()
		end
	end)
	button:SetScript("OnEnter", showButtonTooltip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	button:SetScript("OnDragStart", function(self)
		closeRing()
		GameTooltip:Hide()
		self:SetScript("OnUpdate", followCursor)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		followCursor()
	end)

	placeButton()
	ns.RefreshRing()
end

-- Shows or hides the button to match the settings, and redraws the ring.
function ns.RefreshRing()
	if not button then
		return
	end
	local wanted = ns.db.ring and ns.IsActive()
	button:SetShown(wanted)
	if not wanted then
		closeRing()
	elseif ring:IsShown() then
		layoutRing()
	end
end

function ns.SetRingShown(on)
	ns.db.ring = on and true or false
	ns.RefreshRing()
end

-- For tests: the parts of the ring.
function ns.RingParts()
	return button, ring, ringButtons
end
