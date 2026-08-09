--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

type MatrixRow = {
	coverageId: string,
	input: string,
	reason: string,
	mutation: string,
	cleanup: string,
}

local function row(
	id: string,
	input: string,
	reason: string,
	mutation: string,
	cleanup: string
): MatrixRow
	return {
		coverageId = id,
		input = input,
		reason = reason,
		mutation = mutation,
		cleanup = cleanup,
	}
end

local function swappedHarness(userId: number): (InventoryModel.Harness, InventoryModel.DropView)
	local harness = InventoryModel.new()
	Support.expect(harness.beginRound(1, { userId, userId + 1 }, 0).ok, "drop begin")
	local sequence = Support.fill(harness, userId)
	local request, offer = Support.offer(harness, userId, sequence, 20)
	local confirm = Support.confirm(request, offer, sequence + 1, 21, 3)
	Support.equal(
		harness.prepareReplacement(confirm).reason,
		"REPLACEMENT_READY_SWAP",
		"drop ready"
	)
	local committed = harness.commitReplacement(confirm)
	if committed.drop == nil then
		error("TODO9_MATRIX_DROP_MISSING")
	end
	return harness, committed.drop
end

local tests = {
	{
		name = "inventory-drop-state-and-expiry-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows: { MatrixRow } = {}
			local harness, drop = swappedHarness(1201)
			Support.expectNoMutation(harness, "DROP_GENERATION_STALE", function()
				return harness.claimDrop(1202, drop.pickupId, 2, 24, "generation", 1)
			end, "drop generation")
			table.insert(
				rows,
				row(
					"drop-generation-stale",
					"generation=2",
					"DROP_GENERATION_STALE",
					"none",
					"drop remains"
				)
			)
			Support.expectNoMutation(harness, "DROP_OWNER_RESERVED", function()
				return harness.claimDrop(1202, drop.pickupId, 1, 23.999, "reserved", 1)
			end, "drop reserved")
			table.insert(
				rows,
				row(
					"drop-owner-reserved",
					"now=reservedUntil-0.001",
					"DROP_OWNER_RESERVED",
					"none",
					"drop remains"
				)
			)
			Support.equal(
				harness.claimDrop(1202, drop.pickupId, 1, 24, "public", 1).reason,
				"PICKUP_INSERTED",
				"drop public"
			)
			Support.equal(
				harness.claimDrop(1201, drop.pickupId, 1, 24, "loser", 9).reason,
				"DROP_NOT_WORLD",
				"drop one winner"
			)
			table.insert(
				rows,
				row(
					"drop-public-one-winner",
					"now=reservedUntil",
					"PICKUP_INSERTED",
					"one recipient",
					"drop removed"
				)
			)

			local expiryHarness, expiring = swappedHarness(1211)
			Support.equal(
				expiryHarness.claimDrop(
					1212,
					expiring.pickupId,
					1,
					expiring.expiresAt,
					"expired",
					1
				).reason,
				"DROP_EXPIRED",
				"drop exact expiry"
			)
			Support.equal(#expiryHarness.snapshot().drops, 0, "expired removed")
			table.insert(
				rows,
				row("drop-expiry", "now=expiresAt", "DROP_EXPIRED", "drop removed", "no orphan")
			)

			local fullHarness, fullDrop = swappedHarness(1221)
			Support.fill(fullHarness, 1222)
			Support.equal(
				fullHarness.claimDrop(1222, fullDrop.pickupId, 1, 24, "full", 7).reason,
				"BAG_FULL_OFFERED",
				"full bag drop"
			)
			Support.equal(#fullHarness.snapshot().drops, 1, "full bag preserves drop")
			table.insert(
				rows,
				row(
					"drop-full-bag",
					"recipient slots=6",
					"BAG_FULL_OFFERED",
					"offer only",
					"drop remains"
				)
			)
			fullHarness.assertConservation()
			return { caseCount = #rows, rows = rows }
		end,
	},
	{
		name = "inventory-transition-disconnect-end-cleanup-matrix",
		class = "happy",
		run = function(_seed: number)
			local rows: { MatrixRow } = {}
			local transitionHarness, _drop = swappedHarness(1231)
			Support.expectNoMutation(transitionHarness, "INVENTORY_TIME_INVALID", function()
				return transitionHarness.transition(0 / 0)
			end, "transition invalid time")
			Support.expect(transitionHarness.transition(50).ok, "transition")
			local transitioned = Support.player(transitionHarness, 1231)
			Support.equal(transitioned.convertedCoins, 6, "transition converts six")
			Support.equal(#transitionHarness.snapshot().drops, 0, "transition drops")
			for _, slot in transitioned.slots do
				Support.equal(slot.item, nil, "transition raw cleared")
			end
			table.insert(
				rows,
				row(
					"transition-cleanup",
					"six raw+drop",
					"ok",
					"convertedCoins=6",
					"raw/offers/reservations/drops cleared"
				)
			)

			local disconnectHarness, _disconnectDrop = swappedHarness(1241)
			Support.expect(disconnectHarness.disconnect(1241, 30).ok, "disconnect")
			local disconnected = Support.player(disconnectHarness, 1241)
			for _, slot in disconnected.slots do
				Support.equal(slot.item, nil, "disconnect raw cleared")
			end
			Support.equal(#disconnectHarness.snapshot().drops, 0, "owned drops cleared")
			Support.expectNoMutation(disconnectHarness, "INVENTORY_PLAYER_MISSING", function()
				return disconnectHarness.disconnect(9999, 31)
			end, "disconnect missing")
			table.insert(
				rows,
				row(
					"disconnect-cleanup",
					"owner disconnects during replacement",
					"INVENTORY_DISCONNECTED",
					"round state destroyed",
					"owned drop cleared"
				)
			)

			local endHarness, _endDrop = swappedHarness(1251)
			Support.expect(endHarness.setGadgetBoundary(1251, "Trap", 2).ok, "end gadget")
			Support.expect(endHarness.setUtilityBoundary(1251, "Compass").ok, "end utility")
			Support.expect(endHarness.endRound(60).ok, "end")
			local ended = endHarness.snapshot()
			Support.equal(ended.phase, "WAITING_FOR_6", "end phase")
			Support.equal(#ended.drops, 0, "end drops")
			for _, slot in Support.player(endHarness, 1251).slots do
				Support.equal(slot.item, nil, "end raw cleared")
			end
			table.insert(
				rows,
				row(
					"end-round-cleanup",
					"round-only state present",
					"ok",
					"phase waiting",
					"raw/active/pending/offers/drops cleared"
				)
			)
			endHarness.assertConservation()
			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
