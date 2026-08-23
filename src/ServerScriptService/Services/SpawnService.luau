--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ServerScriptService.World.WorldConfig)
local RoundService = require(script.Parent.RoundService)

type IngredientGrantRequest = Types.IngredientGrantRequest
type IngredientClaimReceipt = Types.IngredientClaimReceipt
type IngredientCompassPing = Types.IngredientCompassPing
type RoundSnapshot = Types.RoundSnapshot
type Harness = SpawnModel.Harness
type PickupView = SpawnModel.PickupView
type Socket = SpawnModel.Socket
type PlayerPosition = SpawnModel.PlayerPosition
type Result = SpawnModel.Result
export type ClaimObserver = (IngredientGrantRequest, IngredientClaimReceipt) -> ()
export type InventoryPickupHandler = (
	Player,
	string,
	string,
	number,
	number,
	Types.IngredientId
) -> InventoryModel.Result
export type InventoryDropHandler = (Player, string, string, number) -> InventoryModel.Result
type InventoryDrop = InventoryModel.DropView

export type StudioBoundaryTrace = {
	stage: string,
	traceId: string,
	userId: number,
	pickupId: string,
	reason: string,
}
type RemoteIngressWitness = {
	remoteName: string,
	handlerInvocations: number,
	admitted: boolean,
	reason: string?,
	mutationBefore: number,
	mutationAfter: number,
}

type Runtime = {
	model: Harness,
	folder: Folder,
	pickupsById: { [string]: Part },
	inventoryDropsById: { [string]: Part },
	heartbeat: RBXScriptConnection?,
	roundDisconnect: (() -> ())?,
	compassConnection: RBXScriptConnection?,
	studioIntentConnection: RBXScriptConnection?,
	securityConnection: RBXScriptConnection,
	compassBoundary: SecurityBoundary.IngressBoundary,
	studioIntentBoundary: SecurityBoundary.IngressBoundary,
	compassIngress: (Player, { unknown }) -> RemoteIngressWitness,
	studioIntentIngress: (Player, { unknown }) -> RemoteIngressWitness,
	ownedRemotes: { RemoteEvent },
	timeOffset: number,
}

local SpawnService = {}
local activeRuntime: Runtime? = nil
local claimObservers: { [number]: ClaimObserver } = {}
local nextClaimObserverId = 0
local inventoryPickupHandler: InventoryPickupHandler? = nil
local inventoryDropHandler: InventoryDropHandler? = nil
local studioBoundaryTraces: { StudioBoundaryTrace } = {}

local COMPASS_REQUEST_REMOTE_NAME = "FoodChainCompassRequest"
local COMPASS_PING_REMOTE_NAME = "FoodChainCompassPing"
local SUPPLY_FOLDER_NAME = "FoodChainIngredientSupply"
local STUDIO_INTENT_REMOTE_NAME = "FoodChainTodo9InventoryIntent"

local function recordAdmission(ok: boolean)
	local attribute = if ok then "FoodChainSecurityAccepted" else "FoodChainSecurityDenied"
	local current = ReplicatedStorage:GetAttribute(attribute)
	ReplicatedStorage:SetAttribute(
		attribute,
		(if type(current) == "number" then current else 0) + 1
	)
end

local function securityMutationCount(): number
	local accepted = ReplicatedStorage:GetAttribute("FoodChainSecurityAccepted")
	local denied = ReplicatedStorage:GetAttribute("FoodChainSecurityDenied")
	return (if type(accepted) == "number" then accepted else 0)
		+ (if type(denied) == "number" then denied else 0)
end

local function studioAccessAllowed(): boolean
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	return RunService:IsStudio()
		and type(rawArgs) == "string"
		and (
			string.sub(rawArgs, 1, 12) == "todo7:spawn:"
			or string.sub(rawArgs, 1, 16) == "todo9:inventory:"
		)
end

local function recordStudioBoundary(
	stage: string,
	traceId: string,
	userId: number,
	pickupId: string,
	reason: string
)
	if studioAccessAllowed() then
		table.insert(
			studioBoundaryTraces,
			table.freeze({
				stage = stage,
				traceId = traceId,
				userId = userId,
				pickupId = pickupId,
				reason = reason,
			})
		)
	end
