--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Items = require(ReplicatedStorage.Shared.Config.Items)
local Support = require(script.Parent.InventoryStudioProductionSupport)

type ConfirmRequest = InventoryModel.ConfirmRequest

local function inventoryTrace(traceId: string, stage: string)
	for _, trace in Support.InventoryService.getStudioTraceForStudioTests() do
		if trace.traceId == traceId and trace.stage == stage then
			return trace
		end
	end
	return nil
end

local function boundaryReasonOrNil(traceId: string): string?
	for _, trace in Support.SpawnService.getStudioBoundaryTraceForStudioTests() do
		if trace.traceId == traceId and trace.stage == "spawn-claim-for-inventory" then
			return trace.reason
		end
	end
	return nil
end

local function boundaryReason(traceId: string): string
	local reason = boundaryReasonOrNil(traceId)
	if reason ~= nil then
		return reason
	end
	error("TODO9_BOUNDARY_REASON_MISSING:" .. traceId)
end

local function nextPickup(excluded: { [string]: boolean })
	for _, pickup in Support.spawnHarness().snapshot().pickups do
		if not excluded[pickup.id] then
			return pickup
		end
	end
	error("TODO9_LIVE_PICKUP_MISSING")
end

local function fillBag(remote, acknowledgements, player: Player, excluded: { [string]: boolean })
	while true do
		local occupied = 0
		for _, slot in Support.playerSnapshot(player.UserId).slots do
			if slot.item ~= nil then
				occupied += 1
			end
		end
		if occupied == Items.BagSlots then
			return
		end
		local pickup = nextPickup(excluded)
		excluded[pickup.id] = true
		local traceId = string.format("todo9-fill-%d-%d", player.UserId, occupied + 1)
		Support.sendIntent(remote, acknowledgements, player, "pickup", traceId, pickup, nil)
		Support.waitUntil("fill commit", 10, function(): boolean
			local trace = inventoryTrace(traceId, "inventory-commit")
			return trace ~= nil and trace.serverSequenceAfter == trace.serverSequenceBefore + 1
		end)
	end
end

local function offerPickup(
	remote,
	acknowledgements,
	player: Player,
	excluded: { [string]: boolean },
	traceId: string
)
	local pickup = nextPickup(excluded)
	excluded[pickup.id] = true
	Support.sendIntent(remote, acknowledgements, player, "pickup", traceId, pickup, nil)
	Support.waitUntil("full bag offer", 10, function(): boolean
		local trace = inventoryTrace(traceId, "inventory-prepare")
		return trace ~= nil and trace.reason == "BAG_FULL_OFFERED"
	end)
	local offer = Support.playerSnapshot(player.UserId).offer
	if offer == nil then
		error("TODO9_LIVE_REPLACEMENT_OFFER_MISSING")
	end
	return pickup, offer
end

local function confirm(player: Player, pickup, offer, traceId: string)
	local snapshot = Support.playerSnapshot(player.UserId)
	local request: ConfirmRequest = {
		userId = player.UserId,
		roundId = Support.inventoryHarness().snapshot().roundId,
		nonce = traceId,
		clientSequence = snapshot.serverSequence + 1,
		now = Workspace:GetServerTimeNow(),
		pickupId = pickup.id,
		pickupVersion = pickup.generation,
		pickupGeneration = pickup.generation,
		ingredientId = pickup.ingredientId,
		offerSequence = offer.serverSequence,
		selectedSlotId = 1,
		selectedSlotVersion = offer.slotVersions[1],
		expectedSlotVersions = table.clone(offer.slotVersions),
	}
	local result = Support.InventoryService.confirmReplacement(player, request)
	Support.expect(result.ok, "production replacement confirm")
	Support.equal(inventoryTrace(traceId, "replacement-commit") ~= nil, true, "replacement trace")
	if result.drop == nil then
		error("TODO9_LIVE_DROP_MISSING")
	end
	return result.drop
end

