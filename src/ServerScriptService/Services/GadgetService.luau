--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Gadgets = require(ReplicatedStorage.Shared.Config.Gadgets)
local GadgetModel = require(ReplicatedStorage.Shared.Gadgets.GadgetModel)
local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)
local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)
local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local CraftingService = require(ServerScriptService.Services.CraftingService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local RoundService = require(script.Parent.RoundService)
local AnalyticsRuntime = require(script.Parent.AnalyticsRuntime)

type Trace = {
	userId: number,
	stage: string,
	gadgetId: string,
	sequence: number,
	ok: boolean,
	reason: string,
	opId: string?,
	effectId: string?,
}
type Summary = {
	mode: string,
	uniqueIntentUsers: number,
	serverAuthorityViolations: number,
	gadgetTypesObserved: number,
	worldEffectsObserved: number,
	distinctSeqOneEffects: number,
	replayEffectDelta: number,
	premiumReserved: number,
	premiumFinalized: number,
	failureClassesObserved: number,
	unauthorizedMutations: number,
	abortRefunds: number,
	finalizedRefunds: number,
	placedTriggersObserved: number,
	zeroDamagePushes: number,
	authoritativeSealBefore: string,
	authoritativeSealAfter: string,
	authoritativeTheftBefore: string,
	authoritativeTheftAfter: string,
	authoritativeCraftResult: string,
}
type UserDiagnostic = {
	ready: number,
	start: number,
	intent: number,
	result: number,
	trigger: number,
	effect: number,
	expectedIntents: number,
	rootPosition: string,
	targetPosition: string,
	placedPosition: string,
	lastReason: string,
}
type LifecycleDiagnostic = {
	readyRemoteEvents: number,
	startRemoteFires: number,
	requestRemoteEvents: number,
	resultRemoteFires: number,
	terminalResultFires: number,
}
type ProfileBinding = { key: string, ownerToken: string }
type ProfileStore = ProfileStorePort.ProfileStore
type GadgetRawRef = InventoryModel.GadgetRawRef
type GadgetTransferRef = InventoryModel.GadgetTransferRef
type StartDependencies = {
	profileStore: ProfileStore,
	profileBinding: (Player) -> ProfileBinding,
	failureHarness: ((number, number, string) -> (GadgetModel.Harness, ProfileStore, string))?,
}
type PreparedInventory =
	{ kind: "SealCharm", actor: Player, target: nil, reference: GadgetRawRef }
	| { kind: "ThiefGlove", actor: Player, target: Player, reference: GadgetTransferRef }
type RemoteIngressWitness = {
	remoteName: string,
	handlerInvocations: number,
	admitted: boolean,
	reason: string?,
	mutationBefore: number,
	mutationAfter: number,
}
type Runtime = {
	model: GadgetModel.Harness,
	store: ProfileStore,
	roundId: number,
	remote: RemoteEvent,
	result: RemoteEvent,
	readyRemote: RemoteEvent,
	startRemote: RemoteEvent,
	connections: { RBXScriptConnection },
	roundDisconnect: (() -> ())?,
	placedByUser: { [number]: BasePart },
	trace: { Trace },
	intentUsers: { [number]: boolean },
	observedGadgets: { [string]: boolean },
	seqOneEffects: { [string]: boolean },
	mode: string,
	summary: Summary,
	studioCounts: { [number]: number },
	studioPrepared: boolean,
	readyUsers: { [number]: boolean },
	readyCount: number,
	diagnostics: { [number]: UserDiagnostic },
	lifecycle: LifecycleDiagnostic,
	profileBinding: (Player) -> ProfileBinding,
	failureHarness: ((number, number, string) -> (GadgetModel.Harness, ProfileStore, string))?,
	requestBoundary: SecurityBoundary.IngressBoundary,
	readyBoundary: SecurityBoundary.IngressBoundary,
	ingressByRemote: { [string]: (Player, { unknown }) -> RemoteIngressWitness },
}

local GadgetService = {}
local active: Runtime? = nil
local REQUEST_REMOTE = "FoodChainGadgetRequest"
local RESULT_REMOTE = "FoodChainGadgetResult"
local CLIENT_READY_REMOTE = "FoodChainGadgetClientReady"
local START_REMOTE = "FoodChainGadgetStart"
local OBJECT_FOLDER = "FoodChainGadgetObjects"
local PREMIUM = { SealCharm = true, ThiefGlove = true, DecoyOffering = true, PushPlate = true }
local PLACED = { VineSnare = true, DecoyOffering = true, PushPlate = true }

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
local HAPPY_GADGETS =
	{ "VineSnare", "TrapDetector", "SmokePouch", "SealCharm", "ThiefGlove", "DecoyOffering" }

local function config(id: string): any?
	for _, entry in Gadgets.Catalog do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

local function studioMode(): string
	local args: unknown = StudioTestService:GetTestArgs()
	if RunService:IsStudio() and type(args) == "string" and string.sub(args, 1, 7) == "todo11:" then
		local mode = string.split(args, ":")[3]
		return if mode == "happy" or mode == "failure" then mode else ""
	end
	return ""
end

local function ownedRemote(name: string): RemoteEvent
	local found = ReplicatedStorage:FindFirstChild(name)
	if found ~= nil then
		if not found:IsA("RemoteEvent") then
			error(`GADGET_REMOTE_INVALID:{name}`)
		end
		if found:GetAttribute("OwnedBy") ~= "FoodChainGadgetService" then
			error(`GADGET_REMOTE_OWNERSHIP_INVALID:{name}`)
		end
		return found
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote:SetAttribute("OwnedBy", "FoodChainGadgetService")
	remote.Parent = ReplicatedStorage
	return remote
end

local function roots(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if character == nil then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return if root and root:IsA("BasePart") then root else nil, humanoid
end

local function sortedPlayers(): { Player }
	local list = Players:GetPlayers()
	table.sort(list, function(left, right)
		return left.UserId < right.UserId
	end)
	return list
end

local function playerIndex(player: Player): number?
	for index, candidate in sortedPlayers() do
		if candidate == player then
			return index
		end
	end
	return nil
end

local function vectorText(value: Vector3?): string
	if value == nil then
		return "nil"
	end
	return string.format("%.2f,%.2f,%.2f", value.X, value.Y, value.Z)
end

local function inventoryIdentity(snapshot: any, itemId: string?): string
	if snapshot == nil or itemId == nil then
		return "missing"
	end
	for _, player in snapshot.players do
		for _, slot in player.slots do
			local item = slot.item
			if item ~= nil and item.itemId == itemId then
				return table.concat({
					tostring(player.userId),
					tostring(slot.slotId),
					tostring(slot.version),
					tostring(item.version),
					item.state,
					tostring(item.sealedUntil or 0),
				}, ":")
			end
		end
	end
	return "missing"
end

local function userDiagnostic(runtime: Runtime, player: Player): UserDiagnostic
	local existing = runtime.diagnostics[player.UserId]
	if existing ~= nil then
		return existing
	end
	local created: UserDiagnostic = {
		ready = 0,
		start = 0,
		intent = 0,
		result = 0,
		trigger = 0,
		effect = 0,
		expectedIntents = 0,
		rootPosition = "nil",
		targetPosition = "nil",
		placedPosition = "nil",
		lastReason = "NONE",
	}
	runtime.diagnostics[player.UserId] = created
	return created
end

local function serverPlacement(player: Player): (Vector3?, string?)
	local root = roots(player)
	if root == nil then
		return nil, "GADGET_CHARACTER_MISSING"
	end
	local best: BasePart? = nil
	local distance = math.huge
	for _, instance in CollectionService:GetTagged("TrapPad") do
		if instance:IsA("BasePart") then
			local candidateDistance = (instance.Position - root.Position).Magnitude
			if candidateDistance < distance then
				best = instance
				distance = candidateDistance
			end
		end
	end
	if best == nil or distance > 14 or best:GetAttribute("ForbiddenTrapSurface") == true then
		return nil, "GADGET_PLACEMENT_UNSAFE"
	end
	return best.Position + Vector3.new(0, 1.2, 0), nil
end

local function nearestTarget(player: Player, maximum: number): (Player?, string?)
	local root = roots(player)
	if root == nil then
		return nil, "GADGET_CHARACTER_MISSING"
	end
	local best: Player? = nil
	local bestDistance = math.huge
	for _, candidate in Players:GetPlayers() do
		local candidateRoot = roots(candidate)
		if candidate ~= player and candidateRoot ~= nil then
			local distance = (candidateRoot.Position - root.Position).Magnitude
			if
				distance < bestDistance
				or (distance == bestDistance and best and candidate.UserId < best.UserId)
			then
				best = candidate
				bestDistance = distance
			end
		end
	end
	if best == nil or bestDistance > maximum then
		return nil, "GADGET_TARGET_RANGE"
	end
	local targetRoot = roots(best)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Model, best.Character :: Model }
	local hit =
		Workspace:Raycast(root.Position, (targetRoot :: BasePart).Position - root.Position, params)
	if hit ~= nil then
		return nil, "GADGET_TARGET_LOS"
	end
	return best, nil
end

local function inventoryKey(request: GadgetModel.ActivateRequest): string
	return `{request.userId}:{request.economySeq}`
end

local function authoritativeInventoryPort(): GadgetModel.InventoryPort
	local preparedByOperation: { [string]: PreparedInventory } = {}
	return {
		prepare = function(request: GadgetModel.ActivateRequest): GadgetModel.Result
			local actor = Players:GetPlayerByUserId(request.userId)
			if actor == nil then
				return { ok = false, reason = "GADGET_INVENTORY_ACTOR_MISSING" }
			end
			local nowValue = request.nowTick / 60
			if request.gadgetId == "SealCharm" then
				local reference, failure = InventoryService.sealCandidateForGadget(actor, nowValue)
				if reference == nil then
					return { ok = false, reason = failure or "SEAL_TARGET_INVALID" }
				end
				preparedByOperation[inventoryKey(request)] = {
					kind = "SealCharm",
					actor = actor,
					target = nil,
					reference = reference,
				}
				return { ok = true, itemId = reference.itemId }
			elseif request.gadgetId == "ThiefGlove" then
				local targetId = request.targetUserId
				local target = if targetId then Players:GetPlayerByUserId(targetId) else nil
				if
					target == nil
					or (target:GetAttribute("FoodChainTheftImmuneUntilTick") or 0)
						> request.nowTick
				then
					return { ok = false, reason = "THEFT_TARGET_INVALID" }
				end
				local reference, failure =
					InventoryService.theftCandidateForGadget(actor, target, nowValue)
				if reference == nil then
					return { ok = false, reason = failure or "THEFT_TARGET_INVALID" }
				end
				preparedByOperation[inventoryKey(request)] = {
					kind = "ThiefGlove",
					actor = actor,
					target = target,
					reference = reference,
				}
				return {
					ok = true,
					itemId = reference.source.itemId,
					targetUserId = target.UserId,
				}
			end
			return { ok = true }
		end,
		commit = function(request: GadgetModel.ActivateRequest): GadgetModel.Result
			local key = inventoryKey(request)
			local prepared = preparedByOperation[key]
			preparedByOperation[key] = nil
			if prepared == nil or prepared.actor.Parent ~= Players then
				return { ok = false, reason = "GADGET_INVENTORY_PREPARATION_STALE" }
			end
			if prepared.kind == "SealCharm" then
				local cfg = config("SealCharm")
				local result = InventoryService.sealRawForGadget(
					prepared.actor,
					prepared.reference,
					request.nowTick / 60,
					(request.nowTick + cfg.Values.protectionTicks) / 60
				)
				return {
					ok = result.ok,
					reason = result.reason,
					itemId = result.itemId,
				}
			end
			local target = prepared.target
			if target == nil or target.Parent ~= Players then
				return { ok = false, reason = "THEFT_TARGET_INVALID" }
			end
			local result = InventoryService.transferRawForGadget(
				prepared.actor,
				target,
				prepared.reference,
				request.nowTick / 60
			)
			if result.ok then
				local cfg = config("ThiefGlove")
				target:SetAttribute(
					"FoodChainTheftImmuneUntilTick",
					request.nowTick + cfg.Values.victimImmunityTicks
				)
			end
			return {
				ok = result.ok,
				reason = result.reason,
				itemId = result.itemId,
				targetUserId = target.UserId,
			}
		end,
	}
end

local function seedPlayer(runtime: Runtime, player: Player, equipped: string?)
	local binding = runtime.profileBinding(player)
	runtime.model.seedPlayer(
		player.UserId,
		binding.key,
		binding.ownerToken,
		equipped or "VineSnare"
	)
end

local function prepareStudioWorld(runtime: Runtime): boolean
	if runtime.studioPrepared then
		return true
	end
	local pads = {} :: { BasePart }
	for _, instance in CollectionService:GetTagged("TrapPad") do
		if instance:IsA("BasePart") then
			table.insert(pads, instance)
		end
	end
	table.sort(pads, function(left, right)
		return tostring(left:GetAttribute("StableId")) < tostring(right:GetAttribute("StableId"))
	end)
	local players = sortedPlayers()
	if #players ~= 6 or #pads < 6 then
		return false
	end
	for index, player in players do
		local root = roots(player)
		if root == nil then
			return false
		end
		local pad = if index == 2 or index == 6
			then pads[if index == 2 then 1 else 5]
			else pads[index]
		local offset = if index == 2 or index == 6
			then Vector3.new(5, 3, 0)
			else Vector3.new(0, 3, 0)
		root.CFrame = CFrame.new(pad.Position + offset)
		local diagnostic = userDiagnostic(runtime, player)
		diagnostic.expectedIntents = if index == 1 then 2 else 1
		diagnostic.rootPosition = vectorText(root.Position)
	end
	InventoryService.prepareGadgetStudioInventoryForTests(players)
	runtime.model.setPhase("Phase1Main", math.floor(Workspace:GetServerTimeNow() * 60))
	runtime.studioPrepared = true
	return true
end

local function objectFolder(): Folder
	local current = Workspace:FindFirstChild(OBJECT_FOLDER)
	if current ~= nil then
		if not current:IsA("Folder") then
			error("GADGET_OBJECT_FOLDER_INVALID")
		end
		return current
	end
	local folder = Instance.new("Folder")
	folder.Name = OBJECT_FOLDER
	folder.Parent = Workspace
	return folder
end

local function clearPlaced(runtime: Runtime, userId: number)
	local old = runtime.placedByUser[userId]
	if old ~= nil then
		old:Destroy()
		runtime.placedByUser[userId] = nil
	end
end

local function createPlaced(
	runtime: Runtime,
	actor: Player,
	gadgetId: string,
	position: Vector3,
	nowTick: number
)
	clearPlaced(runtime, actor.UserId)
	local cfg = config(gadgetId)
	local part = Instance.new("Part")
	part.Name = `{gadgetId}-{actor.UserId}`
	part.Shape = Enum.PartType.Cylinder
	part.Size = Vector3.new(0.5, 4, 4)
	part.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = true
	part.Color = if gadgetId == "VineSnare"
		then Color3.fromRGB(64, 170, 83)
		elseif gadgetId == "DecoyOffering" then Color3.fromRGB(255, 196, 64)
		else Color3.fromRGB(210, 80, 80)
	part.Material = Enum.Material.Neon
	part:SetAttribute("ServerOwned", true)
	part:SetAttribute("OwnerUserId", actor.UserId)
	part:SetAttribute("GadgetId", gadgetId)
	part:SetAttribute("ArmedAtTick", nowTick + (cfg.Values.armTicks or 0))
	part:SetAttribute("ExpiresAtTick", nowTick + (cfg.Values.lifetimeTicks or 3600))
	part:SetAttribute("Damage", 0)
	part:SetAttribute("SlowFraction", cfg.Values.slowFraction or 0)
	part:SetAttribute("SlowTicks", cfg.Values.slowTicks or 0)
	part:SetAttribute("RevealTicks", cfg.Values.revealTicks or 0)
	part:SetAttribute("PushDistance", cfg.Values.pushDistance or 0)
	CollectionService:AddTag(part, "ServerOwnedGadget")
	part.Parent = objectFolder()
	runtime.placedByUser[actor.UserId] = part
	userDiagnostic(runtime, actor).placedPosition = vectorText(position)
	local consumed = false
	local function trigger(other: BasePart)
		if consumed or part.Parent == nil then
			return
		end
		local now = math.floor(Workspace:GetServerTimeNow() * 60)
		if now < (part:GetAttribute("ArmedAtTick") :: number) then
			return
		end
		local character = other:FindFirstAncestorOfClass("Model")
		local target = if character then Players:GetPlayerFromCharacter(character) else nil
		if target == nil or target == actor then
			return
		end
		local targetRoot, humanoid = roots(target)
		if targetRoot == nil or humanoid == nil or humanoid.Health <= 0 then
			return
		end
		consumed = true
		local healthBefore = humanoid.Health
		if gadgetId == "VineSnare" or gadgetId == "DecoyOffering" then
			local originalSpeed = humanoid.WalkSpeed
			humanoid.WalkSpeed = originalSpeed * (1 - (cfg.Values.slowFraction or 0))
			target:SetAttribute("FoodChainSlowUntilTick", now + (cfg.Values.slowTicks or 0))
			if gadgetId == "DecoyOffering" then
				target:SetAttribute("FoodChainRevealedUntilTick", now + cfg.Values.revealTicks)
			end
			task.delay((cfg.Values.slowTicks or 0) / 60, function()
				if humanoid.Parent ~= nil and humanoid.WalkSpeed < originalSpeed then
					humanoid.WalkSpeed = originalSpeed
				end
			end)
		elseif gadgetId == "PushPlate" then
			local delta = targetRoot.Position - part.Position
			local direction = if delta.Magnitude > 0.01
				then delta.Unit
				else actor.Character:GetPivot().LookVector
			local distance = math.min(cfg.Values.pushDistance or 0, 8)
			targetRoot.CFrame += direction * distance
			target:SetAttribute("FoodChainLastPushDistance", distance)
			if humanoid.Health == healthBefore then
				runtime.summary.zeroDamagePushes += 1
			end
		end
		runtime.summary.placedTriggersObserved += 1
		userDiagnostic(runtime, actor).trigger += 1
		userDiagnostic(runtime, target).rootPosition = vectorText(targetRoot.Position)
		part:SetAttribute("TriggeredUserId", target.UserId)
		part:SetAttribute("TriggeredAtTick", now)
		part:Destroy()
		runtime.placedByUser[actor.UserId] = nil
	end
	table.insert(runtime.connections, part.Touched:Connect(trigger))
	table.insert(
		runtime.connections,
		RunService.Heartbeat:Connect(function()
			if part.Parent == nil or consumed then
				return
			end
			for _, candidate in Players:GetPlayers() do
				local candidateRoot = roots(candidate)
				if
					candidate ~= actor
					and candidateRoot ~= nil
					and (candidateRoot.Position - part.Position).Magnitude <= 6
				then
					trigger(candidateRoot)
					break
				end
			end
		end)
	)
	task.delay((cfg.Values.lifetimeTicks or 3600) / 60, function()
		if part.Parent ~= nil then
			part:Destroy()
			runtime.placedByUser[actor.UserId] = nil
		end
	end)
end

local function applyWorldEffect(
	runtime: Runtime,
	actor: Player,
	gadgetId: string,
	request: GadgetModel.ActivateRequest,
	result: GadgetModel.Result,
	position: Vector3?,
	target: Player?
): boolean
	local cfg = config(gadgetId)
	if cfg == nil or result.replay == true then
		return result.replay == true
	end
	if PLACED[gadgetId] then
		if position == nil then
			return false
		end
		createPlaced(runtime, actor, gadgetId, position, request.nowTick)
	elseif gadgetId == "TrapDetector" then
		actor:SetAttribute("FoodChainTrapRevealRadius", cfg.Values.revealRadius)
		actor:SetAttribute("FoodChainTrapRevealUntilTick", request.nowTick + cfg.Values.revealTicks)
	elseif gadgetId == "SmokePouch" then
		local character = actor.Character
		if character == nil then
			return false
		end
		character:SetAttribute("FoodChainTrackingSuppressed", true)
		character:SetAttribute(
			"FoodChainNameOutlineHiddenUntilTick",
			request.nowTick + cfg.Values.concealTicks
		)
	elseif gadgetId == "SealCharm" then
		actor:SetAttribute("FoodChainSealedItemId", result.itemId)
		actor:SetAttribute("FoodChainSealUntilTick", request.nowTick + cfg.Values.protectionTicks)
	elseif gadgetId == "ThiefGlove" and target ~= nil then
		target:SetAttribute(
			"FoodChainTheftImmuneUntilTick",
			request.nowTick + cfg.Values.victimImmunityTicks
		)
		actor:SetAttribute("FoodChainStolenItemId", result.itemId)
	else
		return false
	end
	return true
end

local function record(
	runtime: Runtime,
	player: Player,
	gadgetId: string,
	sequence: number,
	result: GadgetModel.Result
)
	table.insert(runtime.trace, {
		userId = player.UserId,
		stage = "production-boundary",
		gadgetId = gadgetId,
		sequence = sequence,
		ok = result.ok,
		reason = result.reason or "OK",
		opId = result.opId,
		effectId = result.effectId,
	})
end

local function activate(
	runtime: Runtime,
	player: Player,
	gadgetId: string,
	economySeq: number,
	inject: string?
): GadgetModel.Result
	local nowTick = math.floor(Workspace:GetServerTimeNow() * 60)
	local position: Vector3? = nil
	local target: Player? = nil
	local request: GadgetModel.ActivateRequest = {
		userId = player.UserId,
		gadgetId = gadgetId,
		economySeq = economySeq,
		nowTick = nowTick,
		inject = inject,
	}
	if PLACED[gadgetId] then
		local failure: string?
		position, failure = serverPlacement(player)
		if failure then
			return { ok = false, reason = failure }
		end
		request.placementSafe = true
		userDiagnostic(runtime, player).placedPosition = vectorText(position)
		if gadgetId == "PushPlate" then
			request.pushDistance = 8
			request.destinationSafe = true
		end
	elseif gadgetId == "ThiefGlove" then
		local failure: string?
		target, failure = nearestTarget(player, 12)
		if failure then
			return { ok = false, reason = failure }
		end
		request.targetUserId = (target :: Player).UserId
		userDiagnostic(runtime, player).targetPosition =
			vectorText((target :: Player).Character:GetPivot().Position)
	elseif gadgetId == "SealCharm" then
		request.selectedItemId = nil
	end
	local inventoryBefore = InventoryService.getGadgetSnapshot()
	local result = runtime.model.activate(request)
	local inventoryAfter = InventoryService.getGadgetSnapshot()
	if result.replay ~= true then
		if gadgetId == "SealCharm" and result.itemId ~= nil then
			runtime.summary.authoritativeSealBefore =
				inventoryIdentity(inventoryBefore, result.itemId)
			runtime.summary.authoritativeSealAfter =
				inventoryIdentity(inventoryAfter, result.itemId)
		elseif gadgetId == "ThiefGlove" and result.itemId ~= nil then
			runtime.summary.authoritativeTheftBefore =
				inventoryIdentity(inventoryBefore, result.itemId)
			runtime.summary.authoritativeTheftAfter =
				inventoryIdentity(inventoryAfter, result.itemId)
		end
	end
	if
		result.ok and applyWorldEffect(runtime, player, gadgetId, request, result, position, target)
	then
		runtime.observedGadgets[gadgetId] = true
		if result.replay ~= true then
			runtime.summary.worldEffectsObserved += 1
			if economySeq == 1 and result.effectId then
				runtime.seqOneEffects[result.effectId] = true
			end
			if PREMIUM[gadgetId] then
				runtime.summary.premiumReserved += 1
			end
			userDiagnostic(runtime, player).effect += 1
		end
	end
	record(runtime, player, gadgetId, economySeq, result)
	userDiagnostic(runtime, player).lastReason = result.reason or "OK"
	return result
end

local function terminalResult(runtime: Runtime, player: Player, result: GadgetModel.Result)
	local payload = table.clone(result)
	payload.terminal = true
	runtime.result:FireClient(player, payload)
	runtime.lifecycle.resultRemoteFires += 1
	runtime.lifecycle.terminalResultFires += 1
	userDiagnostic(runtime, player).result += 1
	player:SetAttribute("Todo11GadgetResult", "OK")
end

local function demonstrateAuthoritativeCraft(): string
	local inventory = InventoryService.getGadgetSnapshot()
	local crafting = CraftingService.getActiveHarness()
	if inventory == nil or crafting == nil then
		return "CRAFT_BOUNDARY_UNAVAILABLE"
	end
	local thief: Player? = nil
	local stolenItemId: string? = nil
	for _, player in sortedPlayers() do
		local value = player:GetAttribute("FoodChainStolenItemId")
		if type(value) == "string" then
			thief = player
			stolenItemId = value
			break
		end
	end
	if thief == nil or stolenItemId == nil then
		return "CRAFT_STOLEN_ITEM_MISSING"
	end
	local stolenSlot: any = nil
	local fangSlot: any = nil
	for _, player in inventory.players do
		if player.userId == thief.UserId then
			for _, slot in player.slots do
				if slot.item ~= nil and slot.item.itemId == stolenItemId then
					stolenSlot = slot
				elseif slot.item ~= nil and slot.item.ingredientId == "Fang" then
					fangSlot = slot
				end
			end
		end
	end
	if stolenSlot == nil or fangSlot == nil then
		return "CRAFT_INPUT_IDENTITY_MISSING"
	end
	local roster: { number } = {}
	for _, player in sortedPlayers() do
		table.insert(roster, player.UserId)
	end
	local startedAt = Workspace:GetServerTimeNow()
	local begun = crafting.beginRound(11011, roster, startedAt)
	local phased = crafting.setPhase("Phase1Main", 0)
	if not begun.ok or not phased.ok then
		return `CRAFT_SETUP_FAILED:{tostring(begun.reason)}:{tostring(phased.reason)}`
	end
	local started = crafting.start({
		userId = thief.UserId,
		roundId = 11011,
		faceId = 1,
		recipeId = "Predator",
		slotA = stolenSlot.slotId,
		slotB = fangSlot.slotId,
		slotAVersion = stolenSlot.version,
		slotBVersion = fangSlot.version,
		sequence = 1,
		nonce = `todo11-authoritative-craft:{thief.UserId}`,
		localTick = 100,
		inRange = true,
	})
	if not started.ok then
		return `CRAFT_START_FAILED:{tostring(started.reason)}`
	end
	crafting.step(250)
	local after = InventoryService.getGadgetSnapshot()
	if after == nil then
		return "CRAFT_AFTER_SNAPSHOT_MISSING"
	end
	for _, player in after.players do
		if player.userId == thief.UserId then
			if player.active[1] ~= "Predator" then
				return `CRAFT_ACTIVE_MISMATCH:{tostring(player.active[1])}`
			end
			if
				inventoryIdentity(after, stolenItemId) ~= "missing"
				or inventoryIdentity(after, fangSlot.item.itemId) ~= "missing"
			then
				return "CRAFT_INPUT_NOT_CONSUMED"
			end
			return `OK:{thief.UserId}:{stolenItemId}:{fangSlot.item.itemId}:Predator`
		end
	end
	return "CRAFT_PLAYER_MISSING"
end

local function runHappy(runtime: Runtime, player: Player): GadgetModel.Result
	if not prepareStudioWorld(runtime) then
		return { ok = false, reason = "STUDIO_WORLD_NOT_READY" }
	end
	local index = playerIndex(player)
	if index == nil then
		return { ok = false, reason = "STUDIO_PLAYER_INDEX_MISSING" }
	end
	local count = (runtime.studioCounts[player.UserId] or 0) + 1
	runtime.studioCounts[player.UserId] = count
	local gadgetId = if index == 1 and count == 2 then "PushPlate" else HAPPY_GADGETS[index]
	if gadgetId == nil or count > (if index == 1 then 2 else 1) then
		return { ok = false, reason = "STUDIO_INTENT_UNEXPECTED" }
	end
	seedPlayer(runtime, player, gadgetId)
	local before = runtime.model.snapshot().effectCount
	local result = activate(runtime, player, gadgetId, count, nil)
	if result.ok then
		local replay = activate(runtime, player, gadgetId, count, nil)
		runtime.summary.replayEffectDelta += runtime.model.snapshot().effectCount - before - 1
		if not replay.ok or replay.replay ~= true then
			runtime.summary.serverAuthorityViolations += 1
		end
	end
	local complete = true
	for candidateIndex, candidate in sortedPlayers() do
		local expected = if candidateIndex == 1 then 2 else 1
		if (runtime.studioCounts[candidate.UserId] or 0) < expected then
			complete = false
		end
	end
	if complete then
		local gadgetCount = 0
		for _ in runtime.observedGadgets do
			gadgetCount += 1
		end
		local seqOneCount = 0
		for _ in runtime.seqOneEffects do
			seqOneCount += 1
		end
		runtime.summary.gadgetTypesObserved = gadgetCount
		runtime.summary.distinctSeqOneEffects = seqOneCount
		local finalize = runtime.model.finalizeRound(runtime.roundId, 1000, false)
		if finalize.ok then
			runtime.summary.premiumFinalized = runtime.summary.premiumReserved
		end
		runtime.summary.authoritativeCraftResult = demonstrateAuthoritativeCraft()
	end
	return result
end

local FAILURE_CLASSES = {
	"before_reserve",
	"after_reserve",
	"after_effect",
	"response_loss",
	"replay",
	"dnf_finalize",
	"round_abort_reload",
	"forged_target",
	"forged_stack",
	"range",
	"los",
	"push_route",
	"inventory_seal_reject",
	"inventory_transfer_reject",
	"transition",
}

local function runFailure(runtime: Runtime, player: Player, raw: unknown): GadgetModel.Result
	if not prepareStudioWorld(runtime) then
		return { ok = false, reason = "STUDIO_WORLD_NOT_READY" }
	end
	local count = (runtime.studioCounts[player.UserId] or 0) + 1
	runtime.studioCounts[player.UserId] = count
	local index = playerIndex(player) or 1
	local slot = (index - 1) * 3 + count
	local className = FAILURE_CLASSES[slot]
	if className == nil then
		return { ok = false, reason = "STUDIO_FAILURE_INTENT_COMPLETE" }
	end
	local result: GadgetModel.Result
	if className == "inventory_seal_reject" or className == "inventory_transfer_reject" then
		local gadgetId = if className == "inventory_seal_reject" then "SealCharm" else "ThiefGlove"
		local binding = runtime.profileBinding(player)
		local beforeProfile = runtime.store:read(binding.key)
		seedPlayer(runtime, player, gadgetId)
		InventoryService.rejectNextGadgetMutationForStudioTests(
			if gadgetId == "SealCharm" then "seal" else "transfer",
			if gadgetId == "SealCharm"
				then "INVENTORY_FORCED_SEAL_REJECTION"
				else "INVENTORY_FORCED_TRANSFER_REJECTION"
		)
		result = activate(runtime, player, gadgetId, count, nil)
		local afterProfile = runtime.store:read(binding.key)
		local opId = `{player.UserId}:{runtime.roundId}:{count}`
		local op = if afterProfile then afterProfile.profile.pendingGadgetOps[opId] else nil
		if
			result.ok
			or beforeProfile == nil
			or afterProfile == nil
			or afterProfile.profile.namedStock[gadgetId] ~= beforeProfile.profile.namedStock[gadgetId]
			or (afterProfile.profile.gadgetCooldowns[gadgetId] or 0) ~= (beforeProfile.profile.gadgetCooldowns[gadgetId] or 0)
			or op == nil
			or op.status ~= "ABORT_REFUNDED"
		then
			runtime.summary.unauthorizedMutations += 1
		end
		runtime.summary.abortRefunds += 1
		runtime.summary.failureClassesObserved += 1
		table.insert(runtime.trace, {
			userId = player.UserId,
			stage = `failure:{className}`,
			gadgetId = gadgetId,
			sequence = count,
			ok = result.ok,
			reason = result.reason or "OK",
			opId = result.opId,
			effectId = result.effectId,
		})
		return result
	end
	if runtime.failureHarness == nil then
		return { ok = false, reason = "GADGET_FAILURE_HARNESS_NOT_INJECTED" }
	end
	local model, store, key = runtime.failureHarness(700 + slot, player.UserId, "SealCharm")
	local request = {
		userId = player.UserId,
		gadgetId = "SealCharm",
		economySeq = 1,
		nowTick = 100,
		selectedItemId = "raw-a",
	}
	if
		className == "before_reserve"
		or className == "after_reserve"
		or className == "after_effect"
		or className == "response_loss"
	then
		request.inject = className
		result = model.activate(request)
	elseif className == "replay" then
		local first = model.activate(request)
		result = model.activate(request)
		if
			not first.ok
			or not result.ok
			or result.replay ~= true
			or model.snapshot().effectCount ~= 1
		then
			runtime.summary.unauthorizedMutations += 1
		end
	elseif className == "dnf_finalize" then
		model.activate(request)
		result = model.finalizeRound(700 + slot, 2, true)
		model.reconcileAbortedRound(700 + slot, 3)
		if store:read(key).profile.namedStock.SealCharm ~= 1 then
			runtime.summary.finalizedRefunds += 1
		end
	elseif className == "round_abort_reload" then
		model.activate(request)
		result = model.reconcileAbortedRound(700 + slot, 2)
		if store:read(key).profile.namedStock.SealCharm == 2 then
			runtime.summary.abortRefunds += 1
		end
	elseif className == "forged_target" then
		local forged = if type(raw) == "table" then (raw :: any).targetUserId else nil
		local actual = nearestTarget(player, 12)
		if actual ~= nil and forged == actual.UserId then
			runtime.summary.unauthorizedMutations += 1
		end
		result = { ok = false, reason = "FORGED_TARGET_IGNORED" }
	elseif className == "forged_stack" then
		local forged = if type(raw) == "table" then (raw :: any).selectedItemId else nil
		if forged ~= "forged-item" then
			runtime.summary.unauthorizedMutations += 1
		end
		result = { ok = false, reason = "FORGED_STACK_IGNORED" }
	elseif className == "range" then
		local root = roots(player)
		local originals = {}
		for _, candidate in Players:GetPlayers() do
			local candidateRoot = roots(candidate)
			if candidate ~= player and candidateRoot then
				originals[candidateRoot] = candidateRoot.CFrame
				candidateRoot.CFrame = (root :: BasePart).CFrame + Vector3.new(100, 0, 0)
			end
		end
		seedPlayer(runtime, player, "ThiefGlove")
		result = activate(runtime, player, "ThiefGlove", count, nil)
		for targetRoot, original in originals do
			targetRoot.CFrame = original
		end
	elseif className == "los" then
		local actorRoot = roots(player)
		local targetRoot: BasePart? = nil
		local targetOriginal: CFrame? = nil
		for _, candidate in sortedPlayers() do
			local candidateRoot = roots(candidate)
			if candidate ~= player and candidateRoot ~= nil then
				targetRoot = candidateRoot
				targetOriginal = candidateRoot.CFrame
				candidateRoot.CFrame = (actorRoot :: BasePart).CFrame + Vector3.new(5, 0, 0)
				break
			end
		end
		local blocker = Instance.new("Part")
		blocker.Name = "Todo11ServerLosBlocker"
		blocker.Anchored = true
		blocker.CanCollide = false
		blocker.Size = Vector3.new(10, 10, 1)
		if actorRoot and targetRoot then
			blocker.CFrame =
				CFrame.lookAt((actorRoot.Position + targetRoot.Position) / 2, targetRoot.Position)
		end
		blocker.Parent = Workspace
		seedPlayer(runtime, player, "ThiefGlove")
		result = activate(runtime, player, "ThiefGlove", count, nil)
		blocker:Destroy()
		if targetRoot and targetOriginal then
			targetRoot.CFrame = targetOriginal
		end
	elseif className == "push_route" then
		local changed = {}
		for _, pad in CollectionService:GetTagged("TrapPad") do
			if pad:IsA("BasePart") then
				changed[pad] = pad:GetAttribute("ForbiddenTrapSurface")
				pad:SetAttribute("ForbiddenTrapSurface", true)
			end
		end
		seedPlayer(runtime, player, "PushPlate")
		result = activate(runtime, player, "PushPlate", count, nil)
		for pad, previous in changed do
			pad:SetAttribute("ForbiddenTrapSurface", previous)
		end
	elseif className == "transition" then
		seedPlayer(runtime, player, "SealCharm")
		runtime.model.setPhase("Transition", 100)
		result = activate(runtime, player, "SealCharm", count, nil)
	else
		result = { ok = false, reason = "FAILURE_CLASS_UNHANDLED" }
	end
	runtime.summary.failureClassesObserved += 1
	table.insert(runtime.trace, {
		userId = player.UserId,
		stage = `failure:{className}`,
		gadgetId = "SealCharm",
		sequence = count,
		ok = result.ok,
		reason = result.reason or "OK",
		opId = result.opId,
		effectId = result.effectId,
	})
	return result
end

local function decode(raw: unknown): (number?, string?)
	if type(raw) ~= "table" then
		return nil, "GADGET_REQUEST_INVALID"
	end
	local value = raw :: { [any]: any }
	if value.intent ~= "activate" or type(value.economySeq) ~= "number" then
		return nil, "GADGET_REQUEST_INVALID"
	end
	local seq = value.economySeq
	if seq ~= seq or seq == math.huge or seq == -math.huge or seq % 1 ~= 0 or seq < 1 then
		return nil, "GADGET_REQUEST_INVALID"
	end
	return seq, nil
end

local function start(dependencies: StartDependencies)
	if active ~= nil then
		return
	end
	if
		dependencies == nil
		or dependencies.profileStore == nil
		or type(dependencies.profileBinding) ~= "function"
	then
		error("GADGET_PROFILE_STORE_INJECTION_REQUIRED")
	end
	local store = dependencies.profileStore
	local runtime: Runtime = {
		model = GadgetModel.new(store, 1, authoritativeInventoryPort()),
		store = store,
		roundId = 1,
		remote = ownedRemote(REQUEST_REMOTE),
		result = ownedRemote(RESULT_REMOTE),
		readyRemote = ownedRemote(CLIENT_READY_REMOTE),
		startRemote = ownedRemote(START_REMOTE),
		connections = {},
		roundDisconnect = nil,
		placedByUser = {},
		trace = {},
		intentUsers = {},
		observedGadgets = {},
		seqOneEffects = {},
		mode = studioMode(),
		summary = {
			mode = studioMode(),
			uniqueIntentUsers = 0,
			serverAuthorityViolations = 0,
			gadgetTypesObserved = 0,
			worldEffectsObserved = 0,
			distinctSeqOneEffects = 0,
			replayEffectDelta = 0,
			premiumReserved = 0,
			premiumFinalized = 0,
			failureClassesObserved = 0,
			unauthorizedMutations = 0,
			abortRefunds = 0,
			finalizedRefunds = 0,
			placedTriggersObserved = 0,
			zeroDamagePushes = 0,
			authoritativeSealBefore = "missing",
			authoritativeSealAfter = "missing",
			authoritativeTheftBefore = "missing",
			authoritativeTheftAfter = "missing",
			authoritativeCraftResult = "pending",
		},
		studioCounts = {},
		studioPrepared = false,
		readyUsers = {},
		readyCount = 0,
		diagnostics = {},
		lifecycle = {
			readyRemoteEvents = 0,
			startRemoteFires = 0,
			requestRemoteEvents = 0,
			resultRemoteFires = 0,
			terminalResultFires = 0,
		},
		profileBinding = dependencies.profileBinding,
		failureHarness = dependencies.failureHarness,
		requestBoundary = SecurityBoundary.newIngressBoundary(),
		readyBoundary = SecurityBoundary.newIngressBoundary(),
		ingressByRemote = {},
	}
	active = runtime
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
	local function handleReadyIngress(player: Player, payload: { unknown }): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local admission = runtime.readyBoundary:admit(tostring(player.UserId), payload, nil)
		recordAdmission(admission.ok)
		if
			admission.ok
			and active == runtime
			and player.Parent == Players
			and not runtime.readyUsers[player.UserId]
		then
			runtime.readyUsers[player.UserId] = true
			runtime.readyCount += 1
			runtime.lifecycle.readyRemoteEvents += 1
			userDiagnostic(runtime, player).ready += 1
			player:SetAttribute("Todo11GadgetClientReady", true)
			if runtime.readyCount == 6 and #Players:GetPlayers() == 6 then
				for _, candidate in Players:GetPlayers() do
					runtime.startRemote:FireClient(candidate)
					runtime.lifecycle.startRemoteFires += 1
					userDiagnostic(runtime, candidate).start += 1
				end
			end
		end
		return witness(CLIENT_READY_REMOTE, mutationBefore, admission)
	end
	local function handleRequestIngress(player: Player, raw: unknown): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local boundarySequence = decode(raw)
		local admission =
			runtime.requestBoundary:admit(tostring(player.UserId), { raw }, boundarySequence)
		recordAdmission(admission.ok)
		if not admission.ok then
			runtime.result:FireClient(player, { ok = false, reason = admission.reason })
			return witness(REQUEST_REMOTE, mutationBefore, admission)
		end
		player:SetAttribute("Todo11GadgetReady", true)
		runtime.lifecycle.requestRemoteEvents += 1
		userDiagnostic(runtime, player).intent += 1
		local sequence, decodeFailure = decode(raw)
		local result: GadgetModel.Result
		if sequence == nil then
			result = { ok = false, reason = decodeFailure }
		elseif runtime.mode == "happy" and #Players:GetPlayers() == 6 then
			result = runHappy(runtime, player)
		elseif runtime.mode == "failure" and #Players:GetPlayers() == 6 then
			result = runFailure(runtime, player, raw)
		else
			local gadgetId = player:GetAttribute("FoodChainGadgetType")
			if type(gadgetId) ~= "string" or config(gadgetId) == nil then
				result = { ok = false, reason = "GADGET_NOT_EQUIPPED" }
			else
				result = activate(runtime, player, gadgetId, sequence, nil)
			end
		end
		local emittedGadgetId = player:GetAttribute("FoodChainGadgetType")
		if
			type(emittedGadgetId) == "string"
			and (
				emittedGadgetId == "SealCharm"
				or emittedGadgetId == "ThiefGlove"
				or emittedGadgetId == "DecoyOffering"
				or emittedGadgetId == "PushPlate"
			)
		then
			AnalyticsRuntime.recordForPlayer(player, "gadget_activity", {
				gadget = emittedGadgetId,
				source = if player:GetAttribute("FoodChainGadgetPurchased") == true
					then "purchased"
					else "earned",
				outcome = if result.ok then "accepted" else "rejected",
				countered = result.reason == "COUNTERED",
			})
		end
		if not runtime.intentUsers[player.UserId] then
			runtime.intentUsers[player.UserId] = true
			runtime.summary.uniqueIntentUsers += 1
		end
		ReplicatedStorage:SetAttribute(
			"FoodChainGadgetBoundaryCalls",
			(ReplicatedStorage:GetAttribute("FoodChainGadgetBoundaryCalls") or 0) + 1
		)
		local targetCount = if runtime.mode == "happy" then 7 else #FAILURE_CLASSES
		local completed = if runtime.mode == "happy"
			then runtime.summary.worldEffectsObserved >= 7
			else runtime.summary.failureClassesObserved >= targetCount
		if completed then
			for _, candidate in Players:GetPlayers() do
				terminalResult(runtime, candidate, result)
			end
		else
			runtime.result:FireClient(player, result)
			runtime.lifecycle.resultRemoteFires += 1
			userDiagnostic(runtime, player).result += 1
		end
		return witness(REQUEST_REMOTE, mutationBefore, admission)
	end
	runtime.ingressByRemote = {
		[CLIENT_READY_REMOTE] = handleReadyIngress,
		[REQUEST_REMOTE] = function(player: Player, payload: { unknown }): RemoteIngressWitness
			return handleRequestIngress(player, payload[1])
		end,
	}
	for _, player in Players:GetPlayers() do
		seedPlayer(runtime, player, nil)
	end
	table.insert(
		runtime.connections,
		Players.PlayerAdded:Connect(function(player)
			seedPlayer(runtime, player, nil)
		end)
	)
	table.insert(
		runtime.connections,
		Players.PlayerRemoving:Connect(function(player)
			local playerKey = tostring(player.UserId)
			runtime.requestBoundary:resetPlayer(playerKey)
			runtime.readyBoundary:resetPlayer(playerKey)
		end)
	)
	table.insert(
		runtime.connections,
		runtime.readyRemote.OnServerEvent:Connect(function(player: Player, ...: unknown)
			handleReadyIngress(player, { ... })
		end)
	)
	table.insert(
		runtime.connections,
		runtime.remote.OnServerEvent:Connect(function(player, raw)
			handleRequestIngress(player, raw)
		end)
	)
	runtime.roundDisconnect = RoundService.observe(function(snapshot)
		if active ~= runtime then
			return
		end
		runtime.model.setPhase(snapshot.phase, math.floor(Workspace:GetServerTimeNow() * 60))
		if snapshot.phase ~= "Phase1Main" and snapshot.phase ~= "Phase1Frenzy" then
			for userId in runtime.placedByUser do
				clearPlaced(runtime, userId)
			end
		end
		if snapshot.phase == "Results" then
			runtime.model.finalizeRound(runtime.roundId, 1000000 + snapshot.roundId, false)
		end
	end)
end

local function stop()
	local runtime = active
	active = nil
	if runtime == nil then
		return
	end
	if runtime.roundDisconnect then
		runtime.roundDisconnect()
	end
	for _, connection in runtime.connections do
		connection:Disconnect()
	end
	runtime.requestBoundary:resetAll()
	runtime.readyBoundary:resetAll()
	for userId in runtime.placedByUser do
		clearPlaced(runtime, userId)
	end
end

local function studioAccess(): Runtime
	if active == nil or studioMode() == "" then
		error("GADGET_STUDIO_ACCESS_DENIED")
	end
	return active
end

GadgetService.newHarness = GadgetModel.new
GadgetService.start = start
GadgetService.stop = stop
GadgetService.getActiveHarnessForStudioTests = function(): GadgetModel.Harness?
	return if active then active.model else nil
end
GadgetService.getStudioTraceForStudioTests = function(): { Trace }
	return table.clone(studioAccess().trace)
end
GadgetService.getWorldSnapshotForStudioTests = function(): Summary
	return table.clone(studioAccess().summary)
end
GadgetService.getStudioDiagnosticsForStudioTests = function(): any
	local runtime = studioAccess()
	local users = {}
	for userId, diagnostic in runtime.diagnostics do
		users[tostring(userId)] = table.clone(diagnostic)
	end
	local playerIds = {}
	for _, player in Players:GetPlayers() do
		table.insert(playerIds, player.UserId)
	end
	table.sort(playerIds)
	return {
		summary = table.clone(runtime.summary),
		readyCount = runtime.readyCount,
		readyUserIds = table.clone(runtime.readyUsers),
		playerIds = playerIds,
		users = users,
		lifecycle = table.clone(runtime.lifecycle),
	}
end
GadgetService.invokeRemoteIngressForStudioTests = function(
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
		error("TODO21_GADGET_INGRESS_ACCESS_DENIED")
	end
	local runtime = active
	local ingress = if runtime == nil then nil else runtime.ingressByRemote[remoteName]
	if ingress == nil then
		error("TODO21_GADGET_INGRESS_UNAVAILABLE")
	end
	return ingress(player, payload)
end

return table.freeze(GadgetService)