end

local function ensureRemote(name: string): (RemoteEvent, boolean)
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil and not existing:IsA("RemoteEvent") then
		error("SPAWN_REMOTE_TYPE_INVALID:" .. name)
	end
	if existing ~= nil and existing:IsA("RemoteEvent") then
		return existing, false
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote:SetAttribute("OwnedBy", "FoodChainSpawnService")
	remote.Parent = ReplicatedStorage
	return remote, true
end

local function getCharacterPosition(player: Player): Vector3?
	local character = player.Character
	local root = if character == nil then nil else character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function runtimeNow(runtime: Runtime): number
	return Workspace:GetServerTimeNow() + runtime.timeOffset
end

local function updateSupplyAttributes(runtime: Runtime)
	local snapshot = runtime.model.snapshot()
	ReplicatedStorage:SetAttribute("FoodChainActivePickupCount", snapshot.activeCount)
	ReplicatedStorage:SetAttribute("FoodChainClaimReceiptCount", snapshot.receiptCount)
	ReplicatedStorage:SetAttribute("FoodChainSpawnRoundId", snapshot.roundId)
	ReplicatedStorage:SetAttribute("FoodChainSpawnGeneration", snapshot.roundGeneration)
end

local function publishClaim(grant: IngredientGrantRequest, receipt: IngredientClaimReceipt)
	local observerIds: { number } = {}
	for observerId in claimObservers do
		table.insert(observerIds, observerId)
	end
	table.sort(observerIds)
	for _, observerId in observerIds do
		local observer = claimObservers[observerId]
		if observer ~= nil then
			local ok, observerError = pcall(observer, grant, receipt)
			if not ok then
				warn("SPAWN_CLAIM_OBSERVER_ERROR:" .. tostring(observerError))
			end
		end
	end
end

local function pickupColor(id: Types.IngredientId): Color3
	if id == "Claw" then
		return Color3.fromRGB(231, 102, 91)
	elseif id == "Fang" then
		return Color3.fromRGB(236, 224, 190)
	elseif id == "Venom" then
		return Color3.fromRGB(124, 218, 101)
	elseif id == "Shell" then
		return Color3.fromRGB(85, 164, 205)
	elseif id == "Bone" then
		return Color3.fromRGB(210, 201, 175)
	elseif id == "Meat" then
		return Color3.fromRGB(194, 72, 78)
	elseif id == "Wing" then
		return Color3.fromRGB(164, 204, 236)
	elseif id == "Eye" then
		return Color3.fromRGB(238, 197, 66)
	elseif id == "Tail" then
		return Color3.fromRGB(184, 118, 211)
	end
	return Color3.fromRGB(220, 94, 161)
end

local function setPickupAttributes(part: Part, pickup: PickupView)
	part:SetAttribute("OwnedBy", "FoodChainSpawnService")
	part:SetAttribute("SpawnState", "Active")
	part:SetAttribute("PickupId", pickup.id)
	part:SetAttribute("PickupGeneration", pickup.generation)
	part:SetAttribute("PickupVersion", pickup.generation)
	part:SetAttribute("IngredientId", pickup.ingredientId)
	part:SetAttribute("SocketId", pickup.socketId)
	part:SetAttribute("SectorId", pickup.sectorId)
	part:SetAttribute("RoundId", pickup.roundId)
end

