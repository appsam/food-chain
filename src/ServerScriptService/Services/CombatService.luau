--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
local PerformanceSampler = require(ReplicatedStorage.Shared.Combat.PerformanceSampler)
local InputService = require(script.Parent.InputService)
local RoundService = require(script.Parent.RoundService)

type Phase = CombatModel.Phase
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
	studioProfiles: { [string]: StudioProfile },
	studioReady: { [number]: boolean },
	modelUserIds: { [Player]: number },
	modelUserIdOwners: { [number]: Player },
	nextStudioOrdinal: number,
	seeded: { [Player]: boolean },
	studioMode: boolean,
	instanceCount: number,
	ownedInstanceCount: number,
}

local activeRuntime: Runtime? = nil
local RESULT_REMOTE_NAME = "FoodChainCombatResult"
local READY_REMOTE_NAME = "FoodChainCombatClientReady"
local START_REMOTE_NAME = "FoodChainCombatStart"
local METRICS_REMOTE_NAME = "FoodChainCombatMetrics"
local STUDIO_USER_ID_BASE = 8_000_000_000_000_000
local DASH_SWEEP_SIZE = Vector3.new(4, 5, 4)
local DASH_SWEEP_SKIN = 0.25
local PERFORMANCE_SAMPLE_COUNT = 1000
local SERVER_FRAME_WARMUP_COUNT = 60
local OBSERVATION_WARMUP_COUNT = 100
local OBSERVATION_HZ = 100
local INTENT_PAYLOAD_BYTES = 48
local RESULT_PAYLOAD_BYTES = 64

