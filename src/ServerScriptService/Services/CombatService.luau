--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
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
type StudioClientSummary = {
	samples: number,
	ackP95Ms: number,
	convergenceP99Ms: number,
	networkProfileSource: string,
}
type StudioProfile = {
	validated: number,
	modelAccepted: number,
	modelRejected: number,
	networkProfileSource: string,
	clientSummaries: { [number]: StudioClientSummary },
}
type Runtime = {
	model: Model,
	disconnectFixedStep: () -> (),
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
}

local activeRuntime: Runtime? = nil
local RESULT_REMOTE_NAME = "FoodChainCombatResult"
local READY_REMOTE_NAME = "FoodChainCombatClientReady"
local START_REMOTE_NAME = "FoodChainCombatStart"
local METRICS_REMOTE_NAME = "FoodChainCombatMetrics"
local STUDIO_USER_ID_BASE = 8_000_000_000_000_000

local function integer(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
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

local function sweep(from: Vector3, to: Vector3): Vector3
	local direction = to - from
	if direction.Magnitude <= 0.001 then
		return to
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
	if result == nil then
		return to
	end
	return result.Position - direction.Unit * 0.25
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
		sweep = sweep,
	})
	local runtime: Runtime = {
		model = model,
		disconnectFixedStep = function() end,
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
	}
	activeRuntime = runtime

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
			metricsRemote.OnServerEvent:Connect(function(player, profile, summary)
				if type(profile) ~= "string" or type(summary) ~= "table" then
					return
				end
				local state = runtime.studioProfiles[profile]
				if state == nil then
					return
				end
				local raw = summary :: { [string]: unknown }
				if
					type(raw.samples) == "number"
					and type(raw.ackP95Ms) == "number"
					and type(raw.convergenceP99Ms) == "number"
					and raw.networkProfileSource == "StudioNetworkSettings"
				then
					local modelUserId = modelUserIdForPlayer(player)
					if modelUserId == nil then
						return
					end
					state.clientSummaries[modelUserId] = {
						samples = raw.samples,
						ackP95Ms = raw.ackP95Ms,
						convergenceP99Ms = raw.convergenceP99Ms,
						networkProfileSource = raw.networkProfileSource,
					}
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
		clientSummaries = {},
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
	beginStudioProfile = beginStudioProfile,
	getStudioDiagnostics = getStudioDiagnostics,
})