local function materializePickup(runtime: Runtime, pickup: PickupView)
	if runtime.pickupsById[pickup.id] ~= nil then
		error("SPAWN_PICKUP_DUPLICATE_INSTANCE:" .. pickup.id)
	end
	local part = Instance.new("Part")
	part.Name = pickup.id
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(2.6, 2.6, 2.6)
	part.Position = pickup.position + Vector3.new(0, 2, 0)
	part.Color = pickupColor(pickup.ingredientId)
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
	part.CastShadow = false
	setPickupAttributes(part, pickup)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ServerClaimPrompt"
	prompt.ActionText = "Collect"
	prompt.ObjectText = pickup.ingredientId
	prompt.MaxActivationDistance = Items.Spawn.ClaimDistance
	prompt.RequiresLineOfSight = true
	prompt.HoldDuration = 0
	prompt.Parent = part
	part.Parent = runtime.folder
	CollectionService:AddTag(part, Items.Spawn.PickupTag)
	runtime.pickupsById[pickup.id] = part
	prompt.Triggered:Connect(function(player: Player)
		local current = activeRuntime
		if current ~= runtime or part.Parent == nil then
			return
		end
		local position = getCharacterPosition(player)
		local generation = part:GetAttribute("PickupGeneration")
		if position == nil or type(generation) ~= "number" then
			return
		end
		local version = part:GetAttribute("PickupVersion")
		local ingredient = part:GetAttribute("IngredientId")
		if
			inventoryPickupHandler ~= nil
			and type(version) == "number"
			and type(ingredient) == "string"
		then
			inventoryPickupHandler(
				player,
				"prompt:" .. pickup.id,
				pickup.id,
				version,
				generation,
				ingredient :: Types.IngredientId
			)
		else
			current.model.claim(player.UserId, pickup.id, generation, position, runtimeNow(current))
		end
		updateSupplyAttributes(current)
	end)
end

local function removePickup(runtime: Runtime, pickup: PickupView)
	local part = runtime.pickupsById[pickup.id]
	runtime.pickupsById[pickup.id] = nil
	if part ~= nil and part.Parent ~= nil then
		part:Destroy()
	end
end

local function relocatePickup(runtime: Runtime, pickup: PickupView)
	local part = runtime.pickupsById[pickup.id]
	if part == nil or part.Parent == nil then
		warn("SPAWN_RELOCATE_INSTANCE_MISSING:" .. pickup.id)
		return
	end
	part.Position = pickup.position + Vector3.new(0, 2, 0)
	setPickupAttributes(part, pickup)
end

local function collectSockets(): { Socket }
	local sockets: { Socket } = {}
	local stableIds: { [string]: boolean } = {}
	for _, instance in CollectionService:GetTagged(Items.Spawn.SocketTag) do
		if
			instance:IsA("BasePart")
			and instance.Parent ~= nil
			and instance:GetAttribute("SpatialKind") == "PickupSocket"
			and instance:GetAttribute("WorldVersion") == WorldConfig.Version
		then
			local stableId = instance:GetAttribute("StableId")
			local sectorId = instance:GetAttribute("SectorId")
			if
				type(stableId) ~= "string"
				or stableId == ""
				or stableIds[stableId]
				or type(sectorId) ~= "string"
				or sectorId == ""
			then
				error("SPAWN_WORLD_SOCKET_METADATA_INVALID")
			end
			stableIds[stableId] = true
			table.insert(sockets, {
				id = stableId,
				sectorId = sectorId,
				position = instance.Position,
				authoredRisk = instance:GetAttribute(Items.Spawn.AuthoredRiskAttribute) == true,
			})
		end
	end
	table.sort(sockets, function(left: Socket, right: Socket): boolean
		return left.id < right.id
	end)
	return sockets
end

local function collectPlayerPositions(): { PlayerPosition }
	local positions: { PlayerPosition } = {}
	for _, player in Players:GetPlayers() do
		local position = getCharacterPosition(player)
		if position ~= nil then
			table.insert(positions, { userId = player.UserId, position = position })
		end
	end
	return positions
end

