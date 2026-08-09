--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

local function row(id: string, input: string, reason: string, mutation: string, cleanup: string)
	return {
		coverageId = id,
		input = input,
		reason = reason,
		mutation = mutation,
		cleanup = cleanup,
	}
end

local tests = {
	{
		name = "inventory-lifecycle-and-extraction-edge-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows = {}
			local harness = InventoryModel.new()
			Support.expect(harness.beginRound(1, { 1501 }, 0).ok, "lifecycle begin")
			Support.expectNoMutation(harness, "INVENTORY_TIME_INVALID", function()
				return harness.setPhase("Phase1Main", 0 / 0)
			end, "set phase time")
			table.insert(
				rows,
				row(
					"set-phase-invalid-time",
					"now=NaN",
					"INVENTORY_TIME_INVALID",
					"none",
					"unchanged"
				)
			)

			Support.fill(harness, 1501)
			local _, offer = Support.offer(harness, 1501, 7, 10)
			Support.expect(harness.step(offer.expiresAt).ok, "offer exact boundary")
			Support.expect(
				Support.player(harness, 1501).offer ~= nil,
				"offer survives exact boundary"
			)
			table.insert(
				rows,
				row("offer-exact-boundary", "now=expiresAt", "ok", "none", "offer retained")
			)
			Support.expect(harness.step(offer.expiresAt + 0.001).ok, "offer past boundary")
			Support.equal(Support.player(harness, 1501).offer, nil, "offer cleared past boundary")
			table.insert(
				rows,
				row(
					"offer-timeout-cleanup",
					"now=expiresAt+0.001",
					"ok",
					"offer cleared",
					"no stale offer"
				)
			)

			local beforeStep = Support.json(harness.snapshot())
			Support.equal(harness.step(math.huge).reason, "INVENTORY_TIME_INVALID", "step infinite")
			Support.equal(Support.json(harness.snapshot()), beforeStep, "step invalid no mutation")
			table.insert(
				rows,
				row(
					"step-invalid-time",
					"now=math.huge",
					"INVENTORY_TIME_INVALID",
					"none",
					"unchanged"
				)
			)

			local phaseRequest, _ = Support.offer(harness, 1501, 8, 20)
			Support.expect(phaseRequest ~= nil, "phase offer request")
			Support.expect(harness.setPhase("Transition", 21).ok, "set phase legal")
			Support.equal(Support.player(harness, 1501).offer, nil, "phase clears offer")
			table.insert(
				rows,
				row(
					"set-phase-legal-cleanup",
					"phase=Transition",
					"ok",
					"phase changed",
					"offers cleared"
				)
			)

			local extraction = InventoryModel.new()
			Support.expect(extraction.beginRound(1, { 1502 }, 0).ok, "extract begin")
			Support.expectNoMutation(extraction, "RAW_EXTRACTION_INVALID", function()
				return extraction.extractRawForServer(9999, 1, 0)
			end, "extract invalid player")
			table.insert(
				rows,
				row(
					"raw-extraction-invalid",
					"missing user",
					"RAW_EXTRACTION_INVALID",
					"none",
					"unchanged"
				)
			)

			local pickup = Support.pickup(1502, 1, "Claw", "extract", 1)
			Support.equal(extraction.preparePickup(pickup).reason, "PICKUP_READY", "extract ready")
			Support.equal(
				extraction.commitPickup(pickup, 1).reason,
				"PICKUP_INSERTED",
				"extract insert"
			)
			local slot = Support.player(extraction, 1502).slots[1]
			local itemId = slot.item and slot.item.itemId
			Support.expectNoMutation(extraction, "RAW_EXTRACTION_STALE", function()
				return extraction.extractRawForServer(1502, 1, slot.version + 1)
			end, "extract stale")
			table.insert(
				rows,
				row(
					"raw-extraction-stale",
					"expectedVersion+1",
					"RAW_EXTRACTION_STALE",
					"none",
					"item retained"
				)
			)
			Support.equal(
				extraction.extractRawForServer(1502, 1, slot.version).reason,
				"RAW_EXTRACTED",
				"extract legal"
			)
			Support.equal(
				Support.player(extraction, 1502).slots[1].item,
				nil,
				"extract clears slot"
			)
			table.insert(
				rows,
				row(
					"raw-extraction-legal",
					"exact slot version",
					"RAW_EXTRACTED",
					"slot/version/sequence advance",
					"itemId=" .. tostring(itemId) .. " consumed once"
				)
			)

			local disconnect = InventoryModel.new()
			Support.expect(disconnect.beginRound(1, { 1503 }, 0).ok, "repeat begin")
			Support.equal(
				disconnect.disconnect(1503, 1).reason,
				"INVENTORY_DISCONNECTED",
				"first disconnect"
			)
			local afterDisconnect = Support.json(disconnect.snapshot())
			Support.equal(
				disconnect.disconnect(1503, 2).reason,
				"INVENTORY_DISCONNECTED",
				"repeat disconnect"
			)
			Support.equal(
				Support.json(disconnect.snapshot()),
				afterDisconnect,
				"repeat disconnect idempotent"
			)
			table.insert(
				rows,
				row(
					"disconnect-repeated",
					"same user twice",
					"INVENTORY_DISCONNECTED",
					"none on repeat",
					"first cleanup stable"
				)
			)

			extraction.assertConservation()
			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
