--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Types = require(ReplicatedStorage.Shared.Types)
local RoundService = require(script.Parent.RoundService)
local SpawnService = require(script.Parent.SpawnService)
local AnalyticsRuntime = require(script.Parent.AnalyticsRuntime)

type IngredientId = Types.IngredientId
type RoundSnapshot = Types.RoundSnapshot
type PickupRequest = InventoryModel.PickupRequest
type ConfirmRequest = InventoryModel.ConfirmRequest
type Result = InventoryModel.Result
type Harness = InventoryModel.Harness
type GadgetRawRef = InventoryModel.GadgetRawRef
type GadgetTransferRef = InventoryModel.GadgetTransferRef

type Runtime = {
	model: Harness,
	roundDisconnect: (() -> ())?,
	playerConnection: RBXScriptConnection?,
	heartbeat: RBXScriptConnection?,
	busy: { [number]: boolean },
	nextClientSequence: { [number]: number },
	startedRoundId: number,
}

export type StudioTrace = {
	stage: string,
	traceId: string,
	userId: number,
	pickupId: string,
	reason: string,
	serverSequenceBefore: number,
	serverSequenceAfter: number,
}

local InventoryService = {}
local activeRuntime: Runtime? = nil
local studioTraces: { StudioTrace } = {}
local forcedGadgetRejection: { kind: string, reason: string }? = nil

local function studioAccessAllowed(): boolean
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	return RunService:IsStudio()
		and type(rawArgs) == "string"
		and string.sub(rawArgs, 1, 16) == "todo9:inventory:"
end

local function gadgetStudioAccessAllowed(): boolean
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	return RunService:IsStudio()
		and type(rawArgs) == "string"
		and string.sub(rawArgs, 1, 7) == "todo11:"
end

local function serverSequence(runtime: Runtime, userId: number): number
	for _, player in runtime.model.snapshot().players do
		if player.userId == userId then
			return player.serverSequence
		end
	end
	return -1
end

local function recordStudioTrace(
	runtime: Runtime,
	stage: string,
	traceId: string,
	userId: number,
	pickupId: string,
	reason: string,
	before: number
)
	if studioAccessAllowed() then
		table.insert(
			studioTraces,
			table.freeze({
				stage = stage,
				traceId = traceId,
				userId = userId,
				pickupId = pickupId,
				reason = reason,
				serverSequenceBefore = before,
				serverSequenceAfter = serverSequence(runtime, userId),
			})
		)
	end
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function nextClientSequence(runtime: Runtime, userId: number): number
	local sequence = (runtime.nextClientSequence[userId] or 0) + 1
	runtime.nextClientSequence[userId] = sequence
	return sequence
end

local function withPlayerLock(runtime: Runtime, userId: number, operation: () -> Result): Result
	if runtime.busy[userId] then
		return { ok = false, reason = "INVENTORY_TRANSACTION_BUSY" }
	end
	runtime.busy[userId] = true
	local ok, resultOrError = pcall(operation)
	runtime.busy[userId] = nil
	if not ok then
		warn("INVENTORY_TRANSACTION_ERROR:" .. tostring(resultOrError))
		return { ok = false, reason = "INVENTORY_TRANSACTION_FAILED" }
	end
	return resultOrError
end

local function withPlayersLock(
	runtime: Runtime,
	firstUserId: number,
	secondUserId: number,
	operation: () -> Result
): Result
	if firstUserId == secondUserId then
		return { ok = false, reason = "INVENTORY_TRANSACTION_PARTIES_INVALID" }
	end
	if runtime.busy[firstUserId] or runtime.busy[secondUserId] then
		return { ok = false, reason = "INVENTORY_TRANSACTION_BUSY" }
	end
	runtime.busy[firstUserId] = true
	runtime.busy[secondUserId] = true
	local ok, resultOrError = pcall(operation)
	runtime.busy[firstUserId] = nil
	runtime.busy[secondUserId] = nil
	if not ok then
		warn("INVENTORY_TRANSACTION_ERROR:" .. tostring(resultOrError))
		return { ok = false, reason = "INVENTORY_TRANSACTION_FAILED" }
	end
	return resultOrError
