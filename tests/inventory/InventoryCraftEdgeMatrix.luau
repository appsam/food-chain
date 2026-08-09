--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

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
		name = "inventory-craft-complete-edge-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows = {}
			local missing = InventoryModel.new()
			Support.expect(missing.beginRound(1, { 1401 }, 0).ok, "missing begin")
			local beforeMissing = Support.json(missing.snapshot())
			local missingResult = missing.reserveCraft(1401, 1, 2, 1, "missing", 1)
			Support.equal(missingResult.reason, "CRAFT_INPUT_MISSING", "craft missing")
			Support.equal(Support.json(missing.snapshot()), beforeMissing, "missing no mutation")
			table.insert(
				rows,
				row("craft-input-missing", "empty slots1+2", "CRAFT_INPUT_MISSING", "none")
			)

			local reservedHarness = InventoryModel.new()
			Support.expect(reservedHarness.beginRound(1, { 1402 }, 0).ok, "reserved begin")
			Support.fill(reservedHarness, 1402)
			local reservedResult, reservation =
				reservedHarness.reserveCraft(1402, 1, 2, 1, "first", 2)
			Support.equal(reservedResult.reason, "CRAFT_RESERVED", "first reserve")
			if reservation == nil then
				error("TODO9_MATRIX_CRAFT_EDGE_RESERVATION_MISSING")
			end
			local afterReserve = Support.json(reservedHarness.snapshot())
			local notBag = reservedHarness.reserveCraft(1402, 1, 2, 1, "second", 3)
			Support.equal(notBag.reason, "CRAFT_INPUT_NOT_BAG", "reserved input")
			Support.equal(
				Support.json(reservedHarness.snapshot()),
				afterReserve,
				"not bag no mutation"
			)
			table.insert(
				rows,
				row("craft-input-not-bag", "slots already reserved", "CRAFT_INPUT_NOT_BAG", "none")
			)

			Support.equal(
				reservedHarness.cancelCraft(reservation, "cancel", 4).reason,
				"CRAFT_CANCELED",
				"cancel"
			)
			Support.expectNoMutation(reservedHarness, "CRAFT_RESERVATION_STALE", function()
				return reservedHarness.consumeCraft(reservation, "Predator", "stale", 5)
			end, "consume stale")
			table.insert(
				rows,
				row(
					"craft-consume-stale",
					"canceled reservation",
					"CRAFT_RESERVATION_STALE",
					"none"
				)
			)

			local capacity = InventoryModel.new()
			Support.expect(capacity.beginRound(1, { 1403 }, 0).ok, "capacity begin")
			Support.fill(capacity, 1403)
			local _, first = capacity.reserveCraft(1403, 1, 2, 1, "active1", 6)
			if first == nil then
				error("TODO9_MATRIX_CRAFT_ACTIVE1_MISSING")
			end
			Support.equal(
				capacity.consumeCraft(first, "Predator", "one", 7).reason,
				"COMBINATION_EQUIPPED_1",
				"active1"
			)
			table.insert(
				rows,
				row(
					"combination-equipped-1",
					"first recipe",
					"COMBINATION_EQUIPPED_1",
					"active1 set; two raw consumed"
				)
			)

			local _, duplicate = capacity.reserveCraft(1403, 3, 4, 1, "duplicate", 8)
			if duplicate == nil then
				error("TODO9_MATRIX_CRAFT_DUPLICATE_MISSING")
			end
			local beforeDuplicate = Support.json(capacity.snapshot())
			Support.equal(
				capacity.consumeCraft(duplicate, "Predator", "duplicate", 9).reason,
				"COMBINATION_DUPLICATE",
				"duplicate"
			)
			Support.equal(
				Support.json(capacity.snapshot()),
				beforeDuplicate,
				"duplicate no mutation"
			)
			table.insert(
				rows,
				row(
					"combination-duplicate",
					"recipe already active",
					"COMBINATION_DUPLICATE",
					"none"
				)
			)
			Support.expect(
				capacity.cancelCraft(duplicate, "resume", 10).ok,
				"cancel duplicate reservation"
			)

			local _, second = capacity.reserveCraft(1403, 3, 4, 1, "active2", 11)
			if second == nil then
				error("TODO9_MATRIX_CRAFT_ACTIVE2_MISSING")
			end
			Support.equal(
				capacity.consumeCraft(second, "Serpent", "two", 12).reason,
				"COMBINATION_EQUIPPED_2",
				"active2"
			)
			table.insert(
				rows,
				row(
					"combination-equipped-2",
					"second recipe",
					"COMBINATION_EQUIPPED_2",
					"active2 set; two raw consumed"
				)
			)

			local _, pending = capacity.reserveCraft(1403, 5, 6, 1, "pending", 13)
			if pending == nil then
				error("TODO9_MATRIX_CRAFT_PENDING_MISSING")
			end
			Support.equal(
				capacity.consumeCraft(pending, "Turtle", "three", 14).reason,
				"COMBINATION_PENDING_CHOICE",
				"pending"
			)
			table.insert(
				rows,
				row(
					"combination-pending-choice",
					"third recipe",
					"COMBINATION_PENDING_CHOICE",
					"pending set; two raw consumed"
				)
			)

			local unsafeChoose =
				capacity.choosePending :: (number, string, string, number) -> InventoryModel.Result
			Support.expectNoMutation(capacity, "PENDING_CHOICE_INVALID", function()
				return unsafeChoose(1403, "Invalid", "invalid", 15)
			end, "choice invalid")
			table.insert(
				rows,
				row("pending-choice-invalid", "choice=Invalid", "PENDING_CHOICE_INVALID", "none")
			)
			Support.expect(capacity.choosePending(1403, "New", "resume", 16).ok, "resume valid")

			local noPending = InventoryModel.new()
			Support.expect(noPending.beginRound(1, { 1404 }, 0).ok, "no pending begin")
			Support.expectNoMutation(noPending, "PENDING_CHOICE_MISSING", function()
				return noPending.choosePending(1404, "New", "missing", 1)
			end, "choice missing")
			table.insert(
				rows,
				row("pending-choice-missing", "no pending recipe", "PENDING_CHOICE_MISSING", "none")
			)

			capacity.assertConservation()
			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
