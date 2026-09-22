--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
local PerformanceSampler = require(ReplicatedStorage.Shared.Combat.PerformanceSampler)
local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local Types = require(ReplicatedStorage.Shared.Types)
local InputService = require(script.Parent.InputService)
local RoundService = require(script.Parent.RoundService)
local ActiveAbilityService = require(script.Parent.ActiveAbilityService)

type Phase = CombatModel.Phase
type CombatScoreHandoff = Types.CombatScoreHandoff
type Intent = {
	command: string,
	state: string,
	sequence: number,
	clientTick: number,
	cameraYaw: number,
	phase: string,
}
type Model = typeof(CombatModel.new({ seed = 1 }))
type RawPerformanceSeries = PerformanceSampler.RawPerformanceSeries
type StudioClientEvidence = {
	samples: number,
	networkSamples: number,
	frameSamples: number,
	observationSamples: number,
	networkWarmupSamples: number,
	frameWarmupSamples: number,
	observationWarmupSamples: number,
	networkMeasuredFirstSample: number,
	networkMeasuredLastSample: number,
	frameMeasuredFirstSample: number,
	frameMeasuredLastSample: number,
	observationMeasuredFirstSample: number,
	observationMeasuredLastSample: number,
	observationIntervalSeconds: number,
	observationSeconds: number,
	networkProfileSource: string,
	units: { [string]: string },
	remoteMeasurement: string,
	raw: RawPerformanceSeries,
	complete: boolean,
	invalidReason: string?,
}
type StudioServerEvidence = {
	frameWarmupSamples: number,
	frameSamples: number,
	observationWarmupSamples: number,
	observationSamples: number,
	observationIntervalSeconds: number,
	observationSeconds: number,
	units: { [string]: string },
	remoteMeasurement: string,
	serverFrameDurationsMs: { number },
	luaHeapMiB: { number },
	totalMemoryMiB: { number },
	instanceCounts: { number },
	ownedInstanceCounts: { number },
	remoteInboundKiBps: { number },
	remoteOutboundKiBps: { number },
	remoteCombinedKiBps: { number },
	sampler: PerformanceSampler.State,
	profileStartedAt: number,
	remoteInboundBytes: number,
	remoteOutboundBytes: number,
}
type StudioProfile = {
	validated: number,
	modelAccepted: number,
	modelRejected: number,
	networkProfileSource: string,
	clientEvidence: { [number]: StudioClientEvidence },
	serverEvidence: StudioServerEvidence,
	semanticComplete: boolean,
	semanticInvalidReason: string?,
	scenarioName: string,
	tradeTrace: { { [string]: unknown } },
	caseResults: { { [string]: unknown } },
	performanceDiagnostics: { [string]: unknown },
	currentCase: string?,
	caseStep: number,
	caseBaselineHealth: { [number]: number },
	pendingUntilTick: number?,
	semanticDriverUserId: number?,
	lastInputOutcome: string?,
	lastInputReason: string?,
	lastInputSequence: number?,
	lastInputServerTick: number?,
	lastInputClientTick: number?,
	lastInputRewindTicks: number?,
	dashControlAcks: { [number]: boolean },
	dashBarrierPendingCount: number,
	dashTargetInputOutcome: string?,
	dashTargetInputReason: string?,
	dashTargetInputSequence: number?,
	dashTargetModelOutcome: string?,
	dashTargetModelReason: string?,
	dashTargetDirectiveAck: boolean,
	dashTargetCommandId: string?,
	dashTargetDirectiveSentTick: number?,
	dashTargetDirectiveLastSentTick: number?,
	dashTargetDirectiveSendCount: number,
	dashTargetDirectiveDeadlineTick: number?,
	dashDriverDirectiveReceived: boolean,
	dashTargetDirectiveReceived: boolean,
	dashTargetDirectiveReceivedClientTick: number?,
	dashTargetDirectiveReceivedServerTick: number?,
	dashTargetRequestedTick: number?,
	dashTargetReceiptTick: number?,
	dashTargetClientTick: number?,
	dashTargetServerTick: number?,
	happyPlayerOutcomes: { [number]: { [string]: unknown } },
	happyPendingCount: number,
	happyAcceptedTick: number?,
	happyModelTick: number?,
	happyDeaths: number,
	happyHealth: { [number]: number },
	happyLedger: { [number]: { { [string]: unknown } } },
	happyGeometryDiagnostics: { { [string]: unknown } },
}
type StudioSemanticBarrier = {
	mode: string,
	pending: { [number]: Intent },
	receivedTicks: { [number]: number },
	acceptedTick: number?,
	scheduledPlayer: Player?,
	scheduledIntent: Intent?,
	scheduledIntentTick: number?,
	scheduledIntentReceivedTick: number?,
	scheduledAttackPlayer: Player?,
	scheduledAttackIntent: Intent?,
	scheduledAttackTick: number?,
	scheduledAttackReceivedTick: number?,
	dashDirectivePlayers: { [number]: Player },
	dashDirectiveLastSentTicks: { [number]: number },
	dashDirectiveCommandId: string?,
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
	model: Model,
	disconnectFixedStep: () -> (),
	disconnectHeartbeat: () -> (),
	disconnectRound: () -> (),
	connections: { RBXScriptConnection },
	ownedRemotes: { RemoteEvent },
	resultRemote: RemoteEvent,
	studioReadyRemote: RemoteEvent?,
	studioStartRemote: RemoteEvent?,
	studioControlRemote: RemoteEvent?,
	studioProfiles: { [string]: StudioProfile },
	studioReady: { [number]: boolean },
	modelUserIds: { [Player]: number },
	modelUserIdOwners: { [number]: Player },
	nextStudioOrdinal: number,
	seeded: { [Player]: boolean },
	studioMode: boolean,
	studioOriginalPhase: string?,
	instanceCount: number,
	ownedInstanceCount: number,
	studioHistoricalLos: boolean,
	studioCurrentLos: boolean,
	studioSemanticBarrier: StudioSemanticBarrier?,
	semanticReset: (Phase, number, number) -> (),
	semanticModelUserId: (Player) -> number?,
	readyBoundary: SecurityBoundary.IngressBoundary,
	controlBoundary: SecurityBoundary.IngressBoundary,
	metricsBoundary: SecurityBoundary.IngressBoundary,
	ingressByRemote: { [string]: (Player, { unknown }) -> () },
}

local activeRuntime: Runtime? = nil
local deathObservers: { [number]: (CombatScoreHandoff) -> () } = {}
local nextDeathObserverId = 0
local RESULT_REMOTE_NAME = "FoodChainCombatResult"
local READY_REMOTE_NAME = "FoodChainCombatClientReady"
local START_REMOTE_NAME = "FoodChainCombatStart"
local METRICS_REMOTE_NAME = "FoodChainCombatMetrics"
local CONTROL_REMOTE_NAME = "FoodChainCombatScenarioControl"

local function recordAdmission(ok: boolean)
	local attribute = if ok then "FoodChainSecurityAccepted" else "FoodChainSecurityDenied"
	local current = ReplicatedStorage:GetAttribute(attribute)
	ReplicatedStorage:SetAttribute(
		attribute,
		(if type(current) == "number" then current else 0) + 1
	)
end
local function securityCounts(): (number, number)
	local accepted = ReplicatedStorage:GetAttribute("FoodChainSecurityAccepted")
	local denied = ReplicatedStorage:GetAttribute("FoodChainSecurityDenied")
	return if type(accepted) == "number" then accepted else 0,
		if type(denied) == "number" then denied else 0
end
local STUDIO_USER_ID_BASE = 8_000_000_000_000_000
local DASH_SWEEP_SIZE = Vector3.new(4, 5, 4)
local DASH_SWEEP_SKIN = 0.25
local PERFORMANCE_SAMPLE_COUNT = 1000
local SERVER_FRAME_WARMUP_COUNT = 60
local OBSERVATION_WARMUP_COUNT = 100
local OBSERVATION_HZ = 100
local INTENT_PAYLOAD_BYTES = 48
local RESULT_PAYLOAD_BYTES = 64
local DASH_DIRECTIVE_TARGET_LEAD_TICKS = 60
local DASH_DIRECTIVE_DELIVERY_WINDOW_TICKS = 30
local DASH_DIRECTIVE_RETRY_INTERVAL_TICKS = 6
local FAILURE_CASES = table.freeze({
	"teleport-range",
	"wall-historical-los",
	"wall-current-los",
	"dash-iframe",
	"nan-yaw",
	"nan-vector",
	"attack-rate",
	"replay",
	"phase1-zero-damage",
	"stale-timestamp",
})

local function notifyDeathHandoff(handoff: CombatScoreHandoff)
	for observerId = 1, nextDeathObserverId do
		local observer = deathObservers[observerId]
		if observer ~= nil then
			observer(handoff)
		end
	end
end

local function observeDeathHandoff(observer: (CombatScoreHandoff) -> ()): () -> ()
	nextDeathObserverId += 1
	local observerId = nextDeathObserverId
	deathObservers[observerId] = observer
	return function()
		deathObservers[observerId] = nil
	end
end

