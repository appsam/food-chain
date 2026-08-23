--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Crafting = require(ReplicatedStorage.Shared.Config.Crafting)
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)
local CraftingModel = require(ReplicatedStorage.Shared.Crafting.CraftingModel)
local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local RemoteContract = require(ReplicatedStorage.Shared.Net.RemoteContract)
local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local InventoryService = require(script.Parent.InventoryService)
local RoundService = require(script.Parent.RoundService)
local AnalyticsRuntime = require(script.Parent.AnalyticsRuntime)
local AltarWorldQuery = require(script.Parent.Parent.World.AltarWorldQuery)

type Harness = CraftingModel.Harness
type InventoryModelHarness = InventoryModel.Harness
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
	inventory: InventoryModelHarness,
	requestRemote: RemoteEvent,
	resultRemote: RemoteEvent,
	cancelRemote: RemoteEvent,
	choiceRemote: RemoteEvent,
	connections: { RBXScriptConnection },
	roundDisconnect: (() -> ())?,
	roundId: number,
	phase1StartedAt: number?,
	lastTick: number,
	studioTick: number?,
	voidDebounce: { [number]: boolean },
	requestBoundary: SecurityBoundary.IngressBoundary,
	choiceBoundary: SecurityBoundary.IngressBoundary,
	cancelBoundary: SecurityBoundary.IngressBoundary,
	ingressByRemote: { [string]: (Player, { unknown }) -> RemoteIngressWitness },
}

local CraftingService = {}
local activeRuntime: Runtime? = nil
local REQUEST_REMOTE = "FoodChainCraftRequest"
local RESULT_REMOTE = "FoodChainCraftResult"
local CANCEL_REMOTE = "FoodChainCraftCancel"
local CHOICE_REMOTE = "FoodChainCraftChoice"
local FACE_RANGE = 14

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

local function requestSequence(raw: unknown): number?
	if type(raw) ~= "table" then
		return nil
	end
	local value = (raw :: { [string]: unknown }).sequence
	if
		type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value % 1 == 0
		and value >= 1
	then
		return value
	end
	return nil
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function ownedRemote(name: string): RemoteEvent
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil then
		if not existing:IsA("RemoteEvent") then
			error(`CRAFT_REMOTE_INVALID:{name}`)
		end
		return existing
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = ReplicatedStorage
	return remote
end

local function localTick(runtime: Runtime): number
	if runtime.studioTick ~= nil then
		return runtime.studioTick :: number
	end
	local started = runtime.phase1StartedAt
	if started == nil then
		return -1
	end
	return math.max(0, math.floor((now() - started) * Crafting.TickRate + 0.000001))
end

local function facePart(faceId: number): BasePart?
	local root = AltarWorldQuery.root()
	return if root == nil then nil else AltarWorldQuery.face(root, faceId)
end

local function inRange(player: Player, faceId: number): boolean
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local face = facePart(faceId)
	return root ~= nil
		and root:IsA("BasePart")
		and face ~= nil
		and (root.Position - face.Position).Magnitude <= FACE_RANGE
end

local function emit(runtime: Runtime, player: Player, result: { [string]: any })
	runtime.resultRemote:FireClient(player, result)
	ReplicatedStorage:SetAttribute(
		"FoodChainCraftBoundaryCalls",
		(ReplicatedStorage:GetAttribute("FoodChainCraftBoundaryCalls") or 0) + 1
	)
end

local function handleRequest(runtime: Runtime, player: Player, raw: unknown)
	local decoded = RemoteContract.decodeCraftRequest(raw)
	if not decoded.ok or type(decoded.value) ~= "table" then
		AnalyticsRuntime.recordForPlayer(player, "error", { code = "decode", phase = "Phase1" })
		emit(runtime, player, { ok = false, reason = decoded.reason or "CRAFT_DECODE_FAILED" })
		return
	end
	local value = decoded.value :: { [string]: any }
	local tick = localTick(runtime)
	if tick < 0 then
		emit(runtime, player, { ok = false, reason = "CRAFT_PHASE_LOCKED" })
		return
	end
	local result = runtime.model.start({
		userId = player.UserId,
		roundId = runtime.roundId,
		faceId = value.faceId,
		recipeId = value.recipeId,
		slotA = value.slotA,
		slotB = value.slotB,
		slotAVersion = value.slotAVersion,
		slotBVersion = value.slotBVersion,
		sequence = value.sequence,
		nonce = `remote:{runtime.roundId}:{player.UserId}:{value.sequence}`,
		localTick = tick,
		inRange = inRange(player, value.faceId),
	})
	AnalyticsRuntime.recordForPlayer(player, "pickup_craft_timing", {
		action = "craft",
		elapsedSeconds = math.clamp(math.floor(tick / Crafting.TickRate), 0, 240),
	})
	if result.ok then
		local recipeIndex = 1
		for index, recipe in Recipes.Catalog do
			if recipe.Id == value.recipeId then
				recipeIndex = index
				break
			end
		end
		AnalyticsRuntime.recordForPlayer(player, "recipe_loadout", {
			recipeIndex = recipeIndex,
			loadoutPairIndex = math.clamp(recipeIndex, 1, 45),
		})
	end
	emit(runtime, player, result :: any)