end

local function updateAttributes(runtime: Runtime)
	local snapshot = runtime.model.snapshot()
	ReplicatedStorage:SetAttribute("FoodChainInventoryRoundId", snapshot.roundId)
	ReplicatedStorage:SetAttribute("FoodChainInventoryDropCount", #snapshot.drops)
	local occupied = 0
	for _, player in snapshot.players do
		for _, slot in player.slots do
			if slot.item ~= nil then
				occupied += 1
			end
		end
	end
	ReplicatedStorage:SetAttribute("FoodChainInventoryRawCount", occupied)
end

local function pickupRequest(
	runtime: Runtime,
	player: Player,
	traceId: string,
	pickupId: string,
	pickupVersion: number,
	pickupGeneration: number,
	ingredientId: IngredientId
): Result
	return withPlayerLock(runtime, player.UserId, function(): Result
		local before = serverSequence(runtime, player.UserId)
		local sequence = nextClientSequence(runtime, player.UserId)
		local request: PickupRequest = {
			userId = player.UserId,
			roundId = runtime.model.snapshot().roundId,
			nonce = traceId,
			clientSequence = sequence,
			now = now(),
			pickupId = pickupId,
			pickupVersion = pickupVersion,
			pickupGeneration = pickupGeneration,
			ingredientId = ingredientId,
		}
		local prepared = runtime.model.preparePickup(request)
		recordStudioTrace(
			runtime,
			"inventory-prepare",
			traceId,
			player.UserId,
			pickupId,
			prepared.reason or if prepared.ok then "PICKUP_READY" else "PICKUP_REJECTED",
			before
		)
		if not prepared.ok then
			updateAttributes(runtime)
			return prepared
		end
		if prepared.slotId == nil then
			return { ok = false, reason = "INVENTORY_PREPARED_SLOT_MISSING" }
		end
		local claimed = SpawnService.claimForInventory(
			player,
			pickupId,
			pickupGeneration,
			pickupVersion,
			traceId
		)
		recordStudioTrace(
			runtime,
			"spawn-claim",
			traceId,
			player.UserId,
			pickupId,
			claimed.reason or if claimed.ok then "CLAIM_OK" else "CLAIM_FAILED",
			before
		)
		if not claimed.ok then
			return { ok = false, reason = claimed.reason or "INVENTORY_WORLD_CLAIM_FAILED" }
		end
		local committed = runtime.model.commitPickup(request, prepared.slotId)
		recordStudioTrace(
			runtime,
			"inventory-commit",
			traceId,
			player.UserId,
			pickupId,
			committed.reason or if committed.ok then "PICKUP_COMMITTED" else "PICKUP_REJECTED",
			before
		)
		updateAttributes(runtime)
		AnalyticsRuntime.recordForPlayer(player, "pickup_craft_timing", {
			action = "pickup",
			elapsedSeconds = math.clamp(math.floor(request.now), 0, 240),
		})
		return committed
	end)
end

local function confirmReplacement(player: Player, request: ConfirmRequest): Result
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players or player.UserId ~= request.userId then
		return { ok = false, reason = "INVENTORY_SERVICE_NOT_ACTIVE" }
	end
	local result = withPlayerLock(runtime, player.UserId, function(): Result
		local before = serverSequence(runtime, player.UserId)
		local prepared = runtime.model.prepareReplacement(request)
		recordStudioTrace(
			runtime,
			"replacement-prepare",
			request.nonce,
			player.UserId,
			request.pickupId,
			prepared.reason or if prepared.ok then "REPLACEMENT_READY" else "REPLACEMENT_REJECTED",
			before
		)
		if not prepared.ok then
			return prepared
		end
		local claimed = SpawnService.claimForInventory(
			player,
			request.pickupId,
			request.pickupGeneration,
			request.pickupVersion,
			request.nonce
		)
		recordStudioTrace(
			runtime,
			"spawn-claim",
			request.nonce,
			player.UserId,
			request.pickupId,
			claimed.reason or if claimed.ok then "CLAIM_OK" else "CLAIM_FAILED",
			before
		)
		if not claimed.ok then
			return { ok = false, reason = claimed.reason or "INVENTORY_WORLD_CLAIM_FAILED" }
		end
		local committed = runtime.model.commitReplacement(request)
		recordStudioTrace(
			runtime,
			"replacement-commit",
			request.nonce,
			player.UserId,
			request.pickupId,
			committed.reason
				or if committed.ok then "REPLACEMENT_COMMITTED" else "REPLACEMENT_REJECTED",
			before
		)
		if committed.drop ~= nil then
			SpawnService.publishInventoryDrop(player, committed.drop)
		end
		updateAttributes(runtime)
		return committed
	end)
	runtime.nextClientSequence[player.UserId] =
		math.max(runtime.nextClientSequence[player.UserId] or 0, request.clientSequence)
	return result
end

local function dropRequest(
	runtime: Runtime,
	player: Player,
	traceId: string,
	pickupId: string,
	generation: number
): Result
	return withPlayerLock(runtime, player.UserId, function(): Result
		local before = serverSequence(runtime, player.UserId)
		local result = runtime.model.claimDrop(
			player.UserId,
			pickupId,
			generation,
			now(),
			traceId,
			nextClientSequence(runtime, player.UserId)
		)
		recordStudioTrace(
			runtime,
			"drop-claim",
			traceId,
			player.UserId,
			pickupId,
			result.reason or if result.ok then "DROP_CLAIMED" else "DROP_REJECTED",
			before
		)
		if result.ok or result.reason == "DROP_EXPIRED" or result.reason == "DROP_NOT_WORLD" then
			SpawnService.removeInventoryDrop(pickupId)
		end
		updateAttributes(runtime)
		return result
	end)
end

local function applyRound(runtime: Runtime, snapshot: RoundSnapshot)
	if snapshot.phase == "Phase1Opening" and snapshot.roundId ~= runtime.startedRoundId then
		runtime.model.beginRound(snapshot.roundId, snapshot.activeRosterUserIds, now())
		runtime.startedRoundId = snapshot.roundId
	elseif snapshot.phase == "Transition" then
		runtime.model.transition(now())
		SpawnService.clearInventoryDrops()
	elseif snapshot.phase == "WAITING_FOR_6" or snapshot.phase == "Results" then
		runtime.model.endRound(now())
		SpawnService.clearInventoryDrops()
	else
		runtime.model.setPhase(snapshot.phase, now())
	end
	updateAttributes(runtime)
end

local function start()
	if activeRuntime ~= nil then
		return
	end
	local runtime: Runtime = {
		model = InventoryModel.new(),
		roundDisconnect = nil,
		playerConnection = nil,
		heartbeat = nil,
		busy = {},
		nextClientSequence = {},
		startedRoundId = 0,
	}
	activeRuntime = runtime
	SpawnService.setInventoryPickupHandler(
		function(
			player: Player,
			traceId: string,
			pickupId: string,
			pickupVersion: number,
			pickupGeneration: number,
			ingredientId: IngredientId
		)
			if activeRuntime == runtime then
				local before = serverSequence(runtime, player.UserId)
				recordStudioTrace(
					runtime,
					"studio-client-intent",
					traceId,
					player.UserId,
					pickupId,
					"pickup",
					before
				)
				return pickupRequest(
					runtime,
					player,
					traceId,
					pickupId,
					pickupVersion,
					pickupGeneration,
					ingredientId
				)
			end
			return { ok = false, reason = "INVENTORY_SERVICE_NOT_ACTIVE" }
		end
	)
	SpawnService.setInventoryDropHandler(
		function(player: Player, traceId: string, pickupId: string, generation: number)
			if activeRuntime == runtime then
				local before = serverSequence(runtime, player.UserId)
				recordStudioTrace(
					runtime,
					"studio-client-intent",
					traceId,
					player.UserId,
					pickupId,
					"drop",
					before
				)
				return dropRequest(runtime, player, traceId, pickupId, generation)
			end
			return { ok = false, reason = "INVENTORY_SERVICE_NOT_ACTIVE" }
		end
	)
	runtime.roundDisconnect = RoundService.observe(function(snapshot: RoundSnapshot)
		if activeRuntime == runtime then
			applyRound(runtime, snapshot)
		end
	end)
	runtime.playerConnection = Players.PlayerRemoving:Connect(
		function(player: Player, reason: Enum.PlayerExitReason)
			if activeRuntime == runtime then
				local before = serverSequence(runtime, player.UserId)
				runtime.model.disconnect(player.UserId, now())
				recordStudioTrace(
					runtime,
					"player-removing",
					"player-removing",
					player.UserId,
					"",
					tostring(reason),
					before
				)
				SpawnService.clearInventoryDropsForOwner(player.UserId)
				updateAttributes(runtime)
			end
		end
	)
	runtime.heartbeat = RunService.Heartbeat:Connect(function()
		if activeRuntime == runtime then
			runtime.model.step(now())
			SpawnService.reconcileInventoryDrops(runtime.model.snapshot().drops)
			updateAttributes(runtime)
		end
	end)
end

local function stop()
	local runtime = activeRuntime
	activeRuntime = nil
	if runtime == nil then
		return
	end
	if runtime.roundDisconnect ~= nil then
		runtime.roundDisconnect()
	end
	if runtime.playerConnection ~= nil then
		runtime.playerConnection:Disconnect()
	end
	if runtime.heartbeat ~= nil then
		runtime.heartbeat:Disconnect()
	end
	SpawnService.setInventoryPickupHandler(nil)
	SpawnService.setInventoryDropHandler(nil)
	SpawnService.clearInventoryDrops()
	runtime.model.endRound(now())
	ReplicatedStorage:SetAttribute("FoodChainInventoryRoundId", nil)
	ReplicatedStorage:SetAttribute("FoodChainInventoryDropCount", 0)
	ReplicatedStorage:SetAttribute("FoodChainInventoryRawCount", 0)
end

local function getActiveHarnessForStudioTests(): Harness?
	if not studioAccessAllowed() then
		error("INVENTORY_STUDIO_ACCESS_DENIED")
	end
	return if activeRuntime == nil then nil else activeRuntime.model
end

local function getActiveHarness(): Harness?
	return if activeRuntime == nil then nil else activeRuntime.model
end

local function getActiveLoadout(userId: number): { string }
	local runtime = activeRuntime
	if runtime == nil then
		return {}
	end
	for _, player in runtime.model.snapshot().players do
		if player.userId == userId then
			local result: { string } = {}
			for _, activeId in player.active do
				if activeId ~= nil then
					table.insert(result, activeId)
				end
			end
			return result
		end
	end
	return {}
end

local function getUtilityLoadout(userId: number): string?
	local runtime = activeRuntime
	if runtime == nil then
		return nil
	end
	for _, player in runtime.model.snapshot().players do
		if player.userId == userId then
			return player.utilityType
		end
	end
	return nil
end

local function sealRawForGadget(
	player: Player,
	reference: GadgetRawRef,
	nowValue: number,
	sealedUntil: number
): Result
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "INVENTORY_SERVICE_NOT_ACTIVE" }
	end
	if forcedGadgetRejection ~= nil and forcedGadgetRejection.kind == "seal" then
		local failure = forcedGadgetRejection
		forcedGadgetRejection = nil
		return { ok = false, reason = failure.reason }
	end
	return withPlayerLock(runtime, player.UserId, function(): Result
		local result =
			runtime.model.sealRawForGadget(player.UserId, reference, nowValue, sealedUntil)
		updateAttributes(runtime)
		return result
	end)