local function start()
	if activeRuntime ~= nil then
		return
	end
	local existingFolder = Workspace:FindFirstChild(SUPPLY_FOLDER_NAME)
	if existingFolder ~= nil then
		if
			existingFolder:IsA("Folder")
			and existingFolder:GetAttribute("OwnedBy") == "FoodChainSpawnService"
		then
			existingFolder:Destroy()
		else
			error("SPAWN_SUPPLY_FOLDER_CONFLICT")
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = SUPPLY_FOLDER_NAME
	folder:SetAttribute("OwnedBy", "FoodChainSpawnService")
	folder.Parent = Workspace

	local compassRequest, ownsCompassRequest = ensureRemote(COMPASS_REQUEST_REMOTE_NAME)
	local compassPing, ownsCompassPing = ensureRemote(COMPASS_PING_REMOTE_NAME)
	local studioIntent: RemoteEvent? = nil
	local ownsStudioIntent = false
	if studioAccessAllowed() then
		studioIntent, ownsStudioIntent = ensureRemote(STUDIO_INTENT_REMOTE_NAME)
	end
	local ownedRemotes: { RemoteEvent } = {}
	if ownsCompassRequest then
		table.insert(ownedRemotes, compassRequest)
	end
	if ownsCompassPing then
		table.insert(ownedRemotes, compassPing)
	end
	if ownsStudioIntent and studioIntent ~= nil then
		table.insert(ownedRemotes, studioIntent)
	end

	local runtimeRef: Runtime? = nil
	local model = SpawnModel.new({
		seed = 7302026,
		sockets = collectSockets(),
		altarPosition = WorldConfig.Altar.Center,
		onSpawn = function(pickup: PickupView)
			local runtime = runtimeRef
			if runtime ~= nil then
				materializePickup(runtime, pickup)
				updateSupplyAttributes(runtime)
			end
		end,
		onRemove = function(pickup: PickupView, _reason: string)
			local runtime = runtimeRef
			if runtime ~= nil then
				removePickup(runtime, pickup)
				updateSupplyAttributes(runtime)
			end
		end,
		onRelocate = function(pickup: PickupView)
			local runtime = runtimeRef
			if runtime ~= nil then
				relocatePickup(runtime, pickup)
				updateSupplyAttributes(runtime)
			end
		end,
		onGrant = function(grant: IngredientGrantRequest, receipt: IngredientClaimReceipt)
			publishClaim(grant, receipt)
			local runtime = runtimeRef
			if runtime ~= nil then
				updateSupplyAttributes(runtime)
			end
		end,
		onCompass = function(userId: number, ping: IngredientCompassPing)
			local player = Players:GetPlayerByUserId(userId)
			if player ~= nil then
				compassPing:FireClient(player, ping)
			end
		end,
	})
	local compassBoundary = SecurityBoundary.newIngressBoundary()
	local studioIntentBoundary = SecurityBoundary.newIngressBoundary()
	local runtimeRefForIngress: Runtime? = nil
	local function handleCompassIngress(player: Player, payload: { unknown }): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local runtime = runtimeRefForIngress
		if runtime == nil or activeRuntime ~= runtime then
			return {
				remoteName = COMPASS_REQUEST_REMOTE_NAME,
				handlerInvocations = 0,
				admitted = false,
				reason = "SPAWN_SERVICE_INACTIVE",
				mutationBefore = mutationBefore,
				mutationAfter = mutationBefore,
			}
		end
		local admission = runtime.compassBoundary:admit(tostring(player.UserId), payload, nil)
		recordAdmission(admission.ok)
		if admission.ok then
			model.setPlayers(collectPlayerPositions())
			model.requestCompass(player.UserId, runtimeNow(runtime))
			updateSupplyAttributes(runtime)
		end
		return {
			remoteName = COMPASS_REQUEST_REMOTE_NAME,
			handlerInvocations = 1,
			admitted = admission.ok,
			reason = admission.reason,
			mutationBefore = mutationBefore,
			mutationAfter = securityMutationCount(),
		}
	end
	local function handleStudioIntentIngress(
		player: Player,
		tuple: { unknown }
	): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local runtime = runtimeRefForIngress
		if runtime == nil or activeRuntime ~= runtime then
			return {
				remoteName = STUDIO_INTENT_REMOTE_NAME,
				handlerInvocations = 0,
				admitted = false,
				reason = "SPAWN_SERVICE_INACTIVE",
				mutationBefore = mutationBefore,
				mutationAfter = mutationBefore,
			}
		end
		local admission = runtime.studioIntentBoundary:admit(tostring(player.UserId), tuple, nil)
		recordAdmission(admission.ok)
		local reason = admission.reason
		if admission.ok then
			local operation = tuple[1]
			local traceId = tuple[2]
			local pickupId = tuple[3]
			local pickupVersion = tuple[4]
			local pickupGeneration = tuple[5]
			local ingredientId = tuple[6]
			if
				type(operation) ~= "string"
				or type(traceId) ~= "string"
				or traceId == ""
				or type(pickupId) ~= "string"
				or type(pickupVersion) ~= "number"
				or type(pickupGeneration) ~= "number"
				or type(ingredientId) ~= "string"
			then
				reason = "SPAWN_STUDIO_INTENT_INVALID"
			else
				recordStudioBoundary(
					"studio-client-intent",
					traceId,
					player.UserId,
					pickupId,
					operation
				)
				if operation == "pickup" and inventoryPickupHandler ~= nil then
					inventoryPickupHandler(
						player,
						traceId,
						pickupId,
						pickupVersion,
						pickupGeneration,
						ingredientId :: Types.IngredientId
					)
				elseif operation == "drop" and inventoryDropHandler ~= nil then
					inventoryDropHandler(player, traceId, pickupId, pickupGeneration)
				end
			end
		end
		return {
			remoteName = STUDIO_INTENT_REMOTE_NAME,
			handlerInvocations = 1,
			admitted = admission.ok,
			reason = reason,
			mutationBefore = mutationBefore,
			mutationAfter = securityMutationCount(),
		}
	end
	local runtime: Runtime = {
		model = model,
		folder = folder,
		pickupsById = {},
		inventoryDropsById = {},
		heartbeat = nil,
		roundDisconnect = nil,
		compassConnection = nil,
		studioIntentConnection = nil,
		securityConnection = Players.PlayerRemoving:Connect(function(player: Player)
			compassBoundary:resetPlayer(tostring(player.UserId))
			studioIntentBoundary:resetPlayer(tostring(player.UserId))
		end),
		compassBoundary = compassBoundary,
		studioIntentBoundary = studioIntentBoundary,
		compassIngress = handleCompassIngress,
		studioIntentIngress = handleStudioIntentIngress,
		ownedRemotes = ownedRemotes,
		timeOffset = 0,
	}
	runtimeRefForIngress = runtime
	runtimeRef = runtime
	activeRuntime = runtime
	model.setPlayers(collectPlayerPositions())
	runtime.roundDisconnect = RoundService.observe(function(snapshot: RoundSnapshot)
		if activeRuntime ~= runtime then
			return
		end
		model.setPlayers(collectPlayerPositions())
		local result = model.applyRound({
			phase = snapshot.phase,
			roundId = snapshot.roundId,
			seed = snapshot.seed,
			rosterUserIds = snapshot.rosterUserIds,
			activeRosterUserIds = snapshot.activeRosterUserIds,
		}, runtimeNow(runtime))
		if not result.ok then
			warn("SPAWN_ROUND_OBSERVATION_REJECTED:" .. tostring(result.reason))
		end
		updateSupplyAttributes(runtime)
	end)
	runtime.heartbeat = RunService.Heartbeat:Connect(function()
		if activeRuntime ~= runtime then
			return
		end
		model.setPlayers(collectPlayerPositions())
		local result = model.step(runtimeNow(runtime))
		if not result.ok then
			warn("SPAWN_HEARTBEAT_REJECTED:" .. tostring(result.reason))
		end
		updateSupplyAttributes(runtime)
	end)
	runtime.compassConnection = compassRequest.OnServerEvent:Connect(
		function(player: Player, ...: unknown)
			handleCompassIngress(player, { ... })
		end
	)
	if studioIntent ~= nil then
		runtime.studioIntentConnection = studioIntent.OnServerEvent:Connect(
			function(
				player: Player,
				operation: unknown,
				traceId: unknown,
				pickupId: unknown,
				pickupVersion: unknown,
				pickupGeneration: unknown,
				ingredientId: unknown
			)
				handleStudioIntentIngress(player, {
					operation,
					traceId,
					pickupId,
					pickupVersion,
					pickupGeneration,
					ingredientId,
				})
			end
		)
	end
	updateSupplyAttributes(runtime)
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
	if runtime.heartbeat ~= nil then
		runtime.heartbeat:Disconnect()
	end
	if runtime.compassConnection ~= nil then
		runtime.compassConnection:Disconnect()
	end
	if runtime.studioIntentConnection ~= nil then
		runtime.studioIntentConnection:Disconnect()
	end
	runtime.securityConnection:Disconnect()
	runtime.compassBoundary:resetAll()
	runtime.studioIntentBoundary:resetAll()
	local snapshot = runtime.model.snapshot()
	runtime.model.applyRound({
		phase = "WAITING_FOR_6",
		roundId = snapshot.roundId,
		seed = nil,
		rosterUserIds = {},
		activeRosterUserIds = {},
	}, runtimeNow(runtime))
	if runtime.folder.Parent ~= nil then
		runtime.folder:Destroy()
	end
	for _, remote in runtime.ownedRemotes do
		if remote.Parent ~= nil then
			remote:Destroy()
		end
	end
	ReplicatedStorage:SetAttribute("FoodChainActivePickupCount", 0)
	ReplicatedStorage:SetAttribute("FoodChainClaimReceiptCount", 0)
	ReplicatedStorage:SetAttribute("FoodChainSpawnRoundId", nil)
	ReplicatedStorage:SetAttribute("FoodChainSpawnGeneration", nil)
