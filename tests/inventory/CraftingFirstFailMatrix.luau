--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)
local Support = require(script.Parent.InventoryMatrixSupport)

local function craftingModel()
	local folder = ReplicatedStorage.Shared:FindFirstChild("Crafting")
	local module = if folder then folder:FindFirstChild("CraftingModel") else nil
	if module == nil or not module:IsA("ModuleScript") then
		error("TODO10_PRODUCTION_CRAFTING_MODEL_MISSING")
	end
	return require(module)
end

local function grantPair(
	harness: InventoryModel.Harness,
	userId: number,
	first: string,
	second: string,
	startSequence: number?
)
	for index, ingredient in { first, second } do
		local sequence = (startSequence or 0) + index
		local request = Support.pickup(
			userId,
			sequence,
			ingredient :: any,
			`TODO10-{userId}-{sequence}`,
			sequence
		)
		Support.expect(harness.preparePickup(request).ok, "pair prepare")
		Support.expect(harness.commitPickup(request, index).ok, "pair commit")
	end
end

local function setup(roster: { number }, phaseStartedAt: number?)
	local startedAt = phaseStartedAt or 0
	local inventory = InventoryModel.new()
	Support.expect(inventory.beginRound(1, roster, startedAt).ok, "crafting begin inventory")
	local model = craftingModel().new(inventory)
	Support.expect(model.beginRound(1, roster, startedAt).ok, "crafting begin")
	return inventory, model
end

local function equipActivePair(
	inventory: InventoryModel.Harness,
	userId: number,
	first: string,
	second: string,
	recipeId: string,
	startSequence: number,
	now: number
)
	grantPair(inventory, userId, first, second, startSequence)
	local reserved, reservation = inventory.reserveCraft(
		userId,
		1,
		2,
		inventory.snapshot().roundId,
		`active-seed-{userId}-{recipeId}`,
		now
	)
	Support.expect(reserved.ok and reservation ~= nil, "active seed reserve")
	Support.expect(
		inventory.consumeCraft(
			reservation :: any,
			recipeId :: any,
			`active-seed-consume-{userId}-{recipeId}`,
			now
		).ok,
		"active seed consume"
	)
end

local function request(
	userId: number,
	faceId: number,
	recipeId: string,
	tick: number,
	sequence: number
)
	return {
		userId = userId,
		roundId = 1,
		faceId = faceId,
		recipeId = recipeId,
		slotA = 1,
		slotB = 2,
		slotAVersion = 1,
		slotBVersion = 1,
		sequence = sequence,
		nonce = `start-{userId}-{sequence}`,
		localTick = tick,
		inRange = true,
	}
end

local function versionedRequest(
	inventory: InventoryModel.Harness,
	userId: number,
	faceId: number,
	recipeId: string,
	tick: number,
	sequence: number
)
	local value = request(userId, faceId, recipeId, tick, sequence)
	local player = Support.player(inventory, userId)
	value.slotAVersion = player.slots[1].version
	value.slotBVersion = player.slots[2].version
	return value
end

local function pendingInventory(userId: number): InventoryModel.Harness
	local inventory = InventoryModel.new()
	Support.expect(inventory.beginRound(1, { userId }, 0).ok, "pending lifecycle begin")
	local pairs = {
		{ "Claw", "Fang", "Predator" },
		{ "Fang", "Venom", "Serpent" },
		{ "Shell", "Berry", "Turtle" },
	}
	local sequence = 0
	for index, pair in pairs do
		for slotId = 1, 2 do
			sequence += 1
			local pickup = Support.pickup(
				userId,
				sequence,
				pair[slotId] :: any,
				`PENDING-{index}-{slotId}`,
				sequence
			)
			Support.expect(inventory.preparePickup(pickup).ok, "pending pickup prepare")
			Support.expect(inventory.commitPickup(pickup, slotId).ok, "pending pickup commit")
		end
		local reserved, reservation =
			inventory.reserveCraft(userId, 1, 2, 1, `pending-{index}`, 10 + index)
		Support.expect(reserved.ok and reservation ~= nil, "pending reserve")
		Support.expect(
			inventory.consumeCraft(
				reservation :: any,
				pair[3] :: any,
				`consume-{index}`,
				20 + index
			).ok,
			"pending consume"
		)
	end
	Support.expect(Support.player(inventory, userId).pendingChoice ~= nil, "pending exists")
	return inventory