end

local function transferRawForGadget(
	actor: Player,
	target: Player,
	reference: GadgetTransferRef,
	nowValue: number
): Result
	local runtime = activeRuntime
	if runtime == nil or actor.Parent ~= Players or target.Parent ~= Players then
		return { ok = false, reason = "INVENTORY_SERVICE_NOT_ACTIVE" }
	end
	if forcedGadgetRejection ~= nil and forcedGadgetRejection.kind == "transfer" then
		local failure = forcedGadgetRejection
		forcedGadgetRejection = nil
		return { ok = false, reason = failure.reason }
	end
	return withPlayersLock(runtime, actor.UserId, target.UserId, function(): Result
		local result =
			runtime.model.transferRawForGadget(actor.UserId, target.UserId, reference, nowValue)
		updateAttributes(runtime)
		return result
	end)
end

local function rawReferences(runtime: Runtime, userId: number): { GadgetRawRef }?
	for _, player in runtime.model.snapshot().players do
		if player.userId == userId then
			local references: { GadgetRawRef } = {}
			for _, slot in player.slots do
				local item = slot.item
				if item ~= nil then
					table.insert(references, {
						userId = userId,
						slotId = slot.slotId,
						slotVersion = slot.version,
						itemId = item.itemId,
						itemVersion = item.version,
						state = item.state,
						sealedUntil = item.sealedUntil,
					})
				end
			end
			table.sort(references, function(left, right)
				return left.slotId < right.slotId
			end)
			return references
		end
	end
	return nil