end

local function observeClaims(observer: ClaimObserver): () -> ()
	nextClaimObserverId += 1
	local observerId = nextClaimObserverId
	claimObservers[observerId] = observer
	local disconnected = false
	return function()
		if not disconnected then
			disconnected = true
			claimObservers[observerId] = nil
		end
	end
end

local function setSelectedRecipe(player: Player, recipeId: string?): SpawnModel.Result
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "SPAWN_SERVICE_NOT_ACTIVE" }
	end
	return runtime.model.setSelectedRecipe(player.UserId, recipeId)
end

local function setInventoryPickupHandler(handler: InventoryPickupHandler?)
	inventoryPickupHandler = handler
end

local function setInventoryDropHandler(handler: InventoryDropHandler?)
	inventoryDropHandler = handler
end

local function claimForInventory(
	player: Player,
	pickupId: string,
	generation: number,
	version: number,
	traceId: string
): SpawnModel.ClaimResult
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "SPAWN_SERVICE_NOT_ACTIVE" }
	end
	local part = runtime.pickupsById[pickupId]
	if part == nil or part.Parent == nil or part:GetAttribute("SpawnState") ~= "Active" then
		recordStudioBoundary(
			"spawn-claim-for-inventory",
			traceId,
			player.UserId,
			pickupId,
			"CLAIM_PICKUP_NOT_ACTIVE"
		)
		return { ok = false, reason = "CLAIM_PICKUP_NOT_ACTIVE" }
	end
	if generation ~= part:GetAttribute("PickupGeneration") then
		recordStudioBoundary(
			"spawn-claim-for-inventory",
			traceId,
			player.UserId,
			pickupId,
			"CLAIM_GENERATION_STALE"
		)
		return { ok = false, reason = "CLAIM_GENERATION_STALE" }
	end
	if version ~= part:GetAttribute("PickupVersion") then
		recordStudioBoundary(
			"spawn-claim-for-inventory",
			traceId,
			player.UserId,
			pickupId,
			"CLAIM_VERSION_STALE"
		)
		return { ok = false, reason = "CLAIM_VERSION_STALE" }
	end
	local position = getCharacterPosition(player)
	if position == nil then
		return { ok = false, reason = "CLAIM_POSITION_UNAVAILABLE" }
	end
	runtime.model.setPlayers(collectPlayerPositions())
	local result =
		runtime.model.claim(player.UserId, pickupId, generation, position, runtimeNow(runtime))
	recordStudioBoundary(
		"spawn-claim-for-inventory",
		traceId,
		player.UserId,
		pickupId,
		result.reason or if result.ok then "CLAIM_OK" else "CLAIM_FAILED"
	)
	updateSupplyAttributes(runtime)
	return result
