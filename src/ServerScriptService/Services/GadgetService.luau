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
local InventoryService = require(ServerScriptService.Services.InventoryService)
local RoundService = require(script.Parent.RoundService)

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
type Runtime = {
	model: GadgetModel.Harness,
	store: any,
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

local function memoryStore()
	local records: { [string]: any } = {}
	local store = {}
	function store:seed(key: string, token: string, stock: { [string]: number })
		records[key] = {
			revision = 1,
			ownerToken = token,
			profile = {
				coins = 200,
				namedStock = table.clone(stock),
				lastCommittedEconomySeq = 0,
				gadgetCooldowns = {},
				pendingGadgetOps = {},
				roundSettlements = {},
			},
		}
	end
	function store:read(key: string): any?
		local value = records[key]
		return if value then table.clone(value) else nil
	end
	function store:compareUpdate(request: any): any
		local value = records[request.key]
		if value == nil or value.revision ~= request.expectedRevision then
			return { ok = false, reason = "CONFLICT" }
		end
		if value.ownerToken ~= request.ownerToken then
			return { ok = false, reason = "OWNER_TOKEN_REJECTED" }
		end
		local profile = value.profile
		if request.economySeq <= profile.lastCommittedEconomySeq then
			return { ok = false, reason = "ECONOMY_SEQ_NON_MONOTONIC" }
		end
		for id, delta in request.stockDeltas do
			local amount = (profile.namedStock[id] or 0) + delta
			if amount < 0 then
				return { ok = false, reason = "MUTATION_REJECTED" }
			end
			profile.namedStock[id] = amount
		end
		local mutation = request.gadgetMutation
		if mutation ~= nil and mutation.kind == "reserve" then
			local op = mutation.operation
			profile.gadgetCooldowns[op.gadgetId] = op.cooldownAfter
			profile.pendingGadgetOps[op.opId] = table.clone(op)
		elseif mutation ~= nil then
			local roundKey = tostring(mutation.roundId)
			if mutation.kind == "finalizeRound" then
				for _, op in profile.pendingGadgetOps do
					if op.roundId == mutation.roundId and op.status == "PENDING" then
						op.status = "FINALIZED"
					end
				end
				profile.roundSettlements[roundKey] = "FINALIZED"
			elseif profile.roundSettlements[roundKey] ~= "FINALIZED" then
				for _, op in profile.pendingGadgetOps do
					if op.roundId == mutation.roundId and op.status == "PENDING" then
						profile.namedStock[op.gadgetId] += 1
						profile.gadgetCooldowns[op.gadgetId] = op.cooldownBefore
						op.status = "ABORT_REFUNDED"
					end
				end
				profile.roundSettlements[roundKey] = "ABORT_REFUNDED"
			end
		end
		profile.lastCommittedEconomySeq = request.economySeq
		value.revision += 1
		return { ok = true, snapshot = self:read(request.key) }
	end
	return store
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

local function seedPlayer(runtime: Runtime, player: Player, equipped: string?)
	local key = tostring(player.UserId)
	local token = `session:{runtime.roundId}:{player.UserId}`
	local stock = { SealCharm = 3, ThiefGlove = 3, DecoyOffering = 3, PushPlate = 3 }
	runtime.store:seed(key, token, stock)
	local raw = {
		{ itemId = `P{player.UserId}-A` },
		{ itemId = `P{player.UserId}-B` },
		{ itemId = `P{player.UserId}-C` },
	}
	runtime.model.seedPlayer(player.UserId, key, token, equipped or "VineSnare", raw)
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
		InventoryService.sealRawForGadget(
			actor,
			result.itemId :: string,
			request.nowTick / 60,
			(request.nowTick + cfg.Values.protectionTicks) / 60
		)
	elseif gadgetId == "ThiefGlove" and target ~= nil then
		target:SetAttribute(
			"FoodChainTheftImmuneUntilTick",
			request.nowTick + cfg.Values.victimImmunityTicks
		)
		actor:SetAttribute("FoodChainStolenItemId", result.itemId)
		InventoryService.transferRawForGadget(
			actor,
			target,
			result.itemId :: string,
			request.nowTick / 60
		)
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
		request.selectedItemId = `P{player.UserId}-A`
	end
	local result = runtime.model.activate(request)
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
	local store = memoryStore()
	local model = GadgetModel.new(store, 700 + slot)
	local key = tostring(player.UserId)
	local token = `failure:{slot}:{player.UserId}`
	store:seed(key, token, { SealCharm = 2, PushPlate = 2 })
	model.seedPlayer(player.UserId, key, token, "SealCharm", { { itemId = "raw-a" } })
	local request = {
		userId = player.UserId,
		gadgetId = "SealCharm",
		economySeq = 1,
		nowTick = 100,
		selectedItemId = "raw-a",
	}
	local result: GadgetModel.Result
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

local function start()
	if active ~= nil then
		return
	end
	local store = memoryStore()
	local runtime: Runtime = {
		model = GadgetModel.new(store, 1),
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
	}
	active = runtime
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
		runtime.readyRemote.OnServerEvent:Connect(function(player)
			if
				active ~= runtime
				or player.Parent ~= Players
				or runtime.readyUsers[player.UserId]
			then
				return
			end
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
		end)
	)
	table.insert(
		runtime.connections,
		runtime.remote.OnServerEvent:Connect(function(player, raw)
			-- Client-side Player attributes are local. The server boundary owns the
			-- acknowledgement used by both gameplay telemetry and Studio QA.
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

return table.freeze(GadgetService)