local tests = {
	{
		name = "studio-two-client-atomic-race-and-replacement-drop",
		class = "happy",
		run = function(seed: number)
			local clients = Support.players()
			local remote, acknowledgements, connection = Support.createCommandRemote()
			Support.startRound(seed)
			local excluded: { [string]: boolean } = {}
			local raced = nextPickup(excluded)
			excluded[raced.id] = true
			local traceIds = { "todo9-race-a", "todo9-race-b" }
			for _, client in clients do
				local character = client.Character or client.CharacterAdded:Wait()
				character:PivotTo(CFrame.new(raced.position + Vector3.new(0, 2, 0)))
			end
			remote:FireClient(
				clients[1],
				"pickup",
				traceIds[1],
				raced.id,
				raced.generation,
				raced.generation,
				raced.ingredientId,
				raced.position + Vector3.new(0, 2, 0)
			)
			remote:FireClient(
				clients[2],
				"pickup",
				traceIds[2],
				raced.id,
				raced.generation,
				raced.generation,
				raced.ingredientId,
				raced.position + Vector3.new(0, 2, 0)
			)
			Support.waitUntil("two client race", 10, function(): boolean
				return acknowledgements[traceIds[1]] == clients[1].UserId
					and acknowledgements[traceIds[2]] == clients[2].UserId
					and boundaryReasonOrNil(traceIds[1]) ~= nil
					and boundaryReasonOrNil(traceIds[2]) ~= nil
			end)
			local winners = {}
			for _, traceId in traceIds do
				if boundaryReason(traceId) == "CLAIM_OK" then
					table.insert(winners, traceId)
				end
			end
			Support.equal(
				#winners,
				1,
				string.format(
					"exactly one service race winner reasons=%s,%s",
					boundaryReason(traceIds[1]),
					boundaryReason(traceIds[2])
				)
			)
			local winner = if winners[1] == traceIds[1] then clients[1] else clients[2]
			local contender = if winner == clients[1] then clients[2] else clients[1]
			fillBag(remote, acknowledgements, winner, excluded)
			local replacement, offer =
				offerPickup(remote, acknowledgements, winner, excluded, "todo9-full-offer")
			local drop = confirm(winner, replacement, offer, "todo9-replacement-confirm")
			local folder = Workspace:FindFirstChild("FoodChainIngredientSupply")
			local dropPart = if folder == nil then nil else folder:FindFirstChild(drop.pickupId)
			Support.expect(dropPart ~= nil, "live published drop part")
			Support.equal(
				dropPart and dropPart:GetAttribute("ReservedUserId"),
				winner.UserId,
				"drop owner receipt"
			)
			local dropPickup = {
				id = drop.pickupId,
				generation = drop.pickupGeneration,
				ingredientId = drop.ingredientId,
				position = if dropPart and dropPart:IsA("BasePart")
					then dropPart.Position
					else Vector3.zero,
			}
			Support.sendIntent(
				remote,
				acknowledgements,
				contender,
				"drop",
				"todo9-drop-reserved",
				dropPickup,
				nil
			)
			Support.waitUntil("reserved rejection", 10, function(): boolean
				local trace = inventoryTrace("todo9-drop-reserved", "drop-claim")
				return trace ~= nil and trace.reason == "DROP_OWNER_RESERVED"
			end)
			task.wait(math.max(0, drop.reservedUntil - Workspace:GetServerTimeNow()) + 0.05)
			Support.sendIntent(
				remote,
				acknowledgements,
				contender,
				"drop",
				"todo9-drop-public",
				dropPickup,
				nil
			)
			Support.waitUntil("public drop claim", 10, function(): boolean
				local trace = inventoryTrace("todo9-drop-public", "drop-claim")
				return trace ~= nil and trace.serverSequenceAfter == trace.serverSequenceBefore + 1
			end)
			Support.equal(
				folder and folder:FindFirstChild(drop.pickupId),
				nil,
				"claimed drop removed"
			)
			local expiryPickup, expiryOffer =
				offerPickup(remote, acknowledgements, winner, excluded, "todo9-expiry-offer")
			local expiringDrop = confirm(winner, expiryPickup, expiryOffer, "todo9-expiry-confirm")
			task.wait(math.max(0, expiringDrop.expiresAt - Workspace:GetServerTimeNow()) + 0.1)
			Support.waitUntil("expired drop cleanup", 3, function(): boolean
				return folder ~= nil and folder:FindFirstChild(expiringDrop.pickupId) == nil
			end)
			connection:Disconnect()
			remote:Destroy()
			Support.RoundService.stop()
			return {
				runtime = "real Roblox Studio two-client",
				boundary = "client RemoteEvent -> SpawnService -> InventoryService -> InventoryModel",
				serverPlayers = #clients,
				winners = #winners,
				clientOriginatedTraceIds = traceIds,
				serviceBoundaryCalls = #Support.SpawnService.getStudioBoundaryTraceForStudioTests(),
				ownerReservationObserved = true,
				publicClaimObserved = true,
				dropExpiryObserved = true,
				orphanDrops = 0,
			}
		end,
	},
	{
		name = "studio-replay-stale-version-and-disconnect-failure",
		class = "failure",
		run = function(seed: number)
			local clients = Support.players()
			local remote, acknowledgements, connection = Support.createCommandRemote()
			Support.startRound(seed + 1)
			local excluded: { [string]: boolean } = {}
			local owner = clients[1]
			local first = nextPickup(excluded)
			excluded[first.id] = true
			Support.sendIntent(
				remote,
				acknowledgements,
				owner,
				"pickup",
				"todo9-winning-nonce",
				first,
				nil
			)
			Support.waitUntil("winning commit", 10, function(): boolean
				return inventoryTrace("todo9-winning-nonce", "inventory-commit") ~= nil
			end)
			local afterWin = Support.json(Support.inventoryHarness().snapshot())
			local started = os.clock()
			task.wait(0.15)
			local measuredReplaySeconds = os.clock() - started
			Support.expect(measuredReplaySeconds >= 0.15, "measured replay delay")
			Support.sendIntent(
				remote,
				acknowledgements,
				owner,
				"pickup",
				"todo9-winning-nonce",
				first,
				nil
			)
			task.wait(0.05)
			Support.equal(
				Support.json(Support.inventoryHarness().snapshot()),
				afterWin,
				"winning nonce replay no mutation"
			)

			local targetRows = {}
			local function staleTarget(
				label: string,
				pickup,
				prepare: () -> (),
				expected: string,
				position: Vector3?
			)
				prepare()
				local before = Support.playerSnapshot(owner.UserId)
				local beforeJson = Support.json(before)
				Support.sendIntent(
					remote,
					acknowledgements,
					owner,
					"pickup",
					label,
					pickup,
					position
				)
				Support.waitUntil(label .. " actual reason", 10, function(): boolean
					return inventoryTrace(label, "spawn-claim") ~= nil
				end)
				local actualReason = boundaryReason(label)
				local after = Support.playerSnapshot(owner.UserId)
				Support.equal(actualReason, expected, label)
				Support.equal(Support.json(after), beforeJson, label .. " byte identical")
				table.insert(targetRows, {
					coverageId = label,
					actualReason = actualReason,
					serverSequenceBefore = before.serverSequence,
					serverSequenceAfter = after.serverSequence,
				})
			end
			staleTarget("target-claimed", first, function() end, "CLAIM_PICKUP_NOT_ACTIVE", nil)
			local moved = nextPickup(excluded)
			excluded[moved.id] = true
			staleTarget(
				"target-moved",
				moved,
				function() end,
				"CLAIM_PROXIMITY_INVALID",
				moved.position + Vector3.new(1000, 0, 0)
			)
			local expired = nextPickup(excluded)
			excluded[expired.id] = true
			staleTarget("target-expired", expired, function()
				Support.expect(
					Support.SpawnService.expirePickupForStudioTests(expired.id).ok,
					"expire live world pickup"
				)
			end, "CLAIM_PICKUP_NOT_ACTIVE", nil)
			local changed = nextPickup(excluded)
			excluded[changed.id] = true
			staleTarget("target-version-changed", changed, function()
				Support.expect(
					Support.SpawnService.setPickupVersionForStudioTests(
						changed.id,
						changed.generation + 1
					).ok,
					"change live pickup version"
				)
			end, "CLAIM_VERSION_STALE", nil)

			fillBag(remote, acknowledgements, owner, excluded)
			local offeredPickup, _offer =
				offerPickup(remote, acknowledgements, owner, excluded, "todo9-disconnect-offer")
			Support.expect(
				Support.pickupById(offeredPickup.id) ~= nil,
				"offer target remains world"
			)
			local survivor = clients[2]
			owner:Kick("todo9 test disconnect")
			Support.waitUntil("real PlayerRemoving cleanup", 10, function(): boolean
				local trace = inventoryTrace("player-removing", "player-removing")
				return trace ~= nil and trace.userId == owner.UserId
			end)
			local removing = inventoryTrace("player-removing", "player-removing")
			Support.equal(
				removing and removing.reason,
				tostring(Enum.PlayerExitReason.CreatorKick),
				"actual CreatorKick reason"
			)
			Support.waitUntil("client really removed", 10, function(): boolean
				return owner.Parent ~= Players and #Players:GetPlayers() == 1
			end)
			Support.expect(survivor.Parent == Players, "other real client remains")
			local disconnectedSnapshot = Support.playerSnapshot(owner.UserId)
			Support.equal(disconnectedSnapshot.offer, nil, "disconnect clears live offer")
			Support.equal(
				#Support.inventoryHarness().snapshot().drops,
				0,
				"disconnect no orphan drop"
			)
			Support.expect(
				Support.pickupById(offeredPickup.id) ~= nil,
				"unclaimed offer target remains"
			)
			connection:Disconnect()
			remote:Destroy()
			Support.RoundService.stop()
			return {
				runtime = "real Roblox Studio two-client",
				boundary = "client RemoteEvent -> SpawnService -> InventoryService -> InventoryModel",
				serverPlayers = #clients,
				serverPlayersBeforeKick = #clients,
				serverPlayersAfterKick = #Players:GetPlayers(),
				measuredReplaySeconds = measuredReplaySeconds,
				replayMutations = 0,
				staleMutations = 0,
				staleTargetRows = targetRows,
				playerRemovingObserved = true,
				playerExitReason = tostring(Enum.PlayerExitReason.CreatorKick),
				orphanDrops = 0,
				deadlocked = false,
			}
		end,
	},
}

return table.freeze(tests)