end

local function publishInventoryDrop(player: Player, drop: InventoryDrop)
	local runtime = activeRuntime
	if runtime == nil or runtime.inventoryDropsById[drop.pickupId] ~= nil then
		error("INVENTORY_DROP_PUBLISH_INVALID")
	end
	local position = getCharacterPosition(player)
	if position == nil then
		error("INVENTORY_DROP_POSITION_UNAVAILABLE")
	end
	local part = Instance.new("Part")
	part.Name = drop.pickupId
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(2.4, 2.4, 2.4)
	part.Position = position + Vector3.new(0, 2, 0)
	part.Color = pickupColor(drop.ingredientId)
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
	part:SetAttribute("OwnedBy", "FoodChainSpawnService")
	part:SetAttribute("SpawnState", drop.state)
	part:SetAttribute("PickupId", drop.pickupId)
	part:SetAttribute("PickupVersion", drop.pickupVersion)
	part:SetAttribute("PickupGeneration", drop.pickupGeneration)
	part:SetAttribute("IngredientId", drop.ingredientId)
	part:SetAttribute("ReservedUserId", drop.reservedUserId)
	part:SetAttribute("ReservedUntil", drop.reservedUntil)
	part:SetAttribute("ExpiresAt", drop.expiresAt)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ServerDropClaimPrompt"
	prompt.ActionText = "Collect"
	prompt.ObjectText = drop.ingredientId
	prompt.MaxActivationDistance = Items.Spawn.ClaimDistance
	prompt.RequiresLineOfSight = true
	prompt.HoldDuration = 0
	prompt.Parent = part
	part.Parent = runtime.folder
	runtime.inventoryDropsById[drop.pickupId] = part
	prompt.Triggered:Connect(function(triggeringPlayer: Player)
		local current = activeRuntime
		if current == runtime and part.Parent ~= nil and inventoryDropHandler ~= nil then
			inventoryDropHandler(
				triggeringPlayer,
				"prompt-drop:" .. drop.pickupId,
				drop.pickupId,
				drop.pickupGeneration
			)
		end
	end)