end

local function sealCandidateForGadget(player: Player, nowValue: number): (GadgetRawRef?, string?)
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return nil, "INVENTORY_SERVICE_NOT_ACTIVE"
	end
	local references = rawReferences(runtime, player.UserId)
	if references == nil then
		return nil, "GADGET_INVENTORY_UNAVAILABLE"
	end
	for _, reference in references do
		if reference.state == "Bag" and (reference.sealedUntil or 0) <= nowValue then
			return reference, nil
		end
	end
	return nil, "SEAL_TARGET_INVALID"
end

local function theftCandidateForGadget(
	actor: Player,
	target: Player,
	nowValue: number
): (GadgetTransferRef?, string?)
	local runtime = activeRuntime
	if runtime == nil or actor.Parent ~= Players or target.Parent ~= Players then
		return nil, "INVENTORY_SERVICE_NOT_ACTIVE"
	end
	local actorReferences = rawReferences(runtime, actor.UserId)
	local targetReferences = rawReferences(runtime, target.UserId)
	if actorReferences == nil or targetReferences == nil or #targetReferences < 3 then
		return nil, "THEFT_TARGET_INVALID"
	end
	local occupied: { [number]: boolean } = {}
	for _, reference in actorReferences do
		occupied[reference.slotId] = true
	end
	local destinationSlotId: number? = nil
	for slotId = 1, 6 do
		if not occupied[slotId] then
			destinationSlotId = slotId
			break
		end
	end
	if destinationSlotId == nil then
		return nil, "THEFT_TARGET_INVALID"
	end
	local source: GadgetRawRef? = nil
	for _, reference in targetReferences do
		if reference.state == "Bag" and (reference.sealedUntil or 0) <= nowValue then
			source = reference
			break
		end
	end
	if source == nil then
		return nil, "THEFT_NO_ELIGIBLE_ITEM"
	end
	local actorSnapshot = runtime.model.snapshot()
	for _, player in actorSnapshot.players do
		if player.userId == actor.UserId then
			local slot = player.slots[destinationSlotId]
			return {
				source = source,
				destinationSlotId = destinationSlotId,
				destinationSlotVersion = slot.version,
			},
				nil
		end
	end
	return nil, "GADGET_INVENTORY_UNAVAILABLE"
