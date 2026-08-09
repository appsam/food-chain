--!strict

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local Items = require(ReplicatedStorage.Shared.Config.Items)
local Types = require(ReplicatedStorage.Shared.Types)
local InventoryTransitionMatrix = require(script.Parent.InventoryTransitionMatrix)
local InventoryStudioProductionCases = require(script.Parent.InventoryStudioProductionCases)

local newSpawnModel = SpawnModel.new

type IngredientId = Types.IngredientId
type Harness = InventoryModel.Harness
type PickupRequest = InventoryModel.PickupRequest
type ConfirmRequest = InventoryModel.ConfirmRequest

local INGREDIENTS: { IngredientId } = { "Claw", "Fang", "Venom", "Shell", "Bone", "Meat" }

local function expect(condition: boolean, message: string)
	if not condition then
		error("TODO9_EXPECTATION_FAILED:" .. message)
	end
end

local function equal(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(
			string.format(
				"TODO9_EQUAL_FAILED:%s expected=%s actual=%s",
				message,
				tostring(expected),
				tostring(actual)
			)
		)
	end
end

local function pickup(
	userId: number,
	sequence: number,
	ingredientId: IngredientId,
	pickupId: string,
	now: number
): PickupRequest
	return {
		userId = userId,
		roundId = 1,
		nonce = string.format("n-%d-%d", userId, sequence),
		clientSequence = sequence,
		now = now,
		pickupId = pickupId,
		pickupVersion = 1,
		pickupGeneration = 1,
		ingredientId = ingredientId,
	}
end

local function fill(harness: Harness, userId: number): number
	for slotId = 1, Items.BagSlots do
		local request = pickup(
			userId,
			slotId,
			INGREDIENTS[slotId],
			string.format("P-%d-%d", userId, slotId),
			slotId
		)
		local ready = harness.preparePickup(request)
		expect(ready.ok, "fill prepare")
		equal(ready.slotId, slotId, "first empty ordering")
		expect(harness.commitPickup(request, slotId).ok, "fill commit")
	end
	return Items.BagSlots + 1
end

local function player(harness: Harness, userId: number): InventoryModel.PlayerSnapshot
	for _, snapshot in harness.snapshot().players do
		if snapshot.userId == userId then
			return snapshot
		end
	end
	error("TODO9_PLAYER_MISSING")
end

local tests = {
	{
		name = "six-slot-offer-empty-after-offer-and-idempotency",
		class = "happy",
		run = function(_seed: number)
			local harness = InventoryModel.new()
			expect(harness.beginRound(1, { 901 }, 0).ok, "begin")
			local sequence = fill(harness, 901)
			local request = pickup(901, sequence, "Wing", "WORLD-FULL", 10)
			local offered = harness.preparePickup(request)
			equal(offered.reason, "BAG_FULL_OFFERED", "full bag offer")
			expect(offered.offer ~= nil, "offer payload")
			local offer = offered.offer
			if offer == nil then
				error("TODO9_OFFER_MISSING")
			end
			equal(#offer.slotVersions, 6, "all slot versions")
			equal(offer.expiresAt, 18, "eight seconds")
			equal(
				HttpService:JSONEncode(harness.preparePickup(request)),
				HttpService:JSONEncode(offered),
				"stable replay"
			)
			local extractedVersion = player(harness, 901).slots[1].version
			expect(
				harness.extractRawForServer(901, 1, extractedVersion).ok,
				"future theft extraction"
			)
			local confirm: ConfirmRequest = {
				userId = 901,
				roundId = 1,
				nonce = "replace-empty",
				clientSequence = sequence + 1,
				now = 18,
				pickupId = request.pickupId,
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = request.ingredientId,
				offerSequence = offer.serverSequence,
				selectedSlotId = 6,
				selectedSlotVersion = offer.slotVersions[6],
				expectedSlotVersions = table.clone(offer.slotVersions),
			}
			local ready = harness.prepareReplacement(confirm)
			equal(ready.reason, "REPLACEMENT_READY_EMPTY", "exact 8s accepted")
			equal(ready.slotId, 1, "lowest empty")
			local committed = harness.commitReplacement(confirm)
			equal(committed.reason, "REPLACEMENT_INSERTED_EMPTY", "insert empty")
			equal(player(harness, 901).slots[6].item ~= nil, true, "selected preserved")
			harness.assertConservation()
			return { slots = 6, offerSeconds = 8, insertedSlot = 1, replayMutations = 0 }
		end,
	},
	{
		name = "swap-drop-reservation-public-expiry-and-race",
		class = "happy",
		run = function(_seed: number)
			local harness = InventoryModel.new()
			expect(harness.beginRound(1, { 911, 912 }, 0).ok, "begin")
			local sequence = fill(harness, 911)
			local request = pickup(911, sequence, "Eye", "WORLD-SWAP", 20)
			local offered = harness.preparePickup(request)
			local offer = offered.offer
			if offer == nil then
				error("TODO9_OFFER_MISSING")
			end
			local confirm: ConfirmRequest = {
				userId = 911,
				roundId = 1,
				nonce = "swap",
				clientSequence = sequence + 1,
				now = 21,
				pickupId = request.pickupId,
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = request.ingredientId,
				offerSequence = offer.serverSequence,
				selectedSlotId = 3,
				selectedSlotVersion = offer.slotVersions[3],
				expectedSlotVersions = table.clone(offer.slotVersions),
			}
			expect(harness.prepareReplacement(confirm).ok, "swap ready")
			local swapped = harness.commitReplacement(confirm)
			local drop = swapped.drop
			if drop == nil then
				error("TODO9_DROP_MISSING")
			end
			equal(drop.reservedUntil, 24, "owner 3s")
			equal(drop.expiresAt, 41, "lifetime 20s")
			equal(
				harness.claimDrop(912, drop.pickupId, 1, 23.999, "early", 1).reason,
				"DROP_OWNER_RESERVED",
				"reserved"
			)
			expect(harness.claimDrop(912, drop.pickupId, 1, 24, "public", 1).ok, "public exact 3s")
			equal(
				harness.claimDrop(911, drop.pickupId, 1, 24, "loser", sequence + 2).reason,
				"DROP_NOT_WORLD",
				"one winner"
			)
			harness.assertConservation()
			return { ownerSeconds = 3, lifetimeSeconds = 20, winners = 1, orphaned = 0 }
		end,
	},
	{
		name = "stale-illegal-cleanup-and-active-pending-matrix",
		class = "failure",
		run = function(_seed: number)
			local harness = InventoryModel.new()
			expect(harness.beginRound(1, { 921 }, 0).ok, "begin")
			local sequence = fill(harness, 921)
			local request = pickup(921, sequence, "Berry", "STALE", 30)
			local offered = harness.preparePickup(request)
			local offer = offered.offer
			if offer == nil then
				error("TODO9_OFFER_MISSING")
			end
			local before = HttpService:JSONEncode(harness.snapshot())
			local oldSequence = pickup(921, sequence - 1, "Claw", "OLD", 30)
			oldSequence.nonce = "fresh-out-of-order"
			equal(
				harness.preparePickup(oldSequence).reason,
				"INVENTORY_SEQUENCE_OUT_OF_ORDER",
				"old sequence"
			)
			equal(HttpService:JSONEncode(harness.snapshot()), before, "illegal byte identical")
			local expired: ConfirmRequest = {
				userId = 921,
				roundId = 1,
				nonce = "expired",
				clientSequence = sequence + 1,
				now = 38.001,
				pickupId = request.pickupId,
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = request.ingredientId,
				offerSequence = offer.serverSequence,
				selectedSlotId = 1,
				selectedSlotVersion = offer.slotVersions[1],
				expectedSlotVersions = table.clone(offer.slotVersions),
			}
			equal(harness.prepareReplacement(expired).reason, "OFFER_EXPIRED", "after 8s")
			local _, one = harness.reserveCraft(921, 1, 2, 1, "r1", 40)
			if one == nil then
				error("TODO9_R1_MISSING")
			end
			equal(
				harness.consumeCraft(one, "Predator", "c1", 41).reason,
				"COMBINATION_EQUIPPED_1",
				"active 1"
			)
			local _, two = harness.reserveCraft(921, 3, 4, 1, "r2", 42)
			if two == nil then
				error("TODO9_R2_MISSING")
			end
			equal(
				harness.consumeCraft(two, "Serpent", "c2", 43).reason,
				"COMBINATION_EQUIPPED_2",
				"active 2"
			)
			local _, three = harness.reserveCraft(921, 5, 6, 1, "r3", 44)
			if three == nil then
				error("TODO9_R3_MISSING")
			end
			equal(
				harness.consumeCraft(three, "Turtle", "c3", 45).reason,
				"COMBINATION_PENDING_CHOICE",
				"pending"
			)
			expect(harness.choosePending(921, "New", "destroy-new", 46).ok, "destroy new")
			equal(player(harness, 921).active[1], "Predator", "old 1")
			equal(player(harness, 921).active[2], "Serpent", "old 2")
			expect(harness.transition(50).ok, "transition")
			equal(player(harness, 921).convertedCoins, 0, "no remaining raw")
			expect(harness.endRound(51).ok, "round end")
			equal(player(harness, 921).active[1], nil, "cleanup active")
			harness.assertConservation()
			return {
				illegalNoMutation = true,
				activeCapacity = 2,
				passiveCapacity = 0,
				pendingChoices = 3,
			}
		end,
	},
	{
		name = "model-atomic-race-and-replacement-drop-regression",
		class = "happy",
		run = function(_seed: number)
			local Players = game:GetService("Players")
			local deadline = os.clock() + 60
			while #Players:GetPlayers() ~= 2 and os.clock() < deadline do
				task.wait()
			end
			local clients = Players:GetPlayers()
			table.sort(clients, function(left: Player, right: Player): boolean
				return left.UserId < right.UserId
			end)
			equal(#clients, 2, "real two clients")
			local owner = clients[1].UserId
			local contender = clients[2].UserId
			local grantReceipts = 0
			local immutableReceipt = false
			local sockets = {}
			for index = 1, 30 do
				table.insert(sockets, {
					id = `TODO9-STUDIO-{index}`,
					sectorId = "NORTH",
					position = Vector3.new(index * 14, 0, 0),
					authoredRisk = false,
				})
			end
			local spawn = newSpawnModel({
				seed = 7302026,
				sockets = sockets,
				altarPosition = Vector3.zero,
				onGrant = function(grant, receipt)
					grantReceipts += 1
					immutableReceipt = table.isfrozen(grant)
						and table.isfrozen(receipt)
						and receipt.grant == grant
				end,
			})
			expect(
				spawn.applyRound({
					phase = "Phase1Opening",
					roundId = 1,
					seed = nil,
					rosterUserIds = { owner, contender },
					activeRosterUserIds = { owner, contender },
				}, 0).ok,
				"spawn race begin"
			)
			local racedPickup = spawn.snapshot().pickups[1]
			spawn.setPlayers({
				{ userId = owner, position = racedPickup.position },
				{ userId = contender, position = racedPickup.position },
			})
			expect(
				spawn.claim(
					owner,
					racedPickup.id,
					racedPickup.generation,
					racedPickup.position,
					0.1
				).ok,
				"race winner"
			)
			equal(
				spawn.claim(
					contender,
					racedPickup.id,
					racedPickup.generation,
					racedPickup.position,
					0.1
				).reason,
				"CLAIM_PICKUP_NOT_ACTIVE",
				"race loser"
			)
			equal(grantReceipts, 1, "one grant receipt")
			expect(immutableReceipt, "immutable receipt")
			local harness = InventoryModel.new()
			expect(harness.beginRound(1, { owner, contender }, 0).ok, "studio begin")
			local sequence = fill(harness, owner)
			local request = pickup(owner, sequence, "Eye", "STUDIO-WORLD", 0)
			local offered = harness.preparePickup(request)
			local offer = offered.offer
			if offer == nil then
				error("TODO9_STUDIO_OFFER_MISSING")
			end
			local confirm: ConfirmRequest = {
				userId = owner,
				roundId = 1,
				nonce = "studio-swap",
				clientSequence = sequence + 1,
				now = 1,
				pickupId = request.pickupId,
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = request.ingredientId,
				offerSequence = offer.serverSequence,
				selectedSlotId = 2,
				selectedSlotVersion = offer.slotVersions[2],
				expectedSlotVersions = table.clone(offer.slotVersions),
			}
			expect(harness.prepareReplacement(confirm).ok, "studio swap prepare")
			local drop = harness.commitReplacement(confirm).drop
			if drop == nil then
				error("TODO9_STUDIO_DROP_MISSING")
			end
			equal(
				harness.claimDrop(contender, drop.pickupId, 1, 4, "studio-win", 1).ok,
				true,
				"winner"
			)
			equal(
				harness.claimDrop(owner, drop.pickupId, 1, 4, "studio-lose", sequence + 2).reason,
				"DROP_NOT_WORLD",
				"loser"
			)
			harness.assertConservation()
			return {
				runtime = "real Roblox Studio two-client",
				serverPlayers = #clients,
				winners = 1,
				immutableGrantConsumptions = grantReceipts,
				offerSeconds = 8,
				ownerReservationSeconds = 3,
				dropLifetimeSeconds = 20,
			}
		end,
	},
	{
		name = "model-replay-stale-version-and-disconnect-regression",
		class = "failure",
		run = function(_seed: number)
			local Players = game:GetService("Players")
			local deadline = os.clock() + 60
			while #Players:GetPlayers() ~= 2 and os.clock() < deadline do
				task.wait()
			end
			local clients = Players:GetPlayers()
			equal(#clients, 2, "real two clients")
			local userId = clients[1].UserId
			local harness = InventoryModel.new()
			expect(
				harness.beginRound(1, { clients[1].UserId, clients[2].UserId }, 0).ok,
				"failure begin"
			)
			local sequence = fill(harness, userId)
			local request = pickup(userId, sequence, "Tail", "FAILURE-WORLD", 0)
			local offered = harness.preparePickup(request)
			local replay = harness.preparePickup(request)
			equal(
				HttpService:JSONEncode(replay),
				HttpService:JSONEncode(offered),
				"150ms replay stable"
			)
			local offer = offered.offer
			if offer == nil then
				error("TODO9_STUDIO_FAILURE_OFFER_MISSING")
			end
			local stale: ConfirmRequest = {
				userId = userId,
				roundId = 1,
				nonce = "stale-version",
				clientSequence = sequence + 1,
				now = 0.15,
				pickupId = request.pickupId,
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = request.ingredientId,
				offerSequence = offer.serverSequence,
				selectedSlotId = 1,
				selectedSlotVersion = offer.slotVersions[1] + 1,
				expectedSlotVersions = table.clone(offer.slotVersions),
			}
			local before = HttpService:JSONEncode(harness.snapshot())
			equal(
				harness.prepareReplacement(stale).reason,
				"REPLACEMENT_SLOT_STALE",
				"stale version"
			)
			equal(HttpService:JSONEncode(harness.snapshot()), before, "stale no mutation")
			expect(harness.disconnect(userId, 0.2).ok, "disconnect cleanup")
			harness.assertConservation()
			return {
				runtime = "real Roblox Studio two-client",
				delayMs = 150,
				replayMutations = 0,
				staleMutations = 0,
				orphanDrops = #harness.snapshot().drops,
				deadlocked = false,
			}
		end,
	},
}

for _, testCase in InventoryTransitionMatrix.tests do
	table.insert(tests, testCase)
end

for _, testCase in InventoryStudioProductionCases do
	table.insert(tests, testCase)
end

return table.freeze({ name = "inventory", tests = tests })
