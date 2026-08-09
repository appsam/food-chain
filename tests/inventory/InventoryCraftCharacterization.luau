--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

local tests = {
	{
		name = "inventory-craft-reserve-cancel-consume-characterization",
		class = "happy",
		run = function(_seed: number)
			local harness = InventoryModel.new()
			Support.expect(harness.beginRound(1, { 1199 }, 0).ok, "characterization begin")
			Support.fill(harness, 1199)
			local before = Support.player(harness, 1199)
			local firstId = before.slots[1].item and before.slots[1].item.itemId
			local secondId = before.slots[2].item and before.slots[2].item.itemId

			local reserved, reservation =
				harness.reserveCraft(1199, 1, 2, 1, "characterize-cancel", 20)
			Support.equal(reserved.reason, "CRAFT_RESERVED", "reserve before cancel")
			if reservation == nil then
				error("TODO10_CHARACTERIZATION_RESERVATION_MISSING")
			end
			Support.equal(
				harness.cancelCraft(reservation, "characterize-cancel-nonce", 21).reason,
				"CRAFT_CANCELED",
				"cancel reserved craft"
			)
			local restored = Support.player(harness, 1199)
			Support.equal(
				restored.slots[1].item and restored.slots[1].item.itemId,
				firstId,
				"first identity"
			)
			Support.equal(
				restored.slots[2].item and restored.slots[2].item.itemId,
				secondId,
				"second identity"
			)
			Support.equal(
				restored.slots[1].item and restored.slots[1].item.state,
				"Bag",
				"first restored"
			)
			Support.equal(
				restored.slots[2].item and restored.slots[2].item.state,
				"Bag",
				"second restored"
			)
			harness.assertConservation()

			local consumeReserved, consumeReservation =
				harness.reserveCraft(1199, 1, 2, 1, "characterize-consume", 22)
			Support.equal(consumeReserved.reason, "CRAFT_RESERVED", "reserve before consume")
			if consumeReservation == nil then
				error("TODO10_CHARACTERIZATION_CONSUME_RESERVATION_MISSING")
			end
			Support.equal(
				harness.consumeCraft(
					consumeReservation,
					"Predator",
					"characterize-consume-nonce",
					23
				).reason,
				"COMBINATION_EQUIPPED_1",
				"consume once"
			)
			local consumed = harness.snapshot().consumedItemIds
			Support.equal(#consumed, 2, "exactly two consumed identities")
			Support.equal(consumed[1], firstId, "first consumed identity")
			Support.equal(consumed[2], secondId, "second consumed identity")
			harness.assertConservation()
			return {
				reservedIdentities = { firstId, secondId },
				cancelRestoredIdentities = { firstId, secondId },
				consumedIdentities = consumed,
				consumedCount = #consumed,
			}
		end,
	},
}

return table.freeze(tests)