local function integer(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function isOwnedInstance(instance: Instance): boolean
	local ok, ownedBy = pcall(function()
		return instance:GetAttribute("OwnedBy")
	end)
	return ok and ownedBy ~= nil
end

local function countInstances(): (number, number)
	local total = 0
	local owned = 0
	for _, instance in game:GetDescendants() do
		total += 1
		if isOwnedInstance(instance) then
			owned += 1
		end
	end
	return total, owned
end

local function resolveAuthoritativeUserId(
	rawUserId: number,
	isStudioMode: boolean,
	studioOrdinal: number
): number?
	if integer(rawUserId) and rawUserId > 0 then
		return rawUserId
	end
	if not isStudioMode or not integer(rawUserId) then
		return nil
	end
	if not integer(studioOrdinal) or studioOrdinal <= 0 then
		return nil
	end
	return STUDIO_USER_ID_BASE + studioOrdinal
end

local function exactTodo12Args(): { string }?
	local args: unknown = StudioTestService:GetTestArgs()
	if not RunService:IsStudio() or type(args) ~= "string" then
		return nil
	end
	local parts = string.split(args, ":")
	local mode = parts[3]
	local bytes = tonumber(parts[9])
	if
		#parts ~= 11
		or parts[1] ~= "todo12"
		or parts[2] ~= "combat"
		or (mode ~= "happy" and mode ~= "failure")
		or parts[5] ~= ""
		or parts[6] == nil
		or not string.match(parts[6], "^[0-9a-f]+$")
		or #parts[6] ~= 40
		or parts[7] == nil
		or not string.match(parts[7], "^[0-9a-f]+$")
		or #parts[7] ~= 40
		or parts[8] == nil
		or not string.match(parts[8], "^[0-9a-f]+$")
		or #parts[8] ~= 64
		or bytes == nil
		or bytes <= 0
		or bytes % 1 ~= 0
		or parts[10] ~= table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")
		or (parts[11] ~= "0" and parts[11] ~= "50" and parts[11] ~= "150")
	then
		return nil
	end
	return parts
end

local function exactTodo14Args(): { string }?
	local args: unknown = StudioTestService:GetTestArgs()
	if not RunService:IsStudio() or type(args) ~= "string" then
		return nil
	end
	local parts = string.split(args, ":")
	local mode = parts[3]
	local bytes = tonumber(parts[9])
	local bindingModule = ReplicatedStorage:FindFirstChild("BootstrapBuildBinding")
	if
		#parts ~= 10
		or parts[1] ~= "todo14"
		or parts[2] ~= "ability_pipeline"
		or (mode ~= "happy" and mode ~= "failure")
		or parts[5] ~= ""
		or parts[6] == nil
		or not string.match(parts[6], "^[0-9a-f]+$")
		or #parts[6] ~= 40
		or parts[7] == nil
		or not string.match(parts[7], "^[0-9a-f]+$")
		or #parts[7] ~= 40
		or parts[8] == nil
		or not string.match(parts[8], "^[0-9a-f]+$")
		or #parts[8] ~= 64
		or bytes == nil
		or bytes <= 0
		or bytes % 1 ~= 0
		or parts[10] ~= table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")
		or bindingModule == nil
		or not bindingModule:IsA("ModuleScript")
	then
		return nil
	end
	local bindingOk, binding = pcall(require, bindingModule)
	if
		not bindingOk
		or type(binding) ~= "table"
		or binding.schemaVersion ~= 2
		or binding.projectName ~= "FoodChain"
		or binding.sourcesClean ~= true
		or binding.commitSha ~= parts[6]
		or binding.treeSha ~= parts[7]
	then
		return nil
	end
	return parts
end

local function studioMode(): boolean
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	local todo21 = RunService:IsStudio()
		and type(rawArgs) == "string"
		and string.sub(rawArgs, 1, 7) == "todo21:"
	return exactTodo12Args() ~= nil or exactTodo14Args() ~= nil or todo21
end

local function studioNetworkProfile(): string?
	local parts = exactTodo12Args()
	if parts == nil then
		return nil
	end
	local profile = parts[11]
	if profile == "0" or profile == "50" or profile == "150" then
		return profile
	end
	return nil
end

local function ensureRemote(
	name: string,
	owner: string,
	deferParent: boolean?
): (RemoteEvent, boolean)
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil and not existing:IsA("RemoteEvent") then
		error(`COMBAT_REMOTE_TYPE_INVALID:{name}`)
	end
	if existing ~= nil then
		return existing :: RemoteEvent, false
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote:SetAttribute("OwnedBy", owner)
	if not deferParent then
		remote.Parent = ReplicatedStorage
	end
	return remote, true
end

local function lineOfSight(from: Vector3, to: Vector3): boolean
	local direction = to - from
	if direction.Magnitude <= 0.001 then
		return true
	end
	local parameters = RaycastParams.new()
	parameters.FilterType = Enum.RaycastFilterType.Exclude
	local excluded: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character ~= nil then
			table.insert(excluded, player.Character)
		end
	end
	parameters.FilterDescendantsInstances = excluded
	local result = Workspace:Raycast(from, direction, parameters)
	return result == nil
end

local function geometryDistances(from: Vector3, to: Vector3): (number, number)
	local delta = to - from
	return Vector2.new(delta.X, delta.Z).Magnitude, math.abs(delta.Y)
end

local function sweepCharacterVolume(
	from: Vector3,
	to: Vector3,
	providedParameters: RaycastParams?
): Vector3
	local direction = to - from
	if direction.Magnitude <= 0.001 then
		return to
	end
	local parameters = providedParameters
	if parameters == nil then
		parameters = RaycastParams.new()
		parameters.FilterType = Enum.RaycastFilterType.Exclude
		local excluded: { Instance } = {}
		for _, player in Players:GetPlayers() do
			if player.Character ~= nil then
				table.insert(excluded, player.Character)
			end
		end
		parameters.FilterDescendantsInstances = excluded
	end
	local result = Workspace:Blockcast(CFrame.new(from), DASH_SWEEP_SIZE, direction, parameters)
	if result == nil then
		return to
	end
	local allowedDistance = math.max(0, result.Distance - DASH_SWEEP_SKIN)
	return from + direction.Unit * allowedDistance
end

local function coarsePhase(): Phase
	local value = ReplicatedStorage:GetAttribute("FoodChainPhase")
	if value == "Phase1" or value == "Phase2" then
		return value
	end
	return "Lobby"
end

local function rootAndHumanoid(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if character == nil then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return if root ~= nil and root:IsA("BasePart") then root else nil, humanoid
end

local function networkRttMs(player: Player): number
	local ok, seconds = pcall(function(): number
		return player:GetNetworkPing()
	end)
	if not ok or seconds ~= seconds or seconds < 0 then
		return 100
	end
	return seconds * 2000
end

local function stop()
	local runtime = activeRuntime
	activeRuntime = nil
	InputService.setValidatedIntentHandler(nil)
	InputService.setIntentResultHandler(nil)
	ActiveAbilityService.stop()
	if runtime == nil then
		return
	end
	runtime.disconnectFixedStep()
	runtime.disconnectHeartbeat()
	runtime.disconnectRound()
	for _, connection in runtime.connections do
		connection:Disconnect()
	end
	runtime.readyBoundary:resetAll()
	runtime.controlBoundary:resetAll()
	runtime.metricsBoundary:resetAll()
	for _, remote in runtime.ownedRemotes do
		remote:Destroy()
	end
	if runtime.studioMode then
		ReplicatedStorage:SetAttribute("FoodChainPhase", runtime.studioOriginalPhase)
	end
end

local function start()
	if activeRuntime ~= nil then
		return
	end
	ActiveAbilityService.start()
	local isStudioMode = studioMode()
	local resultRemote, ownsResult = ensureRemote(RESULT_REMOTE_NAME, "FoodChainCombatService")
	local readyRemote: RemoteEvent? = nil
	local startRemote: RemoteEvent? = nil
	local metricsRemote: RemoteEvent? = nil
	local controlRemote: RemoteEvent? = nil
	local ownedRemotes: { RemoteEvent } = {}
	if ownsResult then
		table.insert(ownedRemotes, resultRemote)
	end
	if isStudioMode then
		local ready, ownsReady = ensureRemote(READY_REMOTE_NAME, "FoodChainCombatService", true)
		local startSignal, ownsStart = ensureRemote(START_REMOTE_NAME, "FoodChainCombatService")
		local metrics, ownsMetrics = ensureRemote(METRICS_REMOTE_NAME, "FoodChainCombatService")
		local control, ownsControl = ensureRemote(CONTROL_REMOTE_NAME, "FoodChainCombatService")
		readyRemote = ready
		startRemote = startSignal
		metricsRemote = metrics
		controlRemote = control
		if ownsReady then
			table.insert(ownedRemotes, ready)
		end
		if ownsStart then
			table.insert(ownedRemotes, startSignal)
		end
		if ownsMetrics then
			table.insert(ownedRemotes, metrics)
		end
		if ownsControl then
			table.insert(ownedRemotes, control)
		end
	end
	local studioHistoricalLos = true
	local studioCurrentLos = true
	local phaseAttribute = ReplicatedStorage:GetAttribute("FoodChainPhase")
	local model = CombatModel.new({
		seed = 41001,
		phase = if isStudioMode then "Phase2" else coarsePhase(),
		initialTick = RoundService.getFixedTick(),
		historicalLineOfSight = function(from: Vector3, to: Vector3, _tick: number): boolean
			return studioHistoricalLos and lineOfSight(from, to)
		end,
		currentLineOfSight = function(from: Vector3, to: Vector3): boolean
			return studioCurrentLos and lineOfSight(from, to)
		end,
		sweep = sweepCharacterVolume,
		onScoreHandoff = notifyDeathHandoff,
		resolveActiveDamage = ActiveAbilityService.resolveCombatDamage,
	})
	local runtime: Runtime = {
		model = model,
		disconnectFixedStep = function() end,
		disconnectHeartbeat = function() end,
		disconnectRound = function() end,
		connections = {},
		ownedRemotes = ownedRemotes,
		resultRemote = resultRemote,
		studioReadyRemote = readyRemote,
		studioStartRemote = startRemote,
		studioControlRemote = controlRemote,
		studioProfiles = {},
		studioReady = {},
		modelUserIds = {},
		modelUserIdOwners = {},
		nextStudioOrdinal = 0,
		seeded = {},
		studioMode = isStudioMode,
		studioOriginalPhase = if type(phaseAttribute) == "string" then phaseAttribute else nil,
		instanceCount = 0,
		ownedInstanceCount = 0,
		studioHistoricalLos = true,
		studioCurrentLos = true,
		studioSemanticBarrier = nil,
		semanticReset = function() end,
		semanticModelUserId = function(): number?
			return nil
		end,
		readyBoundary = SecurityBoundary.newIngressBoundary(),
		controlBoundary = SecurityBoundary.newIngressBoundary(),
		metricsBoundary = SecurityBoundary.newIngressBoundary(),
		ingressByRemote = {},
	}
	runtime.instanceCount, runtime.ownedInstanceCount = countInstances()
	activeRuntime = runtime
	table.insert(
		runtime.connections,
		Players.PlayerRemoving:Connect(function(player: Player)
			local playerKey = tostring(player.UserId)
			runtime.readyBoundary:resetPlayer(playerKey)
			runtime.controlBoundary:resetPlayer(playerKey)
			runtime.metricsBoundary:resetPlayer(playerKey)
		end)
	)
	table.insert(
		runtime.connections,
		game.DescendantAdded:Connect(function(instance: Instance)
			runtime.instanceCount += 1
			if isOwnedInstance(instance) then
				runtime.ownedInstanceCount += 1
			end
		end)
	)
	table.insert(
		runtime.connections,
		game.DescendantRemoving:Connect(function(instance: Instance)
			runtime.instanceCount -= 1
			if isOwnedInstance(instance) then
				runtime.ownedInstanceCount -= 1
			end
		end)
	)

	local function modelUserIdForPlayer(player: Player): number?
		local existing = runtime.modelUserIds[player]
		if existing ~= nil then
			return existing
		end
		local ordinal = runtime.nextStudioOrdinal + 1
		local resolved = resolveAuthoritativeUserId(player.UserId, runtime.studioMode, ordinal)
		if resolved == nil or runtime.modelUserIdOwners[resolved] ~= nil then
			return nil
		end
		if player.UserId <= 0 then
			runtime.nextStudioOrdinal = ordinal
		end
		runtime.modelUserIds[player] = resolved
		runtime.modelUserIdOwners[resolved] = player
		return resolved
	end
	runtime.semanticModelUserId = modelUserIdForPlayer
	ActiveAbilityService.bindCombatAuthority(runtime.model, modelUserIdForPlayer)

	local function ensurePlayer(player: Player): number?
		local modelUserId = modelUserIdForPlayer(player)
		if modelUserId == nil or runtime.seeded[player] then
			return modelUserId
		end
		local root, humanoid = rootAndHumanoid(player)
		if root == nil or humanoid == nil then
			return modelUserId
		end
		runtime.model.seedPlayer(
			modelUserId,
			root.Position,
			math.atan2(root.CFrame.LookVector.X, root.CFrame.LookVector.Z),
			math.max(1, math.floor(humanoid.Health * 10 + 0.5))
		)
		runtime.seeded[player] = true
		return modelUserId
	end

	local function orderedStudioPlayers(): { Player }
		local ordered = Players:GetPlayers()
		table.sort(ordered, function(left: Player, right: Player): boolean
			local leftId = modelUserIdForPlayer(left) or math.huge
			local rightId = modelUserIdForPlayer(right) or math.huge
			return leftId < rightId
		end)
		return ordered
	end

	local function resetSemanticModel(phase: Phase, healthUnits: number, separation: number)
		local tick = RoundService.getFixedTick()
		runtime.model = CombatModel.new({
			seed = 41001,
			phase = phase,
			initialTick = tick,
			historicalLineOfSight = function(from: Vector3, to: Vector3, _tick: number): boolean
				return runtime.studioHistoricalLos and lineOfSight(from, to)
			end,
			currentLineOfSight = function(from: Vector3, to: Vector3): boolean
				return runtime.studioCurrentLos and lineOfSight(from, to)
			end,
			sweep = sweepCharacterVolume,
			onScoreHandoff = notifyDeathHandoff,
			resolveActiveDamage = ActiveAbilityService.resolveCombatDamage,
		})
		ActiveAbilityService.bindCombatAuthority(runtime.model, modelUserIdForPlayer)
		local ordered = orderedStudioPlayers()
		for index, player in ordered do
			local modelUserId = modelUserIdForPlayer(player)
			if modelUserId ~= nil then
				local position = Vector3.new(0, 20, if index == 1 then 0 else separation)
				local yaw = if index == 1 then 0 else math.pi
				runtime.model.seedPlayer(modelUserId, position, yaw, healthUnits)
				runtime.seeded[player] = true
				local root, humanoid = rootAndHumanoid(player)
				if root ~= nil then
					root.CFrame = CFrame.new(position) * CFrame.Angles(0, yaw, 0)
				end
				if humanoid ~= nil then
					humanoid.Health = healthUnits / 10
				end
			end
		end
	end
	runtime.semanticReset = resetSemanticModel

	local function healthSnapshot(): { [number]: number }
		local result: { [number]: number } = {}
		for userId, playerState in runtime.model.snapshot().players do
			result[userId] = playerState.healthUnits :: number
		end
		return result
	end

	local function completeFailureCase(state: StudioProfile, reason: string)
		local snapshot = runtime.model.snapshot()
		local after: { [number]: number } = {}
		for userId, playerState in snapshot.players do
			after[userId] = playerState.healthUnits :: number
		end
		local unchanged = true
		for userId, beforeHealth in state.caseBaselineHealth do
			if after[userId] ~= beforeHealth then
				unchanged = false
			end
		end
		local failureTrace: { { [string]: unknown } } = {}
		for _, event in snapshot.events do
			table.insert(failureTrace, table.clone(event))
		end
		table.insert(state.caseResults, {
			name = state.currentCase,
			reason = reason,
			healthBefore = table.clone(state.caseBaselineHealth),
			healthAfter = after,
			unauthorizedMutation = not unchanged,
			completionTick = RoundService.getFixedTick(),
			trace = failureTrace,
			dashControlAcks = table.clone(state.dashControlAcks),
			dashAck1 = state.dashControlAcks[1],
			dashAck2 = state.dashControlAcks[2],
			dashBarrierPendingCount = state.dashBarrierPendingCount,
			dashTargetInputOutcome = state.dashTargetInputOutcome,
			dashTargetInputReason = state.dashTargetInputReason,
			dashTargetInputSequence = state.dashTargetInputSequence,
			dashTargetModelOutcome = state.dashTargetModelOutcome,
			dashTargetModelReason = state.dashTargetModelReason,
			dashTargetDirectiveAck = state.dashTargetDirectiveAck,
			dashTargetCommandId = state.dashTargetCommandId,
			dashTargetDirectiveSentTick = state.dashTargetDirectiveSentTick,
			dashTargetDirectiveLastSentTick = state.dashTargetDirectiveLastSentTick,
			dashTargetDirectiveSendCount = state.dashTargetDirectiveSendCount,
			dashTargetDirectiveDeadlineTick = state.dashTargetDirectiveDeadlineTick,
			dashDriverDirectiveReceived = state.dashDriverDirectiveReceived,
			dashTargetDirectiveReceived = state.dashTargetDirectiveReceived,
			dashTargetDirectiveReceivedClientTick = state.dashTargetDirectiveReceivedClientTick,
			dashTargetDirectiveReceivedServerTick = state.dashTargetDirectiveReceivedServerTick,
			dashTargetRequestedTick = state.dashTargetRequestedTick,
			dashTargetReceiptTick = state.dashTargetReceiptTick,
			dashTargetClientTick = state.dashTargetClientTick,
			dashTargetServerTick = state.dashTargetServerTick,
		})
		state.currentCase = nil
		state.pendingUntilTick = nil
		if not unchanged then
			state.semanticInvalidReason = "COMBAT_FAILURE_HEALTH_MUTATED"
		end
		state.semanticComplete = #state.caseResults == #FAILURE_CASES
		local driverId = state.semanticDriverUserId
		local driver = if driverId == nil then nil else runtime.modelUserIdOwners[driverId]
		if driver ~= nil and runtime.studioControlRemote ~= nil then
			runtime.studioControlRemote:FireClient(driver, {
				kind = "case-complete",
				index = #state.caseResults,
				reason = reason,
			})
		end
	end
	local submitProductionIntent: (Player, Intent, number?, number?) -> ()
	local function fireDashDirective(
		state: StudioProfile,
		barrier: StudioSemanticBarrier,
		role: number,
		tick: number
	)
		local target = barrier.dashDirectivePlayers[role]
		local commandId = barrier.dashDirectiveCommandId
		local targetTick = state.dashTargetRequestedTick
		local control = runtime.studioControlRemote
		if target == nil or commandId == nil or targetTick == nil or control == nil then
			state.semanticInvalidReason = "COMBAT_DASH_DIRECTIVE_STATE_INVALID"
			return
		end
		state.dashTargetDirectiveSentTick = state.dashTargetDirectiveSentTick or tick
		state.dashTargetDirectiveLastSentTick = tick
		state.dashTargetDirectiveSendCount += 1
		barrier.dashDirectiveLastSentTicks[role] = tick
		control:FireClient(target, {
			kind = "dash-execute",
			caseName = "dash-iframe",
			commandId = commandId,
			role = role,
			targetTick = targetTick,
		})
	end
	local function beginDashDirectiveHandshake(state: StudioProfile, barrier: StudioSemanticBarrier)
		if barrier.dashDirectiveCommandId ~= nil then
			return
		end
		local driverId = state.semanticDriverUserId
		local driver = if driverId == nil then nil else runtime.modelUserIdOwners[driverId]
		local target: Player? = nil
		local targetId: number? = nil
		for candidateId, candidate in runtime.modelUserIdOwners do
			if candidateId ~= driverId then
				target = candidate
				targetId = candidateId
			end
		end
		if driver == nil or target == nil or targetId == nil then
			state.semanticInvalidReason = "COMBAT_DASH_BARRIER_PLAYER_MISSING"
			return
		end
		local handshakeTick = RoundService.getFixedTick()
		local commandId = `dash-iframe:{handshakeTick}:{targetId}`
		state.dashTargetRequestedTick = handshakeTick + DASH_DIRECTIVE_TARGET_LEAD_TICKS
		state.dashTargetDirectiveDeadlineTick = handshakeTick + DASH_DIRECTIVE_DELIVERY_WINDOW_TICKS
		state.dashTargetCommandId = commandId
		barrier.dashDirectivePlayers[1] = driver
		barrier.dashDirectivePlayers[2] = target
		barrier.dashDirectiveCommandId = commandId
		fireDashDirective(state, barrier, 1, handshakeTick)
		fireDashDirective(state, barrier, 2, handshakeTick)
	end

	runtime.disconnectFixedStep = RoundService.observeFixedStep(function(tick: number)
		if runtime.studioSemanticBarrier == nil then
			for _, player in Players:GetPlayers() do
				local modelUserId = ensurePlayer(player)
				if modelUserId ~= nil and runtime.seeded[player] then
					local root = rootAndHumanoid(player)
					if root ~= nil then
						runtime.model.setPosition(
							modelUserId,
							root.Position,
							math.atan2(root.CFrame.LookVector.X, root.CFrame.LookVector.Z)
						)
					end
				end
			end
		end
		local scheduledBarrier = runtime.studioSemanticBarrier
		if scheduledBarrier ~= nil and scheduledBarrier.dashDirectiveCommandId ~= nil then
			local target = scheduledBarrier.dashDirectivePlayers[2]
			local profile = if target == nil
				then nil
				else target:GetAttribute("Todo12CombatProfile")
			local state = if type(profile) == "string" then runtime.studioProfiles[profile] else nil
			if
				state ~= nil
				and (not state.dashDriverDirectiveReceived or not state.dashTargetDirectiveReceived)
			then
				local deadline = state.dashTargetDirectiveDeadlineTick
				if deadline ~= nil and tick >= deadline then
					state.semanticInvalidReason = "COMBAT_DASH_DIRECTIVE_DELIVERY_TIMEOUT"
				else
					for role = 1, 2 do
						local received = if role == 1
							then state.dashDriverDirectiveReceived
							else state.dashTargetDirectiveReceived
						local lastSent = scheduledBarrier.dashDirectiveLastSentTicks[role]
						if
							not received
							and (
								lastSent == nil
								or tick - lastSent >= DASH_DIRECTIVE_RETRY_INTERVAL_TICKS
							)
						then
							fireDashDirective(state, scheduledBarrier, role, tick)
						end
					end
				end
			end
		end
		if
			scheduledBarrier ~= nil
			and scheduledBarrier.scheduledAttackTick ~= nil
			and scheduledBarrier.scheduledAttackTick <= tick
			and scheduledBarrier.scheduledAttackPlayer ~= nil
			and scheduledBarrier.scheduledAttackIntent ~= nil
		then
			local scheduledPlayer = scheduledBarrier.scheduledAttackPlayer :: Player
			local scheduledIntent = scheduledBarrier.scheduledAttackIntent :: Intent
			local receivedTick = scheduledBarrier.scheduledAttackReceivedTick
			scheduledBarrier.scheduledAttackPlayer = nil
			scheduledBarrier.scheduledAttackIntent = nil
			scheduledBarrier.scheduledAttackTick = nil
			scheduledBarrier.scheduledAttackReceivedTick = nil
			scheduledBarrier.acceptedTick = tick
			submitProductionIntent(scheduledPlayer, scheduledIntent, tick, receivedTick)
		end
		if
			scheduledBarrier ~= nil
			and scheduledBarrier.scheduledIntentTick ~= nil
			and scheduledBarrier.scheduledIntentTick <= tick
			and scheduledBarrier.scheduledPlayer ~= nil
			and scheduledBarrier.scheduledIntent ~= nil
		then
			local scheduledPlayer = scheduledBarrier.scheduledPlayer :: Player
			local scheduledIntent = scheduledBarrier.scheduledIntent :: Intent
			local receivedTick = scheduledBarrier.scheduledIntentReceivedTick
			scheduledBarrier.scheduledPlayer = nil
			scheduledBarrier.scheduledIntent = nil
			scheduledBarrier.scheduledIntentTick = nil
			scheduledBarrier.scheduledIntentReceivedTick = nil
			submitProductionIntent(scheduledPlayer, scheduledIntent, tick, receivedTick)
		end
		ActiveAbilityService.stepAuthoritative(tick)
		runtime.model.step(tick)
		local snapshot = runtime.model.snapshot()
		local barrier = runtime.studioSemanticBarrier
		if barrier ~= nil and barrier.mode == "happy" then
			local profile = studioNetworkProfile()
			local state = if profile == nil then nil else runtime.studioProfiles[profile]
			if state ~= nil then
				state.happyAcceptedTick = barrier.acceptedTick
				state.happyModelTick = tick
				state.happyDeaths = snapshot.deaths
				table.clear(state.happyHealth)
				table.clear(state.happyLedger)
				local diagnosticTrace: { { [string]: unknown } } = {}
				for userId, playerState in snapshot.players do
					state.happyHealth[userId] = playerState.healthUnits
					state.happyLedger[userId] = snapshot.ledger[userId]
				end
				for _, event in snapshot.events do
					if
						event.kind == "action-accepted"
						or event.kind == "damage"
						or event.kind == "death"
					then
						table.insert(diagnosticTrace, event)
					end
				end
				state.tradeTrace = diagnosticTrace
				local hitTick = if barrier.acceptedTick == nil
					then nil
					else (barrier.acceptedTick :: number) + 11
				if hitTick == tick then
					table.clear(state.happyGeometryDiagnostics)
					local ordered = orderedStudioPlayers()
					for attackerIndex, attackerPlayer in ordered do
						local targetPlayer = ordered[if attackerIndex == 1 then 2 else 1]
						local attackerId = modelUserIdForPlayer(attackerPlayer)
						local targetId = if targetPlayer == nil
							then nil
							else modelUserIdForPlayer(targetPlayer)
						if attackerId ~= nil and targetId ~= nil then
							local outcome = state.happyPlayerOutcomes[attackerId]
							local clientTick = if outcome == nil then nil else outcome.clientTick
							local serverTick = if outcome == nil
								then nil
								else outcome.modelServerTick
							local rewindTicks = if outcome == nil then nil else outcome.rewindTicks
							local rewindTick = if type(clientTick) == "number"
									and type(serverTick) == "number"
									and type(rewindTicks) == "number"
								then math.max(
									math.min(clientTick, serverTick),
									serverTick - rewindTicks
								)
								else nil
							local historicalAttacker = if rewindTick == nil
								then nil
								else runtime.model.diagnosticGeometryAt(attackerId, rewindTick)
							local historicalTarget = if rewindTick == nil
								then nil
								else runtime.model.diagnosticGeometryAt(targetId, rewindTick)
							local currentAttacker = snapshot.players[attackerId]
							local currentTarget = snapshot.players[targetId]
							local liveAttackerRoot = rootAndHumanoid(attackerPlayer)
							local liveTargetRoot = rootAndHumanoid(targetPlayer :: Player)
							local historicalPlanar, historicalVertical =
								if historicalAttacker ~= nil and historicalTarget ~= nil
									then geometryDistances(
										historicalAttacker.position,
										historicalTarget.position
									)
									else -1,
								-1
							local currentPlanar, currentVertical =
								if currentAttacker ~= nil and currentTarget ~= nil
									then geometryDistances(
										currentAttacker.position,
										currentTarget.position
									)
									else -1,
								-1
							local livePlanar, liveVertical =
								if liveAttackerRoot ~= nil and liveTargetRoot ~= nil
									then geometryDistances(
										liveAttackerRoot.Position,
										liveTargetRoot.Position
									)
									else -1,
								-1
							table.insert(state.happyGeometryDiagnostics, {
								attackerUserId = attackerId,
								targetUserId = targetId,
								hitTick = tick,
								rewindTick = rewindTick,
								clientCameraYaw = if outcome == nil
									then nil
									else outcome.clientCameraYaw,
								historicalAttackerPosition = if historicalAttacker == nil
									then nil
									else historicalAttacker.position,
								historicalAttackerYaw = if historicalAttacker == nil
									then nil
									else historicalAttacker.yaw,
								historicalTargetPosition = if historicalTarget == nil
									then nil
									else historicalTarget.position,
								historicalTargetYaw = if historicalTarget == nil
									then nil
									else historicalTarget.yaw,
								historicalPlanarDistance = historicalPlanar,
								historicalVerticalDistance = historicalVertical,
								historicalLosPass = historicalAttacker ~= nil
									and historicalTarget ~= nil
									and runtime.studioHistoricalLos
									and lineOfSight(
										historicalAttacker.position,
										historicalTarget.position
									),
								currentAttackerPosition = if currentAttacker == nil
									then nil
									else currentAttacker.position,
								currentAttackerYaw = if currentAttacker == nil
									then nil
									else currentAttacker.yaw,
								currentTargetPosition = if currentTarget == nil
									then nil
									else currentTarget.position,
								currentTargetYaw = if currentTarget == nil
									then nil
									else currentTarget.yaw,
								currentPlanarDistance = currentPlanar,
								currentVerticalDistance = currentVertical,
								currentLosPass = currentAttacker ~= nil
									and currentTarget ~= nil
									and runtime.studioCurrentLos
									and lineOfSight(
										currentAttacker.position,
										currentTarget.position
									),
								liveAttackerPosition = if liveAttackerRoot == nil
									then nil
									else liveAttackerRoot.Position,
								liveAttackerYaw = if liveAttackerRoot == nil
									then nil
									else math.atan2(
										liveAttackerRoot.CFrame.LookVector.X,
										liveAttackerRoot.CFrame.LookVector.Z
									),
								liveTargetPosition = if liveTargetRoot == nil
									then nil
									else liveTargetRoot.Position,
								liveTargetYaw = if liveTargetRoot == nil
									then nil
									else math.atan2(
										liveTargetRoot.CFrame.LookVector.X,
										liveTargetRoot.CFrame.LookVector.Z
									),
								livePlanarDistance = livePlanar,
								liveVerticalDistance = liveVertical,
							})
						end
					end
				end
			end
			if
				state ~= nil
				and barrier.acceptedTick ~= nil
				and not state.semanticComplete
				and snapshot.deaths == 2
			then
				local trace: { { [string]: unknown } } = {}
				for _, event in snapshot.events do
					if
						event.kind == "action-accepted"
						or event.kind == "damage"
						or event.kind == "death"
					then
						table.insert(trace, event)
					end
				end
				state.tradeTrace = trace
				local ordered = orderedStudioPlayers()
				local firstId = if ordered[1] == nil then nil else modelUserIdForPlayer(ordered[1])
				local secondId = if ordered[2] == nil then nil else modelUserIdForPlayer(ordered[2])
				local acceptedTick = barrier.acceptedTick :: number
				local hitTick = acceptedTick + 11
				state.semanticComplete = firstId ~= nil
					and secondId ~= nil
					and #trace == 6
					and trace[1].kind == "action-accepted"
					and trace[1].userId == firstId
					and trace[1].tick == acceptedTick
					and trace[2].kind == "action-accepted"
					and trace[2].userId == secondId
					and trace[2].tick == acceptedTick
					and trace[3].kind == "damage"
					and trace[3].attackerUserId == secondId
					and trace[3].targetUserId == firstId
					and trace[3].damageUnits == 90
					and trace[3].tick == hitTick
					and trace[4].kind == "damage"
					and trace[4].attackerUserId == firstId
					and trace[4].targetUserId == secondId
					and trace[4].damageUnits == 90
					and trace[4].tick == hitTick
					and trace[5].kind == "death"
					and trace[5].victimUserId == firstId
					and trace[5].dealerUserId == secondId
					and trace[5].tick == hitTick
					and trace[6].kind == "death"
					and trace[6].victimUserId == secondId
					and trace[6].dealerUserId == firstId
					and trace[6].tick == hitTick
					and snapshot.players[firstId :: number].healthUnits == 0
					and snapshot.players[secondId :: number].healthUnits == 0
					and #snapshot.ledger[firstId :: number] == 1
					and #snapshot.ledger[secondId :: number] == 1
					and snapshot.ledger[firstId :: number][1].damageUnits == 90
					and snapshot.ledger[secondId :: number][1].damageUnits == 90
				if not state.semanticComplete then
					state.semanticInvalidReason = "COMBAT_TRADE_TRACE_INVALID"
				end
			end
		end
		for _, state in runtime.studioProfiles do
			if
				state.currentCase ~= nil
				and state.pendingUntilTick ~= nil
				and tick >= state.pendingUntilTick
			then
				local reasons = {
					["teleport-range"] = "COMBAT_RANGE_VETO",
					["wall-historical-los"] = "COMBAT_HISTORICAL_LOS_VETO",
					["wall-current-los"] = "COMBAT_CURRENT_LOS_VETO",
					["dash-iframe"] = "COMBAT_DASH_IFRAME_VETO",
				}
				local reason = reasons[state.currentCase]
				if reason ~= nil then
					completeFailureCase(state, reason)
				end
			end
		end
		for _, player in Players:GetPlayers() do
			local modelUserId = runtime.modelUserIds[player]
			local state = if modelUserId == nil then nil else snapshot.players[modelUserId]
			if state ~= nil then
				local root, humanoid = rootAndHumanoid(player)
				if root ~= nil then
					root.CFrame = CFrame.new(state.position) * CFrame.Angles(0, state.yaw, 0)
				end
				if humanoid ~= nil then
					humanoid.Health = math.max(0, state.healthUnits / 10)
				end
			end
		end
	end)
	runtime.disconnectHeartbeat = RoundService.observeHeartbeat(function(deltaSeconds: number)
		for _, profileState in runtime.studioProfiles do
			local server = profileState.serverEvidence
			local framesBefore = #server.sampler.frameDurationsSeconds
			local observationsBefore = #server.sampler.observations
			PerformanceSampler.step(
				server.sampler,
				deltaSeconds,
				server.remoteInboundBytes,
				server.remoteOutboundBytes
			)
			if #server.sampler.frameDurationsSeconds > framesBefore then
				table.insert(
					server.serverFrameDurationsMs,
					server.sampler.frameDurationsSeconds[#server.sampler.frameDurationsSeconds]
						* 1000
				)
			end
			for observationIndex = observationsBefore + 1, #server.sampler.observations do
				local observation = server.sampler.observations[observationIndex]
				table.insert(
					server.luaHeapMiB,
					Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.LuaHeap)
				)
				table.insert(server.totalMemoryMiB, Stats:GetTotalMemoryUsageMb())
				table.insert(server.instanceCounts, runtime.instanceCount)
				table.insert(server.ownedInstanceCounts, runtime.ownedInstanceCount)
				table.insert(server.remoteInboundKiBps, observation.inboundKiBps)
				table.insert(server.remoteOutboundKiBps, observation.outboundKiBps)
				table.insert(server.remoteCombinedKiBps, observation.combinedKiBps)
			end
			server.observationSeconds = server.sampler.observationMeasuredSeconds
			server.frameSamples = #server.serverFrameDurationsMs
			server.observationSamples = #server.luaHeapMiB
			server.remoteInboundBytes = 0
			server.remoteOutboundBytes = 0
		end
	end)
	runtime.disconnectRound = RoundService.observe(function(_snapshot)
		if not runtime.studioMode then
			runtime.model.setPhase(coarsePhase())
		end
	end)

	local function publishResult(
		player: Player,
		intentSequence: number,
		profile: unknown,
		result,
		serverTick: number
	)
		resultRemote:FireClient(player, {
			ok = true,
			sequence = intentSequence,
			serverTick = serverTick,
			actionAccepted = result.ok,
			reason = result.reason,
			stage = result.stage,
			hitTick = result.hitTick,
			rewindTicks = result.rewindTicks,
			profile = profile,
		})
	end

	submitProductionIntent = function(
		player: Player,
		intent: Intent,
		forcedTick: number?,
		receivedTick: number?
	)
		local modelUserId = ensurePlayer(player)
		local profile = player:GetAttribute("Todo12CombatProfile")
		local profileState = if type(profile) == "string"
			then runtime.studioProfiles[profile]
			else nil
		if profileState ~= nil then
			profileState.validated += 1
			profileState.serverEvidence.remoteInboundBytes += INTENT_PAYLOAD_BYTES
		end
		local nowTick = forcedTick or RoundService.getFixedTick()
		local result = if intent.command == "Utility"
			then ActiveAbilityService.handleUtility(player, nowTick)
			elseif
				intent.command == "Active1" or intent.command == "Active2"
			then ActiveAbilityService.handleIntent(
				player,
				if intent.command == "Active1" then 1 else 2,
				nowTick,
				intent.state
			)
			elseif modelUserId ~= nil and runtime.seeded[player] then runtime.model.submit(
				modelUserId,
				{
					sequence = intent.sequence,
					action = intent.command,
					state = intent.state,
					clientTick = intent.clientTick,
					cameraYaw = intent.cameraYaw,
					rttMs = networkRttMs(player),
				},
				nowTick,
				receivedTick
			)
			else { ok = false, reason = "COMBAT_CHARACTER_UNAVAILABLE" }
		if profileState ~= nil then
			profileState.lastInputOutcome = if result.ok then "model-accepted" else "model-rejected"
			profileState.lastInputReason = result.reason
			profileState.lastInputSequence = intent.sequence
			profileState.lastInputServerTick = nowTick
			profileState.lastInputClientTick = intent.clientTick
			profileState.lastInputRewindTicks = result.rewindTicks
			if result.ok then
				profileState.modelAccepted += 1
			else
				profileState.modelRejected += 1
			end
			local barrier = runtime.studioSemanticBarrier
			if barrier ~= nil and barrier.mode == "happy" and modelUserId ~= nil then
				local outcome = profileState.happyPlayerOutcomes[modelUserId]
				if outcome == nil then
					outcome = {}
					profileState.happyPlayerOutcomes[modelUserId] = outcome
				end
				outcome.modelOutcome = if result.ok then "accepted" else "rejected"
				outcome.modelReason = result.reason
				outcome.modelServerTick = nowTick
				outcome.hitTick = result.hitTick
				outcome.rewindTicks = result.rewindTicks
			end
			if
				profileState.currentCase == "dash-iframe"
				and modelUserId ~= profileState.semanticDriverUserId
			then
				profileState.dashTargetModelOutcome = if result.ok then "accepted" else "rejected"
				profileState.dashTargetModelReason = result.reason
				profileState.dashTargetClientTick = intent.clientTick
				profileState.dashTargetServerTick = nowTick
			end
		end
		publishResult(player, intent.sequence, profile, result, nowTick)
		if profileState ~= nil and profileState.currentCase ~= nil then
			local caseName = profileState.currentCase
			if result.ok and result.hitTick ~= nil then
				profileState.pendingUntilTick = result.hitTick
				profileState.caseStep += 1
			elseif result.ok then
				profileState.caseStep += 1
			elseif
				caseName == "phase1-zero-damage"
				or caseName == "stale-timestamp"
				or (caseName == "attack-rate" and profileState.caseStep > 0)
			then
				completeFailureCase(profileState, result.reason or "COMBAT_REASON_MISSING")
			end
		end
		if profileState ~= nil then
			profileState.serverEvidence.remoteOutboundBytes += RESULT_PAYLOAD_BYTES
		end
	end

	InputService.setValidatedIntentHandler(function(player: Player, intent: Intent)
		local barrier = runtime.studioSemanticBarrier
		if barrier ~= nil and barrier.mode == "failure" then
			local profile = player:GetAttribute("Todo12CombatProfile")
			local state = if type(profile) == "string" then runtime.studioProfiles[profile] else nil
			if state ~= nil and state.currentCase == "dash-iframe" then
				local modelUserId = ensurePlayer(player)
				local driverId = state.semanticDriverUserId
				if modelUserId == nil or driverId == nil or barrier.pending[modelUserId] ~= nil then
					return
				end
				local expectedCommand = if modelUserId == driverId then "Attack" else "Dash"
				if intent.command ~= expectedCommand or intent.state ~= "Begin" then
					state.semanticInvalidReason = "COMBAT_DASH_BARRIER_INTENT_INVALID"
					return
				end
				barrier.pending[modelUserId] = intent
				barrier.receivedTicks[modelUserId] = RoundService.getFixedTick()
				local pendingCount = 0
				for _ in barrier.pending do
					pendingCount += 1
				end
				state.dashBarrierPendingCount = pendingCount
				if modelUserId ~= driverId then
					state.dashTargetInputOutcome = "validated"
					state.dashTargetInputReason = nil
					state.dashTargetInputSequence = intent.sequence
					local receiptTick = RoundService.getFixedTick()
					local requestedTick = state.dashTargetRequestedTick
					state.dashTargetReceiptTick = receiptTick
					if requestedTick ~= nil and receiptTick < requestedTick then
						barrier.scheduledPlayer = player
						barrier.scheduledIntent = intent
						barrier.scheduledIntentTick = requestedTick
						barrier.scheduledIntentReceivedTick = receiptTick
					else
						submitProductionIntent(player, intent, nil, receiptTick)
					end
					return
				end
				local receiptTick = RoundService.getFixedTick()
				local requestedTick = state.dashTargetRequestedTick
				local attackTick = if requestedTick == nil then nil else requestedTick - 4
				if attackTick == nil then
					state.semanticInvalidReason = "COMBAT_DASH_DIRECTIVE_STATE_INVALID"
				elseif receiptTick < attackTick then
					barrier.scheduledAttackPlayer = player
					barrier.scheduledAttackIntent = intent
					barrier.scheduledAttackTick = attackTick
					barrier.scheduledAttackReceivedTick = receiptTick
				else
					barrier.acceptedTick = receiptTick
					submitProductionIntent(player, intent, receiptTick, receiptTick)
				end
				return
			end
		end
		if barrier ~= nil and barrier.mode == "happy" then
			local modelUserId = ensurePlayer(player)
			if modelUserId == nil or barrier.pending[modelUserId] ~= nil then
				return
			end
			barrier.pending[modelUserId] = intent
			barrier.receivedTicks[modelUserId] = RoundService.getFixedTick()
			local profile = player:GetAttribute("Todo12CombatProfile")
			local state = if type(profile) == "string" then runtime.studioProfiles[profile] else nil
			if state ~= nil then
				state.happyPlayerOutcomes[modelUserId] = {
					inputOutcome = "validated",
					sequence = intent.sequence,
					clientTick = intent.clientTick,
					clientCameraYaw = intent.cameraYaw,
					inputServerTick = RoundService.getFixedTick(),
				}
				local pendingCount = 0
				for _ in barrier.pending do
					pendingCount += 1
				end
				state.happyPendingCount = pendingCount
			end
			local ordered = orderedStudioPlayers()
			if #ordered == 2 then
				local firstId = modelUserIdForPlayer(ordered[1])
				local secondId = modelUserIdForPlayer(ordered[2])
				if
					firstId ~= nil
					and secondId ~= nil
					and barrier.pending[firstId] ~= nil
					and barrier.pending[secondId] ~= nil
				then
					local acceptedTick = RoundService.getFixedTick()
					barrier.acceptedTick = acceptedTick
					if state ~= nil then
						state.happyAcceptedTick = acceptedTick
					end
					submitProductionIntent(
						ordered[1],
						barrier.pending[firstId],
						acceptedTick,
						barrier.receivedTicks[firstId]
					)
					submitProductionIntent(
						ordered[2],
						barrier.pending[secondId],
						acceptedTick,
						barrier.receivedTicks[secondId]
					)
				end
			end
			return
		end
		submitProductionIntent(player, intent, nil, nil)
	end)

	InputService.setIntentResultHandler(function(player, inputResult, tuple)
		if inputResult.ok then
			return
		end
		local profile = player:GetAttribute("Todo12CombatProfile")
		local sequence = if type(tuple[3]) == "number" then tuple[3] else 0
		publishResult(player, sequence, profile, inputResult, RoundService.getFixedTick())
		local state = if type(profile) == "string" then runtime.studioProfiles[profile] else nil
		local barrier = runtime.studioSemanticBarrier
		if state ~= nil and barrier ~= nil and barrier.mode == "happy" then
			local modelUserId = runtime.modelUserIds[player]
			if modelUserId ~= nil then
				state.happyPlayerOutcomes[modelUserId] = {
					inputOutcome = "rejected",
					inputReason = inputResult.reason,
					sequence = sequence,
					clientTick = if type(tuple[4]) == "number" then tuple[4] else nil,
					inputServerTick = RoundService.getFixedTick(),
				}
			end
		end
		if state ~= nil and state.currentCase ~= nil then
			state.lastInputOutcome = "input-rejected"
			state.lastInputReason = inputResult.reason
			state.lastInputSequence = sequence
			state.lastInputServerTick = RoundService.getFixedTick()
			state.lastInputClientTick = if type(tuple[4]) == "number" then tuple[4] else nil
			state.lastInputRewindTicks = nil
			local caseName = state.currentCase
			local modelUserId = runtime.modelUserIds[player]
			if caseName == "dash-iframe" and modelUserId ~= state.semanticDriverUserId then
				state.dashTargetInputOutcome = "rejected"
				state.dashTargetInputReason = inputResult.reason
				state.dashTargetInputSequence = sequence
			end
			if
				caseName == "nan-yaw"
				or caseName == "nan-vector"
				or (caseName == "replay" and state.caseStep > 0)
			then
				completeFailureCase(state, inputResult.reason or "INPUT_REASON_MISSING")
			end
		end
	end)

	if readyRemote ~= nil then
		local function handleReadyIngress(player: Player, reportedUserId: unknown)
			local admission =
				runtime.readyBoundary:admit(tostring(player.UserId), { reportedUserId }, nil)
			recordAdmission(admission.ok)
			if not admission.ok then
				return
			end
			if reportedUserId == player.UserId then
				local modelUserId = ensurePlayer(player)
				if modelUserId ~= nil then
					runtime.studioReady[modelUserId] = true
				end
			end
		end
		runtime.ingressByRemote[READY_REMOTE_NAME] = function(player: Player, payload: { unknown })
			handleReadyIngress(player, payload[1])
		end
		table.insert(runtime.connections, readyRemote.OnServerEvent:Connect(handleReadyIngress))
		if readyRemote.Parent == nil then
			readyRemote.Parent = ReplicatedStorage
		end
	end
	if controlRemote ~= nil then
		local function handleControlIngress(player: Player, payload: unknown)
			local admission =
				runtime.controlBoundary:admit(tostring(player.UserId), { payload }, nil)
			recordAdmission(admission.ok)
			if not admission.ok then
				return
			end
			if type(payload) ~= "table" then
				return
			end
			local profile = player:GetAttribute("Todo12CombatProfile")
			local state = if type(profile) == "string" then runtime.studioProfiles[profile] else nil
			local modelUserId = modelUserIdForPlayer(player)
			if payload.kind == "execute-ack" then
				if
					state ~= nil
					and modelUserId ~= nil
					and state.currentCase == payload.caseName
					and payload.index == #state.caseResults + 1
					and (payload.role == 1 or payload.role == 2)
				then
					local expectedRole = if modelUserId == state.semanticDriverUserId then 1 else 2
					if payload.role == expectedRole then
						state.dashControlAcks[expectedRole] = true
						if
							state.currentCase == "dash-iframe"
							and state.dashControlAcks[1]
							and state.dashControlAcks[2]
						then
							local barrier = runtime.studioSemanticBarrier
							if barrier ~= nil then
								beginDashDirectiveHandshake(state, barrier)
							end
						end
					end
				end
				return
			end
			if payload.kind == "dash-execute-ack" then
				if
					state ~= nil
					and modelUserId ~= nil
					and state.currentCase == "dash-iframe"
					and payload.role == 2
					and modelUserId ~= state.semanticDriverUserId
					and payload.commandId == state.dashTargetCommandId
					and payload.targetTick == state.dashTargetRequestedTick
				then
					state.dashTargetDirectiveAck = true
				end
				return
			end
			if payload.kind == "dash-execute-received" then
				if
					state ~= nil
					and modelUserId ~= nil
					and state.currentCase == "dash-iframe"
					and (payload.role == 1 or payload.role == 2)
					and payload.commandId == state.dashTargetCommandId
					and payload.targetTick == state.dashTargetRequestedTick
					and type(payload.clientTick) == "number"
				then
					local expectedRole = if modelUserId == state.semanticDriverUserId then 1 else 2
					if payload.role == expectedRole then
						if expectedRole == 1 then
							state.dashDriverDirectiveReceived = true
						else
							state.dashTargetDirectiveReceived = true
							state.dashTargetDirectiveReceivedClientTick = payload.clientTick
							state.dashTargetDirectiveReceivedServerTick =
								RoundService.getFixedTick()
						end
					end
				end
				return
			end
			if payload.kind ~= "prepare" then
				return
			end
			local index = payload.index
			if
				state == nil
				or modelUserId == nil
				or modelUserId ~= state.semanticDriverUserId
				or type(index) ~= "number"
				or index ~= #state.caseResults + 1
				or FAILURE_CASES[index] ~= payload.caseName
				or state.currentCase ~= nil
			then
				return
			end
			local caseName = FAILURE_CASES[index]
			state.currentCase = caseName
			state.caseStep = 0
			state.lastInputOutcome = nil
			state.lastInputReason = nil
			state.lastInputSequence = nil
			state.lastInputServerTick = nil
			state.lastInputClientTick = nil
			state.lastInputRewindTicks = nil
			table.clear(state.dashControlAcks)
			state.dashBarrierPendingCount = 0
			state.dashTargetInputOutcome = nil
			state.dashTargetInputReason = nil
			state.dashTargetInputSequence = nil
			state.dashTargetModelOutcome = nil
			state.dashTargetModelReason = nil
			state.dashTargetDirectiveAck = false
			state.dashTargetCommandId = nil
			state.dashTargetDirectiveSentTick = nil
			state.dashTargetDirectiveLastSentTick = nil
			state.dashTargetDirectiveSendCount = 0
			state.dashTargetDirectiveDeadlineTick = nil
			state.dashDriverDirectiveReceived = false
			state.dashTargetDirectiveReceived = false
			state.dashTargetDirectiveReceivedClientTick = nil
			state.dashTargetDirectiveReceivedServerTick = nil
			state.dashTargetRequestedTick = nil
			state.dashTargetReceiptTick = nil
			state.dashTargetClientTick = nil
			state.dashTargetServerTick = nil
			local barrier = runtime.studioSemanticBarrier
			if barrier ~= nil then
				table.clear(barrier.pending)
				table.clear(barrier.receivedTicks)
				barrier.acceptedTick = nil
				barrier.scheduledPlayer = nil
				barrier.scheduledIntent = nil
				barrier.scheduledIntentTick = nil
				barrier.scheduledIntentReceivedTick = nil
				barrier.scheduledAttackPlayer = nil
				barrier.scheduledAttackIntent = nil
				barrier.scheduledAttackTick = nil
				barrier.scheduledAttackReceivedTick = nil
				table.clear(barrier.dashDirectivePlayers)
				table.clear(barrier.dashDirectiveLastSentTicks)
				barrier.dashDirectiveCommandId = nil
			end
			runtime.studioHistoricalLos = caseName ~= "wall-historical-los"
			runtime.studioCurrentLos = caseName ~= "wall-current-los"
			local phase: Phase = if caseName == "phase1-zero-damage" then "Phase1" else "Phase2"
			ReplicatedStorage:SetAttribute("FoodChainPhase", phase)
			resetSemanticModel(phase, 90, if caseName == "teleport-range" then 20 else 4)
			state.caseBaselineHealth = healthSnapshot()
			local nowTick = RoundService.getFixedTick()
			local executePayload = {
				kind = "execute",
				index = index,
				caseName = caseName,
				serverTick = nowTick,
				phase = phase,
			}
			controlRemote:FireAllClients(executePayload)
		end
		runtime.ingressByRemote[CONTROL_REMOTE_NAME] = function(
			player: Player,
			payload: { unknown }
		)
			handleControlIngress(player, payload[1])
		end
		table.insert(runtime.connections, controlRemote.OnServerEvent:Connect(handleControlIngress))
	end
	if metricsRemote ~= nil then
		local function handleMetricsIngress(player: Player, profile: unknown, payload: unknown)
			local admission =
				runtime.metricsBoundary:admit(tostring(player.UserId), { profile, payload }, nil)
			recordAdmission(admission.ok)
			if not admission.ok then
				return
			end
			if type(profile) ~= "string" or type(payload) ~= "table" then
				return
			end
			local state = runtime.studioProfiles[profile]
			if state == nil then
				return
			end
			local modelUserId = modelUserIdForPlayer(player)
			if modelUserId == nil then
				return
			end
			local raw = payload :: { [string]: unknown }
			local evidence = state.clientEvidence[modelUserId]
			if evidence == nil then
				evidence = {
					samples = 0,
					networkSamples = 0,
					frameSamples = 0,
					observationSamples = 0,
					networkWarmupSamples = 0,
					frameWarmupSamples = 0,
					observationWarmupSamples = 0,
					networkMeasuredFirstSample = 0,
					networkMeasuredLastSample = 0,
					frameMeasuredFirstSample = 0,
					frameMeasuredLastSample = 0,
					observationMeasuredFirstSample = 0,
					observationMeasuredLastSample = 0,
					observationIntervalSeconds = 0,
					observationSeconds = 0,
					networkProfileSource = "",
					units = {},
					remoteMeasurement = "",
					raw = PerformanceSampler.newRawSeries(),
					complete = false,
					invalidReason = nil,
				}
				state.clientEvidence[modelUserId] = evidence
			end
			if raw.kind == "samples" then
				if type(raw.startIndex) ~= "number" then
					evidence.invalidReason = "RAW_SAMPLE_ORDER_INVALID"
					return
				end
				local valid, validationReason = PerformanceSampler.appendValidatedChunk(
					evidence.raw,
					raw.startIndex,
					raw.values,
					100
				)
				if not valid then
					evidence.invalidReason = validationReason or "RAW_SAMPLE_INVALID"
				end
			elseif raw.kind == "complete" then
				if
					evidence.invalidReason ~= nil
					or raw.samples ~= PERFORMANCE_SAMPLE_COUNT
					or raw.networkSamples ~= PERFORMANCE_SAMPLE_COUNT
					or raw.frameSamples ~= PERFORMANCE_SAMPLE_COUNT
					or raw.observationSamples ~= PERFORMANCE_SAMPLE_COUNT
					or not PerformanceSampler.hasExactRawLengths(
						evidence.raw,
						PERFORMANCE_SAMPLE_COUNT
					)
					or type(raw.networkWarmupSamples) ~= "number"
					or raw.networkWarmupSamples <= 0
					or type(raw.frameWarmupSamples) ~= "number"
					or raw.frameWarmupSamples <= 0
					or type(raw.observationWarmupSamples) ~= "number"
					or raw.observationWarmupSamples <= 0
					or raw.networkMeasuredFirstSample ~= raw.networkWarmupSamples + 1
					or raw.networkMeasuredLastSample ~= raw.networkWarmupSamples + raw.samples
					or raw.frameMeasuredFirstSample ~= raw.frameWarmupSamples + 1
					or raw.frameMeasuredLastSample ~= raw.frameWarmupSamples + raw.samples
					or raw.observationMeasuredFirstSample ~= raw.observationWarmupSamples + 1
					or raw.observationMeasuredLastSample ~= raw.observationWarmupSamples + raw.observationSamples
					or raw.observationIntervalSeconds ~= 1 / OBSERVATION_HZ
					or type(raw.observationSeconds) ~= "number"
					or not finite(raw.observationSeconds)
					or raw.observationSeconds < 10
					or raw.networkProfileSource ~= "StudioNetworkSettings"
					or type(raw.units) ~= "table"
					or type(raw.remoteMeasurement) ~= "string"
				then
					evidence.invalidReason = "RAW_SAMPLE_COMPLETION_INVALID"
					return
				end
				local rawUnits = raw.units :: { [string]: unknown }
				if
					rawUnits.latency ~= "ms"
					or rawUnits.frame ~= "ms"
					or rawUnits.memory ~= "MiB"
					or rawUnits.instances ~= "count"
					or rawUnits.remoteRate ~= "KiB/s"
					or raw.remoteMeasurement
						~= "logical combat RemoteEvent payload bytes per fixed observation interval"
				then
					evidence.invalidReason = "RAW_SAMPLE_UNITS_INVALID"
					return
				end
				evidence.samples = raw.samples
				evidence.networkSamples = raw.networkSamples
				evidence.frameSamples = raw.frameSamples
				evidence.observationSamples = raw.observationSamples
				evidence.networkWarmupSamples = raw.networkWarmupSamples
				evidence.frameWarmupSamples = raw.frameWarmupSamples
				evidence.observationWarmupSamples = raw.observationWarmupSamples
				evidence.networkMeasuredFirstSample = raw.networkMeasuredFirstSample
				evidence.networkMeasuredLastSample = raw.networkMeasuredLastSample
				evidence.frameMeasuredFirstSample = raw.frameMeasuredFirstSample
				evidence.frameMeasuredLastSample = raw.frameMeasuredLastSample
				evidence.observationMeasuredFirstSample = raw.observationMeasuredFirstSample
				evidence.observationMeasuredLastSample = raw.observationMeasuredLastSample
				evidence.observationIntervalSeconds = raw.observationIntervalSeconds
				evidence.observationSeconds = raw.observationSeconds
				evidence.networkProfileSource = raw.networkProfileSource
				evidence.units = rawUnits :: { [string]: string }
				evidence.remoteMeasurement = raw.remoteMeasurement
				evidence.complete = true
			end
		end
		runtime.ingressByRemote[METRICS_REMOTE_NAME] = function(
			player: Player,
			payload: { unknown }
		)
			handleMetricsIngress(player, payload[1], payload[2])
		end
		table.insert(runtime.connections, metricsRemote.OnServerEvent:Connect(handleMetricsIngress))
	end
end

local function beginStudioProfile(profile: string): boolean
	local runtime = activeRuntime
	if runtime == nil or not runtime.studioMode or runtime.studioStartRemote == nil then
		return false
	end
	local delayMs = tonumber(profile)
	if delayMs == nil or (delayMs ~= 0 and delayMs ~= 50 and delayMs ~= 150) then
		return false
	end
	if studioNetworkProfile() ~= profile then
		return false
	end
	runtime.studioProfiles[profile] = {
		validated = 0,
		modelAccepted = 0,
		modelRejected = 0,
		networkProfileSource = "StudioNetworkSettings",
		clientEvidence = {},
		serverEvidence = {
			frameWarmupSamples = SERVER_FRAME_WARMUP_COUNT,
			frameSamples = 0,
			observationWarmupSamples = OBSERVATION_WARMUP_COUNT,
			observationSamples = 0,
			observationIntervalSeconds = 1 / OBSERVATION_HZ,
			observationSeconds = 0,
			units = {
				frame = "ms",
				memory = "MiB",
				instances = "count",
				remoteRate = "KiB/s",
			},
			remoteMeasurement = "logical combat RemoteEvent payload bytes per fixed observation interval",
			serverFrameDurationsMs = {},
			luaHeapMiB = {},
			totalMemoryMiB = {},
			instanceCounts = {},
			ownedInstanceCounts = {},
			remoteInboundKiBps = {},
			remoteOutboundKiBps = {},
			remoteCombinedKiBps = {},
			sampler = PerformanceSampler.new({
				sampleCount = PERFORMANCE_SAMPLE_COUNT,
				frameWarmupSamples = SERVER_FRAME_WARMUP_COUNT,
				observationWarmupSamples = OBSERVATION_WARMUP_COUNT,
				observationHz = OBSERVATION_HZ,
				intentHz = 60,
				intentCount = 0,
			}),
			profileStartedAt = os.clock(),
			remoteInboundBytes = 0,
			remoteOutboundBytes = 0,
		},
		semanticComplete = false,
		semanticInvalidReason = nil,
		scenarioName = "combat_trade_rewind",
		tradeTrace = {},
		caseResults = {},
		performanceDiagnostics = {
			gating = false,
			owner = "Todo21/Todo22",
			status = "diagnostic-only",
		},
		currentCase = nil,
		caseStep = 0,
		caseBaselineHealth = {},
		pendingUntilTick = nil,
		semanticDriverUserId = nil,
		lastInputOutcome = nil,
		lastInputReason = nil,
		lastInputSequence = nil,
		lastInputServerTick = nil,
		lastInputClientTick = nil,
		lastInputRewindTicks = nil,
		dashControlAcks = {},
		dashBarrierPendingCount = 0,
		dashTargetInputOutcome = nil,
		dashTargetInputReason = nil,
		dashTargetInputSequence = nil,
		dashTargetModelOutcome = nil,
		dashTargetModelReason = nil,
		dashTargetDirectiveAck = false,
		dashTargetCommandId = nil,
		dashTargetDirectiveSentTick = nil,
		dashTargetDirectiveLastSentTick = nil,
		dashTargetDirectiveSendCount = 0,
		dashTargetDirectiveDeadlineTick = nil,
		dashDriverDirectiveReceived = false,
		dashTargetDirectiveReceived = false,
		dashTargetDirectiveReceivedClientTick = nil,
		dashTargetDirectiveReceivedServerTick = nil,
		dashTargetRequestedTick = nil,
		dashTargetReceiptTick = nil,
		dashTargetClientTick = nil,
		dashTargetServerTick = nil,
		happyPlayerOutcomes = {},
		happyPendingCount = 0,
		happyAcceptedTick = nil,
		happyModelTick = nil,
		happyDeaths = 0,
		happyHealth = {},
		happyLedger = {},
		happyGeometryDiagnostics = {},
	}
	local args = exactTodo12Args()
	local mode = if args == nil then "" else args[3]
	local ordered = Players:GetPlayers()
	for _, player in ordered do
		runtime.semanticModelUserId(player)
	end
	ordered = (function(): { Player }
		table.sort(ordered, function(left: Player, right: Player): boolean
			return (runtime.modelUserIds[left] or math.huge)
				< (runtime.modelUserIds[right] or math.huge)
		end)
		return ordered
	end)()
	if #ordered ~= 2 then
		return false
	end
	if mode == "happy" then
		runtime.studioHistoricalLos = true
		runtime.studioCurrentLos = true
		ReplicatedStorage:SetAttribute("FoodChainPhase", "Phase2")
		runtime.semanticReset("Phase2", 90, 4)
		runtime.studioSemanticBarrier = {
			mode = "happy",
			pending = {},
			receivedTicks = {},
			acceptedTick = nil,
			dashDirectivePlayers = {},
			dashDirectiveLastSentTicks = {},
		}
	else
		runtime.studioSemanticBarrier = {
			mode = "failure",
			pending = {},
			receivedTicks = {},
			acceptedTick = nil,
			dashDirectivePlayers = {},
			dashDirectiveLastSentTicks = {},
		}
		runtime.studioProfiles[profile].scenarioName = "combat_failure_matrix"
		runtime.studioProfiles[profile].semanticDriverUserId = runtime.modelUserIds[ordered[1]]
	end
	for role, player in ordered do
		player:SetAttribute("Todo12CombatProfile", profile)
		runtime.studioStartRemote:FireClient(player, {
			profile = profile,
			mode = mode,
			role = role,
			scenarioName = runtime.studioProfiles[profile].scenarioName,
			serverTick = RoundService.getFixedTick(),
		})
	end
	return true
end

local function getStudioDiagnostics()
	local runtime = activeRuntime
	if runtime == nil then
		return nil
	end
	local ready = 0
	for _ in runtime.studioReady do
		ready += 1
	end
	return {
		ready = ready,
		profiles = runtime.studioProfiles,
		model = runtime.model.snapshot(),
	}
end

local function getTodo14IngressDiagnosticsForStudioTests(player: Player)
	local runtime = activeRuntime
	if runtime == nil or exactTodo14Args() == nil then
		error("TODO14_COMBAT_INGRESS_DIAGNOSTICS_DENIED")
	end
	local modelUserId = runtime.semanticModelUserId(player)
	local root, humanoid = rootAndHumanoid(player)
	return {
		modelUserId = modelUserId,
		model = runtime.model.snapshot(),
		rootPosition = if root == nil then nil else root.Position,
		humanoidHealth = if humanoid == nil then nil else humanoid.Health,
		walkSpeed = if humanoid == nil then nil else humanoid.WalkSpeed,
	}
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
		error("TODO21_COMBAT_INGRESS_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	local ingress = if runtime == nil then nil else runtime.ingressByRemote[remoteName]
	if runtime == nil or ingress == nil then
		error("TODO21_COMBAT_INGRESS_UNAVAILABLE")
	end
	local boundary = if remoteName == READY_REMOTE_NAME
		then runtime.readyBoundary
		elseif remoteName == CONTROL_REMOTE_NAME then runtime.controlBoundary
		elseif remoteName == METRICS_REMOTE_NAME then runtime.metricsBoundary
		else nil
	if boundary == nil then
		error("TODO21_COMBAT_REMOTE_UNKNOWN")
	end
	local before = boundary:diagnostics()
	local acceptedBefore, deniedBefore = securityCounts()
	ingress(player, payload)
	local after = boundary:diagnostics()
	local acceptedAfter, deniedAfter = securityCounts()
	local reason: string? = nil
	if after.rateDenied > before.rateDenied then
		reason = "REMOTE_RATE_LIMITED"
	elseif after.shapeDenied > before.shapeDenied then
		reason = "REMOTE_SHAPE_REJECTED"
	elseif after.sequenceDenied > before.sequenceDenied then
		reason = "REMOTE_SEQUENCE_REJECTED"
	end
	return {
		remoteName = remoteName,
		handlerInvocations = 1,
		admitted = after.accepted > before.accepted,
		reason = reason,
		mutationBefore = acceptedBefore + deniedBefore,
		mutationAfter = acceptedAfter + deniedAfter,
	}
end

return table.freeze({
	start = start,
	stop = stop,
	newHarness = CombatModel.new,
	resolveAuthoritativeUserId = resolveAuthoritativeUserId,
	sweepCharacterVolume = sweepCharacterVolume,
	beginStudioProfile = beginStudioProfile,
	getStudioDiagnostics = getStudioDiagnostics,
	getTodo14IngressDiagnosticsForStudioTests = getTodo14IngressDiagnosticsForStudioTests,
	invokeRemoteIngressForStudioTests = invokeRemoteIngressForStudioTests,
	observeDeathHandoff = observeDeathHandoff,
})
