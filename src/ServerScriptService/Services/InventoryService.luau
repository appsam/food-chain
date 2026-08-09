--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local Types = require(ReplicatedStorage.Shared.Types)
local RoundService = require(script.Parent.RoundService)
local SpawnService = require(script.Parent.SpawnService)

type IngredientId = Types.IngredientId
type RoundSnapshot = Types.RoundSnapshot
type PickupRequest = InventoryModel.PickupRequest
type ConfirmRequest = InventoryModel.ConfirmRequest
type Result = InventoryModel.Result
type Harness = InventoryModel.Harness

type Runtime = {
	model: Harness,
	roundDisconnect: (() -> ())?,
	playerConnection: RBXScriptConnection?,
	heartbeat: RBXScriptConnection?,
	busy: { [number]: boolean },
	nextClientSequence: { [number]: number },
	startedRoundId: number,
}

local InventoryService = {}
local activeRuntime: Runtime? = nil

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
	pickupId: string,
	pickupVersion: number,
	pickupGeneration: number,
	ingredientId: IngredientId
): Result
	return withPlayerLock(runtime, player.UserId, function(): Result
		local sequence = nextClientSequence(runtime, player.UserId)
		local request: PickupRequest = {
			userId = player.UserId,
			roundId = runtime.model.snapshot().roundId,
			nonce = string.format("pickup:%s:%d:%d", pickupId, pickupVersion, pickupGeneration),
			clientSequence = sequence,
			now = now(),
			pickupId = pickupId,
			pickupVersion = pickupVersion,
			pickupGeneration = pickupGeneration,
			ingredientId = ingredientId,
		}
		local prepared = runtime.model.preparePickup(request)
		if not prepared.ok then
			updateAttributes(runtime)
			return prepared
		end
		if prepared.slotId == nil then
			return { ok = false, reason = "INVENTORY_PREPARED_SLOT_MISSING" }
		end
		local claimed = SpawnService.claimForInventory(player, pickupId, pickupGeneration)
		if not claimed.ok then
			return { ok = false, reason = claimed.reason or "INVENTORY_WORLD_CLAIM_FAILED" }
		end
		local committed = runtime.model.commitPickup(request, prepared.slotId)
		updateAttributes(runtime)
		return committed
	end)
end

local function confirmReplacement(player: Player, request: ConfirmRequest): Result
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players or player.UserId ~= request.userId then
		return { ok = false, reason = "INVENTORY_SERVICE_NOT_ACTIVE" }
	end
	return withPlayerLock(runtime, player.UserId, function(): Result
		local prepared = runtime.model.prepareReplacement(request)
		if not prepared.ok then
			return prepared
		end
		local claimed =
			SpawnService.claimForInventory(player, request.pickupId, request.pickupGeneration)
		if not claimed.ok then
			return { ok = false, reason = claimed.reason or "INVENTORY_WORLD_CLAIM_FAILED" }
		end
		local committed = runtime.model.commitReplacement(request)
		if committed.drop ~= nil then
			SpawnService.publishInventoryDrop(player, committed.drop)
		end
		updateAttributes(runtime)
		return committed
	end)
end

local function dropRequest(
	runtime: Runtime,
	player: Player,
	pickupId: string,
	generation: number
): Result
	return withPlayerLock(runtime, player.UserId, function(): Result
		local result = runtime.model.claimDrop(
			player.UserId,
			pickupId,
			generation,
			now(),
			string.format("drop:%s:%d", pickupId, generation),
			nextClientSequence(runtime, player.UserId)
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
			pickupId: string,
			pickupVersion: number,
			pickupGeneration: number,
			ingredientId: IngredientId
		)
			if activeRuntime == runtime then
				pickupRequest(
					runtime,
					player,
					pickupId,
					pickupVersion,
					pickupGeneration,
					ingredientId
				)
			end
		end
	)
	SpawnService.setInventoryDropHandler(
		function(player: Player, pickupId: string, generation: number)
			if activeRuntime == runtime then
				dropRequest(runtime, player, pickupId, generation)
			end
		end
	)
	runtime.roundDisconnect = RoundService.observe(function(snapshot: RoundSnapshot)
		if activeRuntime == runtime then
			applyRound(runtime, snapshot)
		end
	end)
	runtime.playerConnection = Players.PlayerRemoving:Connect(function(player: Player)
		if activeRuntime == runtime then
			runtime.model.disconnect(player.UserId, now())
			SpawnService.clearInventoryDropsForOwner(player.UserId)
			updateAttributes(runtime)
		end
	end)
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
	if not RunService:IsStudio() then
		error("INVENTORY_STUDIO_ACCESS_DENIED")
	end
	return if activeRuntime == nil then nil else activeRuntime.model
end

InventoryService.newHarness = InventoryModel.new
InventoryService.start = start
InventoryService.stop = stop
InventoryService.confirmReplacement = confirmReplacement
InventoryService.getActiveHarnessForStudioTests = getActiveHarnessForStudioTests

return table.freeze(InventoryService)
