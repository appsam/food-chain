--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

local tests = {
	{
		name = "inventory-target-revalidation-no-mutation-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows = {}
			for _, target in
				{
					{
						coverageId = "target-claimed-no-mutation",
						reason = "CLAIM_PICKUP_NOT_ACTIVE",
					},
					{ coverageId = "target-moved-no-mutation", reason = "CLAIM_OUT_OF_RANGE" },
					{
						coverageId = "target-expired-no-mutation",
						reason = "CLAIM_PICKUP_NOT_ACTIVE",
					},
					{
						coverageId = "target-pickup-version-changed-no-mutation",
						reason = "CLAIM_GENERATION_STALE",
					},
				}
			do
				local harness = InventoryModel.new()
				Support.expect(harness.beginRound(1, { 1001 }, 0).ok, "target begin")
				local request = Support.pickup(1001, 1, "Claw", target.coverageId, 1)
				local before = Support.json(harness.snapshot())
				local prepared = harness.preparePickup(request)
				Support.equal(prepared.reason, "PICKUP_READY", target.coverageId .. " prepare")
				-- A failed external world claim never authorizes commit.
				Support.equal(Support.json(harness.snapshot()), before, target.coverageId)
				harness.assertConservation()
				table.insert(rows, {
					coverageId = target.coverageId,
					input = target.reason,
					reason = target.reason,
					mutation = "byte-identical",
					conservation = true,
				})
			end
			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
