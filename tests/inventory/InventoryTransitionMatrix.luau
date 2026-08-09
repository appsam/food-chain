--!strict

local requestTests = require(script.Parent.InventoryRequestMatrix)
local targetTests = require(script.Parent.InventoryTargetMatrix)
local replacementTests = require(script.Parent.InventoryReplacementMatrix)
local craftTests = require(script.Parent.InventoryCraftMatrix)
local craftEdgeTests = require(script.Parent.InventoryCraftEdgeMatrix)
local cleanupTests = require(script.Parent.InventoryCleanupMatrix)
local lifecycleTests = require(script.Parent.InventoryLifecycleMatrix)
local characterizationTests = require(script.Parent.InventoryCraftCharacterization)

-- Machine-consumed completeness IDs. Each ID is executed by a table/property row in a child module.
local coverage = table.freeze({
	{ coverageId = "target-claimed-no-mutation" },
	{ coverageId = "target-moved-no-mutation" },
	{ coverageId = "target-expired-no-mutation" },
	{ coverageId = "target-pickup-version-changed-no-mutation" },
	{ coverageId = "replacement-duplicate-stable" },
	{ coverageId = "replacement-out-of-order-no-mutation" },
	{ coverageId = "replacement-malformed" },
	{ coverageId = "replacement-inactive-roster" },
	{ coverageId = "replacement-phase-locked" },
	{ coverageId = "offer-id-stale" },
	{ coverageId = "offer-version-stale" },
	{ coverageId = "offer-generation-stale" },
	{ coverageId = "offer-sequence-stale" },
	{ coverageId = "offer-expired" },
	{ coverageId = "replacement-slot-invalid" },
	{ coverageId = "replacement-slot-stale" },
	{ coverageId = "replacement-ready-empty" },
	{ coverageId = "replacement-commit-invalid" },
	{ coverageId = "pending-active1" },
	{ coverageId = "pending-active2" },
	{ coverageId = "pending-new" },
	{ coverageId = "pending-timeout" },
	{ coverageId = "craft-cancel-identity-restored" },
	{ coverageId = "craft-input-missing" },
	{ coverageId = "craft-input-not-bag" },
	{ coverageId = "craft-consume-stale" },
	{ coverageId = "combination-equipped-1" },
	{ coverageId = "combination-equipped-2" },
	{ coverageId = "combination-duplicate" },
	{ coverageId = "combination-pending-choice" },
	{ coverageId = "pending-choice-invalid" },
	{ coverageId = "pending-choice-missing" },
	{ coverageId = "gadget-boundary-failures" },
	{ coverageId = "set-phase-invalid-time" },
	{ coverageId = "offer-exact-boundary" },
	{ coverageId = "offer-timeout-cleanup" },
	{ coverageId = "step-invalid-time" },
	{ coverageId = "set-phase-legal-cleanup" },
	{ coverageId = "raw-extraction-invalid" },
	{ coverageId = "raw-extraction-stale" },
	{ coverageId = "raw-extraction-legal" },
	{ coverageId = "transition-cleanup" },
	{ coverageId = "disconnect-cleanup" },
	{ coverageId = "disconnect-repeated" },
	{ coverageId = "end-round-cleanup" },
})

local tests = {}
for _, group in
	{
		targetTests,
		requestTests,
		replacementTests,
		craftTests,
		craftEdgeTests,
		cleanupTests,
		lifecycleTests,
		characterizationTests,
	}
do
	for _, testCase in group do
		table.insert(tests, testCase)
	end
end

return table.freeze({ coverage = coverage, tests = tests })