end

local function removeInventoryDrop(pickupId: string)
	local runtime = activeRuntime
	if runtime == nil then
		return
	end
	local part = runtime.inventoryDropsById[pickupId]
	runtime.inventoryDropsById[pickupId] = nil
	if part ~= nil and part.Parent ~= nil then
		part:Destroy()
	end
end

local function clearInventoryDrops()
	local runtime = activeRuntime
	if runtime == nil then
		return
	end
	for pickupId in table.clone(runtime.inventoryDropsById) do
		removeInventoryDrop(pickupId)
	end
end

local function clearInventoryDropsForOwner(userId: number)
	local runtime = activeRuntime
	if runtime == nil then
		return
	end
	for pickupId, part in table.clone(runtime.inventoryDropsById) do
		if part:GetAttribute("ReservedUserId") == userId then
			removeInventoryDrop(pickupId)
		end
	end
end

local function reconcileInventoryDrops(drops: { InventoryDrop })
	local live: { [string]: boolean } = {}
	for _, drop in drops do
		live[drop.pickupId] = true
	end
	local runtime = activeRuntime
	if runtime == nil then
		return
	end
	for pickupId in table.clone(runtime.inventoryDropsById) do
		if not live[pickupId] then
			removeInventoryDrop(pickupId)
		end
	end
end

local function getActiveHarnessForStudioTests(): Harness?
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	return if runtime == nil then nil else runtime.model
end

local function advanceForStudioTests(seconds: number): Result
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	if seconds ~= seconds or seconds == math.huge or seconds == -math.huge or seconds < 0 then
		return { ok = false, reason = "SPAWN_STUDIO_ADVANCE_INVALID" }
	end
	local runtime = activeRuntime
	if runtime == nil then
		return { ok = false, reason = "SPAWN_SERVICE_NOT_ACTIVE" }
	end
	runtime.timeOffset += seconds
	local result = runtime.model.step(runtimeNow(runtime))
	updateSupplyAttributes(runtime)
	return result
end

local function claimForStudioTests(
	player: Player,
	pickupId: string,
	generation: number
): SpawnModel.ClaimResult
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "SPAWN_SERVICE_NOT_ACTIVE" }
	end
	local position = getCharacterPosition(player)
	if position == nil then
		return { ok = false, reason = "CLAIM_POSITION_UNAVAILABLE" }
	end
	runtime.model.setPlayers(collectPlayerPositions())
	local result =
		runtime.model.claim(player.UserId, pickupId, generation, position, runtimeNow(runtime))
	updateSupplyAttributes(runtime)
	return result