end

local function handleChoice(runtime: Runtime, player: Player, raw: unknown)
	local decoded = RemoteContract.decodeCraftChoiceRequest(raw)
	if not decoded.ok or type(decoded.value) ~= "table" then
		emit(
			runtime,
			player,
			{ ok = false, reason = decoded.reason or "CRAFT_CHOICE_DECODE_FAILED" }
		)
		return
	end
	local value = decoded.value :: { [string]: any }
	local inventory = runtime.inventory
	if inventory == nil then
		emit(runtime, player, { ok = false, reason = "CRAFT_INVENTORY_SERVICE_NOT_ACTIVE" })
		return
	end
	emit(
		runtime,
		player,
		inventory.choosePending(
			player.UserId,
			value.choice,
			`remote-choice:{runtime.roundId}:{player.UserId}:{value.sequence}`,
			now()
		) :: any
	)
end

local function nearestSafeAnchor(position: Vector3): BasePart?
	local selected: BasePart? = nil
	local selectedDistance = math.huge
	for _, instance in CollectionService:GetTagged("SectorSafeAnchor") do
		if instance:IsA("BasePart") then
			local distance = (instance.Position - position).Magnitude
			if distance < selectedDistance then
				selected = instance
				selectedDistance = distance
			end
		end
	end
	return selected
end

local function voidContact(runtime: Runtime, player: Player): CraftingModel.Result
	if runtime.voidDebounce[player.UserId] then
		return { ok = false, reason = "VOID_RELOCATION_ALREADY_PENDING" }
	end
	runtime.voidDebounce[player.UserId] = true
	local tick = localTick(runtime)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local anchor = if root and root:IsA("BasePart") then nearestSafeAnchor(root.Position) else nil
	local cooldown = player:GetAttribute("FoodChainCooldownDeadline")
	local result = runtime.model.voidContact(
		player.UserId,
		tick,
		if type(cooldown) == "number" then cooldown else 0
	)
	if not result.ok then
		runtime.voidDebounce[player.UserId] = nil
		return result
	end
	task.delay(1, function()
		if activeRuntime ~= runtime then
			return
		end
		local currentCharacter = player.Character
		local currentRoot = if currentCharacter
			then currentCharacter:FindFirstChild("HumanoidRootPart")
			else nil
		if
			player.Parent == Players
			and currentRoot ~= nil
			and currentRoot:IsA("BasePart")
			and anchor ~= nil
		then
			currentRoot.CFrame = anchor.CFrame + Vector3.new(0, 4, 0)
		end
		runtime.voidDebounce[player.UserId] = nil
	end)
	return result
end