end

local function prepareGadgetStudioInventoryForTests(players: { Player }): any
	if not gadgetStudioAccessAllowed() then
		error("GADGET_INVENTORY_STUDIO_SETUP_DENIED")
	end
	local runtime = activeRuntime
	if runtime == nil or #players ~= 6 then
		error("GADGET_INVENTORY_STUDIO_SETUP_INVALID")
	end
	local roster: { number } = {}
	for _, player in players do
		table.insert(roster, player.UserId)
	end
	local roundId = 11011
	local begun = runtime.model.beginRound(roundId, roster, now())
	if not begun.ok then
		error(`GADGET_INVENTORY_STUDIO_BEGIN_FAILED:{tostring(begun.reason)}`)
	end
	runtime.model.setPhase("Phase1Main", now())
	local ingredients: { IngredientId } = { "Claw", "Fang", "Venom", "Shell" }
	for _, player in players do
		for index, ingredientId in ingredients do
			local request: PickupRequest = {
				userId = player.UserId,
				roundId = roundId,
				nonce = `todo11-seed:{player.UserId}:{index}`,
				clientSequence = index,
				now = now(),
				pickupId = `todo11-seed-pickup:{player.UserId}:{index}`,
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = ingredientId,
			}
			local inserted = runtime.model.commitPickup(request, index)
			if not inserted.ok then
				error(`GADGET_INVENTORY_STUDIO_SEED_FAILED:{tostring(inserted.reason)}`)
			end
		end
	end
	updateAttributes(runtime)
	return runtime.model.snapshot()
