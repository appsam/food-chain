--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

type MatrixRow = {
	coverageId: string,
	input: string,
	reason: string,
	mutation: string,
	conservation: boolean,
}

local function row(id: string, input: string, reason: string, mutation: string): MatrixRow
	return {
		coverageId = id,
		input = input,
		reason = reason,
		mutation = mutation,
		conservation = true,
	}
end

local tests = {
	{
		name = "inventory-request-and-replacement-rejection-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows: { MatrixRow } = {}
			local harness = InventoryModel.new()
			Support.equal(
				harness.beginRound(0, { 1002 }, 0).reason,
				"INVENTORY_ROUND_INVALID",
				"round invalid"
			)
			table.insert(rows, row("round-invalid", "roundId=0", "INVENTORY_ROUND_INVALID", "none"))
			Support.equal(
				harness.beginRound(1, { 1002, 1002 }, 0).reason,
				"INVENTORY_ROSTER_INVALID",
				"roster duplicate"
			)
			table.insert(
				rows,
				row("roster-invalid", "duplicate userId", "INVENTORY_ROSTER_INVALID", "none")
			)
			Support.expect(harness.beginRound(1, { 1002 }, 0).ok, "begin")

			local malformed = Support.pickup(1002, 1, "Claw", "MALFORMED", 0)
			malformed.nonce = ""
			Support.expectNoMutation(harness, "INVENTORY_REQUEST_INVALID", function()
				return harness.preparePickup(malformed)
			end, "malformed")
			table.insert(
				rows,
				row("pickup-malformed", "nonce empty", "INVENTORY_REQUEST_INVALID", "none")
			)

			local inactive = Support.pickup(9999, 1, "Claw", "INACTIVE", 0)
			Support.expectNoMutation(harness, "INVENTORY_PLAYER_NOT_ACTIVE_ROSTER", function()
				return harness.preparePickup(inactive)
			end, "inactive roster")
			table.insert(
				rows,
				row(
					"pickup-inactive-roster",
					"userId=9999",
					"INVENTORY_PLAYER_NOT_ACTIVE_ROSTER",
					"none"
				)
			)

			local first = Support.pickup(1002, 1, "Claw", "FIRST", 1)
			Support.equal(harness.preparePickup(first).reason, "PICKUP_READY", "first ready")
			Support.equal(
				harness.commitPickup(first, 1).reason,
				"PICKUP_INSERTED",
				"first inserted"
			)
			local replay = harness.preparePickup(first)
			Support.equal(replay.reason, "PICKUP_INSERTED", "committed replay")
			table.insert(
				rows,
				row("pickup-duplicate-stable", "same nonce", "PICKUP_INSERTED", "cached result")
			)

			local old = Support.pickup(1002, 1, "Fang", "OLD", 2)
			old.nonce = "old-new-nonce"
			Support.expectNoMutation(harness, "INVENTORY_SEQUENCE_OUT_OF_ORDER", function()
				return harness.preparePickup(old)
			end, "pickup out of order")
			table.insert(
				rows,
				row(
					"pickup-out-of-order",
					"clientSequence=1",
					"INVENTORY_SEQUENCE_OUT_OF_ORDER",
					"none"
				)
			)

			Support.expect(harness.setPhase("Transition", 3).ok, "lock phase")
			local locked = Support.pickup(1002, 2, "Fang", "LOCKED", 3)
			Support.expectNoMutation(harness, "INVENTORY_PHASE_LOCKED", function()
				return harness.preparePickup(locked)
			end, "phase locked")
			table.insert(
				rows,
				row("pickup-phase-locked", "phase=Transition", "INVENTORY_PHASE_LOCKED", "none")
			)
			Support.expect(harness.setPhase("Phase1Main", 4).ok, "unlock")
			Support.expectNoMutation(harness, "PICKUP_COMMIT_INVALID", function()
				return harness.commitPickup(locked, 1)
			end, "occupied commit")
			table.insert(
				rows,
				row("pickup-commit-invalid", "occupied slot", "PICKUP_COMMIT_INVALID", "none")
			)

			local replacementHarness = InventoryModel.new()
			Support.expect(replacementHarness.beginRound(1, { 1002 }, 0).ok, "replacement begin")
			local replacementSequence = Support.fill(replacementHarness, 1002)
			local request, offer = Support.offer(replacementHarness, 1002, replacementSequence, 10)
			local confirm = Support.confirm(request, offer, replacementSequence + 1, 11, 2)
			local staleOffer = table.clone(confirm)
			staleOffer.pickupVersion = 2
			Support.expectNoMutation(replacementHarness, "OFFER_STALE", function()
				return replacementHarness.prepareReplacement(staleOffer)
			end, "offer version changed")
			table.insert(
				rows,
				row(
					"offer-id-version-generation-sequence-mismatch",
					"pickupVersion=2",
					"OFFER_STALE",
					"none"
				)
			)

			local badLength = table.clone(confirm)
			badLength.expectedSlotVersions = { 1 }
			Support.expectNoMutation(replacementHarness, "OFFER_SLOT_VERSIONS_INVALID", function()
				return replacementHarness.prepareReplacement(badLength)
			end, "slot vector length")
			table.insert(
				rows,
				row(
					"offer-slot-vector-invalid",
					"versions=1",
					"OFFER_SLOT_VERSIONS_INVALID",
					"none"
				)
			)

			local mismatch = table.clone(confirm)
			mismatch.expectedSlotVersions = table.clone(confirm.expectedSlotVersions)
			mismatch.expectedSlotVersions[3] += 1
			Support.expectNoMutation(replacementHarness, "OFFER_NONCE_SLOT_MISMATCH", function()
				return replacementHarness.prepareReplacement(mismatch)
			end, "slot vector mismatch")
			table.insert(
				rows,
				row("offer-slot-vector-mismatch", "slot3+1", "OFFER_NONCE_SLOT_MISMATCH", "none")
			)

			Support.equal(
				replacementHarness.prepareReplacement(confirm).reason,
				"REPLACEMENT_READY_SWAP",
				"swap ready"
			)
			local beforePrepared = Support.json(replacementHarness.snapshot())
			Support.equal(
				replacementHarness.prepareReplacement(confirm).reason,
				"REPLACEMENT_READY_SWAP",
				"duplicate prepare"
			)
			Support.equal(
				Support.json(replacementHarness.snapshot()),
				beforePrepared,
				"replacement duplicate stable"
			)
			table.insert(
				rows,
				row(
					"replacement-duplicate-stable",
					"same nonce before commit",
					"REPLACEMENT_READY_SWAP",
					"none"
				)
			)
			local committed = replacementHarness.commitReplacement(confirm)
			Support.equal(committed.reason, "REPLACEMENT_SWAPPED", "swap commit")
			local afterCommit = Support.json(replacementHarness.snapshot())
			Support.equal(
				Support.json(replacementHarness.commitReplacement(confirm)),
				Support.json(committed),
				"duplicate replacement commit result"
			)
			Support.equal(
				Support.json(replacementHarness.snapshot()),
				afterCommit,
				"duplicate replacement commit snapshot"
			)
			Support.equal(
				replacementHarness.prepareReplacement(confirm).reason,
				"REPLACEMENT_SWAPPED",
				"replacement replay"
			)
			table.insert(
				rows,
				row(
					"replacement-swap-legal",
					"slot2 exact versions",
					"REPLACEMENT_SWAPPED",
					"one in/one drop"
				)
			)

			local outOfOrder = table.clone(confirm)
			outOfOrder.nonce = "replacement-out-of-order"
			Support.expectNoMutation(
				replacementHarness,
				"INVENTORY_SEQUENCE_OUT_OF_ORDER",
				function()
					return replacementHarness.prepareReplacement(outOfOrder)
				end,
				"replacement out of order"
			)
			table.insert(
				rows,
				row(
					"replacement-out-of-order-no-mutation",
					"old clientSequence",
					"INVENTORY_SEQUENCE_OUT_OF_ORDER",
					"none"
				)
			)
			harness.assertConservation()
			replacementHarness.assertConservation()
			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