local function start()
	if activeRuntime ~= nil then
		return
	end
	local inventory = InventoryService.getActiveHarness()
	if inventory == nil then
		error("CRAFT_INVENTORY_SERVICE_NOT_ACTIVE")
	end
	local requestRemote = ownedRemote(REQUEST_REMOTE)
	local resultRemote = ownedRemote(RESULT_REMOTE)
	local cancelRemote = ownedRemote(CANCEL_REMOTE)
	local choiceRemote = ownedRemote(CHOICE_REMOTE)
	local runtime: Runtime = {
		model = CraftingModel.new(inventory),
		inventory = inventory,
		requestRemote = requestRemote,
		resultRemote = resultRemote,
		cancelRemote = cancelRemote,
		choiceRemote = choiceRemote,
		connections = {},
		roundDisconnect = nil,
		roundId = 0,
		phase1StartedAt = nil,
		lastTick = 0,
		studioTick = nil,
		voidDebounce = {},
		requestBoundary = SecurityBoundary.newIngressBoundary(),
		choiceBoundary = SecurityBoundary.newIngressBoundary(),
		cancelBoundary = SecurityBoundary.newIngressBoundary(),
		ingressByRemote = {},
	}
	activeRuntime = runtime
	local function witness(
		remoteName: string,
		mutationBefore: number,
		admission: SecurityBoundary.Decision
	): RemoteIngressWitness
		return {
			remoteName = remoteName,
			handlerInvocations = 1,
			admitted = admission.ok,
			reason = admission.reason,
			mutationBefore = mutationBefore,
			mutationAfter = securityMutationCount(),
		}
	end
	local function handleChoiceIngress(player: Player, raw: unknown): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local admission =
			runtime.choiceBoundary:admit(tostring(player.UserId), { raw }, requestSequence(raw))
		recordAdmission(admission.ok)
		if admission.ok then
			handleChoice(runtime, player, raw)
		else
			emit(runtime, player, { ok = false, reason = admission.reason })
		end
		return witness(CHOICE_REMOTE, mutationBefore, admission)
	end
	local function handleRequestIngress(player: Player, raw: unknown): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local admission =
			runtime.requestBoundary:admit(tostring(player.UserId), { raw }, requestSequence(raw))
		recordAdmission(admission.ok)
		if admission.ok then
			handleRequest(runtime, player, raw)
		else
			emit(runtime, player, { ok = false, reason = admission.reason })
		end
		return witness(REQUEST_REMOTE, mutationBefore, admission)
	end
	local function handleCancelIngress(player: Player, payload: { unknown }): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local admission = runtime.cancelBoundary:admit(tostring(player.UserId), payload, nil)
		recordAdmission(admission.ok)
		if admission.ok then
			emit(
				runtime,
				player,
				runtime.model.cancel(player.UserId, "EXPLICIT_CANCEL", localTick(runtime)) :: any
			)
		else
			emit(runtime, player, { ok = false, reason = admission.reason })
		end
		return witness(CANCEL_REMOTE, mutationBefore, admission)
	end
	local ingressByRemote: { [string]: (Player, { unknown }) -> RemoteIngressWitness } = {
		[CHOICE_REMOTE] = function(player: Player, payload: { unknown }): RemoteIngressWitness
			return handleChoiceIngress(player, payload[1])
		end,
		[REQUEST_REMOTE] = function(player: Player, payload: { unknown }): RemoteIngressWitness
			return handleRequestIngress(player, payload[1])
		end,
		[CANCEL_REMOTE] = handleCancelIngress,
	}
	runtime.ingressByRemote = ingressByRemote
	table.insert(
		runtime.connections,
		choiceRemote.OnServerEvent:Connect(function(player: Player, raw: unknown)
			if activeRuntime ~= runtime then
				return
			end
			handleChoiceIngress(player, raw)
		end)
	)
	table.insert(
		runtime.connections,
		requestRemote.OnServerEvent:Connect(function(player: Player, raw: unknown)
			if activeRuntime ~= runtime then
				return
			end
			handleRequestIngress(player, raw)
		end)
	)
	table.insert(
		runtime.connections,
		cancelRemote.OnServerEvent:Connect(function(player: Player)
			if activeRuntime == runtime then
				handleCancelIngress(player, {})
			end
		end)
	)
	table.insert(
		runtime.connections,
		Players.PlayerRemoving:Connect(function(player: Player)
			if activeRuntime == runtime then
				local playerKey = tostring(player.UserId)
				runtime.requestBoundary:resetPlayer(playerKey)
				runtime.choiceBoundary:resetPlayer(playerKey)
				runtime.cancelBoundary:resetPlayer(playerKey)
				runtime.model.disconnect(player.UserId, localTick(runtime))
			end
		end)
	)
	for _, killPlane in CollectionService:GetTagged("KillPlane") do
		if killPlane:IsA("BasePart") then
			table.insert(
				runtime.connections,
				killPlane.Touched:Connect(function(part: BasePart)
					local character = part:FindFirstAncestorOfClass("Model")
					local player = if character
						then Players:GetPlayerFromCharacter(character)
						else nil
					if player ~= nil and runtime.phase1StartedAt ~= nil then
						voidContact(runtime, player)
					end
				end)
			)
		end
	end
	runtime.roundDisconnect = RoundService.observe(function(snapshot)
		if activeRuntime ~= runtime then
			return
		end
		if snapshot.phase == "Phase1Opening" and snapshot.roundId ~= runtime.roundId then
			runtime.roundId = snapshot.roundId
			local startedAt = snapshot.phaseStartedAt or now()
			runtime.phase1StartedAt = startedAt
			runtime.model.beginRound(snapshot.roundId, snapshot.activeRosterUserIds, startedAt)
		elseif snapshot.phase == "Transition" then
			runtime.model.transition(localTick(runtime))
		elseif snapshot.phase == "WAITING_FOR_6" or snapshot.phase == "Results" then
			runtime.model.setPhase(snapshot.phase, localTick(runtime))
			runtime.phase1StartedAt = nil
		else
			runtime.model.setPhase(snapshot.phase, localTick(runtime))
		end
	end)
	table.insert(
		runtime.connections,
		RunService.Heartbeat:Connect(function()
			if activeRuntime == runtime and runtime.phase1StartedAt ~= nil then
				local tick = localTick(runtime)
				if tick > runtime.lastTick then
					runtime.lastTick = tick
					runtime.model.step(tick)
				end
				for userId, channel in runtime.model.snapshot().channels do
					local player = Players:GetPlayerByUserId(userId)
					if player == nil then
						runtime.model.disconnect(userId, tick)
					elseif not inRange(player, channel.faceId) then
						runtime.model.rangeExit(userId, tick)
					end
				end
			end
		end)
	)
	ReplicatedStorage:SetAttribute("FoodChainCraftBoundaryCalls", 0)