end

local tests = {
	{
		name = "crafting-production-boundary-exists",
		class = "failure",
		run = function(_seed: number)
			local module = ServerScriptService.Services:FindFirstChild("CraftingService")
			Support.expect(module ~= nil and module:IsA("ModuleScript"), "CraftingService module")
			local remote = ReplicatedStorage:FindFirstChild("FoodChainCraftRequest")
			Support.expect(
				remote ~= nil and remote:IsA("RemoteEvent"),
				"craft production RemoteEvent"
			)
			return { module = module.Name, remote = remote.Name }
		end,
	},
	{
		name = "four-faces-channel-for-exactly-150-ticks-with-no-queue",
		class = "happy",
		run = function(_seed: number)
			local roster = { 1201, 1202, 1203, 1204, 1205 }
			local inventory, model = setup(roster)
			for _, userId in roster do
				grantPair(inventory, userId, "Claw", "Fang")
			end
			for faceId = 1, 4 do
				Support.equal(
					model.start(request(roster[faceId], faceId, "Predator", 100, 1)).reason,
					"CRAFT_STARTED",
					"four face start"
				)
			end
			Support.equal(
				model.start(request(1205, 1, "Predator", 100, 1)).reason,
				"FACE_BUSY",
				"no queue"
			)
			Support.expect(model.step(249).ok, "pre-completion step")
			Support.equal(#inventory.snapshot().consumedItemIds, 0, "nothing consumed early")
			Support.expect(model.step(250).ok, "exact completion step")
			Support.equal(#inventory.snapshot().consumedItemIds, 8, "four exact completions")
			return { occupiedFaces = 4, completeTick = 250, consumed = 8 }
		end,
	},
	{
		name = "phase1-last-start-tick-12419-completes-12569-and-12420-rejects",
		class = "failure",
		run = function(_seed: number)
			local inventory, model = setup({ 1211, 1212 })
			grantPair(inventory, 1211, "Claw", "Fang")
			grantPair(inventory, 1212, "Claw", "Fang")
			Support.equal(
				model.start(request(1211, 1, "Predator", 12419, 1)).reason,
				"CRAFT_STARTED",
				"last legal tick"
			)
			Support.equal(
				model.start(request(1212, 2, "Predator", 12420, 1)).reason,
				"CRAFT_START_LOCKED",
				"first illegal tick"
			)
			Support.expect(model.step(12568).ok, "before exact edge")
			Support.equal(#inventory.snapshot().consumedItemIds, 0, "not one tick early")
			Support.expect(model.step(12569).ok, "exact edge")
			Support.equal(#inventory.snapshot().consumedItemIds, 2, "exact edge consumes")
			return { accepted = 12419, rejected = 12420, completed = 12569 }
		end,
	},
	{
		name = "craft-cancel-restores-byte-identical-input-identities-and-versions",
		class = "failure",
		run = function(_seed: number)
			local inventory, model = setup({ 1221 })
			grantPair(inventory, 1221, "Claw", "Fang")
			local before = Support.json(Support.player(inventory, 1221).slots)
			Support.expect(model.start(request(1221, 1, "Predator", 100, 1)).ok, "start")
			Support.equal(
				model.cancel(1221, "EXPLICIT_CANCEL", 101).reason,
				"CRAFT_CANCELED",
				"cancel"
			)
			Support.equal(
				Support.json(Support.player(inventory, 1221).slots),
				before,
				"byte identical slots"
			)
			return { restored = true, slots = before }
		end,
	},
	{
		name = "phase1-void-cancels-no-death-preserves-cooldowns-and-relocates-at-plus-one-second",
		class = "failure",
		run = function(_seed: number)
			local inventory, model = setup({ 1231 })
			grantPair(inventory, 1231, "Claw", "Fang")
			local before = Support.json(Support.player(inventory, 1231).slots)
			Support.expect(model.start(request(1231, 1, "Predator", 600, 1)).ok, "void start")
			Support.equal(
				model.voidContact(1231, 620, 77.5).reason,
				"VOID_RELOCATION_STARTED",
				"void contact"
			)
			Support.equal(
				Support.json(Support.player(inventory, 1231).slots),
				before,
				"void restores"
			)
			Support.expect(model.step(679).ok, "before relocation")
			Support.equal(model.snapshot().relocations[1231].completed, false, "not early")
			Support.expect(model.step(680).ok, "relocation exact")
			local relocation = model.snapshot().relocations[1231]
			Support.equal(relocation.completed, true, "relocated")
			Support.equal(relocation.deaths, 0, "no death")
			Support.equal(relocation.cooldownDeadline, 77.5, "cooldown unchanged")
			Support.expect(model.setPhase("Transition", 681).ok, "void transition")
			Support.equal(
				model.voidContact(1231, 682, 77.5).reason,
				"CRAFT_PHASE_LOCKED",
				"void relocation is phase1 only"
			)
			return { contactTick = 620, relocatedTick = relocation.completedTick, deaths = 0 }
		end,
	},
	{
		name = "hostile-cancel-token-protects-next-channel-only-for-eight-seconds",
		class = "failure",
		run = function(_seed: number)
			local inventory, model = setup({ 1241 })
			grantPair(inventory, 1241, "Claw", "Fang")
			Support.expect(model.start(request(1241, 1, "Predator", 100, 1)).ok, "hostile start")
			Support.equal(
				model.hostileDisplacement(1241, 110, true).reason,
				"CRAFT_CANCELED_HOSTILE",
				"hostile cancels"
			)
			Support.equal(model.snapshot().protectionUntil[1241], 590, "eight second token")
			Support.expect(model.start(request(1241, 2, "Predator", 120, 2)).ok, "protected start")
			Support.equal(
				model.hostileDisplacement(1241, 130, true).reason,
				"DISPLACEMENT_IGNORED",
				"one protected channel"
			)
			Support.expect(model.step(270).ok, "protected completion")
			return { tokenUntil = 590, ignored = 1, completedTick = 270 }
		end,
	},
	{
		name = "all-ten-visible-recipes-require-exact-inputs-and-duplicate-does-not-lease",
		class = "happy",
		run = function(_seed: number)
			local completed: { string } = {}
			for index, recipe in Recipes.Catalog do
				local userId = 1300 + index
				local inventory, model = setup({ userId })
				grantPair(inventory, userId, recipe.Ingredients[1], recipe.Ingredients[2])
				Support.equal(
					model.start(versionedRequest(inventory, userId, 1, recipe.Id, 100, 1)).reason,
					"CRAFT_STARTED",
					recipe.Id .. " starts"
				)
				Support.expect(model.step(250).ok, recipe.Id .. " completes")
				Support.equal(
					Support.player(inventory, userId).active[1],
					recipe.Id,
					recipe.Id .. " equipped"
				)
				table.insert(completed, recipe.Id)

				grantPair(inventory, userId, recipe.Ingredients[1], recipe.Ingredients[2], 2)
				local before = Support.json(model.snapshot().faces)
				Support.equal(
					model.start(versionedRequest(inventory, userId, 2, recipe.Id, 300, 2)).reason,
					"COMBINATION_DUPLICATE",
					recipe.Id .. " duplicate"
				)
				Support.equal(
					Support.json(model.snapshot().faces),
					before,
					recipe.Id .. " no face lease"
				)
				inventory.assertConservation()
			end
			return { recipeCount = #completed, completed = completed, duplicateLeases = 0 }
		end,
	},
	{
		name = "face-lease-and-voluntary-reacquire-deadlines-are-exact",
		class = "failure",
		run = function(_seed: number)
			local inventory, model = setup({ 1251 })
			grantPair(inventory, 1251, "Claw", "Fang")
			Support.expect(model.start(request(1251, 1, "Predator", 100, 1)).ok, "lease start")
			Support.equal(model.snapshot().faces[1].leaseExpiresTick, 280, "three second lease")
			Support.expect(model.cancel(1251, "EXPLICIT_CANCEL", 110).ok, "voluntary cancel")
			Support.equal(model.snapshot().reacquireAt[1251], 185, "1.25 second deadline")
			Support.equal(
				model.start(versionedRequest(inventory, 1251, 1, "Predator", 184, 2)).reason,
				"CRAFT_REACQUIRE_DELAY",
				"one tick early"
			)
			Support.equal(
				model.start(versionedRequest(inventory, 1251, 1, "Predator", 185, 2)).reason,
				"CRAFT_STARTED",
				"exact reacquire"
			)
			return { leaseExpires = 280, reacquireRejected = 184, reacquireAccepted = 185 }
		end,
	},
	{
		name = "pending-choice-all-branches-timeout-transition-and-disconnect-order",
		class = "failure",
		run = function(_seed: number)
			for _, choice in { "Active1", "Active2", "New" } do
				local inventory = pendingInventory(1261)
				Support.expect(
					inventory.choosePending(1261, choice :: any, `choose-{choice}`, 25).ok,
					choice
				)
				local player = Support.player(inventory, 1261)
				Support.equal(player.pendingChoice, nil, choice .. " clears pending")
				Support.equal(#player.active, 2, choice .. " leaves exactly two slots")
				Support.equal(
					inventory.snapshot().destroyedCombinationCount,
					1,
					choice .. " destroys one"
				)
			end

			local timeout = pendingInventory(1262)
			local pending = Support.player(timeout, 1262).pendingChoice
			Support.expect(pending ~= nil, "timeout pending")
			Support.expect(timeout.step((pending :: any).expiresAt).ok, "timeout exact")
			Support.equal(Support.player(timeout, 1262).active[1], "Predator", "timeout old1")
			Support.equal(Support.player(timeout, 1262).active[2], "Serpent", "timeout old2")

			local transitioned = pendingInventory(1263)
			Support.expect(transitioned.transition(30).ok, "pending transition")
			Support.equal(
				Support.player(transitioned, 1263).active[1],
				"Predator",
				"transition old1"
			)
			Support.equal(
				Support.player(transitioned, 1263).active[2],
				"Serpent",
				"transition old2"
			)

			local disconnected = pendingInventory(1264)
			Support.expect(disconnected.disconnect(1264, 30).ok, "pending disconnect")
			local log = disconnected.snapshot().destroyedCombinationLog
			Support.equal(log[1], "P1264:Pending:Turtle", "disconnect destroys new first")
			Support.equal(log[2], "P1264:Active1:Predator", "disconnect old1 second")
			Support.equal(log[3], "P1264:Active2:Serpent", "disconnect old2 third")

			local orderedInventory, orderedModel = setup({ 1265 })
			grantPair(orderedInventory, 1265, "Claw", "Fang")
			Support.expect(
				orderedModel.start(request(1265, 1, "Predator", 100, 1)).ok,
				"ordered disconnect start"
			)
			Support.expect(
				orderedInventory.disconnect(1265, 101).ok,
				"inventory observer disconnects first"
			)
			Support.expect(
				orderedModel.disconnect(1265, 101).ok,
				"craft observer disconnects second"
			)
			Support.equal(#orderedModel.snapshot().faces, 0, "disconnect always releases face")
			return {
				choices = { "Active1", "Active2", "New" },
				timeoutTicks = 600,
				disconnectOrder = log,
			}
		end,
	},
	{
		name = "production-clock-choice-sequence-preserves-two-active-and-destroys-one",
		class = "failure",
		run = function(_seed: number)
			local expected = {
				Active1 = { "Turtle", "Serpent" },
				Active2 = { "Predator", "Turtle" },
				New = { "Predator", "Serpent" },
			}
			local phaseStartedAt = 1000
			for index, choice in { "Active1", "Active2", "New" } do
				local userId = 1270 + index
				local inventory, model = setup({ userId }, phaseStartedAt)
				equipActivePair(inventory, userId, "Claw", "Fang", "Predator", 0, 1000.1)
				equipActivePair(inventory, userId, "Fang", "Venom", "Serpent", 2, 1000.2)
				grantPair(inventory, userId, "Shell", "Berry", 4)
				Support.expect(
					model.start(versionedRequest(inventory, userId, 1, "Turtle", 100, 1)).ok,
					"production choice craft start"
				)
				Support.expect(model.step(250).ok, "production choice craft complete")
				local destroyedBefore = inventory.snapshot().destroyedCombinationCount
				local coinsBefore = Support.player(inventory, userId).convertedCoins
				Support.expect(
					inventory.step(phaseStartedAt + 250 / 60).ok,
					"absolute inventory heartbeat"
				)
				Support.expect(
					Support.player(inventory, userId).pendingChoice ~= nil,
					"pending survives production heartbeat"
				)
				Support.expect(
					inventory.choosePending(
						userId,
						choice :: any,
						`production-choice-{choice}`,
						phaseStartedAt + 4.2
					).ok,
					"production choice resolves"
				)
				local player = Support.player(inventory, userId)
				Support.equal(player.active[1], expected[choice][1], choice .. " active1")
				Support.equal(player.active[2], expected[choice][2], choice .. " active2")
				Support.equal(#player.active, 2, choice .. " exactly two active")
				Support.equal(
					inventory.snapshot().destroyedCombinationCount,
					destroyedBefore + 1,
					choice .. " destroys exactly one"
				)
				Support.equal(player.convertedCoins, coinsBefore, choice .. " no refund")
			end
			return { choices = 3, equipped = 2, destroyedPerChoice = 1, refunds = 0 }
		end,
	},
	{
		name = "ordered-production-transition-observers-preserve-first-raw-conversion",
		class = "failure",
		run = function(_seed: number)
			local inventory, model = setup({ 1266 })
			grantPair(inventory, 1266, "Shell", "Berry")
			Support.expect(
				model.start(versionedRequest(inventory, 1266, 1, "Turtle", 10, 1)).ok,
				"ordered transition start"
			)
			local before = Support.player(inventory, 1266)
			Support.equal(
				before.slots[1].item.state,
				"ReservedForCraft",
				"ordered transition raw1 reserved"
			)
			Support.equal(
				before.slots[2].item.state,
				"ReservedForCraft",
				"ordered transition raw2 reserved"
			)

			-- InventoryService registers its RoundService observer before CraftingService.
			Support.expect(inventory.transition(20).ok, "inventory observer transitions first")
			local afterInventory = Support.player(inventory, 1266)
			Support.equal(
				afterInventory.convertedCoins,
				2,
				"first observer converts both raw inputs"
			)
			Support.equal(afterInventory.slots[1].item, nil, "first observer clears raw1")
			Support.equal(afterInventory.slots[2].item, nil, "first observer clears raw2")

			Support.expect(model.transition(20).ok, "crafting observer transitions second")
			local afterCrafting = Support.player(inventory, 1266)
			Support.equal(
				afterCrafting.convertedCoins,
				2,
				"second observer preserves first conversion"
			)
			Support.equal(model.snapshot().channels[1266], nil, "second observer releases channel")
			inventory.assertConservation()
			return {
				beforeStates = { before.slots[1].item.state, before.slots[2].item.state },
				afterInventoryCoins = afterInventory.convertedCoins,
				afterCraftingCoins = afterCrafting.convertedCoins,
			}
		end,
	},
}

return table.freeze(tests)