local function integer(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function countInstances(): (number, number)
	local total = 0
	local owned = 0
	for _, instance in game:GetDescendants() do
		total += 1
		if instance:GetAttribute("OwnedBy") ~= nil then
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

local function studioMode(): boolean
	local args: unknown = StudioTestService:GetTestArgs()
	return RunService:IsStudio() and type(args) == "string" and string.sub(args, 1, 7) == "todo12:"
end

local function studioNetworkProfile(): string?
	local args: unknown = StudioTestService:GetTestArgs()
	if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo12:" then
		return nil
	end
	local profile = string.split(args, ":")[11]
	if profile == "0" or profile == "50" or profile == "150" then
		return profile
	end
	return nil
end

local function ensureRemote(name: string, owner: string): (RemoteEvent, boolean)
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
	remote.Parent = ReplicatedStorage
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
	if runtime == nil then
		return
	end
	runtime.disconnectFixedStep()
	runtime.disconnectHeartbeat()
	runtime.disconnectRound()
	for _, connection in runtime.connections do
		connection:Disconnect()
	end
	for _, remote in runtime.ownedRemotes do
		remote:Destroy()
	end
end

local function start()
	if activeRuntime ~= nil then
		return
	end
	local isStudioMode = studioMode()
	local resultRemote, ownsResult = ensureRemote(RESULT_REMOTE_NAME, "FoodChainCombatService")
	local readyRemote: RemoteEvent? = nil
	local startRemote: RemoteEvent? = nil
	local metricsRemote: RemoteEvent? = nil
	local ownedRemotes: { RemoteEvent } = {}
	if ownsResult then
		table.insert(ownedRemotes, resultRemote)
	end
	if isStudioMode then
		local ready, ownsReady = ensureRemote(READY_REMOTE_NAME, "FoodChainCombatService")
		local startSignal, ownsStart = ensureRemote(START_REMOTE_NAME, "FoodChainCombatService")
		local metrics, ownsMetrics = ensureRemote(METRICS_REMOTE_NAME, "FoodChainCombatService")
		readyRemote = ready
		startRemote = startSignal
		metricsRemote = metrics
		if ownsReady then
			table.insert(ownedRemotes, ready)
		end
		if ownsStart then
			table.insert(ownedRemotes, startSignal)
		end
		if ownsMetrics then
			table.insert(ownedRemotes, metrics)
		end
	end
	local model = CombatModel.new({
		seed = 41001,
		phase = if isStudioMode then "Phase2" else coarsePhase(),
		initialTick = RoundService.getFixedTick(),
		historicalLineOfSight = function(from: Vector3, to: Vector3, _tick: number): boolean
			return lineOfSight(from, to)
		end,
		currentLineOfSight = lineOfSight,
		sweep = sweepCharacterVolume,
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
		studioProfiles = {},
		studioReady = {},
		modelUserIds = {},
		modelUserIdOwners = {},
		nextStudioOrdinal = 0,
		seeded = {},
		studioMode = isStudioMode,
		instanceCount = 0,
		ownedInstanceCount = 0,
	}
	runtime.instanceCount, runtime.ownedInstanceCount = countInstances()
	activeRuntime = runtime
	table.insert(
		runtime.connections,
		game.DescendantAdded:Connect(function(instance: Instance)
			runtime.instanceCount += 1
			if instance:GetAttribute("OwnedBy") ~= nil then
				runtime.ownedInstanceCount += 1
			end
		end)
	)
	table.insert(
		runtime.connections,
		game.DescendantRemoving:Connect(function(instance: Instance)
			runtime.instanceCount -= 1
			if instance:GetAttribute("OwnedBy") ~= nil then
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

	runtime.disconnectFixedStep = RoundService.observeFixedStep(function(tick: number)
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
		runtime.model.step(tick)
		local snapshot = runtime.model.snapshot()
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

	InputService.setValidatedIntentHandler(function(player: Player, intent: Intent)
		local modelUserId = ensurePlayer(player)
		local profile = player:GetAttribute("Todo12CombatProfile")
		local profileState = if type(profile) == "string"
			then runtime.studioProfiles[profile]
			else nil
		if profileState ~= nil then
			profileState.validated += 1
			profileState.serverEvidence.remoteInboundBytes += INTENT_PAYLOAD_BYTES
		end
		local result = if modelUserId ~= nil and runtime.seeded[player]
			then runtime.model.submit(modelUserId, {
				sequence = intent.sequence,
				action = intent.command,
				state = intent.state,
				clientTick = intent.clientTick,
				cameraYaw = intent.cameraYaw,
				rttMs = networkRttMs(player),
			}, RoundService.getFixedTick())
			else { ok = false, reason = "COMBAT_CHARACTER_UNAVAILABLE" }
		if profileState ~= nil then
			if result.ok then
				profileState.modelAccepted += 1
			else
				profileState.modelRejected += 1
			end
		end
		resultRemote:FireClient(player, {
			ok = true,
			sequence = intent.sequence,
			serverTick = RoundService.getFixedTick(),
			actionAccepted = result.ok,
			reason = result.reason,
			profile = profile,
		})
		if profileState ~= nil then
			profileState.serverEvidence.remoteOutboundBytes += RESULT_PAYLOAD_BYTES
		end
	end)

	if readyRemote ~= nil then
		table.insert(
			runtime.connections,
			readyRemote.OnServerEvent:Connect(function(player, reportedUserId)
				if reportedUserId == player.UserId then
					local modelUserId = modelUserIdForPlayer(player)
					if modelUserId ~= nil then
						runtime.studioReady[modelUserId] = true
					end
				end
			end)
		)
	end
	if metricsRemote ~= nil then
		table.insert(
			runtime.connections,
			metricsRemote.OnServerEvent:Connect(function(player, profile, payload)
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
			end)
		)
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
	}
	for _, player in Players:GetPlayers() do
		player:SetAttribute("Todo12CombatProfile", profile)
	end
	runtime.studioStartRemote:FireAllClients(profile)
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

return table.freeze({
	start = start,
	stop = stop,
	newHarness = CombatModel.new,
	resolveAuthoritativeUserId = resolveAuthoritativeUserId,
	sweepCharacterVolume = sweepCharacterVolume,
	beginStudioProfile = beginStudioProfile,
	getStudioDiagnostics = getStudioDiagnostics,
})
