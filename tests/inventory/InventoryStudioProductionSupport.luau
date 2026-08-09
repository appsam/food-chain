--!strict

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local RoundService = require(ServerScriptService.Services.RoundService)
local SpawnService = require(ServerScriptService.Services.SpawnService)

type PickupView = SpawnModel.PickupView
type PlayerSnapshot = InventoryModel.PlayerSnapshot

local Support = {}

local function expect(condition: boolean, message: string)
	if not condition then
		error("TODO9_PRODUCTION_EXPECTATION_FAILED:" .. message)
	end
end

local function equal(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(
			string.format(
				"TODO9_PRODUCTION_EQUAL_FAILED:%s expected=%s actual=%s",
				message,
				tostring(expected),
				tostring(actual)
			)
		)
	end
end

local function waitUntil(label: string, seconds: number, predicate: () -> boolean)
	local deadline = os.clock() + seconds
	repeat
		if predicate() then
			return
		end
		task.wait()
	until os.clock() >= deadline
	error("TODO9_PRODUCTION_TIMEOUT:" .. label)
end

local function json(value: unknown): string
	return HttpService:JSONEncode(value)
end

local function players(): { Player }
	waitUntil("two connected clients", 60, function(): boolean
		return #Players:GetPlayers() == 2
	end)
	local result = Players:GetPlayers()
	table.sort(result, function(left: Player, right: Player): boolean
		return left.UserId < right.UserId
	end)
	return result
end

local function inventoryHarness(): InventoryModel.Harness
	local harness = InventoryService.getActiveHarnessForStudioTests()
	if harness == nil then
		error("TODO9_INVENTORY_SERVICE_HARNESS_MISSING")
	end
	return harness
end

local function spawnHarness(): SpawnModel.Harness
	local harness = SpawnService.getActiveHarnessForStudioTests()
	if harness == nil then
		error("TODO9_SPAWN_SERVICE_HARNESS_MISSING")
	end
	return harness
end

local function playerSnapshot(userId: number): PlayerSnapshot
	for _, snapshot in inventoryHarness().snapshot().players do
		if snapshot.userId == userId then
			return snapshot
		end
	end
	error("TODO9_INVENTORY_PLAYER_MISSING:" .. tostring(userId))
end

local function pickupById(pickupId: string): PickupView?
	for _, pickup in spawnHarness().snapshot().pickups do
		if pickup.id == pickupId then
			return pickup
		end
	end
	return nil
end

local function startRound(seed: number)
	RoundService.stop()
	InventoryService.stop()
	InventoryService.clearStudioTraceForStudioTests()
	SpawnService.clearStudioBoundaryTraceForStudioTests()
	local round = RoundService.startForStudioTests({
		seed = seed,
		durations = {
			Intermission = 0.15,
			Phase1Opening = 120,
			Phase1Main = 120,
			Phase1Frenzy = 120,
			Transition = 120,
			Phase2 = 120,
			Results = 120,
		},
	})
	InventoryService.start()
	waitUntil("live opening and pickups", 10, function(): boolean
		return round.snapshot().phase == "Phase1Opening" and #spawnHarness().snapshot().pickups >= 8
	end)
	InventoryService.clearStudioTraceForStudioTests()
	SpawnService.clearStudioBoundaryTraceForStudioTests()
end

local function createCommandRemote(): (RemoteEvent, { [string]: number }, RBXScriptConnection)
	local existing = ReplicatedStorage:FindFirstChild("FoodChainTodo9InventoryClientCommand")
	local remote: RemoteEvent
	if
		existing ~= nil
		and existing:IsA("RemoteEvent")
		and existing:GetAttribute("OwnedBy") == "Todo9InventoryProductionTest"
	then
		remote = existing
	else
		if existing ~= nil then
			existing:Destroy()
		end
		remote = Instance.new("RemoteEvent")
		remote.Name = "FoodChainTodo9InventoryClientCommand"
		remote:SetAttribute("OwnedBy", "Todo9InventoryProductionTest")
		remote.Parent = ReplicatedStorage
	end
	local acknowledgements: { [string]: number } = {}
	local connection = remote.OnServerEvent:Connect(function(player: Player, verb, traceId, userId)
		if verb == "sent" and type(traceId) == "string" and userId == player.UserId then
			acknowledgements[traceId] = player.UserId
		end
	end)
	return remote, acknowledgements, connection
end

local function sendIntent(
	remote: RemoteEvent,
	acknowledgements: { [string]: number },
	player: Player,
	operation: string,
	traceId: string,
	pickup: PickupView,
	positionOverride: Vector3?
)
	local character = player.Character or player.CharacterAdded:Wait()
	character:PivotTo(CFrame.new(positionOverride or pickup.position + Vector3.new(0, 2, 0)))
	remote:FireClient(
		player,
		operation,
		traceId,
		pickup.id,
		pickup.generation,
		pickup.generation,
		pickup.ingredientId,
		positionOverride or pickup.position + Vector3.new(0, 2, 0)
	)
	waitUntil("client acknowledgement " .. traceId, 10, function(): boolean
		return acknowledgements[traceId] == player.UserId
	end)
	waitUntil("service trace " .. traceId, 10, function(): boolean
		for _, trace in InventoryService.getStudioTraceForStudioTests() do
			if trace.traceId == traceId and trace.stage == "studio-client-intent" then
				return true
			end
		end
		return false
	end)
end

Support.expect = expect
Support.equal = equal
Support.waitUntil = waitUntil
Support.json = json
Support.players = players
Support.inventoryHarness = inventoryHarness
Support.spawnHarness = spawnHarness
Support.playerSnapshot = playerSnapshot
Support.pickupById = pickupById
Support.startRound = startRound
Support.createCommandRemote = createCommandRemote
Support.sendIntent = sendIntent
Support.InventoryService = InventoryService
Support.SpawnService = SpawnService
Support.RoundService = RoundService

return table.freeze(Support)