end

local function getGadgetSnapshot(): any?
	local runtime = activeRuntime
	return if runtime then runtime.model.snapshot() else nil
end

local function rejectNextGadgetMutationForStudioTests(kind: string, reason: string)
	if
		not gadgetStudioAccessAllowed()
		or (kind ~= "seal" and kind ~= "transfer")
		or reason == ""
	then
		error("GADGET_INVENTORY_REJECTION_INJECTION_DENIED")
	end
	forcedGadgetRejection = { kind = kind, reason = reason }
end

local function getStudioTraceForStudioTests(): { StudioTrace }
	if not studioAccessAllowed() then
		error("INVENTORY_STUDIO_ACCESS_DENIED")
	end
	return table.clone(studioTraces)
end

local function clearStudioTraceForStudioTests()
	if not studioAccessAllowed() then
		error("INVENTORY_STUDIO_ACCESS_DENIED")
	end
	table.clear(studioTraces)
end

InventoryService.newHarness = InventoryModel.new
InventoryService.start = start
InventoryService.stop = stop
InventoryService.confirmReplacement = confirmReplacement
InventoryService.getActiveHarnessForStudioTests = getActiveHarnessForStudioTests
InventoryService.getActiveHarness = getActiveHarness
InventoryService.getActiveLoadout = getActiveLoadout
InventoryService.getUtilityLoadout = getUtilityLoadout
InventoryService.sealRawForGadget = sealRawForGadget
InventoryService.transferRawForGadget = transferRawForGadget
InventoryService.sealCandidateForGadget = sealCandidateForGadget
InventoryService.theftCandidateForGadget = theftCandidateForGadget
InventoryService.prepareGadgetStudioInventoryForTests = prepareGadgetStudioInventoryForTests
InventoryService.getGadgetSnapshot = getGadgetSnapshot
InventoryService.rejectNextGadgetMutationForStudioTests = rejectNextGadgetMutationForStudioTests
InventoryService.getStudioTraceForStudioTests = getStudioTraceForStudioTests
InventoryService.clearStudioTraceForStudioTests = clearStudioTraceForStudioTests

return table.freeze(InventoryService)
