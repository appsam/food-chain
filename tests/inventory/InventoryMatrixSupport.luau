--!strict

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Items = require(ReplicatedStorage.Shared.Config.Items)
local Types = require(ReplicatedStorage.Shared.Types)

type IngredientId = Types.IngredientId
export type Harness = InventoryModel.Harness
export type ConfirmRequest = InventoryModel.ConfirmRequest

local Support = {}
local INGREDIENTS: { IngredientId } = { "Claw", "Fang", "Venom", "Shell", "Bone", "Meat" }

function Support.expect(condition: boolean, message: string)
	if not condition then
		error("TODO9_MATRIX_EXPECTATION_FAILED:" .. message)
	end
end

function Support.equal(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(
			string.format(
				"TODO9_MATRIX_EQUAL_FAILED:%s expected=%s actual=%s",
				message,
				tostring(expected),
				tostring(actual)
			)
		)
	end
end

function Support.json(value: unknown): string
	return HttpService:JSONEncode(value)
end

function Support.pickup(
	userId: number,
	sequence: number,
	ingredientId: IngredientId,
	pickupId: string,
	now: number
): InventoryModel.PickupRequest
	return {
		userId = userId,
		roundId = 1,
		nonce = string.format("matrix-%d-%d-%s", userId, sequence, pickupId),
		clientSequence = sequence,
		now = now,
		pickupId = pickupId,
		pickupVersion = 1,
		pickupGeneration = 1,
		ingredientId = ingredientId,
	}
end

function Support.fill(harness: Harness, userId: number): number
	for slotId = 1, Items.BagSlots do
		local request = Support.pickup(
			userId,
			slotId,
			INGREDIENTS[slotId],
			string.format("MATRIX-FILL-%d-%d", userId, slotId),
			slotId
		)
		local ready = harness.preparePickup(request)
		Support.equal(ready.reason, "PICKUP_READY", "fill ready")
		Support.equal(ready.slotId, slotId, "fill ordering")
		Support.equal(
			harness.commitPickup(request, slotId).reason,
			"PICKUP_INSERTED",
			"fill commit"
		)
	end
	return Items.BagSlots + 1
end

function Support.player(harness: Harness, userId: number): InventoryModel.PlayerSnapshot
	for _, snapshot in harness.snapshot().players do
		if snapshot.userId == userId then
			return snapshot
		end
	end
	error("TODO9_MATRIX_PLAYER_MISSING")
end

function Support.offer(
	harness: Harness,
	userId: number,
	sequence: number,
	now: number
): (InventoryModel.PickupRequest, InventoryModel.PickupOffer)
	local request = Support.pickup(userId, sequence, "Wing", "MATRIX-OFFER", now)
	local result = harness.preparePickup(request)
	Support.equal(result.reason, "BAG_FULL_OFFERED", "offer result")
	if result.offer == nil then
		error("TODO9_MATRIX_OFFER_MISSING")
	end
	return request, result.offer
end

function Support.confirm(
	request: InventoryModel.PickupRequest,
	offer: InventoryModel.PickupOffer,
	sequence: number,
	now: number,
	slotId: number
): ConfirmRequest
	return {
		userId = request.userId,
		roundId = request.roundId,
		nonce = string.format("matrix-confirm-%d-%d", request.userId, sequence),
		clientSequence = sequence,
		now = now,
		pickupId = request.pickupId,
		pickupVersion = request.pickupVersion,
		pickupGeneration = request.pickupGeneration,
		ingredientId = request.ingredientId,
		offerSequence = offer.serverSequence,
		selectedSlotId = slotId,
		selectedSlotVersion = offer.slotVersions[slotId],
		expectedSlotVersions = table.clone(offer.slotVersions),
	}
end

function Support.expectNoMutation(
	harness: Harness,
	expectedReason: string,
	action: () -> InventoryModel.Result,
	message: string
): InventoryModel.Result
	local before = Support.json(harness.snapshot())
	local result = action()
	Support.equal(result.reason, expectedReason, message .. " reason")
	Support.equal(Support.json(harness.snapshot()), before, message .. " snapshot")
	harness.assertConservation()
	return result
end

return table.freeze(Support)
