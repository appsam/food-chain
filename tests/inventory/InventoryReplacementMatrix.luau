--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

local function setup(userId: number, now: number)
	local harness = InventoryModel.new()
	Support.expect(harness.beginRound(1, { userId }, 0).ok, "replacement begin")
	local sequence = Support.fill(harness, userId)
	local request, offer = Support.offer(harness, userId, sequence, now)
	return harness, request, offer, Support.confirm(request, offer, sequence + 1, now + 1, 2)
end

local function row(id: string, input: string, reason: string, mutation: string)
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
		name = "inventory-replacement-complete-edge-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows = {}
			for _, variant in
				{
					{ id = "offer-id-stale", field = "pickupId", value = "OTHER" },
					{ id = "offer-version-stale", field = "pickupVersion", value = 2 },
					{ id = "offer-generation-stale", field = "pickupGeneration", value = 2 },
					{ id = "offer-sequence-stale", field = "offerSequence", value = 999 },
				}
			do
				local harness, _, _, confirm = setup(1301, 10)
				local changed = table.clone(confirm)
				if variant.id == "offer-id-stale" then
					changed.pickupId = "OTHER"
				elseif variant.id == "offer-version-stale" then
					changed.pickupVersion = 2
				elseif variant.id == "offer-generation-stale" then
					changed.pickupGeneration = 2
				else
					changed.offerSequence = 999
				end
				Support.expectNoMutation(harness, "OFFER_STALE", function()
					return harness.prepareReplacement(changed)
				end, variant.id)
				table.insert(
					rows,
					row(variant.id, variant.field .. " changed", "OFFER_STALE", "none")
				)
			end

			local malformedHarness, _, _, malformed = setup(1302, 10)
			malformed.nonce = ""
			Support.expectNoMutation(malformedHarness, "INVENTORY_REQUEST_INVALID", function()
				return malformedHarness.prepareReplacement(malformed)
			end, "replacement malformed")
			table.insert(
				rows,
				row("replacement-malformed", "nonce empty", "INVENTORY_REQUEST_INVALID", "none")
			)

			local inactiveHarness, _, _, inactive = setup(1303, 10)
			inactive.userId = 9999
			Support.expectNoMutation(
				inactiveHarness,
				"INVENTORY_PLAYER_NOT_ACTIVE_ROSTER",
				function()
					return inactiveHarness.prepareReplacement(inactive)
				end,
				"replacement inactive"
			)
			table.insert(
				rows,
				row(
					"replacement-inactive-roster",
					"userId=9999",
					"INVENTORY_PLAYER_NOT_ACTIVE_ROSTER",
					"none"
				)
			)

			local phaseHarness, _, _, locked = setup(1304, 10)
			Support.expect(phaseHarness.setPhase("Transition", 12).ok, "phase lock")
			Support.expectNoMutation(phaseHarness, "INVENTORY_PHASE_LOCKED", function()
				return phaseHarness.prepareReplacement(locked)
			end, "replacement phase")
			table.insert(
				rows,
				row(
					"replacement-phase-locked",
					"phase=Transition",
					"INVENTORY_PHASE_LOCKED",
					"none"
				)
			)

			local expiryHarness, _, expiryOffer, expired = setup(1305, 10)
			expired.now = expiryOffer.expiresAt + 0.001
			Support.equal(
				expiryHarness.prepareReplacement(expired).reason,
				"OFFER_EXPIRED",
				"expiry"
			)
			Support.equal(Support.player(expiryHarness, 1305).offer, nil, "expiry clears offer")
			table.insert(
				rows,
				row("offer-expired", "now=expiresAt+0.001", "OFFER_EXPIRED", "offer cleared only")
			)

			local slotHarness, _, _, invalidSlot = setup(1306, 10)
			invalidSlot.selectedSlotId = 0
			Support.expectNoMutation(slotHarness, "REPLACEMENT_SLOT_INVALID", function()
				return slotHarness.prepareReplacement(invalidSlot)
			end, "slot invalid")
			table.insert(
				rows,
				row(
					"replacement-slot-invalid",
					"selectedSlotId=0",
					"REPLACEMENT_SLOT_INVALID",
					"none"
				)
			)

			local staleHarness, _, _, staleSlot = setup(1307, 10)
			staleSlot.selectedSlotVersion += 1
			Support.expectNoMutation(staleHarness, "REPLACEMENT_SLOT_STALE", function()
				return staleHarness.prepareReplacement(staleSlot)
			end, "slot stale")
			table.insert(
				rows,
				row(
					"replacement-slot-stale",
					"selectedSlotVersion+1",
					"REPLACEMENT_SLOT_STALE",
					"none"
				)
			)

			local emptyHarness, _, _, readyEmpty = setup(1309, 10)
			local emptyVersion = Support.player(emptyHarness, 1309).slots[1].version
			Support.expect(emptyHarness.extractRawForServer(1309, 1, emptyVersion).ok, "make empty")
			local beforeReady = Support.json(emptyHarness.snapshot())
			Support.equal(
				emptyHarness.prepareReplacement(readyEmpty).reason,
				"REPLACEMENT_READY_EMPTY",
				"ready empty"
			)
			Support.equal(
				Support.json(emptyHarness.snapshot()),
				beforeReady,
				"ready empty deferred"
			)
			table.insert(
				rows,
				row(
					"replacement-ready-empty",
					"one empty slot",
					"REPLACEMENT_READY_EMPTY",
					"none until commit"
				)
			)

			local invalidCommit = InventoryModel.new()
			Support.expect(invalidCommit.beginRound(1, { 1310 }, 0).ok, "commit begin")
			local fake = Support.pickup(1310, 1, "Claw", "fake", 1)
			local fakeOffer = {
				pickupId = "fake",
				pickupVersion = 1,
				pickupGeneration = 1,
				expiresAt = 9,
				slotVersions = { 0, 0, 0, 0, 0, 0 },
				serverSequence = 1,
			}
			local fakeConfirm = Support.confirm(fake, fakeOffer, 2, 2, 1)
			fakeConfirm.roundId = 2
			Support.expectNoMutation(invalidCommit, "REPLACEMENT_COMMIT_INVALID", function()
				return invalidCommit.commitReplacement(fakeConfirm)
			end, "commit invalid")
			table.insert(
				rows,
				row(
					"replacement-commit-invalid",
					"roundId mismatch",
					"REPLACEMENT_COMMIT_INVALID",
					"none"
				)
			)

			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