end

local function requestCompassForStudioTests(player: Player): SpawnModel.CompassResult
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "SPAWN_SERVICE_NOT_ACTIVE" }
	end
	runtime.model.setPlayers(collectPlayerPositions())
	local result = runtime.model.requestCompass(player.UserId, runtimeNow(runtime))
	updateSupplyAttributes(runtime)
	return result
end

local function expirePickupForStudioTests(pickupId: string): Result
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	local part = if runtime == nil then nil else runtime.pickupsById[pickupId]
	if runtime == nil or part == nil or part.Parent == nil then
		return { ok = false, reason = "CLAIM_PICKUP_NOT_ACTIVE" }
	end
	part:SetAttribute("SpawnState", "Expired")
	return { ok = true }
end

local function setPickupVersionForStudioTests(pickupId: string, version: number): Result
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	local part = if runtime == nil then nil else runtime.pickupsById[pickupId]
	if runtime == nil or part == nil or part.Parent == nil then
		return { ok = false, reason = "CLAIM_PICKUP_NOT_ACTIVE" }
	end
	part:SetAttribute("PickupVersion", version)
	return { ok = true }
end

local function getStudioBoundaryTraceForStudioTests(): { StudioBoundaryTrace }
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	return table.clone(studioBoundaryTraces)
end

local function clearStudioBoundaryTraceForStudioTests()
	if not studioAccessAllowed() then
		error("SPAWN_STUDIO_ACCESS_DENIED")
	end
	table.clear(studioBoundaryTraces)
end

local function invokeRemoteIngressForStudioTests(
	player: Player,
	remoteName: string,
	payload: { unknown }
): RemoteIngressWitness
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	if
		not RunService:IsStudio()
		or type(rawArgs) ~= "string"
		or string.sub(rawArgs, 1, 7) ~= "todo21:"
	then
		error("TODO21_SPAWN_INGRESS_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	if runtime == nil then
		error("TODO21_SPAWN_INGRESS_UNAVAILABLE")
	end
	if remoteName == COMPASS_REQUEST_REMOTE_NAME then
		return runtime.compassIngress(player, payload)
	elseif remoteName == STUDIO_INTENT_REMOTE_NAME then
		return runtime.studioIntentIngress(player, payload)
	end
	error("TODO21_SPAWN_REMOTE_UNKNOWN")
end

SpawnService.newHarness = SpawnModel.new
SpawnService.start = start
SpawnService.stop = stop
SpawnService.observeClaims = observeClaims
SpawnService.setSelectedRecipe = setSelectedRecipe
SpawnService.setInventoryPickupHandler = setInventoryPickupHandler
SpawnService.setInventoryDropHandler = setInventoryDropHandler
SpawnService.claimForInventory = claimForInventory
SpawnService.publishInventoryDrop = publishInventoryDrop
SpawnService.removeInventoryDrop = removeInventoryDrop
SpawnService.clearInventoryDrops = clearInventoryDrops
SpawnService.clearInventoryDropsForOwner = clearInventoryDropsForOwner
SpawnService.reconcileInventoryDrops = reconcileInventoryDrops
SpawnService.getActiveHarnessForStudioTests = getActiveHarnessForStudioTests
SpawnService.advanceForStudioTests = advanceForStudioTests
SpawnService.claimForStudioTests = claimForStudioTests
SpawnService.requestCompassForStudioTests = requestCompassForStudioTests
SpawnService.expirePickupForStudioTests = expirePickupForStudioTests
SpawnService.setPickupVersionForStudioTests = setPickupVersionForStudioTests
SpawnService.getStudioBoundaryTraceForStudioTests = getStudioBoundaryTraceForStudioTests
SpawnService.clearStudioBoundaryTraceForStudioTests = clearStudioBoundaryTraceForStudioTests
SpawnService.invokeRemoteIngressForStudioTests = invokeRemoteIngressForStudioTests

return table.freeze(SpawnService)