end

local function stop()
	local runtime = activeRuntime
	activeRuntime = nil
	if runtime == nil then
		return
	end
	for _, connection in runtime.connections do
		connection:Disconnect()
	end
	runtime.requestBoundary:resetAll()
	runtime.choiceBoundary:resetAll()
	runtime.cancelBoundary:resetAll()
	if runtime.roundDisconnect ~= nil then
		runtime.roundDisconnect()
	end
end

local function notifyHostileDisplacement(player: Player, playerCreated: boolean)
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "CRAFT_SERVICE_NOT_ACTIVE" }
	end
	return runtime.model.hostileDisplacement(player.UserId, localTick(runtime), playerCreated)
end

local function notifyVoidContact(player: Player)
	local runtime = activeRuntime
	if runtime == nil or player.Parent ~= Players then
		return { ok = false, reason = "CRAFT_SERVICE_NOT_ACTIVE" }
	end
	return voidContact(runtime, player)
end

local function setLocalTickForStudioTests(tick: number)
	local rawArgs: unknown = game:GetService("StudioTestService"):GetTestArgs()
	if
		not RunService:IsStudio()
		or type(rawArgs) ~= "string"
		or string.sub(rawArgs, 1, 7) ~= "todo10:"
		or tick ~= tick
		or tick == math.huge
		or tick == -math.huge
		or tick % 1 ~= 0
		or tick < 0
	then
		error("CRAFT_STUDIO_CLOCK_INJECTION_DENIED")
	end
	local runtime = activeRuntime
	if runtime == nil or runtime.phase1StartedAt == nil then
		error("CRAFT_STUDIO_CLOCK_RUNTIME_MISSING")
	end
	if runtime.studioTick ~= nil and tick < (runtime.studioTick :: number) then
		error("CRAFT_STUDIO_CLOCK_REGRESSION")
	end
	runtime.studioTick = tick
	if tick > runtime.lastTick then
		runtime.lastTick = tick
		runtime.model.step(tick)
	end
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
		error("TODO21_CRAFT_INGRESS_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	local ingress = if runtime == nil then nil else runtime.ingressByRemote[remoteName]
	if ingress == nil then
		error("TODO21_CRAFT_INGRESS_UNAVAILABLE")
	end
	return ingress(player, payload)
end

CraftingService.start = start
CraftingService.stop = stop
CraftingService.newHarness = CraftingModel.new
CraftingService.notifyHostileDisplacement = notifyHostileDisplacement
CraftingService.notifyVoidContact = notifyVoidContact
CraftingService.setLocalTickForStudioTests = setLocalTickForStudioTests
CraftingService.invokeRemoteIngressForStudioTests = invokeRemoteIngressForStudioTests
CraftingService.getActiveHarness = function(): Harness?
	return if activeRuntime then activeRuntime.model else nil
end

return table.freeze(CraftingService)
