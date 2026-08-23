--!strict

local Types = require(script.Parent.AppTypes)
local Topology = require(script.Parent.Topology)

type OverlayId = Types.OverlayId

local Priority: { [OverlayId]: number } = table.freeze({
	PROFILE_STATUS = 110,
	RESULTS = 100,
	NEXT_ROUND_WAIT = 95,
	RESPAWN = 90,
	ACTIVE_REPLACE = 80,
	AFK_WARNING = 75,
	FULL_BAG_OFFER = 70,
	CRAFT_PROGRESS = 60,
	SETTINGS = 55,
	INVENTORY_RECIPE = 50,
	SHOP = 40,
})

local ModalOverlays = Topology.ModalOverlays

local NonModal = table.freeze({
	PHASE_HUD = true,
})

local ClosesLower: { [OverlayId]: boolean } = table.freeze({
	PROFILE_STATUS = true,
	RESULTS = true,
	NEXT_ROUND_WAIT = true,
	ACTIVE_REPLACE = true,
})

local function blocksMatchShopPurchase(modal: OverlayId?): boolean
	return modal == "PROFILE_STATUS"
end

local function resolve(overlays: { OverlayId }): OverlayId?
	local selected: OverlayId? = nil
	local selectedPriority = -math.huge
	for _, overlay in ipairs(overlays) do
		local priority = Priority[overlay]
		if priority ~= nil and priority > selectedPriority then
			selected = overlay
			selectedPriority = priority
		end
	end
	return selected
end

return table.freeze({
	Priority = Priority,
	ModalOverlays = ModalOverlays,
	NonModal = NonModal,
	ClosesLower = ClosesLower,
	blocksMatchShopPurchase = blocksMatchShopPurchase,
	ToastSeconds = 2,
	resolve = resolve,
})
