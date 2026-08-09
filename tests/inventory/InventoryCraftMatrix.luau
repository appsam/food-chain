--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Support = require(script.Parent.InventoryMatrixSupport)

type MatrixRow = {
	coverageId: string,
	input: string,
	reason: string,
	mutation: string,
	identity: string,
}

local function row(
	id: string,
	input: string,
	reason: string,
	mutation: string,
	identity: string
): MatrixRow
	return {
		coverageId = id,
		input = input,
		reason = reason,
		mutation = mutation,
		identity = identity,
	}
end

local function pendingHarness(userId: number): InventoryModel.Harness
	local harness = InventoryModel.new()
	Support.expect(harness.beginRound(1, { userId }, 0).ok, "pending begin")
	Support.fill(harness, userId)
	for index, recipeId in { "Predator", "Serpent", "Turtle" } do
		local firstSlot = (index - 1) * 2 + 1
		local reserved, reservation = harness.reserveCraft(
			userId,
			firstSlot,
			firstSlot + 1,
			1,
			"pending-" .. index,
			40 + index
		)
		Support.equal(reserved.reason, "CRAFT_RESERVED", "reserve pair")
		if reservation == nil then
			error("TODO9_MATRIX_RESERVATION_MISSING")
		end
		Support.expect(
			harness.consumeCraft(reservation, recipeId, "consume-" .. index, 44 + index).ok,
			"consume pair"
		)
	end
	Support.expect(Support.player(harness, userId).pendingChoice ~= nil, "pending created")
	return harness
end

local tests = {
	{
		name = "inventory-craft-cancel-and-boundary-matrix",
		class = "failure",
		run = function(_seed: number)
			local rows: { MatrixRow } = {}
			local harness = InventoryModel.new()
			Support.expect(harness.beginRound(1, { 1101 }, 0).ok, "craft begin")
			Support.fill(harness, 1101)
			local missingResult = harness.reserveCraft(1101, 1, 1, 1, "same-slot", 10)
			Support.equal(missingResult.reason, "CRAFT_RESERVATION_INVALID", "same slot")
			table.insert(
				rows,
				row(
					"craft-reservation-invalid",
					"same slot",
					"CRAFT_RESERVATION_INVALID",
					"none",
					"unchanged"
				)
			)

			local before = Support.player(harness, 1101)
			local firstId = before.slots[1].item and before.slots[1].item.itemId
			local secondId = before.slots[2].item and before.slots[2].item.itemId
			local reserved, reservation = harness.reserveCraft(1101, 1, 2, 1, "cancel", 11)
			Support.equal(reserved.reason, "CRAFT_RESERVED", "reserve")
			if reservation == nil then
				error("TODO9_MATRIX_CANCEL_RESERVATION_MISSING")
			end
			Support.equal(
				harness.cancelCraft(reservation, "cancel-nonce", 12).reason,
				"CRAFT_CANCELED",
				"cancel"
			)
			local restored = Support.player(harness, 1101)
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
				"first bag"
			)
			Support.equal(
				restored.slots[2].item and restored.slots[2].item.state,
				"Bag",
				"second bag"
			)
			table.insert(
				rows,
				row(
					"craft-cancel-identity-restored",
					"slots1+2",
					"CRAFT_CANCELED",
					"versions advance",
					"same itemIds"
				)
			)

			Support.expectNoMutation(harness, "CRAFT_RESERVATION_STALE", function()
				return harness.cancelCraft(reservation, "duplicate-cancel", 13)
			end, "duplicate cancel")
			table.insert(
				rows,
				row(
					"craft-cancel-stale",
					"same reservation twice",
					"CRAFT_RESERVATION_STALE",
					"none",
					"same itemIds"
				)
			)

			for _, stock in { -1, 0.5 } do
				Support.expectNoMutation(harness, "GADGET_BOUNDARY_INVALID", function()
					return harness.setGadgetBoundary(1101, "Trap", stock)
				end, "gadget stock invalid")
			end
			Support.expectNoMutation(harness, "GADGET_BOUNDARY_INVALID", function()
				return harness.setGadgetBoundary(9999, "Trap", 1)
			end, "gadget player invalid")
			table.insert(
				rows,
				row(
					"gadget-boundary-failures",
					"stock=-1|0.5;missing player",
					"GADGET_BOUNDARY_INVALID",
					"none",
					"unchanged"
				)
			)
			Support.expect(harness.setGadgetBoundary(1101, "Trap", 2).ok, "gadget legal")
			Support.expect(harness.setUtilityBoundary(1101, "Compass").ok, "utility legal")
			Support.expectNoMutation(harness, "UTILITY_BOUNDARY_INVALID", function()
				return harness.setUtilityBoundary(9999, "Compass")
			end, "utility player invalid")
			table.insert(
				rows,
				row(
					"gadget-utility-legal",
					"Trap:2;Compass",
					"ok",
					"boundary fields set",
					"raw unchanged"
				)
			)
			harness.assertConservation()
			return { caseCount = #rows, rows = rows }
		end,
	},
	{
		name = "inventory-pending-choice-resolution-and-timeout-matrix",
		class = "happy",
		run = function(_seed: number)
			local rows: { MatrixRow } = {}
			for _, choice in { "Active1", "Active2", "New" } do
				local harness = pendingHarness(1110)
				local resolved = harness.choosePending(1110, choice, "choice-" .. choice, 50)
				Support.equal(resolved.reason, "PENDING_CHOICE_RESOLVED", choice)
				local snapshot = Support.player(harness, 1110)
				Support.equal(snapshot.pendingChoice, nil, choice .. " clears pending")
				if choice == "Active1" then
					Support.equal(snapshot.active[1], "Turtle", "replace active1")
					Support.equal(snapshot.active[2], "Serpent", "preserve active2")
				elseif choice == "Active2" then
					Support.equal(snapshot.active[1], "Predator", "preserve active1")
					Support.equal(snapshot.active[2], "Turtle", "replace active2")
				else
					Support.equal(snapshot.active[1], "Predator", "preserve old1")
					Support.equal(snapshot.active[2], "Serpent", "preserve old2")
				end
				harness.assertConservation()
				table.insert(
					rows,
					row(
						"pending-" .. string.lower(choice),
						choice,
						"PENDING_CHOICE_RESOLVED",
						"one combination destroyed",
						"actives deterministic"
					)
				)
			end

			local timeoutHarness = pendingHarness(1111)
			local pending = Support.player(timeoutHarness, 1111).pendingChoice
			if pending == nil then
				error("TODO9_MATRIX_PENDING_TIMEOUT_MISSING")
			end
			Support.expect(timeoutHarness.step(pending.expiresAt).ok, "timeout step")
			Support.equal(Support.player(timeoutHarness, 1111).pendingChoice, nil, "timeout clears")
			Support.equal(
				timeoutHarness.snapshot().destroyedCombinationCount,
				1,
				"timeout destroys new"
			)
			table.insert(
				rows,
				row("pending-timeout", "now=expiresAt", "ok", "pending cleared", "new destroyed")
			)
			return { caseCount = #rows, rows = rows }
		end,
	},
}

return table.freeze(tests)
